import 'dart:ui' as ui;

import 'package:flutter/material.dart';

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
    canvas.clipRect(Offset.zero & size);
    canvas.translate(l.zoom.d.dx, l.zoom.d.dy);
    canvas.scale(l.zoom.z);
    canvas.drawRect(e.destino, Paint()..color = Colors.white);
    final p = Paint()..filterQuality = FilterQuality.medium;
    void pinta(ui.Image i, Rect r) =>
        canvas.drawImageRect(i, Rect.fromLTWH(0, 0, i.width.toDouble(), i.height.toDouble()), r, p);
    if (l.imagen case final i?) pinta(i, e.destino);
    if (l.detalle case final i?) pinta(i, l.zonaDetalle!);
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
    canvas.clipRect(Offset.zero & size);
    canvas.translate(l.zoom.d.dx, l.zoom.d.dy);
    canvas.scale(l.zoom.z);
    canvas.clipRect(e.destino);
    // El grosor no se deforma: el trazo sigue pareciendo de la misma punta.
    final escala = (e.ex + e.ey) / 2;
    for (final t in trazos()) {
      _pintar(canvas, t, e, escala);
    }
  }

  void _pintar(Canvas c, Trazo t, Encaje e, double escala) {
    if (t.puntos.isEmpty) return;
    final p = Paint()
      ..color = t.color
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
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
    if (pr.every((v) => (v - pr.first).abs() < 0.02)) {
      p.strokeWidth = t.grosor * escala * _factor(pr.first);
      c.drawPath(_curva(q), p);
      return;
    }
    for (var i = 1; i < q.length; i++) {
      p.strokeWidth = t.grosor * escala * _factor((pr[i] + pr[i - 1]) / 2);
      c.drawLine(q[i - 1], q[i], p);
    }
  }

  static double _factor(double presion) => 0.4 + presion * 1.2;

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
