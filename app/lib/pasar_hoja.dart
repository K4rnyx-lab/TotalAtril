// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'utiles.dart';

/// Un paso de página en marcha: la foto de la que sale y la de la que entra, con sus anotaciones.
class Giro {
  Giro({required this.sale, required this.entra, required this.papelSale, required this.papelEntra, required this.adelante, this.haciaArriba = false});

  /// Fotos de la pantalla ya hechas: volver a dibujar la página en cada cuadro no va fluido en un móvil.
  final ui.Image sale, entra;

  /// El sitio de cada hoja en la pantalla.
  final Rect papelSale, papelEntra;
  final bool adelante;

  /// Pasa de abajo arriba, como en un bloc, en lugar de lado.
  final bool haciaArriba;

  void soltar() {
    sale.dispose();
    entra.dispose();
  }
}

class PintorGiro extends CustomPainter {
  PintorGiro(this.giro, this.avance, this.paso, {required this.reverso}) : super(repaint: avance);
  final Giro giro;
  final Animation<double> avance;
  final Paso paso;
  final Color reverso;

  @override
  void paint(Canvas c, Size s) {
    c.clipRect(Offset.zero & s);
    if (giro.haciaArriba) {
      // Lo mismo, con el ancho y el alto cambiados.
      c.transform(_cambia);
      s = s.flipped;
    }
    paso == Paso.deslizar ? _deslizar(c, s) : _doblar(c, s);
  }

  static final _cambia = Float64List.fromList([0, 1, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
  Rect _papel(Rect r) => giro.haciaArriba ? Rect.fromLTRB(r.top, r.left, r.bottom, r.right) : r;

  void _foto(Canvas c, ui.Image f, Size s) {
    c.save();
    if (giro.haciaArriba) c.transform(_cambia);
    c.drawImageRect(f, Offset.zero & Size(f.width.toDouble(), f.height.toDouble()), Offset.zero & (giro.haciaArriba ? s.flipped : s),
        Paint()..filterQuality = FilterQuality.low);
    c.restore();
  }

  void _deslizar(Canvas c, Size s) {
    final x = s.width * avance.value * (giro.adelante ? -1 : 1);
    void en(ui.Image p, double dx) {
      c.save();
      c.translate(dx, 0);
      _foto(c, p, s);
      c.restore();
    }

    en(giro.sale, x);
    en(giro.entra, x + (giro.adelante ? s.width : -s.width));
  }

  /// La hoja de encima se dobla por una línea algo inclinada que va de derecha a izquierda. Hacia atrás, al revés.
  void _doblar(Canvas c, Size s) {
    final t = giro.adelante ? avance.value : 1 - avance.value;
    final (encima, debajo) = giro.adelante ? (giro.sale, giro.entra) : (giro.entra, giro.sale);
    final papel = _papel(giro.adelante ? giro.papelSale : giro.papelEntra);
    _foto(c, debajo, s);
    if (t >= 1) return;
    if (t <= 0) return _foto(c, encima, s);

    final a = 0.16 * math.sin(math.pi * t);
    final n = Offset(math.cos(a), math.sin(a)), d = Offset(-n.dy, n.dx);
    final f = Offset(ui.lerpDouble(papel.right, papel.left, t)!, papel.center.dy + papel.height * 0.25);
    final l = (s.width + s.height) * 2;
    Path lado(double signo) => Path()
      ..addPolygon([f + d * l, f - d * l, f - d * l + n * (l * signo), f + d * l + n * (l * signo)], true);
    Paint sombra(double desde, double hasta, double fuerza) => Paint()
      ..shader = ui.Gradient.linear(
          f + n * desde, f + n * hasta, [Colors.black.withValues(alpha: fuerza), Colors.transparent]);

    // Sombra de la hoja levantada sobre la de debajo.
    c.save();
    c.clipPath(lado(1));
    c.clipRect(papel.expandToInclude(_papel(giro.adelante ? giro.papelEntra : giro.papelSale)));
    c.drawPaint(sombra(0, 46, 0.38));
    c.restore();

    // Lo que aún no se ha levantado.
    c.save();
    c.clipPath(lado(-1));
    c.clipRect(papel);
    _foto(c, encima, s);
    c.drawPaint(sombra(-(papel.right - f.dx), -(papel.right - f.dx) - 30, 0.28));
    c.restore();

    // El reverso: la parte levantada, reflejada al otro lado del doblez.
    final k = 2 * (f.dx * n.dx + f.dy * n.dy);
    c.save();
    c.transform(Float64List.fromList([
      1 - 2 * n.dx * n.dx, -2 * n.dx * n.dy, 0, 0, //
      -2 * n.dx * n.dy, 1 - 2 * n.dy * n.dy, 0, 0,
      0, 0, 1, 0,
      k * n.dx, k * n.dy, 0, 1,
    ]));
    c.clipPath(lado(1));
    c.clipRect(papel);
    _foto(c, encima, s);
    // La música se trasluce un poco.
    c.drawRect(papel, Paint()..color = reverso);
    c.drawPaint(sombra(0, 60, 0.22));
    c.restore();
  }

  @override
  bool shouldRepaint(PintorGiro o) => o.giro != giro || o.paso != paso;
}
