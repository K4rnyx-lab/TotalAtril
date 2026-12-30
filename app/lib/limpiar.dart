// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

/// Lo que hacen las aplicaciones de escanear con una foto: encontrar la hoja, enderezarla y dejar el papel blanco. Todo aquí, sin
/// mandar nada fuera. Trabaja con los puntos ya leídos (RGBA) para poder ir en otro hilo.

enum Aspecto {
  gris('Limpia, en grises', 'Papel blanco y notas negras'),
  color('Limpia, en color', 'Conserva lo escrito en colores'),
  tinta('Blanco y negro', 'Para hojas muy gastadas'),
  foto('Tal cual', 'Solo se endereza');

  const Aspecto(this.nombre, this.ayuda);
  final String nombre, ayuda;
}

/// Qué parte de lo oscuro pasa a negro y qué parte de lo claro a blanco.
enum Limpieza {
  suave('Suave', 'Conserva el lápiz más flojo', 0, 0.96),
  normal('Normal', 'La mejor para casi todo', 0.14, 0.87),
  fuerte('Fuerte', 'Quita manchas y lo que se trasluce', 0.28, 0.76);

  const Limpieza(this.nombre, this.ayuda, this.negro, this.blanco);
  final String nombre, ayuda;
  final double negro, blanco;
}

/// Cómo sale lo guardado.
enum Formato {
  pdf('PDF', 'Todas las hojas en un archivo', 'pdf'),
  jpg('JPG', 'Una imagen por hoja', 'jpg'),
  png('PNG', 'Una imagen por hoja, sin perder nada', 'png');

  const Formato(this.nombre, this.ayuda, this.extension);
  final String nombre, ayuda, extension;
}

/// Lo elegido la última vez con la cámara, y en qué se guarda.
class ComoFoto {
  const ComoFoto({this.camara, this.aspecto = Aspecto.gris, this.limpieza = Limpieza.normal, this.formato = Formato.pdf});

  /// null si aún no se ha elegido entre la cámara y la impresora.
  final bool? camara;
  final Aspecto aspecto;
  final Limpieza limpieza;
  final Formato formato;

  ComoFoto con({bool? camara, Aspecto? aspecto, Limpieza? limpieza, Formato? formato}) => ComoFoto(
      camara: camara ?? this.camara, aspecto: aspecto ?? this.aspecto, limpieza: limpieza ?? this.limpieza, formato: formato ?? this.formato);

  static ComoFoto leer(Object? j) => j is! Map
      ? const ComoFoto()
      : ComoFoto(
          camara: j['camara'] is bool ? j['camara'] as bool : null,
          aspecto: Aspecto.values.asNameMap()[j['aspecto']] ?? Aspecto.gris,
          limpieza: Limpieza.values.asNameMap()[j['limpieza']] ?? Limpieza.normal,
          formato: Formato.values.asNameMap()[j['formato']] ?? Formato.pdf,
        );
  Map<String, Object?> get json => {'camara': camara, 'aspecto': aspecto.name, 'limpieza': limpieza.name, 'formato': formato.name};
}

/// Una imagen de 1 (grises) o 3 canales.
class Puntos {
  Puntos(this.ancho, this.alto, this.canales, this.datos);
  final int ancho, alto, canales;
  final Uint8List datos;
}

const todaLaFoto = [Offset(0, 0), Offset(1, 0), Offset(1, 1), Offset(0, 1)];

// ---- Encontrar la hoja ------------------------------------------------------

class _Recta {
  _Recta(this.a, this.b, this.c, {this.margen = false});

  /// ax + by = c, con (a, b) de largo 1 y mirando hacia dentro de la hoja.
  final double a, b, c;

  /// El borde de la foto: por si la hoja se sale.
  final bool margen;

  Offset? cruce(_Recta o) {
    final d = a * o.b - b * o.a;
    return d.abs() < 0.2 ? null : Offset((c * o.b - b * o.c) / d, (a * o.c - c * o.a) / d);
  }
}

/// Las esquinas de la hoja (arriba izquierda, arriba derecha, abajo derecha y abajo izquierda), de 0 a 1. null si no se ve clara.
/// Basta con una foto pequeña, de unos 640 puntos de largo.
List<Offset>? buscarHoja(Uint8List rgba, int w, int h) {
  final largo = math.max(w, h);
  // Borrando mucho se quitan las notas gordas; borrando poco se conserva una funda o una mesa que asoma apenas.
  final a = _buscarHoja(rgba, w, h, math.max(4, largo ~/ 70)), b = _buscarHoja(rgba, w, h, math.max(3, largo ~/ 128));
  return a == null || b != null && b.$2 > a.$2 * 1.05 ? b?.$1 : a.$1;
}

/// [r]: lo que se borra de lo escrito.
(List<Offset>, double)? _buscarHoja(Uint8List rgba, int w, int h, int r) {
  // El canal más flojo: el papel blanco los tiene todos altos y una mesa de madera, no.
  var g = Uint8List(w * h);
  for (var i = 0, k = 0; i < g.length; i++, k += 4) {
    g[i] = math.min(rgba[k], math.min(rgba[k + 1], rgba[k + 2]));
  }
  // Se borra lo escrito: si no, los pentagramas parecerían bordes.
  g = _extremo(_extremo(g, w, h, r, true), w, h, r, false);
  g = _media(g, w, h, 2);

  final gx = Int16List(w * h), gy = Int16List(w * h), cuantos = Int32List(1100);
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1, i = y * w + 1; x < w - 1; x++, i++) {
      gx[i] = (g[i + 1 - w] + 2 * g[i + 1] + g[i + 1 + w] - g[i - 1 - w] - 2 * g[i - 1] - g[i - 1 + w]) ~/ 4;
      gy[i] = (g[i - 1 + w] + 2 * g[i + w] + g[i + 1 + w] - g[i - 1 - w] - 2 * g[i - w] - g[i + 1 - w]) ~/ 4;
      cuantos[gx[i].abs() + gy[i].abs()]++;
    }
  }
  var fuerte = 1099;
  for (var q = 0; fuerte > 0 && q < w * h * 0.03; fuerte--) {
    q += cuantos[fuerte];
  }
  final corte = math.max(8.0, fuerte * 0.3);

  // Hacia dónde está el papel desde cada lado: arriba, derecha, abajo, izquierda.
  const lados = [Offset(0, 1), Offset(-1, 0), Offset(0, -1), Offset(1, 0)];
  const pasos = 61; // de -30° a 30°, de grado en grado
  final diag = math.sqrt(w * w + h * h).ceil(), rectas = <List<_Recta>>[];
  for (final l in lados) {
    final cos = Float64List(pasos), sen = Float64List(pasos);
    for (var t = 0; t < pasos; t++) {
      final an = math.atan2(l.dy, l.dx) + (t - 30) * math.pi / 180;
      cos[t] = math.cos(an);
      sen[t] = math.sin(an);
    }
    final votos = Int32List(pasos * (2 * diag + 1));
    for (var y = 1; y < h - 1; y++) {
      for (var x = 1, i = y * w + 1; x < w - 1; x++, i++) {
        final dentro = gx[i] * l.dx + gy[i] * l.dy;
        if (dentro < corte) continue;
        final lado = gy[i] * l.dx - gx[i] * l.dy;
        if (lado.abs() > dentro * 0.8) continue;
        // Solo los ángulos parecidos al de este punto.
        final t0 = 30 + (math.atan2(lado, dentro) * 180 / math.pi).round();
        for (var t = math.max(0, t0 - 6); t <= math.min(pasos - 1, t0 + 6); t++) {
          votos[t * (2 * diag + 1) + (x * cos[t] + y * sen[t]).round() + diag]++;
        }
      }
    }
    final mejores = <_Recta>[];
    final minimo = math.min(w, h) * 0.12;
    while (mejores.length < 9) {
      var m = 0, d = 0;
      for (var i = 0; i < votos.length; i++) {
        if (votos[i] > m) {
          m = votos[i];
          d = i;
        }
      }
      if (m < minimo) break;
      final t = d ~/ (2 * diag + 1), c = d % (2 * diag + 1);
      mejores.add(_Recta(cos[t], sen[t], (c - diag).toDouble()));
      for (var tt = math.max(0, t - 6); tt <= math.min(pasos - 1, t + 6); tt++) {
        for (var cc = math.max(0, c - 9); cc <= math.min(2 * diag, c + 9); cc++) {
          votos[tt * (2 * diag + 1) + cc] = 0;
        }
      }
    }
    mejores.add(_Recta(l.dx, l.dy, l == lados[1] ? -(w - 1.0) : l == lados[2] ? -(h - 1.0) : 0, margen: true));
    rectas.add(mejores);
  }

  // Cuánto de un lado tiene de verdad un cambio de claro a oscuro.
  double apoyo(_Recta q, Offset a, Offset b) {
    if (q.margen) return 0.5;
    var si = 0;
    const n = 48;
    for (var k = 1; k < n; k++) {
      final p = Offset.lerp(a, b, k / n)!;
      for (var d = -2; d <= 2; d++) {
        final x = (p.dx + q.a * d).round(), y = (p.dy + q.b * d).round();
        if (x < 1 || y < 1 || x >= w - 1 || y >= h - 1) continue;
        if (gx[y * w + x] * q.a + gy[y * w + x] * q.b >= corte) {
          si++;
          break;
        }
      }
    }
    return si / (n - 1);
  }

  /// Cuánto de lo que hay entre las cuatro esquinas parece el mismo papel: ni la mesa, ni la funda, ni la ropa de alrededor.
  double papel(List<Offset> q) {
    const n = 14;
    final v = <int>[], cerca = <int>[];
    for (var j = 0; j <= n; j++) {
      for (var i = 0; i <= n; i++) {
        final p = Offset.lerp(Offset.lerp(q[0], q[1], 0.02 + i * 0.96 / n), Offset.lerp(q[3], q[2], 0.02 + i * 0.96 / n), 0.02 + j * 0.96 / n)!;
        final x = p.dx.round().clamp(0, w - 1), y = p.dy.round().clamp(0, h - 1);
        v.add(g[y * w + x]);
        cerca.add(math.max(gx[y * w + x].abs(), gy[y * w + x].abs()));
      }
    }
    final medio = ([...v]..sort())[v.length ~/ 2];
    var si = 0;
    for (var k = 0; k < v.length; k++) {
      if (v[k] > medio * 0.55 && v[k] < medio * 1.7 && cerca[k] < corte) si++;
    }
    return si / v.length;
  }

  var nota = 0.0;
  List<Offset>? mejor;
  List<_Recta>? suyas;
  bool cabe(Offset p) => p.dx > -w * 0.04 && p.dy > -h * 0.04 && p.dx < w * 1.04 && p.dy < h * 1.04;
  for (final ar in rectas[0]) {
    for (final iz in rectas[3]) {
      final p0 = ar.cruce(iz);
      if (p0 == null || !cabe(p0)) continue;
      final cache = <_Recta, (Offset, double)>{};
      for (final de in rectas[1]) {
        final p1 = ar.cruce(de);
        if (p1 == null || !cabe(p1) || p1.dx - p0.dx < w * 0.25) continue;
        final arriba = apoyo(ar, p0, p1);
        if (arriba < 0.4) continue;
        for (final ab in rectas[2]) {
          if ([ar, iz, de, ab].where((q) => q.margen).length > 2) continue;
          final p2 = ab.cruce(de), p3 = ab.cruce(iz);
          if (p2 == null || p3 == null || !cabe(p2) || !cabe(p3)) continue;
          if (p2.dx - p3.dx < w * 0.25 || p2.dy - p1.dy < h * 0.25 || p3.dy - p0.dy < h * 0.25) continue;
          final (_, izq) = cache[ab] ??= (p3, apoyo(iz, p0, p3));
          if (izq < 0.4) continue;
          final der = apoyo(de, p1, p2), aba = apoyo(ab, p3, p2);
          if (der < 0.4 || aba < 0.4) continue;
          final q = [p0, p1, p2, p3], area = _area(q) / (w * h);
          if (area < 0.12) continue;
          var n = (arriba + izq + der + aba) / 4 * math.pow(area, 0.35);
          // Entre dos parecidas, la que tenga forma de hoja (A4 y similares).
          final r = proporcion(q, w, h), a4 = (r < 1 ? 1 / r : r) / math.sqrt2 - 1;
          n *= 1 + 0.2 * math.exp(-a4 * a4 * 60);
          if (n <= nota) continue;
          n *= math.pow(papel(q), 3);
          if (n > nota) {
            nota = n;
            mejor = q;
            suyas = [ar, de, ab, iz];
          }
        }
      }
    }
  }
  if (mejor == null) return null;
  final media = [for (var k = 0; k < 4; k++) apoyo(suyas![k], mejor[k], mejor[(k + 1) % 4])].reduce((a, b) => a + b) / 4;
  if (media < 0.6) return null;

  // Más fino: en cada lado se busca dónde cambia más y se pasa la recta por ahí.
  final finas = <_Recta>[
    for (var k = 0; k < 4; k++)
      suyas![k].margen ? suyas[k] : _afinar(suyas[k], mejor[k], mejor[(k + 1) % 4], gx, gy, w, h),
  ];
  final fin = [for (var k = 0; k < 4; k++) finas[k].cruce(finas[(k + 3) % 4]) ?? mejor[k]];
  // Un pelo hacia dentro, para que no asome la mesa.
  final centro = fin.reduce((a, b) => a + b) / 4;
  return ([
    for (final p in fin.map((p) => Offset.lerp(p, centro, 0.006)!)) Offset(((p.dx + 0.5) / w).clamp(0, 1), ((p.dy + 0.5) / h).clamp(0, 1)),
  ], nota);
}

double _area(List<Offset> q) {
  var s = 0.0;
  for (var k = 0; k < q.length; k++) {
    final a = q[k], b = q[(k + 1) % q.length];
    s += a.dx * b.dy - b.dx * a.dy;
  }
  return s.abs() / 2;
}

_Recta _afinar(_Recta q, Offset a, Offset b, Int16List gx, Int16List gy, int w, int h) {
  var l = <Offset>[];
  for (var k = 3; k < 77; k++) {
    final p = Offset.lerp(a, b, k / 80)!;
    var suma = 0.0, peso = 0.0;
    for (var d = -5; d <= 5; d++) {
      final x = (p.dx + q.a * d).round(), y = (p.dy + q.b * d).round();
      if (x < 1 || y < 1 || x >= w - 1 || y >= h - 1) continue;
      final f = math.max(0.0, gx[y * w + x] * q.a + gy[y * w + x] * q.b);
      suma += d * f * f;
      peso += f * f;
    }
    if (peso > 60) l.add(p + Offset(q.a, q.b) * (suma / peso));
  }
  var r = q;
  for (var vuelta = 0; vuelta < 3 && l.length >= 8; vuelta++) {
    final m = l.reduce((x, y) => x + y) / l.length.toDouble();
    var xx = 0.0, xy = 0.0, yy = 0.0;
    for (final p in l) {
      final d = p - m;
      xx += d.dx * d.dx;
      xy += d.dx * d.dy;
      yy += d.dy * d.dy;
    }
    final t = 0.5 * math.atan2(2 * xy, xx - yy);
    var na = -math.sin(t), nb = math.cos(t);
    if (na * q.a + nb * q.b < 0) (na, nb) = (-na, -nb);
    r = _Recta(na, nb, na * m.dx + nb * m.dy);
    double lejos(Offset p) => (na * p.dx + nb * p.dy - r.c).abs();
    final orden = l.map(lejos).toList()..sort();
    final tope = math.max(0.6, orden[orden.length * 7 ~/ 10] * 1.5);
    l = l.where((p) => lejos(p) <= tope).toList();
  }
  return r;
}

Uint8List _extremo(Uint8List g, int w, int h, int r, bool maximo) {
  Uint8List pasar(Uint8List e, int n, int m, int paso, int salto) {
    final s = Uint8List(e.length);
    for (var j = 0; j < m; j++) {
      for (var i = 0; i < n; i++) {
        var v = e[j * salto + i * paso];
        for (var k = math.max(0, i - r), z = math.min(n - 1, i + r); k <= z; k++) {
          final x = e[j * salto + k * paso];
          if (maximo ? x > v : x < v) v = x;
        }
        s[j * salto + i * paso] = v;
      }
    }
    return s;
  }

  return pasar(pasar(g, w, h, 1, w), h, w, w, 1);
}

Uint8List _media(Uint8List g, int w, int h, int r) {
  Uint8List pasar(Uint8List e, int n, int m, int paso, int salto) {
    final s = Uint8List(e.length);
    for (var j = 0; j < m; j++) {
      for (var i = 0; i < n; i++) {
        var v = 0, q = 0;
        for (var k = math.max(0, i - r); k <= math.min(n - 1, i + r); k++) {
          v += e[j * salto + k * paso];
          q++;
        }
        s[j * salto + i * paso] = v ~/ q;
      }
    }
    return s;
  }

  return pasar(pasar(g, w, h, 1, w), h, w, w, 1);
}

// ---- Enderezar --------------------------------------------------------------

/// Alto entre ancho de la hoja de verdad, aunque la foto esté hecha de lado. [q], en puntos de la foto.
double proporcion(List<Offset> q, int w, int h) {
  final [a, b, d, c] = q; // a b / c d
  double largo(Offset x, Offset y) => (x - y).distance;
  final simple = (largo(a, c) + largo(b, d)) / (largo(a, b) + largo(c, d));
  // Con la perspectiva se saca la distancia de la cámara, y con ella la proporción.
  final u0 = w / 2, v0 = h / 2;
  List<double> p(Offset o) => [o.dx - u0, o.dy - v0, 1];
  final m1 = p(a), m2 = p(b), m3 = p(c), m4 = p(d);
  List<double> x(List<double> s, List<double> t) =>
      [s[1] * t[2] - s[2] * t[1], s[2] * t[0] - s[0] * t[2], s[0] * t[1] - s[1] * t[0]];
  double por(List<double> s, List<double> t) => s[0] * t[0] + s[1] * t[1] + s[2] * t[2];
  final k2 = por(x(m1, m4), m3) / por(x(m2, m4), m3), k3 = por(x(m1, m4), m2) / por(x(m3, m4), m2);
  final n2 = [for (var i = 0; i < 3; i++) k2 * m2[i] - m1[i]], n3 = [for (var i = 0; i < 3; i++) k3 * m3[i] - m1[i]];
  if (n2[2].abs() < 0.02 || n3[2].abs() < 0.02) return simple;
  final f2 = -(n2[0] * n3[0] + n2[1] * n3[1]) / (n2[2] * n3[2]);
  final lado = math.max(w, h);
  if (!f2.isFinite || f2 < lado * lado * 0.25 || f2 > lado * lado * 9) return simple;
  double t(List<double> n) => (n[0] * n[0] + n[1] * n[1]) / f2 + n[2] * n[2];
  final r = math.sqrt(t(n3) / t(n2));
  return r.isFinite && (r / simple - 1).abs() < 0.35 ? r : simple;
}

/// Endereza la hoja que hay entre [esquinas] (de 0 a 1) y la limpia. Con [hoja] (alto entre ancho, el lado largo entre el corto), si
/// se le parece se deja con esa proporción exacta. No pierde detalle: sale con los puntos que tenía en la foto, hasta [tope] de largo.
Puntos enderezar(Uint8List rgba, int w, int h, List<Offset> esquinas, Aspecto aspecto, Limpieza limpieza, {double? hoja, int tope = 4700, bool gris = false}) {
  final q = [for (final e in esquinas) Offset(e.dx * w, e.dy * h)];
  final entera = esquinas.every((e) => (e.dx == 0 || e.dx == 1) && (e.dy == 0 || e.dy == 1));
  final recta = q[0].dx == q[3].dx && q[1].dx == q[2].dx && q[0].dy == q[1].dy && q[2].dy == q[3].dy;
  var r = recta ? (q[3].dy - q[0].dy) / (q[1].dx - q[0].dx) : proporcion(q, w, h);
  if (hoja != null && !entera && !recta) {
    final p = r >= 1 ? hoja : 1 / hoja;
    if ((r / p - 1).abs() < 0.12) r = p;
  }
  final an = math.max((q[0] - q[1]).distance, (q[3] - q[2]).distance), al = math.max((q[0] - q[3]).distance, (q[1] - q[2]).distance);
  var aw = math.max(an, al / r), ah = aw * r;
  final e = math.min(1.0, tope / math.max(aw, ah));
  final sw = math.max(16, (aw * e).round()), sh = math.max(16, (ah * e).round()), canales = gris || aspecto == Aspecto.gris || aspecto == Aspecto.tinta ? 1 : 3;
  (aw, ah) = (sw.toDouble(), sh.toDouble());

  // De la hoja derecha a la foto.
  final [Offset(dx: x0, dy: y0), Offset(dx: x1, dy: y1), Offset(dx: x2, dy: y2), Offset(dx: x3, dy: y3)] = q;
  final sx = x0 - x1 + x2 - x3, sy = y0 - y1 + y2 - y3, dx1 = x1 - x2, dx2 = x3 - x2, dy1 = y1 - y2, dy2 = y3 - y2, det = dx1 * dy2 - dx2 * dy1;
  final g = (sx * dy2 - dx2 * sy) / det, k = (dx1 * sy - sx * dy1) / det;
  final a = x1 - x0 + g * x1, b = x3 - x0 + k * x3, c = y1 - y0 + g * y1, d = y3 - y0 + k * y3;
  final out = Uint8List(sw * sh * canales);
  for (var y = 0, o = 0; y < sh; y++) {
    final v = (y + 0.5) / ah;
    for (var x = 0; x < sw; x++) {
      final u = (x + 0.5) / aw, z = 1 / (g * u + k * v + 1);
      var px = (a * u + b * v + x0) * z - 0.5, py = (c * u + d * v + y0) * z - 0.5;
      px = px < 0 ? 0 : px > w - 1.001 ? w - 1.001 : px;
      py = py < 0 ? 0 : py > h - 1.001 ? h - 1.001 : py;
      final ix = px.toInt(), iy = py.toInt(), fx = ((px - ix) * 256).toInt(), fy = ((py - iy) * 256).toInt(), i = (iy * w + ix) * 4, j = i + w * 4;
      final p0 = (256 - fx) * (256 - fy), p1 = fx * (256 - fy), p2 = (256 - fx) * fy, p3 = fx * fy;
      final rr = rgba[i] * p0 + rgba[i + 4] * p1 + rgba[j] * p2 + rgba[j + 4] * p3;
      final gg = rgba[i + 1] * p0 + rgba[i + 5] * p1 + rgba[j + 1] * p2 + rgba[j + 5] * p3;
      final bb = rgba[i + 2] * p0 + rgba[i + 6] * p1 + rgba[j + 2] * p2 + rgba[j + 6] * p3;
      if (canales == 1) {
        out[o++] = (rr * 77 + gg * 150 + bb * 29) >> 24;
      } else {
        out[o++] = rr >> 16;
        out[o++] = gg >> 16;
        out[o++] = bb >> 16;
      }
    }
  }
  final p = Puntos(sw, sh, canales, out);
  if (aspecto != Aspecto.foto) {
    _blanquear(p, aspecto, limpieza);
    _quitarMesa(p);
  }
  return p;
}

/// Mira de qué color es el papel en cada zona (con sus sombras) y lo deja blanco.
void _blanquear(Puntos p, Aspecto aspecto, Limpieza l) {
  final w = p.ancho, h = p.alto, n = p.canales, s = math.max(8, math.max(w, h) ~/ 70), cw = (w / s).ceil(), ch = (h / s).ceil();
  final fondos = [for (var i = 0; i < n; i++) Float64List(cw * ch)], cuantos = Int32List(256);
  for (var c = 0; c < n; c++) {
    final f = fondos[c];
    for (var y = 0; y < ch; y++) {
      for (var x = 0; x < cw; x++) {
        cuantos.fillRange(0, 256, 0);
        var t = 0;
        for (var yy = y * s; yy < math.min(h, y * s + s); yy += 2) {
          for (var i = (yy * w + x * s) * n + c, z = (yy * w + math.min(w, x * s + s)) * n; i < z; i += 2 * n) {
            cuantos[p.datos[i]]++;
            t++;
          }
        }
        var v = 255;
        for (var q = 0; v > 0; v--) {
          q += cuantos[v];
          if (q > t * 0.2) break;
        }
        f[y * cw + x] = v.toDouble();
      }
    }
  }
  for (final f in fondos) {
    final orden = f.toList()..sort(), medio = orden[orden.length ~/ 2];
    // Lo muy negro y grande (un título, una foto) no es papel: se toma el de alrededor.
    for (var i = 0; i < f.length; i++) {
      if (f[i] < medio * 0.45) f[i] = medio;
    }
    for (var vuelta = 0; vuelta < 2; vuelta++) {
      final e = Float64List.fromList(f);
      for (var y = 0; y < ch; y++) {
        for (var x = 0; x < cw; x++) {
          var suma = 0.0, m = 0.0;
          var q = 0;
          for (var yy = math.max(0, y - 1); yy <= math.min(ch - 1, y + 1); yy++) {
            for (var xx = math.max(0, x - 1); xx <= math.min(cw - 1, x + 1); xx++) {
              final v = e[yy * cw + xx];
              suma += v;
              if (v > m) m = v;
              q++;
            }
          }
          f[y * cw + x] = vuelta == 0 ? m : suma / q;
        }
      }
    }
  }
  final (negro, blanco) = aspecto == Aspecto.tinta ? (l.blanco * 0.62, l.blanco * 0.85) : (l.negro, l.blanco);
  final fila = List.generate(n, (_) => Float64List(w)), e = 255 / (blanco - negro);
  final cx = Int32List(w), fx = Float64List(w);
  for (var x = 0; x < w; x++) {
    final v = ((x + 0.5) / s - 0.5).clamp(0.0, cw - 1.0);
    cx[x] = math.min(v.toInt(), math.max(0, cw - 2));
    fx[x] = cw < 2 ? 0 : v - cx[x];
  }
  for (var y = 0, i = 0; y < h; y++) {
    final v = ((y + 0.5) / s - 0.5).clamp(0.0, ch - 1.0), iy = math.min(v.toInt(), math.max(0, ch - 2)), fy = ch < 2 ? 0.0 : v - iy;
    final j = iy * cw, j2 = ch < 2 ? j : j + cw;
    for (var c = 0; c < n; c++) {
      final f = fondos[c], r = fila[c];
      for (var x = 0; x < w; x++) {
        final k = cx[x], k2 = cw < 2 ? k : k + 1, t = fx[x];
        r[x] = 1 / math.max(1, (f[j + k] * (1 - t) + f[j + k2] * t) * (1 - fy) + (f[j2 + k] * (1 - t) + f[j2 + k2] * t) * fy);
      }
    }
    for (var x = 0; x < w; x++) {
      for (var c = 0; c < n; c++, i++) {
        final v = (p.datos[i] * fila[c][x] - negro) * e;
        p.datos[i] = v <= 0 ? 0 : v >= 255 ? 255 : v.toInt();
      }
    }
  }
}

/// Si asoma la mesa por un lado (la hoja se salía un poco de la foto, o no es del todo recta), esa cuña negra pasa a blanco. Solo lo
/// que está pegado al borde, seguido y estrecho: una línea de pentagrama que llegue hasta el borde no se toca.
void _quitarMesa(Puntos p) {
  final w = p.ancho, h = p.alto, n = p.canales, d = p.datos;
  for (final (inicio, dentro, paso, fondo, largo) in [
    (0, 1, w, w, h), (w - 1, -1, w, w, h), (0, w, 1, h, w), ((h - 1) * w, -w, 1, h, w), //
  ]) {
    int luz(int i) {
      var v = d[i * n];
      for (var c = 1; c < n; c++) {
        if (d[i * n + c] > v) v = d[i * n + c];
      }
      return v;
    }

    final tope = fondo * 6 ~/ 100, minimo = largo * 2 ~/ 100;
    var desde = -1;
    for (var k = 0; k <= largo; k++) {
      if (k < largo && luz(inicio + k * paso + 2 * dentro) < 120) {
        if (desde < 0) desde = k;
        continue;
      }
      if (desde >= 0 && k - desde >= minimo) {
        final mas = math.max(6, largo ~/ 50);
        for (var j = math.max(0, desde - mas); j < math.min(largo, k + mas); j++) {
          var x = 0, claros = 0;
          while (x < tope && claros < 4) {
            claros = luz(inicio + j * paso + x * dentro) > 215 ? claros + 1 : 0;
            x++;
          }
          if (claros < 4) continue;
          for (var y = 0; y < x; y++) {
            final i = (inicio + j * paso + y * dentro) * n;
            d.fillRange(i, i + n, 255);
          }
        }
      }
      desde = -1;
    }
  }
}

/// Cuartos de vuelta hacia la derecha.
Puntos girar(Puntos p, int cuartos) {
  cuartos %= 4;
  if (cuartos == 0) return p;
  final w = p.ancho, h = p.alto, n = p.canales, sw = cuartos.isOdd ? h : w, sh = cuartos.isOdd ? w : h, out = Uint8List(p.datos.length);
  for (var y = 0, i = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final (nx, ny) = switch (cuartos) { 1 => (h - 1 - y, x), 2 => (w - 1 - x, h - 1 - y), _ => (y, w - 1 - x) };
      for (var c = 0, o = (ny * sw + nx) * n; c < n; c++) {
        out[o++] = p.datos[i++];
      }
    }
  }
  return Puntos(sw, sh, n, out);
}
