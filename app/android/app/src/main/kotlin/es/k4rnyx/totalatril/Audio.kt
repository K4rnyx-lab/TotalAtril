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
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.IBinder
import android.os.StatFs
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Los micrófonos, escuchar una grabación y seguir grabando con la pantalla apagada. Grabar lo hace nativo/grabar.cpp. */
class Audio(private val actividad: Activity) {
    private var reproductor: MediaPlayer? = null
    private val sonido get() = actividad.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    fun manejar(llamada: MethodCall, resultado: MethodChannel.Result) {
        try {
            when (llamada.method) {
                "microfonos" -> resultado.success(microfonos())
                "libre" -> resultado.success(StatFs(llamada.argument<String>("ruta")!!).availableBytes)
                "segundoPlano" -> {
                    segundoPlano(llamada.argument<Boolean>("si") == true)
                    resultado.success(null)
                }
                "oir" -> oir(llamada.argument<String>("ruta")!!, resultado)
                "oirPausa" -> {
                    if (llamada.argument<Boolean>("si") == true) reproductor?.pause() else reproductor?.start()
                    resultado.success(null)
                }
                "oirIr" -> {
                    reproductor?.seekTo(llamada.argument<Int>("ms")!!)
                    resultado.success(null)
                }
                "oirEstado" -> resultado.success(reproductor?.let { listOf(it.currentPosition, if (it.isPlaying) 1 else 0) })
                "oirFin" -> {
                    cerrar()
                    resultado.success(null)
                }
                else -> resultado.notImplemented()
            }
        } catch (e: Exception) {
            resultado.error("audio", e.message ?: "El sistema de sonido no responde.", null)
        }
    }

    fun cerrar() {
        reproductor?.release()
        reproductor = null
    }

    /** Antes de Android 8.1 no se puede elegir: lo hace el sistema al enchufar uno. */
    private fun microfonos(): List<Map<String, Any>> {
        if (Build.VERSION.SDK_INT < 27) return emptyList()
        val vistos = HashSet<String>()
        return sonido.getDevices(AudioManager.GET_DEVICES_INPUTS).mapNotNull { d ->
            val n = when (d.type) {
                AudioDeviceInfo.TYPE_BUILTIN_MIC -> "El de este aparato"
                AudioDeviceInfo.TYPE_WIRED_HEADSET -> "Auriculares con cable"
                AudioDeviceInfo.TYPE_USB_DEVICE, AudioDeviceInfo.TYPE_USB_ACCESSORY, AudioDeviceInfo.TYPE_USB_HEADSET -> "USB: ${d.productName}"
                AudioDeviceInfo.TYPE_LINE_ANALOG, AudioDeviceInfo.TYPE_LINE_DIGITAL -> "Entrada de línea"
                else -> return@mapNotNull null
            }
            // Los móviles tienen varios (abajo, detrás…), y el sistema ya usa el que toca.
            if (vistos.add(n)) mapOf("id" to d.id, "nombre" to n) else null
        }
    }

    private fun oir(ruta: String, resultado: MethodChannel.Result) {
        cerrar()
        val p = MediaPlayer()
        reproductor = p
        var dicho = false
        p.setAudioAttributes(
            AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build(),
        )
        p.setOnPreparedListener {
            it.start()
            if (!dicho) resultado.success(it.duration)
            dicho = true
        }
        p.setOnErrorListener { _, _, _ ->
            if (!dicho) resultado.error("audio", "Este aparato no puede reproducir ese archivo.", null)
            dicho = true
            true
        }
        try {
            p.setDataSource(ruta)
            p.prepareAsync()
        } catch (e: Exception) {
            dicho = true
            cerrar()
            resultado.error("audio", "Este aparato no puede reproducir ese archivo.", null)
        }
    }

    private fun segundoPlano(si: Boolean) {
        val i = Intent(actividad, Grabando::class.java)
        if (!si) {
            actividad.stopService(i)
        } else if (Build.VERSION.SDK_INT >= 26) {
            actividad.startForegroundService(i)
        } else {
            actividad.startService(i)
        }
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
