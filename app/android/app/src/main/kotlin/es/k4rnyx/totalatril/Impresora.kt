// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

package es.k4rnyx.totalatril

import android.app.Activity
import android.content.Context
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.print.PageRange
import android.print.PrintAttributes
import android.print.PrintAttributes.MediaSize
import android.print.PrintDocumentAdapter
import android.print.PrintDocumentInfo
import android.print.PrintJob
import android.print.PrintManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * La impresión de Android: su ventana elige la impresora, las copias y el papel. El PDF llega ya compuesto; si ahí se cambia
 * de papel, se le vuelve a pedir a la aplicación a la medida nueva.
 */
class Impresora(private val actividad: Activity, private val canal: MethodChannel) {
    private val principal = Handler(Looper.getMainLooper())

    fun manejar(llamada: MethodCall, resultado: MethodChannel.Result) {
        if (llamada.method != "imprimir") return resultado.notImplemented()
        val gestor = actividad.getSystemService(Context.PRINT_SERVICE) as? PrintManager
            ?: return resultado.error("sin_impresion", "Este aparato no puede imprimir. Guárdalo en PDF e imprímelo desde otro.", null)
        try {
            val nombre = llamada.argument<String>("nombre") ?: "Partitura"
            val ancho = llamada.argument<Double>("ancho")!!
            val alto = llamada.argument<Double>("alto")!!
            val atributos = PrintAttributes.Builder()
                .setMediaSize(papel(llamada.argument<String>("papel") ?: "", ancho, alto))
                .setColorMode(
                    if (llamada.argument<Boolean>("color") == false) PrintAttributes.COLOR_MODE_MONOCHROME
                    else PrintAttributes.COLOR_MODE_COLOR,
                )
            if (Build.VERSION.SDK_INT >= 23) {
                atributos.setDuplexMode(
                    when {
                        llamada.argument<Boolean>("doble") != true -> PrintAttributes.DUPLEX_MODE_NONE
                        llamada.argument<Boolean>("corto") == true -> PrintAttributes.DUPLEX_MODE_SHORT_EDGE
                        else -> PrintAttributes.DUPLEX_MODE_LONG_EDGE
                    },
                )
            }
            val hojas = Hojas(File(llamada.argument<String>("ruta")!!), nombre, llamada.argument<Int>("caras")!!, ancho, alto, resultado)
            hojas.trabajo = gestor.print(nombre, hojas, atributos.build())
        } catch (e: Exception) {
            resultado.error("sin_impresion", "Android no ha podido abrir la impresión.", e.message)
        }
    }

    /** De puntos (1/72 de pulgada) a milésimas de pulgada. */
    private fun milesimas(puntos: Double) = (puntos * 1000 / 72).roundToInt()

    private fun papel(id: String, ancho: Double, alto: Double): MediaSize {
        val m = when (id) {
            "a3" -> MediaSize.ISO_A3
            "a4" -> MediaSize.ISO_A4
            "a5" -> MediaSize.ISO_A5
            "a6" -> MediaSize.ISO_A6
            "b5" -> MediaSize.JIS_B5
            "carta" -> MediaSize.NA_LETTER
            "legal" -> MediaSize.NA_LEGAL
            "folio" -> MediaSize("na_foolscap_8.5x13in", "Folio", 8500, 13000)
            else -> MediaSize("medida", "A medida", milesimas(minOf(ancho, alto)), milesimas(maxOf(ancho, alto)))
        }
        return if (ancho > alto) m.asLandscape() else m.asPortrait()
    }

    private inner class Hojas(
        private var archivo: File,
        private val nombre: String,
        private var caras: Int,
        ancho: Double,
        alto: Double,
        private val resultado: MethodChannel.Result,
    ) : PrintDocumentAdapter() {
        var trabajo: PrintJob? = null
        private var w = milesimas(ancho)
        private var h = milesimas(alto)

        override fun onLayout(
            antes: PrintAttributes?, ahora: PrintAttributes, cancelar: CancellationSignal?, aviso: LayoutResultCallback, extras: Bundle?,
        ) {
            val m = ahora.mediaSize
            if (m == null || abs(m.widthMils - w) <= 40 && abs(m.heightMils - h) <= 40) {
                aviso.onLayoutFinished(datos(), antes != ahora)
                return
            }
            val dado = mapOf("ancho" to m.widthMils * 72 / 1000.0, "alto" to m.heightMils * 72 / 1000.0)
            canal.invokeMethod("componer", dado, object : MethodChannel.Result {
                override fun success(r: Any?) {
                    if (cancelar?.isCanceled == true) return aviso.onLayoutCancelled()
                    val x = r as? Map<*, *> ?: return error("", null, null)
                    archivo = File(x["ruta"] as String)
                    caras = x["caras"] as Int
                    w = m.widthMils
                    h = m.heightMils
                    aviso.onLayoutFinished(datos(), true)
                }

                override fun error(codigo: String, mensaje: String?, detalles: Any?) = aviso.onLayoutFailed(mensaje ?: "No se han podido preparar las hojas.")
                override fun notImplemented() = error("", null, null)
            })
        }

        private fun datos() = PrintDocumentInfo.Builder("$nombre.pdf")
            .setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT)
            .setPageCount(caras)
            .build()

        override fun onWrite(
            paginas: Array<out PageRange>?, destino: ParcelFileDescriptor, cancelar: CancellationSignal?, aviso: WriteResultCallback,
        ) {
            val f = archivo
            Thread {
                try {
                    f.inputStream().use { e -> FileOutputStream(destino.fileDescriptor).use { e.copyTo(it, 1 shl 18) } }
                    principal.post {
                        if (cancelar?.isCanceled == true) aviso.onWriteCancelled() else aviso.onWriteFinished(arrayOf(PageRange.ALL_PAGES))
                    }
                } catch (e: Exception) {
                    principal.post { aviso.onWriteFailed("No se han podido enviar las hojas.") }
                }
            }.start()
        }

        /** El estado del trabajo tarda un poco en llegar. */
        override fun onFinish() {
            principal.postDelayed({
                val t = trabajo
                resultado.success(t != null && !t.isCancelled && !t.isFailed)
            }, 400)
        }
    }
}
