// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:totalatril/analisis.dart';
import 'package:totalatril/trazos.dart';
import 'package:totalatril/vista.dart';

/// Hoja de 400×560 con bloques de tinta.
Muestra hoja(List<Rect> tinta, {int papel = 255}) {
  final g = Uint8List(400 * 560)..fillRange(0, 400 * 560, papel);
  for (final r in tinta) {
    for (var y = r.top.toInt(); y < r.bottom; y++) {
      g.fillRange(y * 400 + r.left.toInt(), y * 400 + r.right.toInt(), 20);
    }
  }
  return Muestra(400, 560, g);
}

void main() {
  const sistemas = [
    Rect.fromLTRB(40, 60, 360, 130), Rect.fromLTRB(40, 160, 360, 230), //
    Rect.fromLTRB(40, 250, 360, 330), Rect.fromLTRB(40, 360, 360, 500), //
  ];

  test('recorta a la tinta y parte por un hueco entre sistemas', () {
    final a = analizar(hoja(sistemas));
    expect(a.tinta.left, closeTo(40 / 400, 0.02));
    expect(a.tinta.right, closeTo(360 / 400, 0.02));
    expect(a.tinta.top, closeTo(60 / 560, 0.02));
    expect(a.tinta.bottom, closeTo(500 / 560, 0.02));
    // El centro cae en el tercer sistema: el corte va a un hueco de al lado, no por encima de la música.
    final y = a.corte * 560;
    expect(sistemas.any((r) => y > r.top && y < r.bottom), isFalse, reason: 'corte en $y');
  });

  test('un escaneo gris con borde negro y una mota se recorta igual', () {
    final a = analizar(hoja([
      ...sistemas,
      const Rect.fromLTRB(0, 0, 12, 560),
      const Rect.fromLTRB(390, 540, 391, 541),
    ], papel: 215));
    expect(a.tinta.left, closeTo(40 / 400, 0.02));
    expect(a.tinta.bottom, closeTo(500 / 560, 0.02));
  });

  /// Pentagramas de 1000×1400 con [torcido] píxeles de caída por cada 100.
  Muestra partitura(List<(int, int, int)> l, {double torcido = 0, List<Rect> mas = const []}) {
    final g = Uint8List(1000 * 1400)..fillRange(0, 1000 * 1400, 250);
    void punto(num x, num y) => g[y.round() * 1000 + x.round()] = 30;
    for (final (a, b, y) in l) {
      for (var x = a; x < b; x++) {
        for (var k = 0; k < 5; k++) {
          punto(x, y + k * 9 + x * torcido / 100);
          punto(x, y + k * 9 + 1 + x * torcido / 100);
        }
        for (var k = 0; k < 8 && (x - a) % 60 > 50; k++) {
          punto(x, y + (x % 7) * 4 + k + x * torcido / 100);
        }
      }
    }
    for (final r in mas) {
      for (var y = r.top; y < r.bottom; y++) {
        for (var x = r.left; x < r.right; x++) {
          punto(x, y);
        }
      }
    }
    return Muestra(1000, 1400, g);
  }

  test('los lados los marcan los pentagramas que más sobresalen', () {
    const l = [(140, 900, 200), (90, 900, 400), (90, 930, 600), (90, 900, 1290)];
    for (final t in [0.0, 1.5]) {
      final a = analizar(partitura(l, torcido: t, mas: const [
        Rect.fromLTRB(20, 700, 50, 720), // un apunte en el margen
        Rect.fromLTRB(970, 30, 985, 45), // el número de página
        Rect.fromLTRB(400, 100, 600, 130), // el título
      ]));
      expect(a.pentagramas, 4);
      expect(a.musica.left, closeTo(0.09, 0.008), reason: 'torcido $t');
      expect(a.musica.right, closeTo(0.93, 0.008), reason: 'torcido $t');
      expect(a.musica.top, closeTo(100 / 1400, 0.01));
      expect(a.musica.bottom, greaterThan(1326 / 1400)); // el último pentagrama no es un borde de escáner
      expect(a.tinta.left, closeTo(0.02, 0.01));
    }
  });

  test('un corchete pegado y una estrofa más ancha también cuentan', () {
    final a = analizar(partitura(const [(140, 900, 200), (140, 900, 400)], mas: const [
      Rect.fromLTRB(128, 195, 134, 445),
      Rect.fromLTRB(100, 700, 940, 712),
    ]));
    expect(a.musica.left, closeTo(0.10, 0.008));
    expect(a.musica.right, closeTo(0.94, 0.008));
    expect(analizar(partitura(const [(140, 900, 200), (140, 900, 400)], mas: const [Rect.fromLTRB(128, 195, 134, 445)])).musica.left,
        closeTo(0.128, 0.008));
  });

  test('arriba y abajo manda lo escrito, aunque sea pequeño y esté lejos del pentagrama', () {
    const l = [(140, 900, 300), (140, 900, 600), (140, 900, 900)];
    for (final (r, arriba) in const [
      (Rect.fromLTRB(500, 240, 512, 250), true), // una nota aguda
      (Rect.fromLTRB(500, 80, 540, 95), true), // un signo suelto
      (Rect.fromLTRB(500, 960, 512, 970), false), // una nota grave
      (Rect.fromLTRB(820, 1290, 870, 1305), false), // «Fine» al pie
    ]) {
      final a = analizar(partitura(l, mas: [r]));
      if (arriba) {
        expect(a.musica.top, closeTo(r.top / 1400, 0.006), reason: '$r');
      } else {
        expect(a.musica.bottom, closeTo(r.bottom / 1400, 0.006), reason: '$r');
      }
      expect(a.musica.left, closeTo(0.14, 0.008));
    }
    // Lo del margen no se ve, así que tampoco alarga; lo que solo asoma se respeta.
    expect(analizar(partitura(l, mas: const [Rect.fromLTRB(20, 1300, 60, 1320)])).musica.bottom, lessThan(0.75));
    expect(analizar(partitura(l, mas: const [Rect.fromLTRB(800, 150, 915, 170)])).musica.right, closeTo(0.915, 0.008));
  });

  test('a lo ancho, y sin dejar fuera lo anotado', () {
    Encaje f(Rect? anotado) => encajar(
          pagina: const Size(600, 800),
          analisis: const Analisis(Rect.fromLTRB(0.1, 0.05, 0.9, 0.95), Rect.fromLTWH(0, 0, 1, 1), 0.5),
          mitad: 0,
          llenar: 0,
          pantalla: const Size(960, 500),
          ancho: true,
          anotado: anotado,
        );
    expect(f(null).destino, const Rect.fromLTWH(0, 0, 960, 1440));
    expect(f(null).origen.left, closeTo(60, 1e-9));
    expect(f(const Rect.fromLTRB(57, 100, 90, 120)).origen.left, closeTo(60, 1e-9));
    expect(f(const Rect.fromLTRB(20, 100, 90, 120)).origen.left, closeTo(20, 1e-9));
  });

  test('una página en blanco no se recorta', () {
    expect(analizar(hoja([])).tinta, const Rect.fromLTWH(0, 0, 1, 1));
  });

  Encaje e(int mitad, double llenar) => encajar(
        pagina: const Size(595, 842),
        analisis: const Analisis(Rect.fromLTRB(0.07, 0.05, 0.93, 0.95), Rect.fromLTRB(0.02, 0.01, 0.98, 0.99), 0.48),
        mitad: mitad,
        llenar: llenar,
        pantalla: const Size(1280, 800),
      );

  test('una página a medias se ve del tamaño de las demás y arriba, no en el centro', () {
    Encaje f(Rect musica, int mitad, {Cortas cortas = Cortas.igual, double? llenar, Size z = const Size(384, 832), Margenes m = Margenes.musica, bool ancho = false}) =>
        encajar(
            pagina: const Size(595, 842),
            analisis: Analisis(musica, musica, musica.center.dy),
            mitad: mitad, llenar: llenar, pantalla: z, cortas: cortas, margenes: m, ancho: ancho);
    const llena = Rect.fromLTRB(0.07, 0.05, 0.93, 0.95), corta = Rect.fromLTRB(0.07, 0.05, 0.93, 0.25);
    for (final z in const [Size(384, 832), Size(800, 1232), Size(832, 384)]) {
      final a = f(llena, 0, z: z), b = f(corta, 0, z: z);
      expect(b.ex, closeTo(a.ex, 0.01));
      expect(b.ey, closeTo(a.ey, 0.01));
      expect(b.destino.top, closeTo(a.destino.top, 1));
      expect(f(corta, 0, z: z, cortas: Cortas.ampliar).ey, greaterThan(b.ey));
    }
    // Las mitades: del tamaño de las de una hoja llena y pegadas arriba.
    const t = Size(832, 384);
    final a = f(llena, 1, z: t), b = f(corta, 1, z: t);
    expect(b.destino.top, 0);
    expect(b.ey, closeTo(a.ey, a.ey * 0.02));
    // Escrita solo por abajo: no se toca.
    expect(f(const Rect.fromLTRB(0.07, 0.7, 0.93, 0.95), 0).origen.top, closeTo(0.7 * 842, 0.01));
    final l = f(corta, 0, m: Margenes.lados).origen;
    expect((l.top, l.bottom), (0, 842));
    expect(l.left, closeTo(0.07 * 595, 0.01));
  });

  test('media hoja: sin deformar conserva proporciones y llenando ocupa toda la pantalla', () {
    for (final m in [1, 2]) {
      expect(e(m, 0).ex, closeTo(e(m, 0).ey, 1e-9));
      expect(e(m, 0).destino.width, lessThanOrEqualTo(1280.01));
      expect(e(m, 0).destino.height, lessThanOrEqualTo(800.01));
      expect(e(m, 1).destino.width, closeTo(1280, 0.01));
      expect(e(m, 1).destino.height, closeTo(800, 0.01));
    }
    expect(e(1, 0).ex, closeTo(e(2, 0).ex, 1e-9)); // la música no cambia de tamaño entre mitades
    expect(e(1, 0).origen.bottom, closeTo(e(2, 0).origen.top, 1e-9)); // no se pierde nada en el corte
    expect(e(1, 0).ex, greaterThan(e(0, 0).ex * 1.5)); // y se ve mucho más grande que la hoja entera
  });

  test('un punto de la página vuelve a su sitio con deformación y zoom', () {
    final v = e(1, 0.6);
    final z = Zoom()..ampliar(2.3, const Offset(300, 200), v.destino, const Size(1280, 800));
    const p = Offset(200, 210);
    final pantalla = z.d + v.aBase(p) * z.z;
    expect((v.aPagina(z.aBase(pantalla)) - p).distance, lessThan(1e-6));
  });

  test('la goma quita el trazo tocado; deshacer y rehacer', () {
    final a = Anotaciones();
    final t = Trazo(pagina: 0, color: const Color(0xff000000), grosor: 1)
      ..anadir(const Offset(10, 10), 0.5)
      ..anadir(const Offset(100, 10), 0.5);
    a.poner(t);
    expect(t.toca(const Offset(50, 13), 4, 1, 1), isTrue);
    expect(t.toca(const Offset(50, 20), 4, 1, 1), isFalse);
    a.quitar([t]);
    expect(a.dePagina(0), isEmpty);
    a.deshacer();
    expect(a.dePagina(0), [t]);
    a.deshacer();
    expect(a.dePagina(0), isEmpty);
    a.rehacer();
    expect(a.dePagina(0), [t]);
  });
}
