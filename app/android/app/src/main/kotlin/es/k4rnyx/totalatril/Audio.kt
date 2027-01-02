// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

package es.k4rnyx.totalatril

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.IBinder
import android.os.StatFs
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Los micrófonos y seguir grabando con la pantalla apagada. Grabar lo hace nativo/grabar.cpp, y escuchar, nativo/tocar.cpp. */
class Audio(private val actividad: Activity, private val canal: MethodChannel) {
    private val sonido get() = actividad.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    /** Una llamada u otra aplicación con música: se pausa, como hacen todas. */
    private val alPerder = AudioManager.OnAudioFocusChangeListener {
        if (it == AudioManager.AUDIOFOCUS_LOSS || it == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT) pausar()
    }
    private var peticion: AudioFocusRequest? = null

    /** Al quitar los auriculares no se sigue por el altavoz. */
    private val alDesenchufar = object : BroadcastReceiver() {
        override fun onReceive(c: Context?, i: Intent?) = pausar()
    }
    private var suena = false

    fun manejar(llamada: MethodCall, resultado: MethodChannel.Result) {
        try {
            when (llamada.method) {
                "microfonos" -> resultado.success(microfonos())
                "salida" -> resultado.success(salida())
                "libre" -> resultado.success(StatFs(llamada.argument<String>("ruta")!!).availableBytes)
                "segundoPlano" -> {
                    segundoPlano(llamada.argument<Boolean>("si") == true)
                    resultado.success(null)
                }
                "suena" -> {
                    suena(llamada.argument<String>("titulo"))
                    resultado.success(null)
                }
                else -> resultado.notImplemented()
            }
        } catch (e: Exception) {
            resultado.error("audio", e.message ?: "El sistema de sonido no responde.", null)
        }
    }

    /** Antes de Android 8.1 no se puede elegir: lo hace el sistema al enchufar uno. */
    private fun microfonos(): List<Map<String, Any>> {
        if (Build.VERSION.SDK_INT < 27) return emptyList()
        val vistos = HashSet<String>()
        return sonido.getDevices(AudioManager.GET_DEVICES_INPUTS).mapNotNull { d ->
            val n = when (d.type) {
                AudioDeviceInfo.TYPE_BUILTIN_MIC -> "El de este aparato"
                AudioDeviceInfo.TYPE_WIRED_HEADSET -> "Toma de auriculares"
                AudioDeviceInfo.TYPE_USB_DEVICE, AudioDeviceInfo.TYPE_USB_ACCESSORY, AudioDeviceInfo.TYPE_USB_HEADSET -> "USB: ${d.productName}"
                AudioDeviceInfo.TYPE_LINE_ANALOG, AudioDeviceInfo.TYPE_LINE_DIGITAL -> "Entrada de línea"
                else -> return@mapNotNull null
            }
            // Los móviles tienen varios (abajo, detrás…), y el sistema ya usa el que toca.
            if (vistos.add(n)) mapOf("id" to d.id, "nombre" to n) else null
        }
    }

    /** Por dónde suena ahora la música. Si hay varias, Android manda lo inalámbrico por delante. */
    private fun salida(): Map<String, String> {
        if (Build.VERSION.SDK_INT < 23) {
            @Suppress("DEPRECATION")
            val tipo = if (sonido.isBluetoothA2dpOn) "bluetooth" else if (sonido.isWiredHeadsetOn) "cable" else "altavoz"
            return mapOf("tipo" to tipo, "nombre" to "")
        }
        val l = sonido.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        fun uno(vararg tipos: Int) = l.firstOrNull { it.type in tipos }
        // 23 y 26: auriculares para oír mejor y Bluetooth de bajo consumo.
        uno(AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, 23, 26)?.let { return mapOf("tipo" to "bluetooth", "nombre" to it.productName.toString()) }
        uno(AudioDeviceInfo.TYPE_USB_HEADSET, AudioDeviceInfo.TYPE_USB_DEVICE, AudioDeviceInfo.TYPE_USB_ACCESSORY)?.let {
            return mapOf("tipo" to "usb", "nombre" to it.productName.toString())
        }
        val cable = uno(AudioDeviceInfo.TYPE_WIRED_HEADPHONES, AudioDeviceInfo.TYPE_WIRED_HEADSET, AudioDeviceInfo.TYPE_LINE_ANALOG)
        return mapOf("tipo" to if (cable != null) "cable" else "altavoz", "nombre" to "")
    }

    private fun pausar() {
        actividad.runOnUiThread { canal.invokeMethod("pausa", null) }
    }

    /** [titulo] null: ya no suena nada. */
    private fun suena(titulo: String?) {
        val i = Intent(actividad, Sonando::class.java)
        if (titulo == null) {
            if (!suena) return
            suena = false
            Sonando.alPausar = null
            actividad.unregisterReceiver(alDesenchufar)
            if (Build.VERSION.SDK_INT >= 26) {
                peticion?.let { sonido.abandonAudioFocusRequest(it) }
                peticion = null
            } else {
                @Suppress("DEPRECATION")
                sonido.abandonAudioFocus(alPerder)
            }
            actividad.stopService(i)
            return
        }
        if (!suena) {
            suena = true
            Sonando.alPausar = { pausar() }
            actividad.registerReceiver(alDesenchufar, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY))
            if (Build.VERSION.SDK_INT >= 26) {
                peticion = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                    .setAudioAttributes(
                        AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build(),
                    )
                    .setOnAudioFocusChangeListener(alPerder)
                    .build()
                    .also { sonido.requestAudioFocus(it) }
            } else {
                @Suppress("DEPRECATION")
                sonido.requestAudioFocus(alPerder, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
            }
        }
        lanzar(i.putExtra("titulo", titulo))
    }

    fun cerrar() = suena(null)

    private fun lanzar(i: Intent) {
        if (Build.VERSION.SDK_INT >= 26) actividad.startForegroundService(i) else actividad.startService(i)
    }

    private fun segundoPlano(si: Boolean) {
        val i = Intent(actividad, Grabando::class.java)
        if (si) lanzar(i) else actividad.stopService(i)
    }
}

/** El aviso de lo que suena, con su botón de pausa. Con él, Android no lo corta al salir de la aplicación o apagar la pantalla. */
class Sonando : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == PAUSA) {
            alPausar?.invoke() ?: stopSelf()
            return START_NOT_STICKY
        }
        val gestor = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val aviso = if (Build.VERSION.SDK_INT >= 26) {
            gestor.createNotificationChannel(NotificationChannel(CANAL, "Audio que suena", NotificationManager.IMPORTANCE_LOW))
            Notification.Builder(this, CANAL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val fijo = if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0
        val abrir = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val pausa = PendingIntent.getService(this, 1, Intent(this, Sonando::class.java).setAction(PAUSA), fijo)
        @Suppress("DEPRECATION")
        aviso.setContentTitle(intent?.getStringExtra("titulo") ?: "TotalAtril")
            .setContentText("TotalAtril")
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setOngoing(true)
            .setContentIntent(PendingIntent.getActivity(this, 2, abrir, fijo))
            .addAction(Notification.Action.Builder(android.R.drawable.ic_media_pause, "Pausa", pausa).build())
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(2, aviso.build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
            } else {
                startForeground(2, aviso.build())
            }
        } catch (_: Exception) {
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) = stopSelf()

    companion object {
        private const val CANAL = "sonando"
        private const val PAUSA = "es.k4rnyx.totalatril.PAUSA"
        var alPausar: (() -> Unit)? = null
    }
}

/** El aviso fijo de que se está grabando. Con él, Android no calla el micrófono al salir de la aplicación. */
class Grabando : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val gestor = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val aviso = if (Build.VERSION.SDK_INT >= 26) {
            gestor.createNotificationChannel(NotificationChannel(CANAL, "Grabación en marcha", NotificationManager.IMPORTANCE_LOW))
            Notification.Builder(this, CANAL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val abrir = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        aviso.setContentTitle("TotalAtril está grabando")
            .setContentText("Toca para volver a la grabadora.")
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setOngoing(true)
            .setContentIntent(PendingIntent.getActivity(this, 0, abrir, if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0))
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                startForeground(1, aviso.build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            } else {
                startForeground(1, aviso.build())
            }
        } catch (_: Exception) {
            stopSelf()
        }
        return START_NOT_STICKY
    }

    /** Al quitar la aplicación de las recientes se acaba también la grabación; lo grabado queda para recuperarlo. */
    override fun onTaskRemoved(rootIntent: Intent?) = stopSelf()

    private companion object {
        const val CANAL = "grabando"
    }
}
