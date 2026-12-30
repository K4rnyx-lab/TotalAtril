// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:math' as math;
import 'dart:ui';

/// Las figuras que se pueden dibujar. Los nombres se guardan en los archivos: no se cambian.
enum Forma {
  linea('Línea'),
  flecha('Flecha'),
  flechaDoble('Flecha doble'),
  rectangulo('Rectángulo'),
  redondeado('Rectángulo redondeado'),
  elipse('Elipse o círculo'),
  triangulo('Triángulo'),
  trianguloRecto('Triángulo rectángulo'),
  rombo('Rombo'),
  pentagono('Pentágono'),
  hexagono('Hexágono'),
  estrella('Estrella'),
  cruz('Cruz'),
  aspa('Aspa'),
  corazon('Corazón'),
  bocadillo('Bocadillo'),
  flechaGruesa('Flecha gruesa'),
  llave('Llave'),
  corchete('Corchete'),
  ligadura('Ligadura'),
  crescendo('Regulador creciendo'),
  diminuendo('Regulador disminuyendo'),

  /// Un signo musical (ver sellos.dart). No sale entre las figuras.
  sello('Signo musical'),

  /// Botones que llevan a otro sitio de la partitura. Tampoco salen entre las figuras.
  saltoAtras('Salto atrás'),
  saltoAdelante('Salto adelante');

  const Forma(this.nombre);
  final String nombre;

  /// Va de un punto a otro, no dentro de un recuadro.
  bool get esLinea => this == linea || this == flecha || this == flechaDoble;

  static final dibujables = [for (final f in values) if (!f.esSalto && f != sello) f];

  bool get esSalto => this == saltoAtras || this == saltoAdelante;

  /// Se puede rellenar.
  bool get cerrada => switch (this) {
        linea || flecha || flechaDoble || aspa || llave || corchete || ligadura || crescendo || diminuendo => false,
        _ => true,
      };
}

/// Un recorrido de rectas (un punto) y curvas de Bézier (dos controles y el final). Sirve igual para la pantalla y el PDF.
class Camino {
  Camino(this.inicio, {this.cerrado = false});
  final Offset inicio;
  final bool cerrado;
  final List<List<Offset>> tramos = [];

  void recta(Offset p) => tramos.add([p]);
  void curva(Offset a, Offset b, Offset c) => tramos.add([a, b, c]);

  Camino pasar(Offset Function(Offset) f) {
    final c = Camino(f(inicio), cerrado: cerrado);
    for (final t in tramos) {
      c.tramos.add([for (final p in t) f(p)]);
    }
    return c;
  }

  /// Aproximado con rectas.
  List<Offset> get puntos {
    final l = [inicio];
    for (final t in tramos) {
      if (t.length == 1) {
        l.add(t.first);
        continue;
      }
      final a = l.last;
      for (var i = 1; i <= 12; i++) {
        final s = i / 12, r = 1 - s;
        l.add(a * (r * r * r) + t[0] * (3 * r * r * s) + t[1] * (3 * r * s * s) + t[2] * (s * s * s));
      }
    }
    if (cerrado) l.add(inicio);
    return l;
  }

  void enPath(Path p) {
    p.moveTo(inicio.dx, inicio.dy);
    for (final t in tramos) {
      t.length == 1
          ? p.lineTo(t[0].dx, t[0].dy)
          : p.cubicTo(t[0].dx, t[0].dy, t[1].dx, t[1].dy, t[2].dx, t[2].dy);
    }
    if (cerrado) p.close();
  }
}

/// La figura de [a] a [b]: las esquinas del recuadro, o los extremos. Al arrastrar al revés sale volteada.
List<Camino> contorno(Forma f, Offset a, Offset b, double grosor) {
  final d = b - a;
  Offset p(double u, double v) => Offset(a.dx + d.dx * u, a.dy + d.dy * v);
  Camino poligono(List<(double, double)> l, {bool cerrado = true}) {
    final c = Camino(p(l.first.$1, l.first.$2), cerrado: cerrado);
    for (final (u, v) in l.skip(1)) {
      c.recta(p(u, v));
    }
    return c;
  }

  /// Polígono regular o estrella, estirado hasta tocar los bordes.
  Camino regular(int n, [double dentro = 1]) {
    final m = dentro == 1 ? n : n * 2;
    final q = [
      for (var i = 0; i < m; i++)
        Offset.fromDirection(-math.pi / 2 + 2 * math.pi * i / m, i.isOdd ? dentro : 1),
    ];
    final x = q.map((o) => o.dx), y = q.map((o) => o.dy);
    final x0 = x.reduce(math.min), x1 = x.reduce(math.max), y0 = y.reduce(math.min), y1 = y.reduce(math.max);
    return poligono([for (final o in q) ((o.dx - x0) / (x1 - x0), (o.dy - y0) / (y1 - y0))]);
  }

  Camino punta(Offset en, Offset desde) {
    final v = en - desde, l = v.distance;
    final n = l == 0 ? const Offset(1, 0) : v / l;
    final t = math.min(grosor * 4.5, math.max(l * 0.6, grosor));
    final q = Offset(-n.dy, n.dx);
    return Camino(en - n * t + q * (t * 0.5))
      ..recta(en)
      ..recta(en - n * t - q * (t * 0.5));
  }

  const k = 0.5523;
  switch (f) {
    case Forma.sello:
      throw StateError('Los signos tienen sus propios contornos.');
    case Forma.saltoAtras:
    case Forma.saltoAdelante:
      double x(double u) => f == Forma.saltoAtras ? u : 1 - u;
      return [
        ...contorno(Forma.elipse, a, b, grosor),
        // Una flecha que da la vuelta.
        Camino(p(x(0.72), 0.7))
          ..curva(p(x(0.86), 0.42), p(x(0.62), 0.3), p(x(0.3), 0.4)),
        poligono([(x(0.46), 0.24), (x(0.27), 0.41), (x(0.48), 0.56)], cerrado: false),
      ];
    case Forma.linea:
      return [Camino(a)..recta(b)];
    case Forma.flecha:
      return [Camino(a)..recta(b), punta(b, a)];
    case Forma.flechaDoble:
      return [Camino(a)..recta(b), punta(b, a), punta(a, b)];
    case Forma.rectangulo:
      return [poligono(const [(0, 0), (1, 0), (1, 1), (0, 1)])];
    case Forma.redondeado:
      final r = math.min(d.dx.abs(), d.dy.abs()) * 0.2;
      final u = d.dx == 0 ? 0.0 : r / d.dx.abs(), v = d.dy == 0 ? 0.0 : r / d.dy.abs();
      final ku = u * (1 - k), kv = v * (1 - k);
      return [
        Camino(p(u, 0), cerrado: true)
          ..recta(p(1 - u, 0))
          ..curva(p(1 - ku, 0), p(1, kv), p(1, v))
          ..recta(p(1, 1 - v))
          ..curva(p(1, 1 - kv), p(1 - ku, 1), p(1 - u, 1))
          ..recta(p(u, 1))
          ..curva(p(ku, 1), p(0, 1 - kv), p(0, 1 - v))
          ..recta(p(0, v))
          ..curva(p(0, kv), p(ku, 0), p(u, 0)),
      ];
    case Forma.elipse:
      const m = k / 2;
      return [
        Camino(p(0.5, 0), cerrado: true)
          ..curva(p(0.5 + m, 0), p(1, 0.5 - m), p(1, 0.5))
          ..curva(p(1, 0.5 + m), p(0.5 + m, 1), p(0.5, 1))
          ..curva(p(0.5 - m, 1), p(0, 0.5 + m), p(0, 0.5))
          ..curva(p(0, 0.5 - m), p(0.5 - m, 0), p(0.5, 0)),
      ];
    case Forma.triangulo:
      return [poligono(const [(0.5, 0), (1, 1), (0, 1)])];
    case Forma.trianguloRecto:
      return [poligono(const [(0, 0), (1, 1), (0, 1)])];
    case Forma.rombo:
      return [poligono(const [(0.5, 0), (1, 0.5), (0.5, 1), (0, 0.5)])];
    case Forma.pentagono:
      return [regular(5)];
    case Forma.hexagono:
      return [poligono(const [(0.25, 0), (0.75, 0), (1, 0.5), (0.75, 1), (0.25, 1), (0, 0.5)])];
    case Forma.estrella:
      return [regular(5, 0.382)];
    case Forma.cruz:
      const x = 1 / 3, y = 2 / 3;
      return [
        poligono(const [
          (x, 0), (y, 0), (y, x), (1, x), (1, y), (y, y), (y, 1), (x, 1), (x, y), (0, y), (0, x), (x, x), //
        ]),
      ];
    case Forma.aspa:
      return [poligono(const [(0, 0), (1, 1)], cerrado: false), poligono(const [(1, 0), (0, 1)], cerrado: false)];
    case Forma.corazon:
      return [
        Camino(p(0.5, 0.25), cerrado: true)
          ..curva(p(0.5, 0.08), p(0.38, 0), p(0.25, 0))
          ..curva(p(0.1, 0), p(0, 0.12), p(0, 0.3))
          ..curva(p(0, 0.58), p(0.3, 0.78), p(0.5, 1))
          ..curva(p(0.7, 0.78), p(1, 0.58), p(1, 0.3))
          ..curva(p(1, 0.12), p(0.9, 0), p(0.75, 0))
          ..curva(p(0.62, 0), p(0.5, 0.08), p(0.5, 0.25)),
      ];
    case Forma.bocadillo:
      return [poligono(const [(0, 0), (1, 0), (1, 0.75), (0.45, 0.75), (0.2, 1), (0.22, 0.75), (0, 0.75)])];
    case Forma.flechaGruesa:
      return [poligono(const [(0, 0.28), (0.6, 0.28), (0.6, 0), (1, 0.5), (0.6, 1), (0.6, 0.72), (0, 0.72)])];
    case Forma.llave:
      return [
        Camino(p(1, 0))
          ..curva(p(0.3, 0.02), p(0.55, 0.12), p(0.52, 0.3))
          ..curva(p(0.5, 0.42), p(0.45, 0.48), p(0, 0.5))
          ..curva(p(0.45, 0.52), p(0.5, 0.58), p(0.52, 0.7))
          ..curva(p(0.55, 0.88), p(0.3, 0.98), p(1, 1)),
      ];
    case Forma.corchete:
      return [poligono(const [(1, 0), (0, 0), (0, 1), (1, 1)], cerrado: false)];
    case Forma.ligadura:
      return [Camino(p(0, 1))..curva(p(0.2, -1 / 3), p(0.8, -1 / 3), p(1, 1))];
    case Forma.crescendo:
      return [poligono(const [(1, 0), (0, 0.5), (1, 1)], cerrado: false)];
    case Forma.diminuendo:
      return [poligono(const [(0, 0), (1, 0.5), (0, 1)], cerrado: false)];
  }
}

/// Donde se cruza la recta exacta: casi horizontal o casi vertical queda recta del todo.
Offset enderezar(Offset a, Offset b, [double grados = 10]) {
  final d = b - a, l = math.tan(grados * math.pi / 180);
  if (d.dy.abs() <= d.dx.abs() * l) return Offset(b.dx, a.dy);
  if (d.dx.abs() <= d.dy.abs() * l) return Offset(a.dx, b.dy);
  return b;
}
