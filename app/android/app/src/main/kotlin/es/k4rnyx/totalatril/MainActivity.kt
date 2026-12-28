package es.k4rnyx.totalatril

import android.os.Bundle
import android.view.MotionEvent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Con la partitura delante, la pantalla no se apaga.
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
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
