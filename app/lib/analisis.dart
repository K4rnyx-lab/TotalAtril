// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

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
  const Analisis(this.musica, this.tinta, this.corte, {this.huecos = const [], this.pentagramas = 0, this.numero, this.sinNumero, this.manchas});

  /// Los lados los marcan los pentagramas que más sobresalen o, si es letra, los renglones.
  final Rect musica;

  /// Todo lo impreso.
  final Rect tinta;

  /// Altura por la que partir la hoja en dos sin cortar un pentagrama.
  final double corte;

  /// Alturas en blanco de lado a lado, de arriba abajo: por ahí se puede cortar.
  final List<double> huecos;

  /// Cuántos se han reconocido.
  final int pentagramas;

  /// Dónde está impreso el número de la página, y el análisis como si no estuviera.
  final Rect? numero;
  final Analisis? sinNumero;

  /// Por cuadritos, de izquierda a derecha y de arriba abajo, si hay algo impreso: para poner el número donde no tape nada.
  final Uint8List? manchas;
  static const manchasAncho = 84, manchasAlto = 120;

  /// Si en [r] (en fracciones de la página) hay algo impreso. Fuera del papel no lo hay.
  bool hayTinta(Rect r) {
    final m = manchas;
    if (m == null) return false;
    final x0 = math.max(0, (r.left * manchasAncho).floor()), x1 = math.min(manchasAncho, (r.right * manchasAncho).ceil());
    final y0 = math.max(0, (r.top * manchasAlto).floor()), y1 = math.min(manchasAlto, (r.bottom * manchasAlto).ceil());
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        if (m[y * manchasAncho + x] != 0) return true;
      }
    }
    return false;
  }

  static const entera = Analisis(Rect.fromLTWH(0, 0, 1, 1), Rect.fromLTWH(0, 0, 1, 1), 0.5);
}

/// [textos]: lo que en el texto del PDF parece un número de página, en fracciones. null si no tiene texto.
Analisis analizar(Muestra m, {List<Rect>? textos}) {
  final w = m.ancho, h = m.alto;
  if (w < 20 || h < 20) return Analisis.entera;
  final negro = _tinta(m);

  final filas = List.filled(h, 0), columnas = List.filled(w, 0);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (negro[y * w + x] != 0) {
        filas[y]++;
        columnas[x]++;
      }
    }
  }

  // Bordes negros de escaneo: una franja casi entera oscura que empieza en el mismo canto (como mucho, un 10 %). Una
  // línea suelta más adentro puede ser del último pentagrama.
  int borde(List<int> l, int largo, bool alReves) {
    final tope = l.length ~/ 10, salto = math.max(3, l.length ~/ 150);
    var fin = 0;
    for (var i = 0; i < tope && i - fin <= salto; i++) {
      if (l[alReves ? l.length - 1 - i : i] > largo * 0.6) fin = i + 1;
    }
    return fin == 0 ? 0 : math.min(fin + 2, tope);
  }

  final x0 = borde(columnas, h, false), x1 = w - borde(columnas, h, true);
  final y0 = borde(filas, w, false), y1 = h - borde(filas, w, true);

  // Se vuelve a contar sin esos bordes: una franja negra lateral ensucia todas las filas.
  final f = List.filled(h, 0), c = List.filled(w, 0);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (y < y0 || y >= y1 || x < x0 || x >= x1) {
        negro[y * w + x] = 0;
      } else if (negro[y * w + x] != 0) {
        f[y]++;
        c[x]++;
      }
    }
  }

  final manchas = Uint8List(Analisis.manchasAncho * Analisis.manchasAlto);
  for (var y = y0; y < y1; y++) {
    final fila = y * Analisis.manchasAlto ~/ h * Analisis.manchasAncho;
    for (var x = x0; x < x1; x++) {
      if (negro[y * w + x] != 0) manchas[fila + x * Analisis.manchasAncho ~/ w] = 1;
    }
  }

  final pentas = _pentagramas(negro, w, h);
  final todo = _resultado(negro, f, c, w, h, pentas, x0, x1, y0, y1);
  final numero = _numero(negro, f, w, h, pentas, textos);
  if (numero == null) {
    return Analisis(todo.musica, todo.tinta, todo.corte, huecos: todo.huecos, pentagramas: todo.pentagramas, manchas: manchas);
  }
  final (nx0, ny0, nx1, ny1) = numero;
  for (var y = ny0; y < ny1; y++) {
    for (var x = nx0; x < nx1; x++) {
      if (negro[y * w + x] == 0) continue;
      negro[y * w + x] = 0;
      f[y]--;
      c[x]--;
    }
  }
  return Analisis(todo.musica, todo.tinta, todo.corte,
      huecos: todo.huecos,
      pentagramas: todo.pentagramas,
      manchas: manchas,
      numero: Rect.fromLTRB(nx0 / w, ny0 / h, nx1 / w, ny1 / h),
      sinNumero: _resultado(negro, f, c, w, h, pentas, x0, x1, y0, y1));
}

/// El número de la página: unas pocas cifras solas, arriba del todo o abajo del todo y lejos de la música. En píxeles.
(int, int, int, int)? _numero(Uint8List negro, List<int> filas, int w, int h, List<_Penta> pentas, List<Rect>? textos) {
  // Un número de compás o una digitación van pegados al pentagrama.
  bool lejos(int a, int b) => pentas.every((p) {
        final t = math.min(p.y0, p.y1), u = math.max(p.y0, p.y1) + p.paso * 4;
        return b < t - p.paso * 5 || a > u + p.paso * 5;
      });
  double alBorde((int, int, int, int) r) => math.min(r.$2, h - r.$4).toDouble();
  final l = <(int, int, int, int)>[];
  if (textos != null) {
    for (final r in textos) {
      final x = (
        math.max(0, (r.left * w).floor() - 3), math.max(0, (r.top * h).floor() - 3), //
        math.min(w, (r.right * w).ceil() + 3), math.min(h, (r.bottom * h).ceil() + 3),
      );
      if (lejos(x.$2, x.$4)) l.add(x);
    }
  } else {
    // Sin texto que leer, por la forma: una, dos o tres cifras en el centro o en una esquina.
    final banda = (h * 0.09).round();
    for (final (desde, hasta) in [(0, banda), (h - banda, h)]) {
      for (var y = desde; y < hasta; y++) {
        if (filas[y] == 0) continue;
        final a = y;
        while (y < h && filas[y] > 0) {
          y++;
        }
        final alto = y - a;
        if (a == 0 && desde > 0 || alto < h * 0.005 || alto > h * 0.022 || a > 0 && filas[a - 1] > 0) continue;
        final trozos = <(int, int)>[];
        for (var x = 0; x < w; x++) {
          var hay = false;
          for (var j = a; j < y && !hay; j++) {
            hay = negro[j * w + x] != 0;
          }
          if (!hay) continue;
          if (trozos.isNotEmpty && x - trozos.last.$2 < w * 0.02) {
            trozos.last = (trozos.last.$1, x + 1);
          } else {
            trozos.add((x, x + 1));
          }
        }
        for (final (i, (p, q)) in trozos.indexed) {
          final medio = (p + q) / 2 / w, ancho = q - p;
          if (ancho > alto * 1.9 || ancho < alto * 0.15) continue;
          if ((medio - 0.5).abs() > 0.04 && medio > 0.16 && medio < 0.84) continue;
          if (i > 0 && p - trozos[i - 1].$2 < w * 0.12 || i + 1 < trozos.length && trozos[i + 1].$1 - q < w * 0.12) continue;
          if (lejos(a, y)) l.add((math.max(0, p - 1), math.max(0, a - 1), math.min(w, q + 1), math.min(h, y + 1)));
        }
      }
    }
  }
  return l.isEmpty ? null : l.reduce((a, b) => alBorde(b) < alBorde(a) ? b : a);
}

Analisis _resultado(
    Uint8List negro, List<int> f, List<int> c, int w, int h, List<_Penta> pentas, int x0, int x1, int y0, int y1) {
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

  Rect con(num l, num t, num r, num b, double aire) => Rect.fromLTRB(math.max(0, l - aire) / w,
      math.max(0, t - aire) / h, math.min(w.toDouble(), r + aire) / w, math.min(h.toDouble(), b + aire) / h);
  final tinta = con(izq, arr, der, aba, w * 0.008);

  final (a, b, s, i) = _lados(negro, w, h, pentas, arr, aba);
  final musica = b - a < w * 0.15 || i <= s ? tinta : con(a, s, b, i, w * 0.004);

  final huecos = <double>[];
  for (var y = arr; y < aba; y++) {
    if (f[y] > 1) continue;
    var j = y;
    while (j < aba && f[j] <= 1) {
      j++;
    }
    if (j - y >= math.max(2, h * 0.003)) huecos.add((y + j) / 2 / h);
    y = j;
  }
  return Analisis(musica, tinta, _corte(f, arr, aba) / h, huecos: huecos, pentagramas: pentas.length);
}

/// 1 donde hay tinta. El tono del papel se mira por zonas: una foto tiene sombras.
Uint8List _tinta(Muestra m) {
  final w = m.ancho, h = m.alto;
  int percentil(List<int> hist, int total, double p) {
    var quedan = total * (1 - p);
    for (var v = 255; v > 0; v--) {
      quedan -= hist[v];
      if (quedan <= 0) return v;
    }
    return 0;
  }

  final todo = List.filled(256, 0);
  for (final v in m.gris) {
    todo[v]++;
  }
  // El tono claro más corriente (los escaneos no son blancos del todo).
  var papel = 255;
  for (var v = 255; v >= 100; v--) {
    if (todo[v] > todo[papel]) papel = v;
  }
  final lado = math.max(16, w ~/ 14);
  final out = Uint8List(w * h);
  for (var ty = 0; ty < h; ty += lado) {
    for (var tx = 0; tx < w; tx += lado) {
      final fx = math.min(w, tx + lado), fy = math.min(h, ty + lado);
      final hist = List.filled(256, 0);
      for (var y = ty; y < fy; y++) {
        for (var x = tx; x < fx; x++) {
          hist[m.gris[y * w + x]]++;
        }
      }
      // Una zona muy oscura es un borde o un dibujo, no papel en sombra.
      final local = percentil(hist, (fx - tx) * (fy - ty), 0.8);
      final umbral = (local < papel * 0.45 ? papel : math.min(local, papel)) * 0.78;
      for (var y = ty; y < fy; y++) {
        for (var x = tx; x < fx; x++) {
          if (m.gris[y * w + x] < umbral) out[y * w + x] = 1;
        }
      }
    }
  }
  return out;
}

/// Un pentagrama: de [x0] a [x1], la línea de arriba en cada extremo ([y0], [y1]) y lo que separa dos líneas.
class _Penta {
  _Penta(this.x0, this.y0, this.paso)
      : x1 = x0,
        y1 = y0;
  double x0, y0, x1, y1, paso;
  int trozos = 1;

  double get pendiente => x1 > x0 ? (y1 - y0) / (x1 - x0) : 0;
  double en(num x) => y0 + (x - x0) * pendiente;
}

/// Busca cinco líneas horizontales a la misma distancia en tiras verticales estrechas y une las que se siguen. Por
/// tiras, un escaneo algo torcido también vale.
List<_Penta> _pentagramas(Uint8List negro, int w, int h) {
  final tira = math.max(8, w ~/ 40);
  final l = <_Penta>[];
  for (var x = 0; x + tira <= w; x += tira) {
    // Alturas de las líneas que cruzan la tira.
    final lineas = <double>[];
    var desde = -1;
    for (var y = 0; y <= h; y++) {
      var n = 0;
      if (y < h - 1) {
        for (var k = x; k < x + tira; k++) {
          n += negro[y * w + k] | negro[(y + 1) * w + k];
        }
      }
      if (n >= tira * 0.8) {
        if (desde < 0) desde = y;
      } else if (desde >= 0) {
        // Lo grueso es una barra de corcheas, no una línea.
        if (y - desde <= math.max(4, w * 0.006)) lineas.add((desde + y) / 2);
        desde = -1;
      }
    }
    for (var i = 0; i + 4 < lineas.length; i++) {
      final paso = (lineas[i + 4] - lineas[i]) / 4;
      if (paso < 3 || paso > w * 0.03) continue;
      final margen = math.max(1.0, paso * 0.16);
      if ([for (var k = 1; k < 4; k++) (lineas[i + k] - lineas[i] - paso * k).abs()].any((d) => d > margen)) continue;
      final cx = x + tira / 2, y = lineas[i];
      _Penta? de;
      for (final p in l) {
        final dx = cx - p.x1;
        if (dx <= 0 || dx > w * 0.25 || (p.paso - paso).abs() > math.max(0.8, paso * 0.15)) continue;
        if ((y - p.y1).abs() < paso * 0.5 + dx * 0.02) de = p;
      }
      if (de == null) {
        l.add(_Penta(cx, y, paso));
      } else {
        de
          ..x1 = cx
          ..y1 = y
          ..trozos += 1;
      }
      i += 4;
    }
  }
  return l.where((p) => p.trozos >= 5).toList();
}

/// De dónde a dónde llega la música: izquierda, derecha, arriba y abajo, en píxeles.
(int, int, int, int) _lados(Uint8List negro, int w, int h, List<_Penta> pentas, int arr, int aba) {
  var izq = w, der = 0;
  final deMusica = Uint8List(h);
  for (final p in pentas) {
    // Las cinco líneas, columna a columna, hasta que se acaban.
    int seguir(double desde, int d) {
      var x = desde.round(), ultimo = x, faltan = 0;
      for (; x >= 0 && x < w && faltan <= 4; x += d) {
        var n = 0;
        for (var k = 0; k < 5; k++) {
          final y = (p.en(x) + p.paso * k).round();
          for (var j = math.max(0, y - 2); j <= math.min(h - 1, y + 1); j++) {
            if (negro[j * w + x] != 0) {
              n++;
              break;
            }
          }
        }
        if (n >= 4) {
          ultimo = x;
          faltan = 0;
        } else {
          faltan++;
        }
      }
      // Lo que va pegado: llaves, corchetes, el nombre del instrumento…
      final tope = w * 0.15;
      var hueco = 0;
      final fin = ultimo;
      for (x = ultimo + d; x >= 0 && x < w && hueco <= p.paso * 1.6 && (x - fin).abs() < tope; x += d) {
        var n = 0;
        final a = math.max(0, p.en(x).round()), b = math.min(h, (p.en(x) + p.paso * 4).round() + 1);
        for (var y = a; y < b; y++) {
          n += negro[y * w + x];
        }
        if (n >= 2) {
          ultimo = x;
          hueco = 0;
        } else {
          hueco++;
        }
      }
      return ultimo;
    }

    izq = math.min(izq, seguir(p.x0, -1));
    der = math.max(der, seguir(p.x1, 1) + 1);
    final a = math.max(0, (math.min(p.y0, p.y1) - p.paso * 2).round());
    final b = math.min(h, (math.max(p.y0, p.y1) + p.paso * 6).round());
    deMusica.fillRange(a, math.max(a, b), 1);
  }

  // Los renglones de letra, uno a uno: los largos también marcan los lados.
  var arriba = -1, abajo = -1;
  final renglones = <(int, int, int, int)>[];
  for (var y = arr; y < aba; y++) {
    if (deMusica[y] != 0) {
      if (arriba < 0) arriba = y;
      abajo = y + 1;
      continue;
    }
    final col = Uint8List(w);
    var j = y, algo = false;
    for (; j < aba && deMusica[j] == 0; j++) {
      var n = 0;
      for (var x = 0; x < w; x++) {
        if (negro[j * w + x] != 0) {
          n++;
          col[x] = 1;
        }
      }
      if (n == 0) break;
      algo = true;
    }
    if (!algo) continue;
    if (_largo(col, w, j - y, conMusica: pentas.isNotEmpty) case (final a, final b)) renglones.add((a, b, y, j));
    y = j - 1;
  }
  for (final (a, b, _, _) in renglones) {
    if (pentas.isEmpty || b - a > w * 0.25) {
      izq = math.min(izq, a);
      der = math.max(der, b);
    }
  }
  // Arriba y abajo manda cualquier cosa escrita: notas, signos o letra. Si asoma un poco por un lado, no se corta.
  final asoma = w * 0.03, i0 = izq, d0 = der;
  for (final (a, b, y, j) in renglones) {
    if (b <= i0 || a >= d0) continue; // en el margen, fuera de lo que se ve
    if (i0 - a <= asoma) izq = math.min(izq, a);
    if (b - d0 <= asoma) der = math.max(der, b);
    if (arriba < 0 || y < arriba) arriba = y;
    abajo = math.max(abajo, j);
  }
  return (izq, der, math.max(arriba, 0), abajo);
}

/// Dónde empieza y acaba un renglón, sin las motas ni lo suelto del margen.
(int, int)? _largo(Uint8List col, int w, int alto, {required bool conMusica}) {
  final mota = math.max(2, w * 0.004), hueco = w * 0.04;
  final l = <(int, int)>[];
  for (var x = 0; x < w; x++) {
    if (col[x] == 0) continue;
    var j = x;
    while (j < w && col[j] != 0) {
      j++;
    }
    // Se juntan las letras de la misma palabra.
    if (l.isNotEmpty && x - l.last.$2 < w * 0.012) {
      l.last = (l.last.$1, j);
    } else {
      l.add((x, j));
    }
    x = j;
  }
  bool esMota((int, int) r) => r.$2 - r.$1 < mota && alto < mota * 2;
  bool sobra((int, int) r, int d) {
    final n = r.$2 - r.$1;
    return esMota(r) || n < mota / 2 && d > hueco || conMusica && n < w * 0.015 && d > hueco;
  }

  while (l.length > 1 && sobra(l.first, l[1].$1 - l.first.$2)) {
    l.removeAt(0);
  }
  while (l.length > 1 && sobra(l.last, l.last.$1 - l[l.length - 2].$2)) {
    l.removeLast();
  }
  // Sola en su altura, solo se descarta si es una mota: puede ser una nota aguda.
  if (l.isEmpty || l.length == 1 && esMota(l.first)) return null;
  return (l.first.$1, l.last.$2);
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
