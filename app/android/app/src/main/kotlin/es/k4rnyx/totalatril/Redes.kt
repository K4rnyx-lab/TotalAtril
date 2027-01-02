// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

package es.k4rnyx.totalatril

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address

/** Lo que hace falta para llegar a los aparatos de la red: saber si hay wifi, y hablar por ella aunque no tenga internet. */
class Redes(private val actividad: Activity) {
    private val gestor = actividad.applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager

    fun manejar(llamada: MethodCall, resultado: MethodChannel.Result) {
        try {
            when (llamada.method) {
                "estado" -> resultado.success(red()?.let { mapOf("ip" to ip(it)) })
                // La red que crea la propia impresora no tiene internet: sin esto, Android sacaría las preguntas por los datos.
                "porLaWifi" -> {
                    val r = if (llamada.arguments == true) red() else null
                    atar(if (r != null && r != activa()) r else null)
                    resultado.success(null)
                }
                "ajustes" -> {
                    actividad.startActivity(
                        Intent(if (llamada.arguments == "imprimir") Settings.ACTION_PRINT_SETTINGS else Settings.ACTION_WIFI_SETTINGS),
                    )
                    resultado.success(null)
                }
                "web" -> {
                    actividad.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(llamada.arguments as String)))
                    resultado.success(true)
                }
                else -> resultado.notImplemented()
            }
        } catch (e: Exception) {
            resultado.error("sin_red", "Android no ha podido hacerlo.", e.message)
        }
    }

    fun cerrar() = runCatching { atar(null) }

    private fun activa(): Network? = if (Build.VERSION.SDK_INT >= 23) gestor.activeNetwork else null

    @Suppress("DEPRECATION")
    private fun red(): Network? = gestor.allNetworks.firstOrNull {
        val c = gestor.getNetworkCapabilities(it)
        c != null && !c.hasTransport(NetworkCapabilities.TRANSPORT_VPN) &&
            (c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) || c.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET))
    }

    private fun ip(r: Network): String =
        gestor.getLinkProperties(r)?.linkAddresses?.firstOrNull { it.address is Inet4Address }?.address?.hostAddress ?: ""

    @Suppress("DEPRECATION")
    private fun atar(r: Network?) {
        if (Build.VERSION.SDK_INT >= 23) gestor.bindProcessToNetwork(r) else ConnectivityManager.setProcessDefaultNetwork(r)
    }
}
