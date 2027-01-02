// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

package es.k4rnyx.totalatril

import android.content.Intent
import android.content.res.Configuration
import android.view.MotionEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private lateinit var archivos: Archivos
    private lateinit var audio: Audio
    private lateinit var redes: Redes
    private lateinit var video: Video

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        archivos = Archivos(this)
        val canalArchivos = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "totalatril/archivos")
        canalArchivos.setMethodCallHandler { llamada, resultado -> archivos.manejar(llamada, resultado) }
        archivos.avisar = { canalArchivos.invokeMethod("llega", null) }
        // Al volver a abrirse desde los recientes de Android, el intento es el de la otra vez: ya se atendió.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) archivos.llega(intent)
        val canalAudio = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "totalatril/audio")
        audio = Audio(this, canalAudio)
        canalAudio.setMethodCallHandler { llamada, resultado -> audio.manejar(llamada, resultado) }
        val imprimir = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "totalatril/imprimir")
        val impresora = Impresora(this, imprimir)
        imprimir.setMethodCallHandler { llamada, resultado -> impresora.manejar(llamada, resultado) }
        val canalVideo = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "totalatril/video")
        video = Video(this, canalVideo)
        canalVideo.setMethodCallHandler { llamada, resultado -> video.manejar(llamada, resultado) }
        flutterEngine.platformViewsController.registry.registerViewFactory("totalatril/video", video)
        redes = Redes(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "totalatril/red")
            .setMethodCallHandler { llamada, resultado -> redes.manejar(llamada, resultado) }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        super.cleanUpFlutterEngine(flutterEngine)
        archivos.cerrar()
        audio.cerrar()
        redes.cerrar()
        video.cerrar()
    }

    override fun onPictureInPictureModeChanged(si: Boolean, c: Configuration?) {
        super.onPictureInPictureModeChanged(si, c)
        video.enVentanita(si)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        archivos.llega(intent)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (!archivos.alResultado(requestCode, resultCode, data)) super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (!archivos.alPermiso(requestCode, grantResults)) {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        val arreglado = arreglarSPen(ev) ?: return super.dispatchTouchEvent(ev)
        try {
            return super.dispatchTouchEvent(arreglado)
        } finally {
            arreglado.recycle()
        }
    }

    /**
     * Las Samsung antiguas, con el botón del S Pen apretado, mandan acciones propias (211 a 214) que Flutter no conoce,
     * y marcan el botón como si fuera de ratón. Se pasan a las normales. null si no hay nada que arreglar.
     */
    private fun arreglarSPen(ev: MotionEvent): MotionEvent? {
        val accion = when (ev.action) {
            211 -> MotionEvent.ACTION_DOWN
            212 -> MotionEvent.ACTION_UP
            213 -> MotionEvent.ACTION_MOVE
            214 -> MotionEvent.ACTION_CANCEL
            else -> ev.action
        }
        val lapiz = ev.getToolType(0) == MotionEvent.TOOL_TYPE_STYLUS
        val botonRaton = lapiz && ev.buttonState and MotionEvent.BUTTON_SECONDARY != 0 &&
            ev.buttonState and BOTON_LAPIZ == 0
        if (accion == ev.action && !botonRaton) return null

        val n = ev.pointerCount
        val propiedades = Array(n) { i -> MotionEvent.PointerProperties().also { ev.getPointerProperties(i, it) } }
        // Los puntos intermedios van antes, para que el trazo no pierda detalle.
        fun historia(h: Int) =
            Array(n) { i -> MotionEvent.PointerCoords().also { ev.getHistoricalPointerCoords(i, h, it) } }
        val ahora = Array(n) { i -> MotionEvent.PointerCoords().also { ev.getPointerCoords(i, it) } }
        val hay = ev.historySize
        val r = MotionEvent.obtain(
            ev.downTime, if (hay > 0) ev.getHistoricalEventTime(0) else ev.eventTime, accion, n, propiedades,
            if (hay > 0) historia(0) else ahora, ev.metaState, ev.buttonState or BOTON_LAPIZ,
            ev.xPrecision, ev.yPrecision, ev.deviceId, ev.edgeFlags, ev.source, ev.flags,
        )
        if (hay > 0) {
            for (h in 1 until hay) r.addBatch(ev.getHistoricalEventTime(h), historia(h), ev.metaState)
            r.addBatch(ev.eventTime, ahora, ev.metaState)
        }
        return r
    }

    private companion object {
        /** MotionEvent.BUTTON_STYLUS_PRIMARY, que no existe hasta Android 6. */
        const val BOTON_LAPIZ = 32
    }
}
