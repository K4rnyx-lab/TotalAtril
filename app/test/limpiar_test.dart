// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Fotos de una partitura hechas con el ordenador, de las que se sabe dónde está cada esquina.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:totalatril/imagen_pdf.dart';
import 'package:totalatril/jpeg.dart';
import 'package:totalatril/limpiar.dart';

Future<(Uint8List, int, int)> leer(List<int> b, [int? lado]) async {
  final c = await ui.instantiateImageCodecWithSize(await ui.ImmutableBuffer.fromUint8List(Uint8List.fromList(b)), getTargetSize: (w, h) {
    final e = lado == null ? 1.0 : lado / math.max(w, h);
    return ui.TargetImageSize(width: (w * e).round(), height: (h * e).round());
  });
  final i = (await c.getNextFrame()).image, d = await i.toByteData();
  return (d!.buffer.asUint8List(), i.width, i.height);
}

void main() {
  final cap = Platform.environment['CAPTURAS'];
  final bien = (jsonDecode(File('test/fotos/esquinas.json').readAsStringSync()) as Map).map(
      (k, v) => MapEntry('$k', [for (final p in v as List) ui.Offset((p as List)[0] / 1200 as double, p[1] / 1600 as double)]));

  for (final n in ['madera', 'negra', 'clara', 'oscura', 'cortada', 'igual', 'tumbada', 'funda']) {
    test('la hoja de «$n»', () async {
      final f = File('test/fotos/$n.jpg').readAsBytesSync();
      final (d, w, h) = await leer(f, 640);
      final t = Stopwatch()..start();
      final e = buscarHoja(d, w, h);
      final ms = t.elapsedMilliseconds;
      if (n == 'igual') return expect(e, isNull); // hoja blanca en mesa blanca: no se inventa nada
      // Las esquinas empiezan por la de arriba a la izquierda de la foto, no de la hoja.
      final q = n == 'tumbada' ? [for (var k = 0; k < 4; k++) bien[n]![(k + 3) % 4]] : bien[n]!;
      var peor = 0.0;
      for (var k = 0; k < 4; k++) {
        final p = ui.Offset(q[k].dx.clamp(0, 1), q[k].dy.clamp(0, 1));
        peor = math.max(peor, (e![k] - p).distance);
      }
      final (g, gw, gh) = await leer(f);
      t.reset();
      final s = enderezar(g, gw, gh, e!, n == 'negra' ? Aspecto.color : Aspecto.gris, Limpieza.normal, hoja: math.sqrt2);
      // ignore: avoid_print
      print('$n: ${(peor * 100).toStringAsFixed(2)} %, buscar $ms ms, enderezar ${t.elapsedMilliseconds} ms, ${s.ancho} × ${s.alto}');
      if (cap != null) File('$cap/li_$n.png').writeAsBytesSync(aPng(s));
      if (n == 'cortada') return expect(peor, lessThan(0.03));
      if (n == 'funda') {
        expect(peor, lessThan(0.03)); // se sale de la foto por la izquierda
        // No asoma la funda por ningún lado.
        for (var y = 0; y < s.alto; y += 3) {
          expect([s.datos[y * s.ancho + 2], s.datos[(y + 1) * s.ancho - 3]], everyElement(greaterThan(150)), reason: 'fila $y');
        }
        return;
      }
      expect(peor, lessThan(0.008));
      expect(s.alto / s.ancho, closeTo(n == 'tumbada' ? 1 / math.sqrt2 : math.sqrt2, 0.002));
      // El papel, blanco; lo escrito, negro.
      final c = Int32List(256);
      for (var i = 0; i < s.datos.length; i += s.canales) {
        c[s.datos[i]]++;
      }
      final total = s.ancho * s.alto;
      expect(c.sublist(250).reduce((a, b) => a + b) / total, greaterThan(0.75));
      expect(c.sublist(0, 60).reduce((a, b) => a + b) / total, inInclusiveRange(0.02, 0.15));
    });
  }

  test('la proporción se saca de la perspectiva', () {
    final q = [for (final p in bien['madera']!) ui.Offset(p.dx * 1200, p.dy * 1600)];
    expect(proporcion(q, 1200, 1600), closeTo(math.sqrt2, 0.02));
  });

  test('JPEG y PNG', () async {
    for (final n in [1, 3]) {
      const w = 203, h = 77;
      final p = Puntos(w, h, n, Uint8List(w * h * n));
      for (var y = 0, i = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          for (var c = 0; c < n; c++) {
            p.datos[i++] = ((math.sin(x / 9 + c) + math.cos(y / 7)) * 60 + 127).round();
          }
        }
      }
      for (final (b, tope) in [(aJpeg(p), 7), (aPng(p), 0)]) {
        final (d, dw, dh) = await leer(b);
        expect((dw, dh), (w, h));
        var peor = 0;
        for (var i = 0; i < w * h; i++) {
          for (var c = 0; c < 3; c++) {
            peor = math.max(peor, (d[i * 4 + c] - p.datos[i * n + (n == 1 ? 0 : c)]).abs());
          }
        }
        expect(peor, lessThanOrEqualTo(tope));
      }
      final j = Jpeg.leer(aJpeg(p))!;
      expect((j.ancho, j.alto, j.canales), (w, h, n));
      final g = girar(p, 1);
      expect((g.ancho, g.alto, g.datos[(h - 1) * n]), (h, w, p.datos[0]));
      expect(girar(girar(p, 3), 1).datos, p.datos);
      expect(girar(girar(p, 2), 2).datos, p.datos);
    }
  });
}
