// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'limpiar.dart' show todaLaFoto;

/// Para poner a mano las esquinas o los lados de la hoja sobre la foto. Se arrastra desde cualquier sitio cercano, sin tapar la esquina con el
/// dedo, y una lupa enseña dónde queda. Devuelve las cuatro.
class PantallaEsquinas extends StatefulWidget {
  const PantallaEsquinas({super.key, required this.ruta, required this.ancho, required this.alto, required this.esquinas, required this.automaticas});
  final String ruta;
  final int ancho, alto;
  final List<Offset> esquinas;

  /// Las que encuentra la aplicación. null si no ve la hoja.
  final List<Offset>? automaticas;

  @override
  State<PantallaEsquinas> createState() => _PantallaEsquinasState();
}

class _PantallaEsquinasState extends State<PantallaEsquinas> {
  late var _l = [...widget.esquinas];

  /// De 0 a 3, la esquina; de 4 a 7, el lado que empieza en esa esquina.
  int? _cual;
  Offset _desde = Offset.zero;

  /// Que no se crucen: cada una se queda en su lado de las demás.
  bool _vale(List<Offset> l) {
    for (var k = 0; k < 4; k++) {
      final a = l[k], b = l[(k + 1) % 4], c = l[(k + 2) % 4];
      if ((b.dx - a.dx) * (c.dy - b.dy) - (b.dy - a.dy) * (c.dx - b.dx) < 0.01) return false;
    }
    return true;
  }

  Offset _medio(int lado) => (_l[lado] + _l[(lado + 1) % 4]) / 2;
  Offset _punto(int k) => k < 4 ? _l[k] : _medio(k - 4);

  void _mover(Offset p) {
    final l = [..._l], k = _cual!;
    if (k < 4) {
      l[k] = Offset(p.dx.clamp(0, 1), p.dy.clamp(0, 1));
    } else {
      // El lado entero, sin torcerlo: arriba y abajo solo suben o bajan; los otros, a los lados.
      final a = k - 4, b = (a + 1) % 4, m = _medio(a);
      var d = a.isEven ? Offset(0, p.dy - m.dy) : Offset(p.dx - m.dx, 0);
      Offset cabe(Offset q, Offset d) => Offset((q.dx + d.dx).clamp(0.0, 1.0) - q.dx, (q.dy + d.dy).clamp(0.0, 1.0) - q.dy);
      d = cabe(l[b], cabe(l[a], d));
      l[a] += d;
      l[b] += d;
    }
    if (_vale(l)) setState(() => _l = l);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), auto = widget.automaticas;
    final botones = [
      OutlinedButton(onPressed: auto == null ? null : () => setState(() => _l = [...auto]), child: const Text('Automático')),
      OutlinedButton(onPressed: () => setState(() => _l = [...todaLaFoto]), child: const Text('Toda la foto')),
      FilledButton(onPressed: () => Navigator.pop(context, _l), child: const Text('Aceptar')),
    ];
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(children: [
          Material(
            color: t.colorScheme.surface,
            child: Row(children: [
              const BackButton(),
              Expanded(child: Text('Arrastra los lados o las esquinas hasta el borde de la hoja', maxLines: 2, style: t.textTheme.titleSmall)),
              const SizedBox(width: 12),
            ]),
          ),
          Expanded(
            child: LayoutBuilder(builder: (context, z) {
              final libre = Size(z.maxWidth - 48, z.maxHeight - 48);
              final e = math.min(libre.width / widget.ancho, libre.height / widget.alto);
              final s = Size(widget.ancho * e, widget.alto * e), o = Offset((z.maxWidth - s.width) / 2, (z.maxHeight - s.height) / 2);
              Offset ver(Offset p) => o + Offset(p.dx * s.width, p.dy * s.height);
              final foto = Image.file(File(widget.ruta), width: s.width, height: s.height, fit: BoxFit.fill, cacheWidth: math.min(widget.ancho, 2000));
              const lupa = 120.0, mas = 2.5;
              final c = _cual;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanDown: (d) {
                  var k = 0;
                  for (var i = 1; i < 8; i++) {
                    if ((ver(_punto(i)) - d.localPosition).distance < (ver(_punto(k)) - d.localPosition).distance) k = i;
                  }
                  setState(() {
                    _cual = k;
                    _desde = ver(_punto(k)) - d.localPosition;
                  });
                },
                onPanUpdate: (d) {
                  final p = d.localPosition + _desde - o;
                  _mover(Offset(p.dx / s.width, p.dy / s.height));
                },
                onPanEnd: (_) => setState(() => _cual = null),
                onPanCancel: () => setState(() => _cual = null),
                child: Stack(children: [
                  Positioned(left: o.dx, top: o.dy, child: foto),
                  Positioned.fill(child: CustomPaint(painter: _Marco([for (final p in _l) ver(p)], c, t.colorScheme.primary))),
                  if (c != null)
                    Positioned(
                      // En el lado contrario al dedo.
                      left: _punto(c).dx < 0.5 ? null : 8,
                      right: _punto(c).dx < 0.5 ? 8 : null,
                      top: 8,
                      child: Container(
                        width: lupa,
                        height: lupa,
                        foregroundDecoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)),
                        child: ClipOval(
                          child: ColoredBox(
                            color: Colors.black,
                            child: Stack(clipBehavior: Clip.hardEdge, children: [
                              Positioned(
                                left: lupa / 2 - _punto(c).dx * s.width * mas,
                                top: lupa / 2 - _punto(c).dy * s.height * mas,
                                width: s.width * mas,
                                height: s.height * mas,
                                child: Image.file(File(widget.ruta), fit: BoxFit.fill, cacheWidth: math.min(widget.ancho, 2000)),
                              ),
                              const Center(child: Icon(Icons.add, color: Color(0xffff1744), size: 40)),
                            ]),
                          ),
                        ),
                      ),
                    ),
                ]),
              );
            }),
          ),
          Material(
            color: t.colorScheme.surface,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(children: [
                for (final (i, b) in botones.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: ButtonTheme(
                      child: Theme(
                        data: t.copyWith(
                          outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4))),
                          filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4))),
                        ),
                        child: b,
                      ),
                    ),
                  ),
                ],
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Marco extends CustomPainter {
  _Marco(this.l, this.cual, this.color);
  final List<Offset> l;
  final int? cual;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()..addPolygon(l, true);
    canvas
      ..drawPath(Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), p), Paint()..color = const Color(0x99000000))
      ..drawPath(
          p,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3);
    for (var i = 0; i < 4; i++) {
      final a = l[i], b = l[(i + 1) % 4], m = (a + b) / 2, d = b - a, sel = cual == i + 4;
      canvas.save();
      canvas.translate(m.dx, m.dy);
      canvas.rotate(d.direction);
      final r = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: sel ? 48 : 42, height: sel ? 18 : 14), const Radius.circular(9));
      canvas
        ..drawRRect(r, Paint()..color = Colors.white.withValues(alpha: sel ? 0.35 : 0.9))
        ..drawRRect(
            r,
            Paint()
              ..color = color
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3);
      canvas.restore();
    }
    for (final (i, o) in l.indexed) {
      canvas
        ..drawCircle(o, i == cual ? 16 : 13, Paint()..color = Colors.white.withValues(alpha: i == cual ? 0.35 : 0.9))
        ..drawCircle(
            o,
            i == cual ? 16 : 13,
            Paint()
              ..color = color
              ..style = PaintingStyle.stroke
              ..strokeWidth = 4);
    }
  }

  @override
  bool shouldRepaint(_Marco o) => true;
}
