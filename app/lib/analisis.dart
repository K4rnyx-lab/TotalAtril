import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// Copia pequeña de una página en grises (0 negro, 255 blanco), para buscar dónde hay tinta.
class Muestra {
  Muestra(this.ancho, this.alto, this.gris);

  /// Desde píxeles de 4 bytes. El orden de rojo y azul no importa: se promedian igual.
  factory Muestra.dePixeles(int ancho, int alto, Uint8List px) {
    final g = Uint8List(ancho * alto);
    for (var i = 0, j = 0; i < g.length; i++, j += 4) {
      g[i] = (px[j] + 2 * px[j + 1] + px[j + 2]) >> 2;
    }
    return Muestra(ancho, alto, g);
  }

  final int ancho, alto;
  final Uint8List gris;
}

/// Resultado del análisis, en fracciones de la página (0 a 1).
class Analisis {
  const Analisis(this.recorte, this.corte);

  /// Zona con música, con un pequeño margen.
  final Rect recorte;

  /// Altura por la que partir la hoja en dos sin cortar un pentagrama.
  final double corte;

  static const entera = Analisis(Rect.fromLTWH(0, 0, 1, 1), 0.5);
}

Analisis analizar(Muestra m) {
  final w = m.ancho, h = m.alto;
  if (w < 20 || h < 20) return Analisis.entera;

  // Papel: el tono claro más corriente (los escaneos no son blancos del todo).
  final hist = List.filled(256, 0);
  for (final v in m.gris) {
    hist[v]++;
  }
  var papel = 255;
  for (var v = 255; v >= 100; v--) {
    if (hist[v] > hist[papel]) papel = v;
  }
  final umbral = papel - 60;

  final filas = List.filled(h, 0), columnas = List.filled(w, 0);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (m.gris[y * w + x] < umbral) {
        filas[y]++;
        columnas[x]++;
      }
    }
  }

  // Bordes negros de escaneo: líneas casi enteras oscuras pegadas a un lado (como mucho, un 10 %).
  int borde(List<int> l, int largo, bool alReves) {
    final tope = l.length ~/ 10;
    var fin = 0;
    for (var i = 0; i < tope; i++) {
      if (l[alReves ? l.length - 1 - i : i] > largo * 0.6) fin = i + 1;
    }
    return fin == 0 ? 0 : math.min(fin + 2, tope);
  }

  final x0 = borde(columnas, h, false), x1 = w - borde(columnas, h, true);
  final y0 = borde(filas, w, false), y1 = h - borde(filas, w, true);

  // Se vuelve a contar sin esos bordes: una franja negra lateral ensucia todas las filas.
  final f = List.filled(h, 0), c = List.filled(w, 0);
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      if (m.gris[y * w + x] < umbral) {
        f[y]++;
        c[x]++;
      }
    }
  }

  // Dos líneas seguidas con tinta: así una mota suelta no cuenta.
  int primera(List<int> l, int a, int b) {
    for (var i = a; i < b - 1; i++) {
      if (l[i] >= 2 && l[i + 1] >= 2) return i;
    }
    return -1;
  }

  int ultima(List<int> l, int a, int b) {
    for (var i = b - 1; i > a; i--) {
      if (l[i] >= 2 && l[i - 1] >= 2) return i + 1;
    }
    return -1;
  }

  final izq = primera(c, x0, x1), der = ultima(c, x0, x1);
  final arr = primera(f, y0, y1), aba = ultima(f, y0, y1);
  // Página en blanco o casi: no se recorta.
  if (izq < 0 || arr < 0 || der - izq < w * 0.15 || aba - arr < h * 0.05) return Analisis.entera;

  final aire = w * 0.012;
  final r = Rect.fromLTRB(
    math.max(0, izq - aire) / w,
    math.max(0, arr - aire) / h,
    math.min(w.toDouble(), der + aire) / w,
    math.min(h.toDouble(), aba + aire) / h,
  );
  return Analisis(r, _corte(f, arr, aba) / h);
}

/// El hueco en blanco más cercano al centro. Dentro de un sistema, las barras de compás unen los pentagramas, así que
/// los huecos limpios quedan entre sistemas.
double _corte(List<int> filas, int arriba, int abajo) {
  final alto = abajo - arriba, centro = (arriba + abajo) / 2;
  final a = (arriba + alto * 0.36).round(), b = (arriba + alto * 0.64).round();
  var mejor = -1.0, nota = double.infinity;
  var i = a;
  while (i < b) {
    if (filas[i] > 0) {
      i++;
      continue;
    }
    var j = i;
    while (j < b && filas[j] == 0) {
      j++;
    }
    final largo = j - i;
    if (largo >= 2) {
      final medio = (i + j) / 2;
      // Cercanía al centro, con algo de preferencia por los huecos anchos.
      final n = (medio - centro).abs() - math.min(largo.toDouble(), alto * 0.05) * 1.5;
      if (n < nota) {
        nota = n;
        mejor = medio;
      }
    }
    i = j;
  }
  if (mejor >= 0) return mejor;
  // Sin huecos: la fila con menos tinta.
  var fila = centro.round();
  for (var k = a; k < b; k++) {
    if (filas[k] < filas[fila]) fila = k;
  }
  return fila.toDouble();
}
