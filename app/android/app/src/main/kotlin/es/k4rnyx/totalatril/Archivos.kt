// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

package es.k4rnyx.totalatril

import android.Manifest
import android.app.Activity
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.storage.StorageManager
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.provider.MediaStore
import android.provider.Settings
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors
import java.util.zip.ZipFile

/**
 * Archivos y carpetas elegidos con el selector del sistema (memoria, tarjetas, pendrives, Drive…). Se conserva el
 * permiso para volver a abrirlos desde los recientes. Los originales solo se leen: se trabaja con una copia en la caché,
 * y solo se escribe en las copias anotadas.
 */
class Archivos(private val actividad: Activity) {
    private val hilos = Executors.newFixedThreadPool(3)
    private val principal = Handler(Looper.getMainLooper())
    private var pendiente: MethodChannel.Result? = null
    private val resolver get() = actividad.contentResolver

    fun manejar(llamada: MethodCall, resultado: MethodChannel.Result) {
        val id = llamada.argument<String>("id") ?: ""
        when (llamada.method) {
            "elegirArchivos" -> lanzar(resultado, PEDIR_ARCHIVOS, Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                val fotos = llamada.argument<Boolean>("imagenes") == true
                if (fotos) type = "image/*" else putExtra(Intent.EXTRA_MIME_TYPES, arrayOf(
                    "application/pdf", "image/*", "text/plain", "application/msword", DOCX,
                    "application/vnd.ms-word.document.macroenabled.12",
                    // Los .cho no tienen tipo propio.
                    "application/octet-stream",
                ))
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                empezarEn(id)
            })
            "elegirFotos" -> {
                // El de Android 13 en adelante, la galería de siempre o, si no hay ninguna, el selector de archivos.
                val suyo = Build.VERSION.SDK_INT >= 33
                val galeria = if (suyo) Intent(MediaStore.ACTION_PICK_IMAGES).apply {
                    type = "image/*"
                    putExtra(MediaStore.EXTRA_PICK_IMAGES_MAX, minOf(30, MediaStore.getPickImagesMaxLimit()))
                } else Intent(Intent.ACTION_PICK, MediaStore.Images.Media.EXTERNAL_CONTENT_URI).apply {
                    setDataAndType(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, "image/*")
                    putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                }
                lanzar(resultado, PEDIR_ARCHIVOS, galeria, otro = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "image/*"
                    putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                })
            }
            "foto" -> {
                // La cámara solo puede escribir en este archivo; luego se lleva a donde lo quiere la aplicación.
                val f = File(File(actividad.cacheDir, "camara").apply { mkdirs() }, "foto.jpg").apply { delete() }
                val uri = FileProvider.getUriForFile(actividad, "${actividad.packageName}.compartir", f)
                destinoFoto = File(llamada.argument<String>("ruta")!!)
                lanzar(resultado, PEDIR_FOTO, Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                    putExtra(MediaStore.EXTRA_OUTPUT, uri)
                    // Las versiones antiguas solo pasan el permiso con el ClipData.
                    clipData = ClipData.newRawUri("", uri)
                    addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }, "Este aparato no tiene una aplicación de cámara.")
            }
            "elegirCarpeta" -> lanzar(resultado, PEDIR_CARPETA, carpetaDe(llamada.argument<String>("uuid")).apply {
                empezarEn(id)
                if (llamada.argument<Boolean>("escribir") == true) addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
            })
            "elegirDestino" -> lanzar(resultado, PEDIR_DESTINO, Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = if (llamada.argument<String>("nombre")?.endsWith(".totalatril") == true) "application/octet-stream" else PDF
                putExtra(Intent.EXTRA_TITLE, llamada.argument<String>("nombre") ?: "Partitura.pdf")
                empezarEn(id)
                addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
            })
            "crearCarpeta" -> enSegundoPlano(resultado) { crearCarpeta(Uri.parse(id), llamada.argument<String>("nombre")!!) }
            "guardarEn" -> enSegundoPlano(resultado) {
                guardarEn(File(llamada.argument<String>("ruta")!!), Uri.parse(id), llamada.argument<String>("nombre")!!)
            }
            "sobrescribir" -> enSegundoPlano(resultado) {
                val u = Uri.parse(id)
                // Al elegir el sitio, Android ya ha creado el archivo vacío: si luego no se puede escribir, no se deja ahí un PDF que no se abre.
                val vacio = tamano(u) == 0L
                try {
                    escribir(File(llamada.argument<String>("ruta")!!), u)
                } catch (e: Exception) {
                    if (vacio) try {
                        DocumentsContract.deleteDocument(resolver, u)
                    } catch (_: Exception) {
                    }
                    throw e
                }
                null
            }
            "renombrar" -> enSegundoPlano(resultado) { renombrar(Uri.parse(id), llamada.argument<String>("nombre")!!) }
            // Solo grabaciones, y después de preguntar.
            "borrar" -> enSegundoPlano(resultado) {
                if (!DocumentsContract.deleteDocument(resolver, Uri.parse(id))) throw IllegalStateException("Android no ha podido eliminarlo.")
                null
            }
            "listar" -> enSegundoPlano(resultado) { listar(Uri.parse(id)) }
            "preparar" -> enSegundoPlano(resultado) { preparar(Uri.parse(id)) }
            // Sin aligerar la caché hasta el final: hacen falta todos a la vez.
            "prepararVarios" -> enSegundoPlano(resultado) {
                llamada.argument<List<String>>("ids")!!.map { preparar(Uri.parse(it), aligerar = false) }
            }
            "enviar" -> try {
                enviar(llamada.argument<List<String>>("rutas")!!.map { File(it) })
                resultado.success(null)
            } catch (e: Exception) {
                resultado.error("sin_compartir", "Este aparato no tiene con qué compartirlo.", null)
            }
            "enviarTexto" -> try {
                val t = Intent(Intent.ACTION_SEND).setType("text/plain")
                    .putExtra(Intent.EXTRA_TEXT, llamada.argument<String>("texto"))
                    .putExtra(Intent.EXTRA_SUBJECT, llamada.argument<String>("titulo"))
                actividad.startActivity(Intent.createChooser(t, null))
                resultado.success(null)
            } catch (e: Exception) {
                resultado.error("sin_compartir", "Este aparato no tiene con qué compartirlo.", null)
            }
            "verCarpeta" -> try {
                verCarpeta(Uri.parse(id))
                resultado.success(null)
            } catch (e: Exception) {
                resultado.error("sin_explorador", "Este aparato no deja abrir la carpeta desde otra aplicación.", null)
            }
            "editar" -> try {
                resultado.success(editar(Uri.parse(id)))
            } catch (e: Exception) {
                resultado.error("sin_programa", "No hay ninguna aplicación que abra este archivo, como Word o Google Docs.", null)
            }
            "pdfium" -> enSegundoPlano(resultado) { pdfium() }
            "recibidos" -> {
                val l = llegados
                llegados = emptyList()
                enSegundoPlano(resultado) { l.map { recibir(it) } }
            }
            "tieneDrive" -> resultado.success(actividad.packageManager.getLaunchIntentForPackage(DRIVE) != null)
            "abrirDrive" -> resultado.success(
                actividad.packageManager.getLaunchIntentForPackage(DRIVE)?.let {
                    try {
                        actividad.startActivity(it)
                        true
                    } catch (_: Exception) {
                        false
                    }
                } ?: false,
            )
            "existe" -> enSegundoPlano(resultado) { existe(Uri.parse(id)) }
            "soltar" -> resultado.success(soltar(Uri.parse(id)))
            "unidades" -> enSegundoPlano(resultado) { unidades() }
            "microfono" -> pedirMicro(resultado)
            "vibrar" -> resultado.success(vibrar(llamada.argument<Int>("fuerza") ?: 1))
            "expulsar" -> resultado.success(abrirAjustes(Settings.ACTION_INTERNAL_STORAGE_SETTINGS, Settings.ACTION_MEMORY_CARD_SETTINGS))
            "bluetooth" -> resultado.success(abrirAjustes(Settings.ACTION_BLUETOOTH_SETTINGS))
            "pantallaEncendida" -> {
                val f = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                if (llamada.argument<Boolean>("si") == true) actividad.window.addFlags(f) else actividad.window.clearFlags(f)
                resultado.success(null)
            }
            else -> resultado.notImplemented()
        }
    }

    fun cerrar() = hilos.shutdown()

    // ---- PDFium ---------------------------------------------------------------

    /**
     * Android 5 y 6 traen su propio libpdfium.so, ya cargado y sin lo que hace falta: pidiendo el nuestro por su nombre, aunque sea
     * con la ruta entera, dan el suyo. Con otro nombre no hay confusión. null: desde Android 7 cada aplicación ve solo las suyas.
     */
    private fun pdfium(): String? {
        if (Build.VERSION.SDK_INT >= 24) return null
        val info = actividad.applicationInfo
        val suya = File(info.nativeLibraryDir, "libpdfium.so")
        val carpeta = File(actividad.filesDir, "nativo").apply { mkdirs() }
        // La fecha de la instalación, en el nombre: con una versión nueva de la aplicación se copia otra vez.
        val cuando = actividad.packageManager.getPackageInfo(actividad.packageName, 0).lastUpdateTime
        val destino = File(carpeta, "libpdfium_atril_$cuando.so")
        if (!destino.isFile) {
            val parcial = File(carpeta, "parcial")
            if (suya.isFile) {
                suya.copyTo(parcial, overwrite = true)
            } else {
                ZipFile(info.sourceDir).use { z ->
                    val e = Build.SUPPORTED_ABIS.firstNotNullOf { z.getEntry("lib/$it/libpdfium.so") }
                    z.getInputStream(e).use { de -> parcial.outputStream().use { de.copyTo(it) } }
                }
            }
            if (!parcial.renameTo(destino)) throw IllegalStateException("No se puede preparar el lector de PDF.")
            // Las nuestras de versiones anteriores.
            carpeta.listFiles { f -> f.name.startsWith("libpdfium_atril_") && f != destino }?.forEach { it.delete() }
        }
        return destino.path
    }

    // ---- Lo que llega de otras aplicaciones -----------------------------------

    private var llegados = emptyList<Uri>()
    var avisar: (() -> Unit)? = null

    fun llega(i: Intent) {
        if (i.action != Recibir.ACCION) return
        llegados = i.clipData?.let { c -> List(c.itemCount) { c.getItemAt(it).uri } }.orEmpty().filterNotNull()
        if (llegados.isNotEmpty()) avisar?.invoke()
    }

    private val recibidas get() = File(actividad.filesDir, "recibidas")

    /** El permiso es solo para ahora: se guarda una copia, para poder volver a ella desde los recientes. */
    private fun recibir(uri: Uri): Map<String, String> {
        val nombre = (resolver.query(uri, null, null, null, null)?.use { c ->
            val i = c.getColumnIndex(Document.COLUMN_DISPLAY_NAME)
            if (i >= 0 && c.moveToFirst()) c.getString(i) else null
        } ?: uri.lastPathSegment?.substringAfterLast('/') ?: "Partitura").replace(Regex("[/\\\\:*?\"<>|]"), "_")
        // Algunas no dicen la extensión.
        val extension = if (nombre.substringAfterLast('.', "").length in 2..6) "" else when (resolver.getType(uri)) {
            PDF -> ".pdf"
            DOCX -> ".docx"
            "application/msword" -> ".doc"
            "text/plain" -> ".txt"
            "image/png" -> ".png"
            "image/webp" -> ".webp"
            "image/jpeg" -> ".jpg"
            else -> ""
        }
        recibidas.mkdirs()
        val parcial = File(recibidas, ".parcial-${System.nanoTime()}")
        try {
            (resolver.openInputStream(uri) ?: throw IllegalStateException("No se puede leer $nombre."))
                .use { e -> parcial.outputStream().use { s -> e.copyTo(s, 1 shl 18) } }
            if (parcial.length() == 0L) throw IllegalStateException("«$nombre» ha llegado vacía.")
            val base = (nombre + extension).substringBeforeLast('.')
            val fin = (nombre + extension).substringAfterLast('.', "").let { if (it.isEmpty()) "" else ".$it" }
            var n = 1
            while (true) {
                val f = File(recibidas, if (n == 1) "$base$fin" else "$base ($n)$fin")
                // La misma otra vez: vale la que hay, con sus anotaciones.
                val ya = f.isFile && f.length() == parcial.length() && iguales(f, parcial)
                if (!ya && f.exists()) {
                    n++
                    continue
                }
                if (!ya && !parcial.renameTo(f)) throw IllegalStateException("No se puede guardar $nombre.")
                return mapOf("id" to direccion(f).toString(), "nombre" to f.name)
            }
        } finally {
            parcial.delete()
        }
    }

    private fun iguales(a: File, b: File): Boolean = a.inputStream().buffered(1 shl 16).use { x ->
        b.inputStream().buffered(1 shl 16).use { y ->
            var igual = true
            while (igual) {
                val n = x.read()
                igual = n == y.read()
                if (n < 0) break
            }
            igual
        }
    }

    private fun direccion(f: File): Uri = Uri.Builder().scheme("content").authority(RECIBIDAS).appendPath(f.name).build()

    /** El archivo, si es una de las recibidas. */
    private fun propio(u: Uri): File? =
        if (u.authority == RECIBIDAS) File(recibidas, File(u.lastPathSegment ?: "").name) else null

    // ---- Selector del sistema -------------------------------------------------

    private fun Intent.empezarEn(id: String) {
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        if (id.isNotEmpty() && Build.VERSION.SDK_INT >= 26) {
            val u = Uri.parse(id)
            putExtra(DocumentsContract.EXTRA_INITIAL_URI, if (esSoloArbol(u)) documentoDe(u) else u)
        }
    }

    /** El selector de carpetas, abierto en la unidad [uuid] si Android lo permite (desde Android 10). */
    private fun carpetaDe(uuid: String?): Intent {
        if (uuid != null && Build.VERSION.SDK_INT >= 29) {
            val sm = actividad.getSystemService(Context.STORAGE_SERVICE) as StorageManager
            sm.storageVolumes.firstOrNull { it.uuid == uuid }?.let { return it.createOpenDocumentTreeIntent() }
        }
        return Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
    }

    private var destinoFoto: File? = null

    private fun lanzar(
        resultado: MethodChannel.Result, codigo: Int, intento: Intent, sin: String = "Este aparato no tiene selector de archivos.",
        otro: Intent? = null,
    ) {
        pendiente?.success(null)
        pendiente = resultado
        try {
            @Suppress("DEPRECATION")
            actividad.startActivityForResult(intento, codigo)
        } catch (e: Exception) {
            pendiente = null
            if (otro != null) return lanzar(resultado, codigo, otro, sin)
            resultado.error("sin_selector", sin, null)
        }
    }

    fun alResultado(codigo: Int, estado: Int, datos: Intent?): Boolean {
        if (codigo == PEDIR_FOTO) {
            val resultado = pendiente ?: return true
            pendiente = null
            val f = File(File(actividad.cacheDir, "camara"), "foto.jpg")
            val destino = destinoFoto
            if (estado != Activity.RESULT_OK || destino == null || f.length() == 0L) {
                resultado.success(false)
            } else {
                enSegundoPlano(resultado) {
                    f.copyTo(destino, overwrite = true)
                    f.delete()
                    true
                }
            }
            return true
        }
        if (codigo != PEDIR_ARCHIVOS && codigo != PEDIR_CARPETA && codigo != PEDIR_DESTINO) return false
        val resultado = pendiente ?: return true
        pendiente = null
        if (estado != Activity.RESULT_OK || datos == null) {
            resultado.success(null)
            return true
        }
        val uris = datos.clipData?.let { c -> List(c.itemCount) { c.getItemAt(it).uri } } ?: listOfNotNull(datos.data)
        for (u in uris) {
            // Algunas nubes no lo dan: vale para ahora, pero quizá no desde los recientes.
            for (modo in listOf(LEER_Y_ESCRIBIR, Intent.FLAG_GRANT_READ_URI_PERMISSION)) {
                if (modo and datos.flags != modo) continue
                try {
                    resolver.takePersistableUriPermission(u, modo)
                    break
                } catch (_: Exception) {
                }
            }
        }
        enSegundoPlano(resultado) { uris.map { mapOf("id" to it.toString(), "nombre" to datosDe(it).nombre) } }
        return true
    }

    private fun enSegundoPlano(resultado: MethodChannel.Result, tarea: () -> Any?) {
        hilos.execute {
            try {
                val r = tarea()
                principal.post { resultado.success(r) }
            } catch (e: Exception) {
                principal.post { resultado.error("sin_acceso", e.message ?: e.javaClass.simpleName, null) }
            }
        }
    }

    // ---- Documentos -----------------------------------------------------------

    private class Datos(val nombre: String, val tamano: Long, val fecha: Long)

    /** /tree/x, sin /document/y detrás. */
    private fun esSoloArbol(u: Uri) = u.pathSegments.let { it.size == 2 && it[0] == "tree" }

    private fun documentoDe(u: Uri): Uri =
        if (esSoloArbol(u)) DocumentsContract.buildDocumentUriUsingTree(u, DocumentsContract.getTreeDocumentId(u)) else u

    private fun datosDe(uri: Uri): Datos {
        propio(uri)?.let {
            if (!it.isFile) throw IllegalStateException("No se encuentra.")
            return Datos(it.name, it.length(), it.lastModified())
        }
        val columnas = arrayOf(Document.COLUMN_DISPLAY_NAME, Document.COLUMN_SIZE, Document.COLUMN_LAST_MODIFIED)
        resolver.query(documentoDe(uri), columnas, null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                fun n(col: String) = c.getColumnIndex(col).let { if (it < 0 || c.isNull(it)) 0L else c.getLong(it) }
                val i = c.getColumnIndex(Document.COLUMN_DISPLAY_NAME)
                val nombre = if (i < 0 || c.isNull(i)) null else c.getString(i)
                return Datos(nombre ?: "Sin nombre", n(Document.COLUMN_SIZE), n(Document.COLUMN_LAST_MODIFIED))
            }
        }
        throw IllegalStateException("No se encuentra. Puede estar en una unidad desconectada.")
    }

    private fun existe(uri: Uri): Boolean = try {
        datosDe(uri)
        true
    } catch (_: Exception) {
        false
    }

    private fun soltar(uri: Uri): Boolean = try {
        resolver.releasePersistableUriPermission(uri, LEER_Y_ESCRIBIR)
        true
    } catch (_: Exception) {
        false
    }

    private fun listar(uri: Uri): List<Map<String, Any?>> {
        val id = if (esSoloArbol(uri)) DocumentsContract.getTreeDocumentId(uri) else DocumentsContract.getDocumentId(uri)
        val hijos = DocumentsContract.buildChildDocumentsUriUsingTree(uri, id)
        val columnas = arrayOf(
            Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE,
            Document.COLUMN_SIZE, Document.COLUMN_LAST_MODIFIED,
        )
        val c = resolver.query(hijos, columnas, null, null, null)
            ?: throw IllegalStateException("No se puede leer la carpeta.")
        return c.use {
            val out = ArrayList<Map<String, Any?>>(it.count)
            while (it.moveToNext()) {
                val tipo = it.getString(2) ?: ""
                out.add(
                    mapOf(
                        "id" to DocumentsContract.buildDocumentUriUsingTree(uri, it.getString(0)).toString(),
                        "nombre" to (it.getString(1) ?: "Sin nombre"),
                        "carpeta" to (tipo == Document.MIME_TYPE_DIR),
                        "tamano" to (if (it.isNull(3)) 0L else it.getLong(3)),
                        "fecha" to (if (it.isNull(4)) 0L else it.getLong(4)),
                    ),
                )
            }
            out
        }
    }

    /** Copia de trabajo en la caché de la app. Si el original no ha cambiado, sirve la de la otra vez. */
    private fun preparar(uri: Uri, aligerar: Boolean = true): String {
        val d = datosDe(uri)
        val base = File(actividad.cacheDir, "abiertos")
        val clave = "$uri ${d.tamano} ${d.fecha}".let { "${it.hashCode().toUInt().toString(16)}-${it.length}" }
        val carpeta = File(base, clave)
        val destino = File(carpeta, d.nombre.replace(Regex("[/\\\\:*?\"<>|]"), "_"))
        // Sin fecha no se sabe si ha cambiado, y se vuelve a copiar.
        if (d.fecha > 0 && destino.isFile && (d.tamano <= 0 || destino.length() == d.tamano)) {
            carpeta.setLastModified(System.currentTimeMillis())
            return destino.path
        }
        carpeta.mkdirs()
        val parcial = File(carpeta, "parcial-${System.nanoTime()}")
        try {
            (propio(uri)?.inputStream() ?: resolver.openInputStream(documentoDe(uri)) ?: throw IllegalStateException("No se puede leer ${d.nombre}."))
                .use { e -> parcial.outputStream().use { s -> e.copyTo(s, 1 shl 18) } }
            if (!parcial.renameTo(destino)) throw IllegalStateException("No se puede preparar ${d.nombre}.")
        } finally {
            parcial.delete()
        }
        if (aligerar) aligerar(base)
        return destino.path
    }

    /** La caché no pasa de unos 300 MB: se van las copias más antiguas, menos las 30 últimas. */
    private fun aligerar(base: File) {
        val l = base.listFiles()?.sortedByDescending { it.lastModified() } ?: return
        var total = 0L
        l.forEachIndexed { i, f ->
            total += f.listFiles()?.sumOf { it.length() } ?: 0L
            if (i >= 30 && total > 300L * 1024 * 1024) f.deleteRecursively()
        }
    }

    // ---- Micrófono ------------------------------------------------------------

    private var pideMicro: MethodChannel.Result? = null

    /** true si se puede usar: hasta Android 5 se concede al instalar; después se pregunta. */
    /** Un golpe corto, de 1 a 3. Devuelve si hay vibrador. */
    private fun vibrar(fuerza: Int): Boolean {
        @Suppress("DEPRECATION")
        val v = actividad.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        if (v == null || !v.hasVibrator()) return false
        val ms = when (fuerza) { 3 -> 55L; 2 -> 35L; else -> 22L }
        if (Build.VERSION.SDK_INT >= 26) {
            val a = if (v.hasAmplitudeControl()) when (fuerza) { 3 -> 255; 2 -> 190; else -> 130 } else VibrationEffect.DEFAULT_AMPLITUDE
            v.vibrate(VibrationEffect.createOneShot(ms, a))
        } else {
            @Suppress("DEPRECATION")
            v.vibrate(ms)
        }
        return true
    }

    private fun pedirMicro(resultado: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 23 ||
            actividad.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        ) {
            resultado.success(true)
            return
        }
        pideMicro?.success(false)
        pideMicro = resultado
        actividad.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), PEDIR_MICRO)
    }

    fun alPermiso(codigo: Int, dados: IntArray): Boolean {
        if (codigo != PEDIR_MICRO) return false
        pideMicro?.success(dados.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        pideMicro = null
        return true
    }

    // ---- Compartir y ver dónde está -------------------------------------------

    /** El menú de compartir de Android: Bluetooth, correo, WhatsApp, Drive… Se envían copias de la caché. */
    private fun enviar(lista: List<File>) {
        // Solo se puede compartir lo de esta carpeta de la caché: lo demás se copia a ella.
        val base = File(actividad.cacheDir, "abiertos")
        val archivos = lista.map { f ->
            if (f.path.startsWith(base.path + File.separator)) f
            else f.copyTo(File(File(base, "salida").apply { mkdirs() }, f.name), overwrite = true)
        }
        val uris = archivos.map { FileProvider.getUriForFile(actividad, "${actividad.packageName}.compartir", it) }
        val tipos = archivos.map { f ->
            tipoDe(f.name) ?: "*/*"
        }.distinct()
        val intento = Intent(if (uris.size == 1) Intent.ACTION_SEND else Intent.ACTION_SEND_MULTIPLE).apply {
            type = tipos.singleOrNull() ?: if (tipos.all { it.startsWith("image/") }) "image/*" else "*/*"
            if (uris.size == 1) {
                putExtra(Intent.EXTRA_STREAM, uris[0])
            } else {
                putParcelableArrayListExtra(Intent.EXTRA_STREAM, ArrayList(uris))
            }
            clipData = ClipData.newUri(actividad.contentResolver, archivos[0].name, uris[0]).also { c ->
                uris.drop(1).forEach { c.addItem(ClipData.Item(it)) }
            }
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        actividad.startActivity(Intent.createChooser(intento, "Compartir"))
    }

    /** Abre el original en su programa. Quien lo cambia es esa aplicación, no esta. false si solo se le puede dejar leer. */
    private fun editar(uri: Uri): Boolean {
        val doc = propio(uri)?.let { FileProvider.getUriForFile(actividad, "${actividad.packageName}.compartir", it) } ?: documentoDe(uri)
        val nombre = datosDe(uri).nombre.lowercase()
        val tipo = when {
            nombre.endsWith(".docx") -> DOCX
            nombre.endsWith(".doc") -> "application/msword"
            nombre.endsWith(".txt") || nombre.endsWith(".cho") || nombre.endsWith(".chopro") || nombre.endsWith(".crd") -> "text/plain"
            else -> resolver.getType(doc) ?: "*/*"
        }
        val intento = Intent(Intent.ACTION_VIEW).setDataAndType(doc, tipo).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        try {
            actividad.startActivity(Intent(intento).addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION))
            return true
        } catch (_: SecurityException) {
            actividad.startActivity(intento)
            return false
        }
    }

    /** Abre en el explorador de archivos la carpeta en la que está. Solo en la memoria, tarjetas y pendrives. */
    private fun verCarpeta(uri: Uri) {
        val doc = if (esSoloArbol(uri)) DocumentsContract.getTreeDocumentId(uri) else DocumentsContract.getDocumentId(uri)
        val raiz = doc.substringBefore(':') + ":"
        val ruta = doc.substringAfter(':')
        val carpeta = if (ruta.contains('/')) ruta.substringBeforeLast('/') else ""
        actividad.startActivity(
            Intent(Intent.ACTION_VIEW).setDataAndType(
                DocumentsContract.buildDocumentUri("com.android.externalstorage.documents", raiz + carpeta),
                Document.MIME_TYPE_DIR,
            ),
        )
    }

    // ---- Guardar (solo copias anotadas) ---------------------------------------

    /** Solo el nombre. Android le pondría un número si ya hay otro igual: entonces se deja como estaba y se avisa. */
    private fun renombrar(uri: Uri, nombre: String): Map<String, String> {
        val antes = datosDe(uri).nombre
        propio(uri)?.let { f ->
            val otro = File(f.parentFile, nombre)
            if (otro.exists() && !antes.equals(nombre, ignoreCase = true)) throw IllegalStateException("Ya hay otra recibida que se llama «$nombre».")
            if (!f.renameTo(otro)) throw IllegalStateException("Android no ha podido cambiarle el nombre.")
            return mapOf("id" to direccion(otro).toString(), "nombre" to otro.name)
        }
        val puede = resolver.query(uri, arrayOf(Document.COLUMN_FLAGS), null, null, null)?.use {
            it.moveToFirst() && it.getInt(0) and Document.FLAG_SUPPORTS_RENAME != 0
        } ?: false
        if (!puede) throw IllegalStateException("Ese sitio no deja cambiar nombres. Prueba entrando desde su carpeta.")
        var u = uri
        fun poner(n: String) {
            // null: la dirección no ha cambiado.
            val nueva = DocumentsContract.renameDocument(resolver, u, n) ?: return
            if (nueva != u) {
                try {
                    resolver.takePersistableUriPermission(nueva, LEER_Y_ESCRIBIR)
                } catch (_: Exception) {
                    // El permiso es el de su carpeta.
                }
            }
            u = nueva
        }
        try {
            // «vals» y «Vals» son el mismo para la memoria: hay que pasar por otro nombre.
            if (antes != nombre && antes.equals(nombre, ignoreCase = true)) poner("~$nombre")
            poner(nombre)
        } catch (e: SecurityException) {
            throw IllegalStateException("Android no da permiso para cambiarlo. Vuelve a elegir su carpeta en Inicio y prueba desde ella.")
        } catch (e: Exception) {
            if (u != uri) try { poner(antes) } catch (_: Exception) {}
            throw IllegalStateException("Android no ha podido cambiarle el nombre.")
        }
        val queda = datosDe(u).nombre
        if (queda != nombre) {
            poner(antes)
            throw IllegalStateException("Ya hay un archivo «$nombre» en esa carpeta.")
        }
        return mapOf("id" to u.toString(), "nombre" to queda)
    }

    private fun crearCarpeta(donde: Uri, nombre: String): String {
        listar(donde).firstOrNull { it["carpeta"] == true && (it["nombre"] as String).equals(nombre, ignoreCase = true) }
            ?.let { return it["id"] as String }
        return DocumentsContract.createDocument(resolver, documentoDe(donde), Document.MIME_TYPE_DIR, nombre)?.toString()
            ?: throw IllegalStateException("No se puede crear la carpeta «$nombre» en ese sitio.")
    }

    private fun tipoDe(nombre: String): String? = when (val x = nombre.substringAfterLast('.', "").lowercase()) {
        "pdf" -> PDF
        "jpg", "jpeg" -> "image/jpeg"
        "docx" -> DOCX
        "doc" -> "application/msword"
        "txt", "cho", "chopro", "crd" -> "text/plain"
        "mp3" -> "audio/mpeg"
        "wav" -> "audio/x-wav"
        "flac" -> "audio/flac"
        "opus", "ogg" -> "audio/ogg"
        "png", "webp", "bmp", "gif" -> "image/$x"
        else -> null
    }

    /** Un archivo nuevo. Si ya hay uno con ese nombre no se toca: Android le pone un número a este. */
    private fun guardarEn(local: File, carpeta: Uri, nombre: String): Map<String, String> {
        val u = DocumentsContract.createDocument(resolver, documentoDe(carpeta), tipoDe(nombre) ?: "application/octet-stream", nombre)
            ?: throw IllegalStateException("No se puede guardar en esa carpeta.")
        try {
            escribir(local, u)
        } catch (e: Exception) {
            // Se quita el archivo a medias que se acaba de crear.
            try {
                DocumentsContract.deleteDocument(resolver, u)
            } catch (_: Exception) {
            }
            throw e
        }
        return mapOf("id" to u.toString(), "nombre" to datosDe(u).nombre)
    }

    /** Leyéndolo de verdad: lo que dice Android puede ir con retraso. null si no se puede leer. */
    private fun tamano(uri: Uri): Long? = try {
        resolver.openInputStream(uri)?.use { e ->
            val b = ByteArray(1 shl 18)
            var t = 0L
            while (true) {
                val k = e.read(b)
                if (k < 0) break
                t += k
            }
            t
        }
    } catch (_: Exception) {
        null
    }

    private fun escribir(local: File, uri: Uri) {
        val salida = resolver.openOutputStream(uri, "wt") ?: throw IllegalStateException("No se puede escribir ahí.")
        salida.use { s ->
            local.inputStream().use { it.copyTo(s, 1 shl 18) }
            s.flush()
            // Que llegue de verdad a la tarjeta o al pendrive, no solo a la memoria.
            try {
                (s as? FileOutputStream)?.fd?.sync()
            } catch (_: Exception) {
            }
        }
        // En las nubes aún puede estar subiendo.
        if (uri.authority in setOf("com.android.externalstorage.documents", "com.android.providers.downloads.documents", "com.android.providers.media.documents")) {
            val n = tamano(uri)
            if (n != local.length()) throw IllegalStateException("La copia no se ha escrito entera.")
        }
    }

    // ---- Unidades -------------------------------------------------------------

    private fun unidades(): List<Map<String, Any?>> {
        val sm = actividad.getSystemService(Context.STORAGE_SERVICE) as StorageManager
        val lista: List<Any> = try {
            if (Build.VERSION.SDK_INT >= 24) sm.storageVolumes.toList()
            else (sm.javaClass.getMethod("getVolumeList").invoke(sm) as Array<*>).filterNotNull()
        } catch (_: Exception) {
            emptyList()
        }
        val vistas = mutableSetOf<String>()
        val out = mutableListOf<Map<String, Any?>>()
        for (v in lista) {
            val uuid = llamar(v, "getUuid") as? String
            val principal = llamar(v, "isPrimary") as? Boolean ?: false
            var ruta = if (Build.VERSION.SDK_INT >= 30) (llamar(v, "getDirectory") as? File)?.path else null
            if (ruta == null) ruta = llamar(v, "getPath") as? String
            if (ruta == null && uuid != null) ruta = "/storage/$uuid"
            @Suppress("DEPRECATION")
            if (ruta == null && principal) ruta = Environment.getExternalStorageDirectory().path
            if (ruta == null || !vistas.add(ruta)) continue
            val estado = llamar(v, "getState") as? String ?: try {
                sm.javaClass.getMethod("getVolumeState", String::class.java).invoke(sm, ruta) as? String
            } catch (_: Exception) {
                null
            }
            if (estado != null && estado != Environment.MEDIA_MOUNTED && estado != Environment.MEDIA_MOUNTED_READ_ONLY) continue
            if (estado == null && !File(ruta).exists()) continue
            val nombre = try {
                v.javaClass.getMethod("getDescription", Context::class.java).invoke(v, actividad) as? String
            } catch (_: Exception) {
                null
            }
            var capacidad = 0L
            var libre = 0L
            try {
                val s = StatFs(ruta)
                capacidad = s.blockCountLong * s.blockSizeLong
                libre = s.availableBlocksLong * s.blockSizeLong
            } catch (_: Exception) {
            }
            out.add(
                mapOf(
                    "nombre" to (nombre ?: File(ruta).name), "uuid" to uuid, "principal" to principal,
                    "extraible" to (llamar(v, "isRemovable") as? Boolean ?: !principal),
                    "capacidad" to capacidad, "libre" to libre,
                ),
            )
        }
        return out
    }

    private fun llamar(o: Any, metodo: String): Any? = try {
        o.javaClass.getMethod(metodo).invoke(o)
    } catch (_: Throwable) {
        null
    }

    /** Una app normal no puede desmontar unidades: se abre la pantalla de almacenamiento de Android. */
    private fun abrirAjustes(vararg cuales: String): Boolean {
        for (a in cuales.toList() + Settings.ACTION_SETTINGS) {
            try {
                actividad.startActivity(Intent(a))
                return true
            } catch (_: Exception) {
            }
        }
        return false
    }

    private companion object {
        /** Las recibidas de otras aplicaciones. No es un proveedor de verdad: solo la dirección con la que las apuntamos. */
        const val RECIBIDAS = "es.k4rnyx.totalatril.recibidas"
        const val DRIVE = "com.google.android.apps.docs"
        const val PEDIR_ARCHIVOS = 4101
        const val PEDIR_CARPETA = 4102
        const val PEDIR_DESTINO = 4103
        const val PEDIR_FOTO = 4105
        const val PEDIR_MICRO = 7104
        const val PDF = "application/pdf"
        const val DOCX = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        const val LEER_Y_ESCRIBIR = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    }
}
