// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'escaner.dart' show HojaEscaneo;
import 'imagen_pdf.dart';
import 'jpeg.dart';
import 'limpiar.dart';

/// Una hoja escaneada o fotografiada. La imagen que se captó, en [ruta], no se cambia: todo se vuelve a sacar de ella.
class Hoja {
  Hoja(this.ruta, {this.ppp = 0, required this.papel, required this.aspecto, required this.limpieza, this.giro = 0, this.esquinas});
  final String ruta;

  /// Los del escáner. 0 si es una foto.
  final int ppp;
  bool get esFoto => ppp == 0;
  HojaEscaneo papel;
  Aspecto aspecto;
  Limpieza limpieza;

  /// Cuartos de vuelta hacia la derecha.
  int giro;

  /// null: en una foto, que aún no se han buscado; en un escaneo, la hoja entera.
  List<ui.Offset>? esquinas;

  /// Las que encuentra la aplicación.
  List<ui.Offset>? automaticas;

  /// Ya enderezada y limpia. null si está como se captó.
  String? hecha;
  int ancho = 0, alto = 0, pedidas = 0, terminadas = 0;
  bool get ocupada => pedidas != terminadas;
  bool get comoSalio => !esFoto && aspecto == Aspecto.foto && esquinas == null;

  static Hoja? leer(Object? j) {
    if (j is! Map || j['ruta'] is! String || !File(j['ruta'] as String).existsSync()) return null;
    final e = j['esquinas'];
    return Hoja(
      j['ruta'] as String,
      ppp: j['ppp'] is int ? j['ppp'] as int : 0,
      papel: HojaEscaneo.values.asNameMap()[j['papel']] ?? HojaEscaneo.a4,
      aspecto: Aspecto.values.asNameMap()[j['aspecto']] ?? Aspecto.gris,
      limpieza: Limpieza.values.asNameMap()[j['limpieza']] ?? Limpieza.normal,
      giro: j['giro'] is int ? j['giro'] as int : 0,
      esquinas: e is List && e.length == 8 && e.every((x) => x is num)
          ? [for (var k = 0; k < 8; k += 2) ui.Offset((e[k] as num).toDouble(), (e[k + 1] as num).toDouble())]
          : null,
    );
  }

  Map<String, Object?> get json => {
        'ruta': ruta,
        'ppp': ppp,
        'papel': papel.name,
        'aspecto': aspecto.name,
        'limpieza': limpieza.name,
        'giro': giro,
        if (esquinas case final l?) 'esquinas': [for (final p in l) ...[p.dx, p.dy]],
      };
}

/// La carpeta de trabajo de un escaneo. Apunta lo que hay: al volver a Escanear sigue todo ahí, aunque se haya guardado, se haya
/// salido o Android haya cerrado la aplicación durante la foto, hasta que se vacíe.
class Taller {
  Taller._(this.dir);
  final Directory dir;
  final hojas = <Hoja>[];
  int _numero = 0;

  /// En las pruebas.
  static Directory? base;

  static Future<Directory> _donde() async {
    if (base case final b?) return b;
    try {
      // Aquí Android no borra nada por su cuenta.
      return Directory('${(await getApplicationSupportDirectory()).path}/escaneo');
    } catch (_) {
      return Directory('${Directory.systemTemp.path}/escaneo');
    }
  }

  static Future<Taller> nuevo() async {
    final b = await _donde();
    return Taller._(await Directory('${b.path}/${DateTime.now().microsecondsSinceEpoch}').create(recursive: true));
  }

  /// Lo que quedó a medias, si quedó algo.
  static Future<Taller?> pendiente() async {
    try {
      final b = await _donde();
      if (!await b.exists()) return null;
      final l = (await b.list().toList()).whereType<Directory>().toList()..sort((x, y) => y.path.compareTo(x.path));
      Taller? r;
      for (final d in l) {
        final t = Taller._(d), f = File('${d.path}/hojas.json');
        if (r == null && await f.exists()) {
          try {
            final j = jsonDecode(await f.readAsString()) as Map;
            t.hojas.addAll((j['hojas'] as List).map(Hoja.leer).nonNulls);
            // La cámara llegó a hacer la foto, pero no hubo a quién dársela.
            if (Hoja.leer(j['foto']) case final h? when await File(h.ruta).length() > 0) t.hojas.add(h);
            t._numero = j['numero'] as int;
          } catch (e) {
            debugPrint('Escaneo a medias: $e');
          }
          if (t.hojas.isNotEmpty) {
            r = t;
            continue;
          }
        }
        await d.delete(recursive: true);
      }
      return r;
    } catch (e) {
      debugPrint('Escaneo a medias: $e');
      return null;
    }
  }

  String ruta([String extension = 'jpg']) => '${dir.path}/${++_numero}.$extension';

  void apuntar({Hoja? foto}) {
    try {
      File('${dir.path}/hojas.json').writeAsStringSync(jsonEncode({
        'numero': _numero,
        'hojas': [for (final h in hojas) h.json],
        if (foto != null) 'foto': foto.json,
      }));
    } catch (e) {
      debugPrint('No se apunta el escaneo: $e');
    }
  }

  static Future<(Uint8List, int, int)> _puntos(String ruta, {int? lado}) async {
    final b = await ui.ImmutableBuffer.fromUint8List(await File(ruta).readAsBytes());
    final c = await ui.instantiateImageCodecWithSize(b, getTargetSize: (w, h) {
      // 16 millones de puntos dan de sobra para un A4 y caben en la memoria de una tableta antigua.
      final e = math.min(1.0, lado == null ? math.sqrt(16e6 / (w * h)) : lado / math.max(w, h));
      return ui.TargetImageSize(width: (w * e).round(), height: (h * e).round());
    });
    final i = (await c.getNextFrame()).image;
    try {
      return ((await i.toByteData())!.buffer.asUint8List(), i.width, i.height);
    } finally {
      i.dispose();
      c.dispose();
    }
  }

  static double? _proporcion(HojaEscaneo p) => p == HojaEscaneo.todo ? null : p.alto / p.ancho;

  /// Endereza y limpia la hoja como esté pedido ahora. Devuelve si se ve dónde acaba.
  Future<bool> hacer(Hoja h) async {
    var vista = true;
    if (h.ancho == 0) {
      final (d, w, a) = await _puntos(h.ruta, lado: 640);
      h.ancho = w;
      h.alto = a;
      h.automaticas = await Isolate.run(() => buscarHoja(d, w, a));
      if (h.esFoto && h.esquinas == null) {
        h.esquinas = h.automaticas ?? todaLaFoto;
        vista = h.automaticas != null;
      }
    }
    final antes = h.hecha;
    if (h.comoSalio) {
      h.hecha = null;
    } else {
      final s = ruta();
      await _sacar(h, s, Formato.jpg, giro: 0);
      h.hecha = s;
    }
    if (antes != null) await File(antes).delete().then((_) {}, onError: (_) {});
    return vista;
  }

  static Future<void> _sacar(Hoja h, String salida, Formato f, {required int giro, bool recortar = false}) async {
    final (d, w, a) = await _puntos(h.ruta);
    var q = h.esquinas ?? todaLaFoto;
    if (recortar && h.esquinas == null && h.papel != HojaEscaneo.todo) {
      double m(int puntos, double pulgadas) => puntos > pulgadas * h.ppp * 1.02 ? pulgadas * h.ppp / puntos : 1;
      final x = m(w, h.papel.ancho), y = m(a, h.papel.alto);
      q = [ui.Offset.zero, ui.Offset(x, 0), ui.Offset(x, y), ui.Offset(0, y)];
    }
    final Hoja(:aspecto, :limpieza, :ppp, :papel) = h;
    // En un escaneo en grises, no hace falta guardar tres colores iguales.
    final gris = !h.esFoto && (Jpeg.leer(await File(h.ruta).readAsBytes())?.canales ?? 3) == 1;
    final b = await Isolate.run(() {
      final p = girar(enderezar(d, w, a, q, aspecto, limpieza, hoja: _proporcion(papel), gris: gris), giro);
      final z = ppp > 0 ? ppp : papel == HojaEscaneo.todo ? 300 : (math.max(p.ancho, p.alto) / papel.alto).round();
      return f == Formato.png ? aPng(p, ppp: z) : aJpeg(p, calidad: 92, ppp: z);
    });
    await File(salida).writeAsBytes(b);
  }

  /// Los archivos que hay que guardar: uno en PDF o una imagen por hoja.
  Future<List<String>> salida(Formato f) async {
    if (f == Formato.pdf) {
      final s = ruta('pdf');
      await imagenesAPdf([for (final h in hojas) h.hecha ?? h.ruta], s, escaneos: [
        for (final h in hojas)
          (ppp: h.ppp, hoja: h.esFoto && h.papel == HojaEscaneo.todo ? ui.Size.zero : ui.Size(h.papel.ancho * 72, h.papel.alto * 72), cuartos: h.giro),
      ]);
      return [s];
    }
    final l = <String>[];
    for (final h in hojas) {
      final s = ruta(f.extension);
      await _sacar(h, s, f, giro: h.giro, recortar: true);
      l.add(s);
    }
    return l;
  }
}
