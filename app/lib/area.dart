// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'documento.dart';

/// Lo elegido: la zona, en fracciones de la página, y si vale para todas.
typedef AreaElegida = ({Rect zona, bool todas});

/// La página entera, para marcar con el dedo lo que se quiere ver. null si se cancela.
Future<AreaElegida?> elegirArea(BuildContext context, Documento doc, int pagina, {Rect? antes, bool todas = true, ColorFilter? filtro}) =>
    Navigator.of(context).push(PageRouteBuilder<AreaElegida>(
        fullscreenDialog: true,
        transitionDuration: const Duration(milliseconds: 150),
        reverseTransitionDuration: const Duration(milliseconds: 120),
        transitionsBuilder: (_, a, __, w) => FadeTransition(opacity: a, child: w),
        pageBuilder: (_, __, ___) => _ElegirArea(doc, pagina, antes ?? _toda, todas, filtro)));

const _toda = Rect.fromLTWH(0, 0, 1, 1);

/// Lo menos que se puede elegir, de ancho y de alto.
const _minimo = 0.08;

class _ElegirArea extends StatefulWidget {
  const _ElegirArea(this.doc, this.pagina, this.antes, this.todas, this.filtro);
  final Documento doc;
  final int pagina;
  final Rect antes;
  final bool todas;
  final ColorFilter? filtro;

  @override
  State<_ElegirArea> createState() => _ElegirAreaState();
}

class _ElegirAreaState extends State<_ElegirArea> {
  late Rect _r = widget.antes;
  late bool _todas = widget.todas;
  ui.Image? _imagen;
  Object? _error;

  /// Lo que mueve el dedo: los lados cogidos (-1, 0 o 1 en cada sentido), todo el recuadro o uno nuevo.
  Offset _lados = Offset.zero, _desde = Offset.zero;
  Rect _inicio = _toda;
  bool _nuevo = false;

  @override
  void initState() {
    super.initState();
    _dibujar();
  }

  Future<void> _dibujar() async {
    try {
      final t = widget.doc.tamano(widget.pagina), k = 1600 / math.max(t.width, t.height);
      final i = await widget.doc.dibujar(widget.pagina, Offset.zero & t, (t.width * k).round(), (t.height * k).round());
      mounted ? setState(() => _imagen = i) : i.dispose();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    _imagen?.dispose();
    super.dispose();
  }

  void _coge(Offset p, Size z) {
    final f = Offset(p.dx / z.width, p.dy / z.height);
    // Media yema de dedo alrededor de cada lado; en un recuadro pequeño, menos, para poder moverlo entero.
    final mx = math.min(26 / z.width, _r.width / 3), my = math.min(26 / z.height, _r.height / 3), fuera = 26 / z.width, fueraY = 26 / z.height;
    double lado(double v, double a, double b, double dentro, double fuera) => v > a - fuera && v < a + dentro
        ? -1
        : v > b - dentro && v < b + fuera
            ? 1
            : 0;
    final cerca = Rect.fromLTRB(_r.left - fuera, _r.top - fueraY, _r.right + fuera, _r.bottom + fueraY).contains(f);
    final dx = cerca ? lado(f.dx, _r.left, _r.right, mx, fuera) : 0.0, dy = cerca ? lado(f.dy, _r.top, _r.bottom, my, fueraY) : 0.0;
    _lados = Offset(dx, dy);
    // Con la hoja entera elegida no hay nada que mover: se marca una zona nueva.
    _nuevo = _lados == Offset.zero && (_r == _toda || !_r.contains(f));
    _desde = Offset(f.dx.clamp(0, 1), f.dy.clamp(0, 1));
    _inicio = _r;
  }

  void _mueve(Offset p, Size z) {
    final f = Offset((p.dx / z.width).clamp(0.0, 1.0), (p.dy / z.height).clamp(0.0, 1.0)), d = f - _desde, i = _inicio;
    setState(() {
      if (_nuevo) {
        _r = Rect.fromPoints(_desde, f);
      } else if (_lados == Offset.zero) {
        _r = i.shift(Offset(d.dx.clamp(-i.left, 1 - i.right), d.dy.clamp(-i.top, 1 - i.bottom)));
      } else {
        _r = Rect.fromLTRB(
          _lados.dx < 0 ? (i.left + d.dx).clamp(0, i.right - _minimo) : i.left,
          _lados.dy < 0 ? (i.top + d.dy).clamp(0, i.bottom - _minimo) : i.top,
          _lados.dx > 0 ? (i.right + d.dx).clamp(i.left + _minimo, 1) : i.right,
          _lados.dy > 0 ? (i.bottom + d.dy).clamp(i.top + _minimo, 1) : i.bottom,
        );
      }
    });
  }

  /// Un toque o una raya no es una zona: se queda como estaba.
  void _suelta() {
    if (_nuevo && (_r.width < _minimo || _r.height < _minimo)) setState(() => _r = _inicio);
  }

  Widget _hoja() => LayoutBuilder(builder: (context, c) {
        final t = widget.doc.tamano(widget.pagina), color = Theme.of(context).colorScheme.primary;
        final e = math.min((c.maxWidth - 28) / t.width, (c.maxHeight - 28) / t.height), z = Size(t.width * e, t.height * e);
        Widget foto = RawImage(image: _imagen, fit: BoxFit.fill, filterQuality: FilterQuality.medium);
        if (widget.filtro case final f?) foto = ColorFiltered(colorFilter: f, child: foto);
        // El dedo también vale un poco fuera de la hoja: las esquinas quedan en el borde.
        return GestureDetector(
          key: const ValueKey('area'),
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onPanStart: (d) => _coge(d.localPosition - Offset((c.maxWidth - z.width) / 2, (c.maxHeight - z.height) / 2), z),
          onPanUpdate: (d) => _mueve(d.localPosition - Offset((c.maxWidth - z.width) / 2, (c.maxHeight - z.height) / 2), z),
          onPanEnd: (_) => _suelta(),
          child: Center(
            child: SizedBox.fromSize(
              size: z,
              child: _error != null
                  ? Center(child: Text('No se ha podido mostrar la página: $_error', style: const TextStyle(color: Colors.white)))
                  : _imagen == null
                      ? const Center(child: CircularProgressIndicator())
                      : CustomPaint(foregroundPainter: _Recuadro(_r, color), child: foto),
            ),
          ),
        );
      });

  Widget _boton(IconData i, String t, VoidCallback? f, {bool lleno = false}) => lleno
      ? FilledButton.icon(onPressed: f, icon: Icon(i, size: 20), label: Text(t, softWrap: false))
      : OutlinedButton.icon(
          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)), onPressed: f, icon: Icon(i, size: 20), label: Text(t, softWrap: false));

  List<Widget> _mandos() => [
        const Text('Marca con el dedo lo que quieres ver. Después puedes ajustar los lados y las esquinas, o mover el recuadro.', textAlign: TextAlign.center),
        const SizedBox(height: 8),
        if (widget.doc.paginas > 1) ...[
          Wrap(spacing: 8, runSpacing: 4, alignment: WrapAlignment.center, children: [
            for (final (si, n) in const [(true, 'En todas las páginas'), (false, 'Solo en esta')])
              ChoiceChip(
                  label: Text(n),
                  selected: _todas == si,
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => setState(() => _todas = si)),
          ]),
          const SizedBox(height: 8),
        ],
        Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
          _boton(Icons.fullscreen, 'Toda la hoja', _r == _toda ? null : () => setState(() => _r = _toda)),
          _boton(Icons.close, 'Cancelar', () => Navigator.pop(context)),
          _boton(Icons.check, 'Ver así', _imagen == null ? null : () => Navigator.pop(context, (zona: _r, todas: _todas)), lleno: true),
        ]),
      ];

  @override
  Widget build(BuildContext context) {
    final z = MediaQuery.sizeOf(context), tumbado = z.width > z.height;
    final hoja = Expanded(child: ColoredBox(color: const Color(0xff202423), child: _hoja()));
    // Los mandos no quitan sitio a la hoja: abajo o, tumbado, al lado.
    return Scaffold(
      body: SafeArea(
        child: tumbado
            ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                hoja,
                SizedBox(
                  width: math.min(300, z.width * 0.42),
                  child: Center(
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Container(
                              width: math.min(300, z.width * 0.42),
                              padding: const EdgeInsets.all(12),
                              child: Column(mainAxisSize: MainAxisSize.min, children: _mandos())))),
                ),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                hoja,
                Padding(padding: const EdgeInsets.all(12), child: Column(mainAxisSize: MainAxisSize.min, children: _mandos())),
              ]),
      ),
    );
  }
}

class _Recuadro extends CustomPainter {
  const _Recuadro(this.r, this.color);
  final Rect r;
  final Color color;

  @override
  void paint(Canvas c, Size s) {
    final d = Rect.fromLTRB(r.left * s.width, r.top * s.height, r.right * s.width, r.bottom * s.height);
    c.drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & s)
          ..addRect(d),
        Paint()..color = const Color(0x99000000));
    c.drawRect(
        d,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = color);
    for (final p in [d.topLeft, d.topCenter, d.topRight, d.centerLeft, d.centerRight, d.bottomLeft, d.bottomCenter, d.bottomRight]) {
      c
        ..drawCircle(p, 9, Paint()..color = Colors.white)
        ..drawCircle(p, 7, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_Recuadro o) => o.r != r || o.color != color;
}
