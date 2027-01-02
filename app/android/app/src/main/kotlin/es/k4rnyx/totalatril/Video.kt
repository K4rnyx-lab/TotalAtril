// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

package es.k4rnyx.totalatril

import android.app.Activity
import android.app.PictureInPictureParams
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.ParcelFileDescriptor
import android.util.Rational
import android.view.TextureView
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import org.videolan.libvlc.Dialog
import org.videolan.libvlc.LibVLC
import org.videolan.libvlc.Media
import org.videolan.libvlc.MediaPlayer
import org.videolan.libvlc.RendererDiscoverer
import org.videolan.libvlc.RendererItem
import org.videolan.libvlc.interfaces.IMedia
import org.videolan.libvlc.util.MediaBrowser
import java.io.File
import java.io.FileOutputStream
import kotlin.concurrent.thread
import kotlin.math.min

/** Los vídeos y lo de la red, con libVLC. El audio de siempre lo toca nativo/tocar.cpp. Sin discos: no se abre ninguno. */
class Video(private val actividad: Activity, private val canal: MethodChannel) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    private var vlc: LibVLC? = null
    private var opciones: List<String> = emptyList()
    private var mira: MediaPlayer? = null
    private var archivo: ParcelFileDescriptor? = null
    private var lienzo: TextureView? = null
    private var acabado = false
    private var error = false
    private var alEmpezar: (() -> Unit)? = null

    private val buscadores = ArrayList<RendererDiscoverer>()
    private val teles = ArrayList<RendererItem>()
    private var tele: RendererItem? = null
    private var multicast: WifiManager.MulticastLock? = null
    private var explora: MediaBrowser? = null
    private var pide: Dialog.LoginDialog? = null

    fun manejar(llamada: MethodCall, r: MethodChannel.Result) {
        try {
            val p = mira
            when (llamada.method) {
                "abrir" -> abrir(llamada)
                "cerrar" -> cerrarVideo()
                "estado" -> return r.success(estado())
                "pistas" -> return r.success(pistas())
                "capturar" -> return r.success(capturar())
                "ventanita" -> return r.success(ventanita())
                "teles" -> buscarTeles(llamada.arguments == true)
                "tele" -> mandarA(llamada.arguments as Int?)
                "explorar" -> explorar(llamada.arguments as String?)
                "dejarRed" -> dejarRed()
                "clave" -> {
                    val d = pide
                    pide = null
                    val nombre = llamada.argument<String>("nombre")
                    if (nombre == null) d?.dismiss() else d?.postLogin(nombre, llamada.argument<String>("clave") ?: "", false)
                }
                "brillo" -> {
                    val v = (llamada.arguments as Number?)?.toFloat()
                    actividad.window.attributes = actividad.window.attributes.apply { screenBrightness = v ?: WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE }
                }
                "suena" -> if (p != null) {
                    if (llamada.arguments == true) {
                        // Al llegar al final hay que pararlo del todo para volver a empezar.
                        if (acabado) p.stop()
                        acabado = false
                        p.play()
                    } else if (p.isPlaying) {
                        p.pause()
                    }
                    despierta(llamada.arguments == true)
                }
                "ir" -> if (p != null) {
                    val ms = (llamada.arguments as Number).toLong()
                    if (acabado) {
                        acabado = false
                        p.stop()
                        alEmpezar = { p.setTime(ms) }
                        p.play()
                        despierta(true)
                    } else {
                        p.setTime(ms)
                    }
                }
                "velocidad" -> p?.setRate((llamada.arguments as Number).toFloat())
                "volumen" -> p?.setVolume((llamada.arguments as Number).toInt())
                "ecualizador" -> p?.let { ecualizador(it, llamada.arguments as List<*>?) }
                "pista" -> {
                    val id = llamada.argument<Int>("id")!!
                    if (llamada.argument<Boolean>("texto") == true) p?.setSpuTrack(id) else p?.setAudioTrack(id)
                }
                "retraso" -> {
                    val us = llamada.argument<Number>("ms")!!.toLong() * 1000
                    if (llamada.argument<Boolean>("texto") == true) p?.setSpuDelay(us) else p?.setAudioDelay(us)
                }
                "proporcion" -> p?.let { proporcion(it, llamada.arguments as String) }
                "capitulo" -> p?.setChapter(llamada.arguments as Int)
                "subtitulos" -> p?.addSlave(IMedia.Slave.Type.Subtitle, Uri.fromFile(File(llamada.arguments as String)), true)
                else -> return r.notImplemented()
            }
            r.success(null)
        } catch (e: Throwable) {
            // También un UnsatisfiedLinkError: que falte libVLC no cierra la aplicación.
            r.error("video", e.message ?: "No se puede abrir.", null)
        }
    }

    private fun motor(mas: List<String>): LibVLC {
        vlc?.let { if (mas == opciones) return it }
        cerrarVideo()
        dejarRed()
        buscarTeles(false)
        teles.forEach { it.release() }
        teles.clear()
        tele = null
        vlc?.release()
        opciones = mas
        // Con «gles2» los subtítulos van en la misma imagen que el vídeo.
        return LibVLC(actividad.applicationContext, arrayListOf("--vout=gles2,none", "--no-stats", "--audio-time-stretch") + mas).also {
            vlc = it
            Dialog.setCallbacks(it, dialogos)
        }
    }

    private fun abrir(l: MethodCall) {
        val id = l.argument<String>("id")!!
        val v = motor(l.argument<List<String>>("opciones")!!)
        cerrarVideo()
        val m = when {
            id.startsWith("content:") -> {
                val f = actividad.contentResolver.openFileDescriptor(Uri.parse(id), "r") ?: throw IllegalStateException("Android no deja leer ese archivo.")
                archivo = f
                Media(v, f.fileDescriptor)
            }
            id.startsWith("/") -> Media(v, id)
            else -> Media(v, Uri.parse(id))
        }
        m.setHWDecoderEnabled(true, false)
        val desde = l.argument<Number>("desde")!!.toLong()
        if (desde > 0) m.addOption(":start-time=" + desde / 1000)
        val p = MediaPlayer(v)
        p.setEventListener { e -> if (p == mira) alPasar(e) }
        mira = p
        acabado = false
        error = false
        p.media = m
        m.release()
        tele?.let { p.setRenderer(it) }
        ecualizador(p, l.argument<List<*>>("ecualizador"))
        p.setRate(l.argument<Number>("velocidad")!!.toFloat())
        val volumen = l.argument<Number>("volumen")!!.toInt()
        alEmpezar = { p.setVolume(volumen) }
        conectar()
        p.play()
        despierta(true)
    }

    private fun alPasar(e: MediaPlayer.Event) {
        when (e.type) {
            MediaPlayer.Event.Playing -> {
                val f = alEmpezar
                alEmpezar = null
                f?.invoke()
            }
            MediaPlayer.Event.EndReached -> {
                acabado = true
                despierta(false)
                canal.invokeMethod("fin", null)
            }
            MediaPlayer.Event.EncounteredError -> {
                error = true
                despierta(false)
            }
            MediaPlayer.Event.ESAdded, MediaPlayer.Event.ESDeleted, MediaPlayer.Event.Vout -> canal.invokeMethod("pistas", null)
        }
    }

    private fun despierta(si: Boolean) {
        val f = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
        if (si) actividad.window.addFlags(f) else actividad.window.clearFlags(f)
    }

    private fun cerrarVideo() {
        val p = mira ?: return
        mira = null
        alEmpezar = null
        despierta(false)
        p.setEventListener(null)
        p.vlcVout.detachViews()
        val f = archivo
        archivo = null
        // Pararlo puede tardar si espera a la red: aparte, para no dejar colgada la pantalla.
        thread {
            runCatching { p.stop() }
            runCatching { p.release() }
            runCatching { f?.close() }
        }
    }

    private fun estado(): Map<String, Any>? {
        val p = mira ?: return null
        return mapOf(
            "va" to if (acabado) p.length else p.time, "dura" to p.length, "suena" to p.isPlaying, "fin" to acabado, "error" to error,
            "salta" to p.isSeekable, "capitulo" to p.chapter,
        )
    }

    private fun pistas(): Map<String, Any?>? {
        val p = mira ?: return null
        fun lista(l: Array<MediaPlayer.TrackDescription>?) = l.orEmpty().filter { it.id >= 0 }.map { mapOf("id" to it.id, "nombre" to (it.name ?: "")) }
        val v = p.currentVideoTrack
        val girado = v != null && v.orientation >= 4
        return mapOf(
            "audio" to lista(p.audioTracks), "audioVa" to p.audioTrack, "texto" to lista(p.spuTracks), "textoVa" to p.spuTrack,
            "capitulos" to p.getChapters(-1).orEmpty().map { mapOf("en" to it.timeOffset, "nombre" to (it.name ?: "")) },
            "ancho" to (if (v == null) 0 else if (girado) v.height else v.width * (if (v.sarDen > 0 && v.sarNum > 0) v.sarNum else 1) / (if (v.sarDen > 0) v.sarDen else 1)),
            "alto" to (if (v == null) 0 else if (girado) v.width else v.height),
        )
    }

    /** [n]: el volumen previo y las diez bandas, o null. Las mismas que las nuestras. */
    private fun ecualizador(p: MediaPlayer, n: List<*>?) {
        if (n == null) {
            p.setEqualizer(null)
            return
        }
        val e = MediaPlayer.Equalizer.create()
        e.setPreAmp((n[0] as Number).toFloat())
        for (i in 1 until n.size) e.setAmp(i - 1, (n[i] as Number).toFloat())
        p.setEqualizer(e)
    }

    /** '' normal; 'llena', recortando lo que sobra; 'estira', a toda la pantalla; o «16:9» y demás. */
    private fun proporcion(p: MediaPlayer, x: String) {
        val v = lienzo
        p.scale = 0f
        p.aspectRatio = when (x) {
            "", "llena" -> null
            "estira" -> if (v != null && v.height > 0) "${v.width}:${v.height}" else null
            else -> x
        }
        // Más grande que la pantalla y centrado: lo que sobra queda fuera.
        var s = 1f
        if (x == "llena" && v != null) {
            val m = pistas()
            val w = m?.get("ancho") as Int? ?: 0
            val h = m?.get("alto") as Int? ?: 0
            if (w > 0 && h > 0 && v.width > 0 && v.height > 0) {
                val a = v.width.toFloat() / w
                val b = v.height.toFloat() / h
                s = maxOf(a, b) / min(a, b)
            }
        }
        v?.scaleX = s
        v?.scaleY = s
    }

    /** Lo que se ve, sin las franjas negras, en un PNG de la caché. */
    private fun capturar(): String {
        val v = lienzo ?: throw IllegalStateException("No hay imagen.")
        val b = v.bitmap ?: throw IllegalStateException("No hay imagen.")
        val m = pistas()
        val w = m?.get("ancho") as Int? ?: 0
        val h = m?.get("alto") as Int? ?: 0
        var sale = b
        if (w > 0 && h > 0 && mira?.aspectRatio == null) {
            val s = min(b.width.toFloat() / w, b.height.toFloat() / h)
            val x = (w * s).toInt().coerceIn(1, b.width)
            val y = (h * s).toInt().coerceIn(1, b.height)
            sale = Bitmap.createBitmap(b, (b.width - x) / 2, (b.height - y) / 2, x, y)
        }
        val f = File(File(actividad.cacheDir, "capturas").apply { mkdirs() }, "captura.png")
        FileOutputStream(f).use { sale.compress(Bitmap.CompressFormat.PNG, 100, it) }
        return f.path
    }

    private fun ventanita(): Boolean {
        if (Build.VERSION.SDK_INT < 26 || !actividad.packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)) return false
        val m = pistas()
        val w = m?.get("ancho") as Int? ?: 0
        val h = m?.get("alto") as Int? ?: 0
        // Android no admite ventanitas más alargadas que esto.
        val r = if (w > 0 && h > 0) (w.toFloat() / h).coerceIn(0.42f, 2.38f) else 16f / 9
        return actividad.enterPictureInPictureMode(PictureInPictureParams.Builder().setAspectRatio(Rational((r * 1000).toInt(), 1000)).build())
    }

    fun enVentanita(si: Boolean) = canal.invokeMethod("ventanita", si)

    // ---- La tele ----

    private fun buscarTeles(si: Boolean) {
        if (!si) {
            buscadores.forEach {
                it.setEventListener(null)
                it.stop()
                it.release()
            }
            buscadores.clear()
            multicast?.let { if (it.isHeld) it.release() }
            multicast = null
            return
        }
        if (buscadores.isNotEmpty()) return avisarTeles()
        val v = motor(opciones)
        // Sin esto, muchos móviles no dejan pasar las respuestas de la red.
        multicast = (actividad.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager).createMulticastLock("teles").apply { acquire() }
        for (d in RendererDiscoverer.list(v).orEmpty()) {
            val b = RendererDiscoverer(v, d.name)
            b.setEventListener { e ->
                val t = e.item
                if (e.type == RendererDiscoverer.Event.ItemAdded) {
                    t.retain()
                    teles.add(t)
                } else {
                    teles.remove(t)
                }
                avisarTeles()
            }
            if (b.start()) buscadores.add(b) else b.release()
        }
        avisarTeles()
    }

    private fun avisarTeles() = canal.invokeMethod("teles", mapOf("hay" to teles.map { it.displayName ?: it.name }, "va" to teles.indexOf(tele)))

    /** null: otra vez en este aparato. */
    private fun mandarA(cual: Int?) {
        tele = cual?.let { teles[it] }
        val p = mira ?: return avisarTeles()
        val va = p.time
        p.stop()
        p.setRenderer(tele)
        acabado = false
        alEmpezar = { if (va > 0) p.setTime(va) }
        p.play()
        avisarTeles()
    }

    // ---- La red de casa ----

    private fun explorar(donde: String?) {
        val v = motor(opciones)
        explora?.release()
        val b = MediaBrowser(v, object : MediaBrowser.EventListener {
            override fun onMediaAdded(i: Int, m: IMedia) {
                canal.invokeMethod(
                    "red",
                    mapOf(
                        "de" to donde, "id" to m.uri.toString(), "carpeta" to (m.type == IMedia.Type.Directory),
                        "nombre" to (m.getMeta(IMedia.Meta.Title) ?: m.uri.lastPathSegment ?: m.uri.toString()),
                    ),
                )
            }

            override fun onMediaRemoved(i: Int, m: IMedia) = canal.invokeMethod("redMenos", m.uri.toString())
            override fun onBrowseEnd() = canal.invokeMethod("redFin", donde)
        })
        explora = b
        if (donde == null) b.discoverNetworkShares() else b.browse(Uri.parse(donde), MediaBrowser.Flag.Interact)
    }

    private fun dejarRed() {
        pide?.dismiss()
        pide = null
        explora?.release()
        explora = null
    }

    private val dialogos = object : Dialog.Callbacks {
        override fun onDisplay(d: Dialog.ErrorMessage) = canal.invokeMethod("aviso", d.text ?: d.title)
        override fun onDisplay(d: Dialog.LoginDialog) {
            pide = d
            canal.invokeMethod("clave", mapOf("texto" to (d.text ?: ""), "nombre" to (d.defaultUsername ?: "")))
        }

        // Certificados que no cuadran y demás: no se acepta nada sin saber qué es.
        override fun onDisplay(d: Dialog.QuestionDialog) = d.dismiss()
        override fun onDisplay(d: Dialog.ProgressDialog) = Unit
        override fun onProgressUpdate(d: Dialog.ProgressDialog) = Unit
        override fun onCanceled(d: Dialog) {
            if (d == pide) pide = null
        }
    }

    // ---- Dónde se ve ----

    private fun conectar() {
        val p = mira ?: return
        val v = lienzo ?: return
        val salida = p.vlcVout
        if (salida.areViewsAttached()) salida.detachViews()
        salida.setVideoView(v)
        if (v.width > 0) salida.setWindowSize(v.width, v.height)
        salida.attachViews()
    }

    override fun create(c: Context?, id: Int, datos: Any?): PlatformView {
        val v = TextureView(actividad)
        val caja = FrameLayout(actividad).apply {
            setBackgroundColor(0xff000000.toInt())
            clipChildren = true
            addView(v, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        }
        v.addOnLayoutChangeListener { _, a, b, x, y, _, _, _, _ -> if (v == lienzo && x > a && y > b) mira?.vlcVout?.setWindowSize(x - a, y - b) }
        lienzo = v
        conectar()
        return object : PlatformView {
            override fun getView(): View = caja
            override fun dispose() {
                if (lienzo != v) return
                lienzo = null
                mira?.vlcVout?.detachViews()
            }
        }
    }

    fun cerrar() {
        cerrarVideo()
        dejarRed()
        buscarTeles(false)
        teles.forEach { it.release() }
        teles.clear()
        vlc?.release()
        vlc = null
    }
}
