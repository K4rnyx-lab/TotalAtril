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
    expect(a.recorte.left, closeTo(40 / 400, 0.02));
    expect(a.recorte.right, closeTo(360 / 400, 0.02));
    expect(a.recorte.top, closeTo(60 / 560, 0.02));
    expect(a.recorte.bottom, closeTo(500 / 560, 0.02));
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
    expect(a.recorte.left, closeTo(40 / 400, 0.02));
    expect(a.recorte.bottom, closeTo(500 / 560, 0.02));
  });

  test('una página en blanco no se recorta', () {
    expect(analizar(hoja([])).recorte, const Rect.fromLTWH(0, 0, 1, 1));
  });

  Encaje e(int mitad, double llenar) => encajar(
        pagina: const Size(595, 842),
        analisis: const Analisis(Rect.fromLTRB(0.07, 0.05, 0.93, 0.95), 0.48),
        recortar: true,
        mitad: mitad,
        llenar: llenar,
        pantalla: const Size(1280, 800),
      );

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
