// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'letra.dart';
import 'trazos.dart';
import 'vista.dart';

/// Lo que comparten las capas: la vista, el zoom y la imagen de la hoja.
class Lienzo extends ChangeNotifier {
  Encaje? encaje;
  final zoom = Zoom();
  ui.Image? imagen;

  /// La parte visible dibujada con más detalle cuando hay zoom, y su sitio en la vista sin zoom.
  ui.Image? detalle;
  Rect? zonaDetalle;

  void avisar() => notifyListeners();

  void quitarDetalle() {
    detalle?.dispose();
    detalle = null;
    zonaDetalle = null;
  }

  /// De puntos de la página a la pantalla.
  Offset aPantalla(Offset p) => zoom.d + encaje!.aBase(p) * zoom.z;

  /// De la pantalla a puntos de la página.
  Offset aPagina(Offset pantalla) => encaje!.aPagina(zoom.aBase(pantalla));
}

class PintorHoja extends CustomPainter {
  PintorHoja(this.l) : super(repaint: l);
  final Lienzo l;

  @override
  void paint(Canvas canvas, Size size) {
    final e = l.encaje;
    if (e == null) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(l.zoom.d.dx, l.zoom.d.dy);
    canvas.scale(l.zoom.z);
    canvas.drawRect(e.destino, Paint()..color = Colors.white);
    final p = Paint()..filterQuality = FilterQuality.medium;
    void pinta(ui.Image i, Rect r) =>
        canvas.drawImageRect(i, Rect.fromLTWH(0, 0, i.width.toDouble(), i.height.toDouble()), r, p);
    if (l.imagen case final i?) pinta(i, e.destino);
    if (l.detalle case final i?) pinta(i, l.zonaDetalle!);
    canvas.restore();
  }

  @override
  bool shouldRepaint(PintorHoja old) => old.l != l;
}

class PintorTrazos extends CustomPainter {
  PintorTrazos(this.l, this.trazos, {Listenable? repintar}) : super(repaint: repintar ?? l);
  final Lienzo l;
  final Iterable<Trazo> Function() trazos;

  @override
  void paint(Canvas canvas, Size size) {
    final e = l.encaje;
    if (e == null) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(l.zoom.d.dx, l.zoom.d.dy);
    canvas.scale(l.zoom.z);
    canvas.clipRect(e.destino);
    // El grosor no se deforma: el trazo sigue pareciendo de la misma punta.
    final escala = (e.ex + e.ey) / 2;
    for (final t in trazos()) {
      pintar(canvas, t, e, escala);
    }
    canvas.restore();
  }

  static void pintar(Canvas c, Trazo t, Encaje e, double escala) {
    if (t.puntos.isEmpty) return;
    if (t.enmarcado case final m when m.isNotEmpty) {
      c.drawPath(
          Path()..addPolygon([for (final p in m) e.aBase(p)], true),
          Paint()
            ..color = t.marco!.$1
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = t.marco!.$2 * escala);
    }
    if (t.texto != null) {
      // Repartido en la medida de la página: al deformar o ampliar no cambian los renglones.
      final o = e.aBase(t.puntos.first), p = componer(t);
      c.save();
      c.translate(o.dx, o.dy);
      c.scale(e.ex, e.ey);
      if (t.giro != 0) {
        final m = t.limites.size.center(Offset.zero);
        c
          ..translate(m.dx, m.dy)
          ..rotate(t.giro)
          ..translate(-m.dx, -m.dy);
      }
      p.paint(c, Offset.zero);
      c.restore();
      p.dispose();
      return;
    }
    final p = Paint()
      ..color = t.color
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    if (t.forma != null) {
      final r = Path();
      for (final x in t.contornos) {
        x.pasar(e.aBase).enPath(r);
      }
      if (t.sello != null) {
        c.drawPath(r, Paint()..color = t.color);
        return;
      }
      if (t.dentro case final x?) c.drawPath(r, Paint()..color = x);
      c.drawPath(r, p..strokeWidth = t.grosor * escala);
      return;
    }
    final q = [for (final o in t.puntos) e.aBase(o)];
    if (t.marcador) {
      p
        ..strokeWidth = t.grosor * escala
        ..blendMode = BlendMode.multiply;
      c.drawPath(_curva(q), p);
      return;
    }
    // Sin cambios de presión, un solo camino: es mucho más rápido.
    final pr = t.presiones;
    if (t.grosorFijo) {
      p.strokeWidth = t.grosor * escala * Trazo.factor(pr.first);
      c.drawPath(_curva(q), p);
      return;
    }
    for (var i = 1; i < q.length; i++) {
      p.strokeWidth = t.grosor * escala * Trazo.factor((pr[i] + pr[i - 1]) / 2);
      c.drawLine(q[i - 1], q[i], p);
    }
  }

  /// Curva suave por los puntos medios.
  static Path _curva(List<Offset> q) {
    final r = Path()..moveTo(q.first.dx, q.first.dy);
    if (q.length == 1) return r..lineTo(q.first.dx + 0.01, q.first.dy);
    for (var i = 1; i < q.length - 1; i++) {
      final m = (q[i] + q[i + 1]) / 2;
      r.quadraticBezierTo(q[i].dx, q[i].dy, m.dx, m.dy);
    }
    return r..lineTo(q.last.dx, q.last.dy);
  }

  @override
  bool shouldRepaint(PintorTrazos old) => true;
}

/// De dónde se puede estirar: los extremos de una recta, el lado de un texto y su esquina o las cuatro esquinas.
List<Offset> tiradores(Trazo t) {
  if (t.esRecta) return [t.puntos.first, t.puntos.last];
  final e = t.esquinas;
  return t.texto != null ? [(e[1] + e[3]) / 2, e[3]] : e;
}

/// El mango para girar, en la pantalla: por encima de lo elegido o, si no cabe, por debajo. [e]: sus cuatro esquinas en la página.
(Offset base, Offset mango) mangoGiro(Lienzo l, List<Offset> e, double alto) {
  final p = [for (final x in e) l.aPantalla(x)], arriba = (p[0] + p[1]) / 2, abajo = (p[2] + p[3]) / 2;
  Offset fuera(Offset a, Offset b) {
    final d = a - b;
    return a + (d.distance < 1 ? const Offset(0, -1) : d / d.distance) * 38;
  }

  final m = fuera(arriba, abajo);
  // La barra de arriba taparía el mango.
  if (m.dy > 70 && m.dy < alto - 24) return (arriba, m);
  return (abajo, fuera(abajo, arriba));
}

class PintorSeleccion extends CustomPainter {
  PintorSeleccion(this.l, this.trazo, {required this.color, required Listenable repintar}) : super(repaint: repintar);
  final Lienzo l;
  final Trazo Function() trazo;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (l.encaje == null) return;
    final t = trazo();
    final linea = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    if (!t.esRecta) {
      final e = [for (final p in t.esquinas) l.aPantalla(p)];
      canvas.drawPath(Path()..addPolygon([e[0], e[1], e[3], e[2]], true), linea);
      if (t.sePuedeGirar) pintarMango(canvas, mangoGiro(l, t.esquinas, size.height), color);
    }
    for (final p in tiradores(t)) {
      canvas
        ..drawCircle(l.aPantalla(p), 8, Paint()..color = Colors.white)
        ..drawCircle(l.aPantalla(p), 8, linea..strokeWidth = 3);
    }
  }

  @override
  bool shouldRepaint(PintorSeleccion old) => true;
}

void pintarMango(Canvas c, (Offset, Offset) m, Color color) {
  final (base, p) = m;
  final linea = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 1.4;
  c
    ..drawLine(base, p, linea)
    ..drawCircle(p, 13, Paint()..color = color);
  // Una flecha que da la vuelta.
  final blanco = Paint()
    ..color = Colors.white
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 2;
  c.drawArc(Rect.fromCircle(center: p, radius: 6), -0.6, 5, false, blanco);
  final q = p + Offset.fromDirection(-0.6, 6);
  c
    ..drawLine(q, q + const Offset(-4.5, 0), blanco)
    ..drawLine(q, q + const Offset(0.5, -4.5), blanco);
}

/// El aro que enseña dónde se ha saltado.
class PintorAro extends CustomPainter {
  PintorAro(this.l, this.punto, this.v, this.color) : super(repaint: l);
  final Lienzo l;
  final Offset punto;

  /// De 0 a 1.
  final double v;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (l.encaje == null) return;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..color = color.withValues(alpha: (1 - v) * 0.9);
    canvas.drawCircle(l.aPantalla(punto), 60 - 34 * Curves.easeOut.transform((v * 2).clamp(0, 1)), p);
  }

  @override
  bool shouldRepaint(PintorAro o) => o.v != v || o.punto != punto;
}

/// El lazo que se dibuja, lo que se ha cogido con él y por dónde pasa la goma.
class PintorGestos extends CustomPainter {
  PintorGestos(this.l, {required this.lazo, required this.goma, required this.grupo, required this.girando, required this.zona, required this.color, required Listenable repintar})
      : super(repaint: repintar);
  final Lienzo l;
  final bool Function() girando;

  /// La zona que se marca para borrar, en puntos de la página.
  final Rect? Function() zona;
  final List<Offset>? Function() lazo;
  final (Offset, double)? Function() goma;
  final Rect? Function() grupo;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (l.encaje == null) return;
    final linea = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    if (lazo() case final q? when q.length > 1) {
      final c = Path()..addPolygon([for (final o in q) l.aPantalla(o)], true);
      canvas
        ..drawPath(c, Paint()..color = color.withAlpha(0x22))
        ..drawPath(c, linea);
    }
    if (grupo() case final r?) {
      final z = Rect.fromPoints(l.aPantalla(r.topLeft), l.aPantalla(r.bottomRight));
      canvas.drawRect(z, linea);
      if (!girando()) pintarMango(canvas, mangoGiro(l, [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight], size.height), color);
      for (final p in [z.topLeft, z.topRight, z.bottomLeft, z.bottomRight]) {
        canvas
          ..drawCircle(p, 8, Paint()..color = Colors.white)
          ..drawCircle(p, 8, linea..strokeWidth = 3);
      }
    }
    if (zona() case final r?) {
      final z = Rect.fromPoints(l.aPantalla(r.topLeft), l.aPantalla(r.bottomRight));
      canvas
        ..drawRect(z, Paint()..color = const Color(0x33d32f2f))
        ..drawRect(z, linea..color = const Color(0xffd32f2f));
    }
    if (goma() case (final p, final r)) {
      canvas
        ..drawCircle(p, r, Paint()..color = const Color(0x55ffffff))
        ..drawCircle(p, r, Paint()
          ..color = const Color(0xff616161)
          ..style = PaintingStyle.stroke);
    }
  }

  @override
  bool shouldRepaint(PintorGestos o) => true;
}
