// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'abridor.dart';
import 'dibujo.dart';
import 'movible.dart';
import 'respaldo.dart';

String _dia(DateTime d) => '${d.day}/${d.month}/${d.year} a las ${d.hour}:${'${d.minute}'.padLeft(2, '0')}';

String _cuanto(Resumen r) {
  final l = [
      for (final (n, uno, varios) in [
        (r.colecciones, 'colección', 'colecciones'), (r.fichas, 'ficha', 'fichas'), (r.notas, 'nota', 'notas'), (r.fotos, 'foto', 'fotos'), //
      ])
        if (n > 0) '$n ${n == 1 ? uno : varios}',
  ];
  return l.isEmpty ? 'los ajustes' : '${l.join(', ')} y los ajustes';
}

/// Lo que había antes de recuperar una copia, por si acaso.
File _antes(Directory datos) => File('${datos.path}${Platform.pathSeparator}antes_de_recuperar.totalatril');

Future<T?> _espera<T>(NavigatorState nav, String que, Future<T> Function() f) async {
  final r = DialogRoute<void>(
      context: nav.context,
      barrierDismissible: false,
      builder: (_) => PopScope(
            canPop: false,
            child: AlertDialog(content: Row(mainAxisSize: MainAxisSize.min, children: [const CircularProgressIndicator(), const SizedBox(width: 20), Flexible(child: Text(que))])),
          ));
  unawaited(nav.push(r));
  try {
    return await f();
  } finally {
    if (nav.mounted && r.isActive) nav.removeRoute(r);
  }
}

/// Guarda la copia donde se elija o la comparte.
Future<void> guardarRespaldo(NavigatorState nav, Abridor ab) async {
  final datos = ab.datos;
  if (datos == null) return;
  final compartir = await dialogo<bool>(
    context: nav.context,
    builder: (d) => AlertDialog(
      title: const Text('Copia de seguridad'),
      content: const Text('Un solo archivo con los ajustes, las colecciones, las fichas y las notas con sus fotos.\n\n'
          'Las partituras y las grabaciones no van dentro: siguen en tus carpetas.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
        if (ab.archivos.puedeCompartir) TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Compartir…')),
        FilledButton(onPressed: () => Navigator.pop(d, false), child: const Text('Guardar…')),
      ],
    ),
  );
  if (compartir == null) return;
  final tmp = await Directory.systemTemp.createTemp('copia');
  try {
    final h = DateTime.now(), nombre = 'TotalAtril ${h.year}-${'${h.month}'.padLeft(2, '0')}-${'${h.day}'.padLeft(2, '0')}.totalatril';
    final f = '${tmp.path}${Platform.pathSeparator}$nombre';
    await ab.ajustes.guardar();
    await ab.ajustes.apuntes.guardar();
    if (!nav.mounted) return;
    final r = await _espera(nav, 'Haciendo la copia…', () => hacerRespaldo(datos, f));
    if (compartir) return await ab.archivos.enviar([f]);
    final e = await ab.archivos.elegirDestino(nombre);
    if (e == null) return;
    await ab.archivos.sobrescribir(f, e.id);
    if (nav.mounted) avisoCorto(nav, 'Copia guardada: ${_cuanto(r!)}.');
  } catch (e) {
    avisar(nav, 'No se ha podido hacer la copia', e);
  } finally {
    // Lo que se comparte lo lee luego la otra aplicación.
    if (!compartir) unawaited(tmp.delete(recursive: true).then((_) {}, onError: (_) {}));
  }
}

/// En cuanto la aplicación, que ha vuelto a empezar, tenga dónde.
void _decir(Abridor? ab, String que) => WidgetsBinding.instance.addPostFrameCallback((_) {
      if (ab?.navegador.currentState case final n?) avisoCorto(n, que);
    });

/// Elige una copia, dice qué tiene, pregunta y la pone. Antes guarda lo que hay ahora.
Future<void> recuperarDeRespaldo(NavigatorState nav, Abridor ab) async {
  final datos = ab.datos, volver = ab.volverAEmpezar;
  if (datos == null || volver == null) return;
  if (ab.sinGuardar case final n?) return avisoCorto(nav, 'Antes, guarda lo anotado en «$n».');
  if (ab.grabadora.activa) return avisoCorto(nav, 'Antes, termina la grabación.');
  Abridor? nuevo;
  try {
    final antes = _antes(datos);
    String? ruta;
    if (await antes.exists()) {
      final r = await mirarRespaldo(antes.path).then<Resumen?>((x) => x, onError: (_) => null);
      if (!nav.mounted) return;
      if (r != null) {
        final v = await dialogo<bool>(
          context: nav.context,
          builder: (d) => AlertDialog(
            title: const Text('Recuperar una copia'),
            contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(leading: const Dibujo('open_file_folder'), title: const Text('Elegir el archivo de la copia…'), onTap: () => Navigator.pop(d, false)),
              ListTile(
                  leading: const Dibujo('counterclockwise_arrows_button'),
                  title: const Text('Volver a como estaba antes de recuperar'),
                  subtitle: Text('Del ${_dia(r.fecha)}'),
                  onTap: () => Navigator.pop(d, true)),
            ]),
            actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar'))],
          ),
        );
        if (v == null) return;
        if (v) ruta = antes.path;
      }
    }
    if (ruta == null) {
      final e = await ab.archivos.elegirCopia();
      if (e == null) return;
      ruta = await ab.archivos.preparar(e.id);
    }
    // La de antes se va a volver a escribir: se trabaja con una aparte.
    final tmp = await Directory.systemTemp.createTemp('copia');
    try {
      final de = await File(ruta).copy('${tmp.path}${Platform.pathSeparator}copia');
      final r = await mirarRespaldo(de.path);
      if (!nav.mounted) return;
      if (!await confirmar(
          nav.context,
          '¿Recuperar esta copia?',
          'Es del ${_dia(r.fecha)} y tiene ${_cuanto(r)}.\n\nPasa a ocupar el sitio de lo que hay ahora, que se guarda por si quieres volver atrás. '
              'En otro aparato tendrás que elegir otra vez tus carpetas de partituras.',
          'Recuperar')) {
        return;
      }
      if (!nav.mounted) return;
      nav.popUntil((r) => r.isFirst);
      ab.metronomo.parar();
      await ab.ajustes.guardar();
      await ab.ajustes.apuntes.guardar();
      if (!nav.mounted) return;
      await _espera(nav, 'Recuperando…', () async {
        await hacerRespaldo(datos, antes.path);
        // Desde aquí, lo que hay en la memoria ya no se escribe.
        await ab.ajustes.cerrar();
        await ab.sincro.cerrar(olvidar: true);
        try {
          await recuperarRespaldo(de.path, datos);
        } catch (_) {
          await recuperarRespaldo(antes.path, datos).then((_) {}, onError: (_) {});
          rethrow;
        } finally {
          nuevo = await volver();
        }
      });
      _decir(nuevo, 'Copia recuperada: ${_cuanto(r)}.');
    } finally {
      unawaited(tmp.delete(recursive: true).then((_) {}, onError: (_) {}));
    }
  } catch (e) {
    if (nuevo != null) return _decir(nuevo, 'No se ha podido recuperar. Todo sigue como estaba. ${motivo(e)}');
    avisar(nav, 'No se ha podido recuperar', e);
  }
}
