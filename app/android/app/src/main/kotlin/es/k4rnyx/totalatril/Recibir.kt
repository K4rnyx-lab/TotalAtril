// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

package es.k4rnyx.totalatril

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle

/**
 * «Abrir con» y «Compartir» desde Drive, WhatsApp, el correo… Sin ventana: se lo pasa a la de siempre. Así no hay nunca dos
 * TotalAtril a la vez, una dentro de la otra aplicación y otra aparte, escribiendo los mismos ajustes.
 */
class Recibir : Activity() {
    override fun onCreate(estado: Bundle?) {
        super.onCreate(estado)
        val uris = deIntento(intent)
        try {
            startActivity(Intent(this, MainActivity::class.java).apply {
                action = ACCION
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                if (uris.isNotEmpty()) {
                    // Con el ClipData pasa también el permiso para leerlos.
                    clipData = ClipData.newRawUri("", uris[0]).also { c -> uris.drop(1).forEach { c.addItem(ClipData.Item(it)) } }
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
            })
        } finally {
            finish()
        }
    }

    @Suppress("DEPRECATION")
    private fun deIntento(i: Intent): List<Uri> = when (i.action) {
        Intent.ACTION_SEND -> listOfNotNull(
            if (Build.VERSION.SDK_INT >= 33) i.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            else i.getParcelableExtra<Uri>(Intent.EXTRA_STREAM),
        )
        Intent.ACTION_SEND_MULTIPLE -> (
            if (Build.VERSION.SDK_INT >= 33) i.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
            else i.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
            ).orEmpty().filterNotNull()
        else -> listOfNotNull(i.data)
    }.filter { it.scheme == "content" }

    companion object {
        const val ACCION = "es.k4rnyx.totalatril.RECIBIR"
    }
}
