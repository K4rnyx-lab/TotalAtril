// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Los fondos de las pantallas. Son dibujos hechos por la propia aplicación: se ven nítidos en cualquier tamaño y no ocupan.
enum Fondo {
  ninguno('Liso'),
  pentagramas('Pentagramas'),
  notas('Notas al vuelo'),
  colores('Colores suaves'),
  aurora('Aurora'),
  concierto('Concierto'),
  telon('Telón'),
  madera('Madera'),
  roseta('Laúd'),
  trastes('Trastes'),
  teclado('Teclado'),
  pergamino('Pergamino'),
  mudejar('Mudéjar'),
  ondas('Ondas de sonido'),
  noche('Noche estrellada');

  const Fondo(this.nombre);
  final String nombre;
}

/// El elegido, para todas las pantallas.
class FondoElegido extends InheritedWidget {
  const FondoElegido({super.key, required this.fondo, required super.child});
  final Fondo fondo;
  static Fondo de(BuildContext c) => c.dependOnInheritedWidgetOfExactType<FondoElegido>()?.fondo ?? Fondo.ninguno;

  @override
  bool updateShouldNotify(FondoElegido o) => o.fondo != fondo;
}

/// Pone el fondo elegido detrás de una pantalla. [velo]: cuánto se tapa, para que se lea lo que lleva escrito encima.
class SobreFondo extends StatelessWidget {
  const SobreFondo({super.key, required this.velo, required this.child});
  final double velo;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final f = FondoElegido.de(context), t = Theme.of(context);
    // Siempre con la misma forma: al cambiar de fondo no se pierde nada.
    return Stack(fit: StackFit.expand, children: [
      if (f == Fondo.ninguno)
        ColoredBox(color: t.scaffoldBackgroundColor)
      else ...[
        VistaFondo(f),
        ColoredBox(color: t.colorScheme.surface.withValues(alpha: velo)),
      ],
      Theme(
        data: f == Fondo.ninguno
            ? t
            : t.copyWith(
                scaffoldBackgroundColor: Colors.transparent,
                appBarTheme: t.appBarTheme.copyWith(backgroundColor: Colors.transparent, surfaceTintColor: Colors.transparent, scrolledUnderElevation: 0),
              ),
        child: child,
      ),
    ]);
  }
}

class VistaFondo extends StatelessWidget {
  const VistaFondo(this.fondo, {super.key, this.miniatura = false});
  final Fondo fondo;

  /// Dibujado como en una pantalla entera, y encogido.
  final bool miniatura;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final p = CustomPaint(painter: _Pintor(fondo, c, MediaQuery.devicePixelRatioOf(context)), size: Size.infinite, isComplex: true);
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: miniatura ? FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: SizedBox(width: 360, height: 480, child: p)) : p,
      ),
    );
  }
}

class _Pintor extends CustomPainter {
  _Pintor(this.f, this.c, this.dpr);
  final Fondo f;
  final ColorScheme c;
  final double dpr;

  bool get _oscuro => c.brightness == Brightness.dark;

  @override
  bool shouldRepaint(_Pintor o) => o.f != f || o.c != c;

  @override
  void paint(Canvas k, Size z) {
    if (z.isEmpty) return;
    k.clipRect(Offset.zero & z);
    final r = math.Random(7);
    switch (f) {
      case Fondo.ninguno:
        k.drawColor(c.surface, BlendMode.src);
      case Fondo.pentagramas:
        _liso(k, z, [_tono(c.primary, 0.93, 0.13), _tono(c.primary, 0.82, 0.22)]);
        _pentagramas(k, z, r);
      case Fondo.notas:
        _liso(k, z, [_tono(c.primary, 0.80, 0.16), _tono(c.primary, 0.92, 0.24)], de: Alignment.topRight, a: Alignment.bottomLeft);
        _notas(k, z, r);
      case Fondo.colores:
        _liso(k, z, const [Color(0xfffff1dc), Color(0xffffdbe4), Color(0xffdbe6ff)]);
        _burbujas(k, z, r, const [Color(0xffffb74d), Color(0xfff06292), Color(0xff64b5f6), Color(0xff81c784), Color(0xffba68c8)]);
      case Fondo.aurora:
        _aurora(k, z);
      case Fondo.concierto:
        _concierto(k, z, r);
      case Fondo.telon:
        _telon(k, z);
      case Fondo.madera:
        _madera(k, z, r, const Color(0xffb9783f));
      case Fondo.roseta:
        _laud(k, z, r);
      case Fondo.trastes:
        _trastes(k, z, r);
      case Fondo.teclado:
        _teclado(k, z);
      case Fondo.pergamino:
        _pergamino(k, z, r);
      case Fondo.mudejar:
        _mudejar(k, z);
      case Fondo.ondas:
        _ondas(k, z);
      case Fondo.noche:
        _noche(k, z, r);
    }
    // De noche, los claros se apagan.
    if (_oscuro && f != Fondo.ninguno && !const [Fondo.concierto, Fondo.noche, Fondo.aurora, Fondo.pentagramas, Fondo.notas].contains(f)) {
      k.drawColor(const Color(0x8c000000), BlendMode.srcOver);
    }
  }

  /// Un color del tema más claro (de día) o más oscuro (de noche).
  Color _tono(Color x, double dia, double noche) {
    final h = HSLColor.fromColor(x);
    return h.withLightness(_oscuro ? noche : dia).withSaturation(math.min(h.saturation, 0.75)).toColor();
  }

  static void _liso(Canvas k, Size z, List<Color> l, {Alignment de = Alignment.topLeft, Alignment a = Alignment.bottomRight}) =>
      k.drawRect(Offset.zero & z, Paint()..shader = LinearGradient(begin: de, end: a, colors: l).createShader(Offset.zero & z));

  /// Una nota: cabeza, plica y, si es corchea, corchete.
  static void _nota(Canvas k, Offset p, double e, Paint q, {bool corchea = false, double giro = 0, bool par = false}) {
    k
      ..save()
      ..translate(p.dx, p.dy)
      ..rotate(giro);
    void cabeza(double x, double y) {
      k
        ..save()
        ..translate(x, y)
        ..rotate(-0.35)
        ..drawOval(Rect.fromCenter(center: Offset.zero, width: e * 1.35, height: e * 0.95), q)
        ..restore();
    }

    final plica = Paint()
      ..color = q.color
      ..strokeWidth = e * 0.16
      ..strokeCap = StrokeCap.round;
    cabeza(0, 0);
    k.drawLine(Offset(e * 0.58, -e * 0.15), Offset(e * 0.58, -e * 3.4), plica);
    if (par) {
      cabeza(e * 2.6, -e * 0.4);
      k
        ..drawLine(Offset(e * 3.18, -e * 0.55), Offset(e * 3.18, -e * 3.8), plica)
        ..drawPath(
            Path()
              ..addPolygon([Offset(e * 0.5, -e * 3.4), Offset(e * 3.26, -e * 3.8), Offset(e * 3.26, -e * 3.2), Offset(e * 0.5, -e * 2.8)], true),
            q);
    } else if (corchea) {
      k.drawPath(
          Path()
            ..moveTo(e * 0.5, -e * 3.4)
            ..cubicTo(e * 0.7, -e * 2.3, e * 2.1, -e * 2.1, e * 1.3, -e * 0.7)
            ..cubicTo(e * 1.7, -e * 1.9, e * 0.8, -e * 2.1, e * 0.5, -e * 2.3)
            ..close(),
          q);
    }
    k.restore();
  }

  void _pentagramas(Canvas k, Size z, math.Random r) {
    final tinta = _tono(c.primary, 0.42, 0.62), e = 9.0;
    for (var j = 0, y0 = 70.0; y0 < z.height + 80; j++, y0 += 128) {
      double onda(double x) => y0 + math.sin(x / 150 + j * 1.7) * 20 + math.sin(x / 61 + j) * 5;
      final linea = Paint()
        ..color = tinta.withValues(alpha: 0.42)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2;
      for (var i = -2; i <= 2; i++) {
        final p = Path()..moveTo(-10, onda(-10) + i * e);
        for (var x = 0.0; x <= z.width + 12; x += 12) {
          p.lineTo(x, onda(x) + i * e);
        }
        k.drawPath(p, linea);
      }
      final q = Paint()..color = tinta.withValues(alpha: 0.62);
      for (var x = 26.0 + r.nextDouble() * 40; x < z.width; x += 44 + r.nextDouble() * 52) {
        final paso = r.nextInt(7) - 2;
        _nota(k, Offset(x, onda(x) + paso * e / 2), e, q, corchea: r.nextBool(), par: r.nextInt(3) == 0, giro: math.cos(x / 150 + j * 1.7) * 0.12);
      }
    }
  }

  void _notas(Canvas k, Size z, math.Random r) {
    final n = (z.width * z.height / 9000).clamp(20, 220).round();
    for (var i = 0; i < n; i++) {
      final p = Offset(r.nextDouble() * z.width, r.nextDouble() * z.height), e = 5 + math.pow(r.nextDouble(), 3) * 26;
      final q = Paint()..color = _tono(HSLColor.fromColor(c.primary).withHue((HSLColor.fromColor(c.primary).hue + r.nextInt(70) - 35) % 360).toColor(), 0.5, 0.6)
            .withValues(alpha: 0.18 + r.nextDouble() * 0.4);
      _nota(k, p, e.toDouble(), q, corchea: r.nextBool(), par: r.nextInt(3) == 0, giro: (r.nextDouble() - 0.5) * 0.9);
    }
  }

  void _burbujas(Canvas k, Size z, math.Random r, List<Color> l) {
    for (var i = 0; i < 26; i++) {
      final p = Offset(r.nextDouble() * z.width, r.nextDouble() * z.height), a = z.longestSide * (0.05 + r.nextDouble() * 0.2);
      final x = l[i % l.length];
      k.drawCircle(p, a, Paint()..shader = ui.Gradient.radial(p, a, [x.withValues(alpha: 0.10), x.withValues(alpha: 0.42), x.withValues(alpha: 0.0)], const [0, 0.93, 1]));
    }
  }

  void _aurora(Canvas k, Size z) {
    _liso(k, z, const [Color(0xff0b1033), Color(0xff1b2a6b), Color(0xff0f4c75)], de: Alignment.topCenter, a: Alignment.bottomCenter);
    for (final (i, x) in const [Color(0xff34e5b0), Color(0xff4aa8ff), Color(0xffb36bff), Color(0xffff7ab8)].indexed) {
      final y = z.height * (0.12 + i * 0.2), p = Path()..moveTo(0, y);
      for (var a = 0.0; a <= z.width + 20; a += 20) {
        p.lineTo(a, y + math.sin(a / z.width * 5 + i * 1.3) * z.height * 0.08);
      }
      final h = z.height * 0.34;
      p
        ..lineTo(z.width + 20, y + h)
        ..lineTo(0, y + h)
        ..close();
      k.drawPath(p, Paint()..shader = ui.Gradient.linear(Offset(0, y - z.height * 0.08), Offset(0, y + h), [x.withValues(alpha: 0.55), x.withValues(alpha: 0)]));
    }
  }

  void _concierto(Canvas k, Size z, math.Random r) {
    _liso(k, z, const [Color(0xff120a24), Color(0xff2a1147), Color(0xff0c0716)], de: Alignment.topCenter, a: Alignment.bottomCenter);
    // Los focos, desde arriba.
    for (final (x, a, color) in const [
      (0.1, 0.55, Color(0xffffc857)), (0.35, 0.3, Color(0xffff5d8f)), (0.65, -0.3, Color(0xff5db7ff)), (0.9, -0.55, Color(0xffffe08a)), //
    ]) {
      final o = Offset(z.width * x, -20), largo = z.height * 1.05;
      Offset en(double g) => o + Offset(math.sin(g), math.cos(g)) * largo;
      k.drawPath(Path()..addPolygon([o, en(a - 0.17), en(a + 0.17)], true),
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = ui.Gradient.radial(o, largo, [color.withValues(alpha: 0.55), color.withValues(alpha: 0.05), color.withValues(alpha: 0)], const [0, 0.75, 1]));
      k.drawCircle(o + const Offset(0, 22), 9, Paint()..color = color);
    }
    // El público.
    final q = Paint()..color = const Color(0xff07040d);
    final n = (z.width / 34).ceil(), alto = z.height * 0.075;
    for (var i = -1; i <= n; i++) {
      final x = i * 34 + r.nextDouble() * 12, y = z.height - alto * (0.55 + r.nextDouble() * 0.45);
      k
        ..drawCircle(Offset(x, y), 13, q)
        ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - 21, y + 10, 42, z.height), const Radius.circular(18)), q);
      if (r.nextInt(5) == 0) k.drawLine(Offset(x + 14, y + 20), Offset(x + 22, y - 26), Paint()..color = q.color..strokeWidth = 7..strokeCap = StrokeCap.round);
    }
  }

  void _telon(Canvas k, Size z) {
    const w = 46.0;
    for (var x = 0.0; x < z.width; x += w) {
      final s = Rect.fromLTWH(x, 0, w + 0.5, z.height);
      k.drawRect(
          s,
          Paint()
            ..shader = const LinearGradient(
                    colors: [Color(0xff4d0710), Color(0xffa3182a), Color(0xffd2354a), Color(0xff97152a), Color(0xff4d0710)], stops: [0, 0.3, 0.48, 0.7, 1])
                .createShader(s));
    }
    // La guardamalleta, con su fleco dorado.
    const b = 92.0;
    final n = math.max(3, (z.width / 150).round()), l = z.width / n;
    for (var i = 0; i < n; i++) {
      final p = Path()
        ..moveTo(i * l, 0)
        ..lineTo(i * l, b * 0.5)
        ..quadraticBezierTo(i * l + l / 2, b * 1.35, (i + 1) * l, b * 0.5)
        ..lineTo((i + 1) * l, 0)
        ..close();
      k
        ..drawPath(p, Paint()..shader = ui.Gradient.linear(Offset.zero, const Offset(0, b), const [Color(0xff7a0f1e), Color(0xffb81f33)]))
        ..drawPath(
            Path()
              ..moveTo(i * l, b * 0.5)
              ..quadraticBezierTo(i * l + l / 2, b * 1.35, (i + 1) * l, b * 0.5),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 5
              ..color = const Color(0xffe3b64d));
    }
  }

  static void _madera(Canvas k, Size z, math.Random r, Color base) {
    const alto = 74.0;
    for (var y = 0.0; y < z.height; y += alto) {
      final h = HSLColor.fromColor(base), x = h.withLightness((h.lightness + (r.nextDouble() - 0.5) * 0.1).clamp(0, 1)).toColor();
      final tabla = Rect.fromLTWH(0, y, z.width, alto);
      k
        ..save()
        ..clipRect(tabla)
        ..drawRect(tabla, Paint()..shader = ui.Gradient.linear(tabla.topLeft, tabla.bottomLeft, [Color.lerp(x, Colors.white, 0.08)!, x, Color.lerp(x, Colors.black, 0.12)!], const [0, 0.5, 1]));
      final fase = r.nextDouble() * 9, nudo = Offset(r.nextDouble() * z.width, y + alto * (0.3 + r.nextDouble() * 0.4));
      for (var i = 0; i < 15; i++) {
        final v = y + i * alto / 14, p = Path()..moveTo(-5, v);
        for (var a = 0.0; a <= z.width + 14; a += 14) {
          // Las vetas rodean el nudo.
          final d = (a - nudo.dx) / 46, empuje = math.exp(-d * d) * 15 * (v < nudo.dy ? -1 : 1) * math.exp(-(v - nudo.dy).abs() / 20);
          p.lineTo(a, v + math.sin(a / 95 + fase + i * 0.35) * 3 + empuje);
        }
        k.drawPath(p, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.7 + r.nextDouble() * 1.5
          ..color = const Color(0xff4a2408).withValues(alpha: 0.10 + r.nextDouble() * 0.16));
      }
      k
        ..drawOval(Rect.fromCenter(center: nudo, width: 20, height: 9), Paint()..color = const Color(0x664a2408))
        ..restore()
        ..drawRect(Rect.fromLTWH(0, y + alto - 1.6, z.width, 1.6), Paint()..color = const Color(0x803b1c06));
    }
  }

  void _laud(Canvas k, Size z, math.Random r) {
    k
      ..save()
      ..translate(z.width, 0)
      ..rotate(math.pi / 2);
    _madera(k, Size(z.height, z.width), r, const Color(0xffd9a55e));
    k.restore();
    final o = Offset(z.width / 2, z.height * 0.56), a = z.shortestSide * 0.36;
    k.drawCircle(o, a * 1.24, Paint()..color = const Color(0xff5a2d10));
    void anillo(double x, double w, Color q) => k.drawCircle(o, x, Paint()..style = PaintingStyle.stroke..strokeWidth = w..color = q);
    anillo(a * 1.22, 3, const Color(0xfff3dfb4));
    anillo(a * 1.03, 3, const Color(0xfff3dfb4));
    for (var i = 0; i < 48; i++) {
      final g = i * math.pi / 24;
      k
        ..save()
        ..translate(o.dx + math.cos(g) * a * 1.125, o.dy + math.sin(g) * a * 1.125)
        ..rotate(g + math.pi / 4)
        ..drawRect(Rect.fromCenter(center: Offset.zero, width: a * 0.09, height: a * 0.09), Paint()..color = i.isEven ? const Color(0xfff0c36a) : const Color(0xffb6532c))
        ..restore();
    }
    k.drawCircle(o, a, Paint()..shader = ui.Gradient.radial(o - Offset(0, a * 0.2), a * 1.2, const [Color(0xff0d0603), Color(0xff2e1507)]));
    // Las seis cuerdas dobles.
    for (var i = 0; i < 6; i++) {
      for (final s in const [-2.4, 2.4]) {
        final x = o.dx + (i - 2.5) * a * 0.24 + s;
        k
          ..drawRect(Rect.fromLTWH(x + 2, 0, 1.6, z.height), Paint()..color = const Color(0x55000000))
          ..drawRect(Rect.fromLTWH(x, 0, 1 + i * 0.22, z.height), Paint()..color = i < 2 ? const Color(0xfff2f2f2) : const Color(0xffe2c07a));
      }
    }
  }

  void _trastes(Canvas k, Size z, math.Random r) {
    k
      ..save()
      ..translate(z.width, 0)
      ..rotate(math.pi / 2);
    _madera(k, Size(z.height, z.width), r, const Color(0xff5b3420));
    k.restore();
    var y = 30.0, paso = 150.0;
    for (var i = 1; y < z.height + 150; i++) {
      final s = Rect.fromLTWH(0, y, z.width, 7);
      k
        ..drawRect(s.shift(const Offset(0, 5)), Paint()..color = const Color(0x66000000))
        ..drawRect(s, Paint()..shader = ui.Gradient.linear(s.topLeft, s.bottomLeft, const [Color(0xffffffff), Color(0xffa9adb1), Color(0xff6f7377)], const [0, 0.5, 1]));
      if (const [3, 5, 7, 9].contains(i % 12)) {
        k.drawCircle(Offset(z.width / 2, y - paso / 2), 13, Paint()..color = const Color(0xfff1e9d8));
      } else if (i % 12 == 0) {
        for (final x in const [0.3, 0.7]) {
          k.drawCircle(Offset(z.width * x, y - paso / 2), 13, Paint()..color = const Color(0xfff1e9d8));
        }
      }
      y += paso;
      paso = math.max(70, paso * 0.944);
    }
    for (var i = 0; i < 6; i++) {
      final x = z.width * (0.1 + i * 0.16), w = 1.5 + i * 0.7;
      k
        ..drawRect(Rect.fromLTWH(x + 5, 0, w, z.height), Paint()..color = const Color(0x55000000))
        ..drawRect(Rect.fromLTWH(x, 0, w, z.height), Paint()..color = i < 3 ? const Color(0xffe9edf0) : const Color(0xffd9b46b));
    }
  }

  void _teclado(Canvas k, Size z) {
    _liso(k, z, [_tono(c.primary, 0.72, 0.2), _tono(c.primary, 0.90, 0.3)], de: Alignment.topCenter, a: Alignment.bottomCenter);
    k
      ..save()
      ..translate(z.width / 2, z.height / 2)
      ..rotate(-0.42);
    final d = Offset(z.width, z.height).distance / 2 + 60;
    const w = 46.0, alto = 210.0;
    for (var f = -d; f < d; f += alto * 2) {
      final n = (d / w).ceil();
      for (var i = -n; i < n; i++) {
        final s = RRect.fromRectAndRadius(Rect.fromLTWH(i * w + 1, f, w - 2, alto), const Radius.circular(5));
        k
          ..drawRRect(s.shift(const Offset(3, 5)), Paint()..color = const Color(0x33000000))
          ..drawRRect(s, Paint()..shader = ui.Gradient.linear(Offset(0, f), Offset(0, f + alto), const [Color(0xffe9e6df), Color(0xffffffff)]));
      }
      for (var i = -n; i < n; i++) {
        if (!const [0, 1, 3, 4, 5].contains((i + 700) % 7)) continue;
        final s = RRect.fromRectAndRadius(Rect.fromLTWH((i + 1) * w - 14, f, 28, alto * 0.62), const Radius.circular(4));
        k
          ..drawRRect(s, Paint()..shader = ui.Gradient.linear(Offset(0, f), Offset(0, f + alto * 0.62), const [Color(0xff16181b), Color(0xff3d4248)]))
          ..drawRRect(s.deflate(5), Paint()..color = const Color(0x18ffffff));
      }
    }
    k.restore();
  }

  void _pergamino(Canvas k, Size z, math.Random r) {
    k.drawColor(const Color(0xfff0dfb8), BlendMode.src);
    for (var i = 0; i < 36; i++) {
      final p = Offset(r.nextDouble() * z.width, r.nextDouble() * z.height), a = 30 + r.nextDouble() * z.shortestSide * 0.3;
      k.drawCircle(p, a, Paint()..shader = ui.Gradient.radial(p, a, [const Color(0xffb98a45).withValues(alpha: 0.05 + r.nextDouble() * 0.14), const Color(0x00b98a45)]));
    }
    final fibra = Paint()..strokeWidth = 0.7;
    for (var i = 0; i < z.width * z.height / 900; i++) {
      final p = Offset(r.nextDouble() * z.width, r.nextDouble() * z.height), g = r.nextDouble() * math.pi;
      k.drawLine(p, p + Offset(math.cos(g), math.sin(g)) * (3 + r.nextDouble() * 9), fibra..color = const Color(0xff7a5520).withValues(alpha: 0.06 + r.nextDouble() * 0.12));
    }
    // Un canto antiguo, casi borrado: tetragramas con notas cuadradas.
    final tinta = Paint()..color = const Color(0xff5a3510).withValues(alpha: 0.5), roja = Paint()..color = const Color(0xffa8321e).withValues(alpha: 0.45);
    for (var y = 80.0; y < z.height; y += 150) {
      for (var i = 0; i < 4; i++) {
        k.drawRect(Rect.fromLTWH(26, y + i * 12, z.width - 52, 1.3), roja);
      }
      for (var x = 58.0; x < z.width - 50; x += 24 + r.nextDouble() * 34) {
        k.drawRect(Rect.fromCenter(center: Offset(x, y + r.nextInt(7) * 6), width: 10, height: 10), tinta);
      }
    }
    final s = Offset.zero & z;
    k.drawRect(s, Paint()..shader = ui.Gradient.radial(s.center, z.longestSide * 0.72, const [Color(0x00603a10), Color(0x00603a10), Color(0x77603a10)], const [0, 0.6, 1]));
  }

  /// La lacería de los azulejos de las torres de Teruel y Zaragoza: estrellas de ocho puntas.
  void _mudejar(Canvas k, Size z) {
    k.drawColor(const Color(0xfff4ead6), BlendMode.src);
    const l = 92.0;
    final n = (z.width / l).ceil(), m = (z.height / l).ceil(), dx = (z.width - n * l) / 2;
    Path estrella(Offset o, double a) => Path.combine(
        PathOperation.union,
        Path()..addRect(Rect.fromCenter(center: o, width: a, height: a)),
        Path()..addPolygon([for (var i = 0; i < 4; i++) o + Offset(math.cos(i * math.pi / 2), math.sin(i * math.pi / 2)) * a * math.sqrt1_2], true));
    final cinta = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..color = const Color(0xffc98a3c);
    for (var j = 0; j <= m; j++) {
      for (var i = 0; i <= n; i++) {
        final o = Offset(dx + i * l, j * l), v = (i + j).isEven;
        k
          ..drawPath(estrella(o, l * 0.7), Paint()..color = v ? const Color(0xff1f6f5c) : const Color(0xff23568f))
          ..drawPath(estrella(o, l * 0.7), cinta)
          ..drawPath(estrella(o, l * 0.36), Paint()..color = const Color(0xfff4ead6))
          ..drawPath(estrella(o, l * 0.19), Paint()..color = const Color(0xffb5452c));
        final q = o + const Offset(l / 2, l / 2);
        k
          ..drawPath(Path()..addPolygon([q + const Offset(0, -l * 0.17), q + const Offset(l * 0.17, 0), q + const Offset(0, l * 0.17), q + const Offset(-l * 0.17, 0)], true),
              Paint()..color = const Color(0xffb5452c))
          ..drawCircle(q, 5, Paint()..color = const Color(0xfff4ead6));
      }
    }
  }

  void _ondas(Canvas k, Size z) {
    _liso(k, z, [_tono(c.primary, 0.88, 0.14), _tono(c.primary, 0.78, 0.24)], de: Alignment.topCenter, a: Alignment.bottomCenter);
    final h = HSLColor.fromColor(c.primary);
    for (var i = 0; i < 26; i++) {
      final p = Path();
      for (var x = 0.0; x <= z.width + 8; x += 8) {
        final u = x / z.width, sobre = math.sin(u * math.pi);
        final y = z.height * 0.55 + sobre * math.sin(u * 9 + i * 0.13) * (z.height * 0.32) * math.cos(i * 0.12 + u * 2);
        x == 0 ? p.moveTo(x, y) : p.lineTo(x, y);
      }
      k.drawPath(p, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7
        ..color = h.withHue((h.hue + i * 5) % 360).withLightness(_oscuro ? 0.6 : 0.5).toColor().withValues(alpha: 0.5));
    }
  }

  void _noche(Canvas k, Size z, math.Random r) {
    _liso(k, z, const [Color(0xff050a24), Color(0xff16265c), Color(0xff43407d)], de: Alignment.topCenter, a: Alignment.bottomCenter);
    for (var i = 0; i < z.width * z.height / 1500; i++) {
      final p = Offset(r.nextDouble() * z.width, r.nextDouble() * z.height * 0.95), a = 0.4 + math.pow(r.nextDouble(), 4) * 1.9;
      k.drawCircle(p, a.toDouble(), Paint()..color = Colors.white.withValues(alpha: 0.35 + r.nextDouble() * 0.6));
    }
    final l = Offset(z.width * 0.8, z.height * 0.17), a = z.shortestSide * 0.09;
    k
      ..drawCircle(l, a * 2.6, Paint()..shader = ui.Gradient.radial(l, a * 2.6, const [Color(0x55fff3c4), Color(0x00fff3c4)]))
      ..drawPath(
          Path.combine(PathOperation.difference, Path()..addOval(Rect.fromCircle(center: l, radius: a)),
              Path()..addOval(Rect.fromCircle(center: l + Offset(a * 0.5, -a * 0.25), radius: a * 0.88))),
          Paint()..color = const Color(0xfffff3c4));
    // Un pentagrama y sus notas entre las estrellas.
    for (var i = 0; i < 5; i++) {
      k.drawRect(Rect.fromLTWH(0, z.height * 0.62 + i * 20, z.width, 1), Paint()..color = const Color(0x40ffffff));
    }
    for (var x = 50.0; x < z.width; x += 70 + r.nextDouble() * 60) {
      _nota(k, Offset(x, z.height * 0.62 + r.nextInt(9) * 10), 18, Paint()..color = const Color(0x8cfff3c4), corchea: r.nextBool(), par: r.nextInt(3) == 0);
    }
  }
}
