// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'ajustes.dart';
import 'trazos.dart';

/// Cada cambio se apunta al momento en un archivo interno, por si la app se cierra sin guardar. La primera línea dice de
/// qué partitura es; las demás, lo que se pone y se quita. Al guardar o descartar se borra.
class Recuperacion {
  Recuperacion(this._carpeta, this._reciente, [this._archivo]);
  final Directory _carpeta;
  final Reciente _reciente;
  File? _archivo;
  Future<void> _cola = Future.value();

  void apuntar(List<Trazo> puestos, List<Trazo> quitados, Copia? copia) {
    final linea = jsonEncode({
      if (puestos.isNotEmpty) '+': [for (final t in puestos) t.json()],
      if (quitados.isNotEmpty) '-': [for (final t in quitados) t.id],
    });
    _hacer(() async {
      var f = _archivo;
      if (f == null) {
        await _carpeta.create(recursive: true);
        f = _archivo = File('${_carpeta.path}${Platform.pathSeparator}${DateTime.now().microsecondsSinceEpoch}.jsonl');
        await f.writeAsString('${jsonEncode({'obra': _reciente.json, 'copia': copia?.json})}\n');
      }
      await f.writeAsString('$linea\n', mode: FileMode.append, flush: true);
    });
  }

  Future<void> borrar() => _hacer(() async {
        final f = _archivo;
        _archivo = null;
        if (f != null && await f.exists()) await f.delete();
      });

  Future<void> _hacer(Future<void> Function() f) => _cola = _cola.then((_) => f()).catchError((Object e) {
        debugPrint('Recuperación: $e');
      });

  static Future<List<Pendiente>> pendientes(Directory carpeta) async {
    final l = <Pendiente>[];
    if (!await carpeta.exists()) return l;
    await for (final f in carpeta.list()) {
      if (f is! File || !f.path.endsWith('.jsonl')) continue;
      try {
        if (await Pendiente.leer(f) case final p?) l.add(p);
      } catch (e) {
        debugPrint('Recuperación ${f.path}: $e');
      }
    }
    return l..sort((a, b) => a.fecha.compareTo(b.fecha));
  }
}

/// Cambios que se quedaron sin guardar.
class Pendiente {
  Pendiente(this.archivo, this.reciente, this.copia, this.fecha, this._cambios);
  final File archivo;
  final Reciente reciente;
  final Copia? copia;
  final DateTime fecha;
  final List<(List<Trazo>, Set<String>)> _cambios;

  static Future<Pendiente?> leer(File f) async {
    // Tolera bytes cortados al final.
    final l = const LineSplitter().convert(utf8.decode(await f.readAsBytes(), allowMalformed: true));
    if (l.length < 2) return null;
    final c = jsonDecode(l.first);
    final r = c is Map ? Reciente.leer(c['obra']) : null;
    if (r == null) return null;
    final cambios = <(List<Trazo>, Set<String>)>[];
    for (final s in l.skip(1)) {
      try {
        final j = jsonDecode(s) as Map;
        cambios.add((
          [for (final t in j['+'] as List? ?? const []) ?Trazo.leer(t)],
          {...(j['-'] as List? ?? const []).cast<String>()},
        ));
      } catch (_) {
        break; // la última línea, a medio escribir
      }
    }
    return cambios.isEmpty ? null : Pendiente(f, r, Copia.leer((c as Map)['copia']), await f.lastModified(), cambios);
  }

  void aplicar(Anotaciones a) {
    for (final (p, q) in _cambios) {
      a.repetir(p, q);
    }
  }
}
