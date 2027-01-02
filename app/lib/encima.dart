// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'documento.dart';

/// La franja de la pantalla que queda junto a la cámara, donde nunca hay música, en coordenadas de la hoja. Ahí caben el número, el
/// reloj y el botón de los menús sin tapar nada.
class Franja {
  Franja(this.zona, this.tramos);
  final Rect zona;

  /// Lo que queda libre a cada lado de la cámara, sin las esquinas redondeadas. Siempre dos.
  final List<Rect> tramos;
  bool get acostada => zona.width > zona.height;

  static const minima = 22.0, _esquina = 24.0, _aire = 6.0;

  /// [hoja]: su tamaño. [bordes]: lo que la pantalla deja fuera. [camaras]: dónde están, en la pantalla entera.
  static Franja? de(Size hoja, EdgeInsets bordes, Iterable<Rect> camaras) {
    final zona = bordes.top >= minima
        ? Rect.fromLTRB(0, -bordes.top, hoja.width, 0)
        : bordes.left >= minima
            ? Rect.fromLTRB(-bordes.left, 0, 0, hoja.height)
            : bordes.right >= minima
                ? Rect.fromLTRB(hoja.width, 0, hoja.width + bordes.right, hoja.height)
                : null;
    if (zona == null) return null;
    final acostada = zona.width > zona.height, largo = acostada ? zona.width : zona.height;
    var (a, b) = (largo / 2 - 16, largo / 2 + 16);
    for (final c in camaras.map((c) => c.translate(-bordes.left, -bordes.top)).where((c) => c.overlaps(zona))) {
      (a, b) = acostada ? (c.left, c.right) : (c.top, c.bottom);
    }
    // Con la cámara en una esquina todo queda a un lado: se parte ese lado en dos.
    if (a - _aire - _esquina < 60) (a, b) = ((b + largo) / 2, (b + largo) / 2);
    if (largo - b - _aire - _esquina < 60) (a, b) = (a / 2, a / 2);
    Rect tramo(double x, double y) => acostada ? Rect.fromLTRB(x, zona.top, y, zona.bottom) : Rect.fromLTRB(zona.left, x, zona.right, y);
    return Franja(zona, [tramo(_esquina, a - _aire), tramo(b + _aire, largo - _esquina)]);
  }
}

/// El hueco libre más cercano a [sitio], primero por el borde de arriba o de abajo en el que está y luego por el lado. null: no hay.
Rect? huecoCerca(Size hoja, Rect sitio, bool Function(Rect) libre) {
  const m = 6.0, paso = 6.0;
  final l = <Rect>[
    for (var x = m; x + sitio.width <= hoja.width - m; x += paso) Rect.fromLTWH(x, sitio.top, sitio.width, sitio.height),
    if (sitio.left < hoja.width * 0.25 || sitio.right > hoja.width * 0.75)
      for (var y = m; y + sitio.height <= hoja.height - m; y += paso) Rect.fromLTWH(sitio.left, y, sitio.width, sitio.height),
  ]..sort((a, b) => (a.center - sitio.center).distanceSquared.compareTo((b.center - sitio.center).distanceSquared));
  return l.where(libre).firstOrNull;
}

/// Lo que mide un texto de una línea, con la letra de la aplicación.
Size medirTexto(BuildContext context, String texto, TextStyle estilo) {
  final p = TextPainter(text: TextSpan(text: texto, style: (Theme.of(context).textTheme.bodyMedium ?? const TextStyle()).merge(estilo)), textDirection: TextDirection.ltr, maxLines: 1)..layout();
  final s = p.size;
  p.dispose();
  return s;
}

/// El botón para volver a los menús. Si [tapa] algo de la música, a los pocos segundos se queda casi transparente.
class BotonMenus extends StatefulWidget {
  const BotonMenus({super.key, required this.tapa, required this.alTocar});
  final bool tapa;
  final VoidCallback alTocar;

  @override
  State<BotonMenus> createState() => _BotonMenusState();
}

class _BotonMenusState extends State<BotonMenus> {
  bool _tenue = false;
  late final _reloj = Timer(const Duration(milliseconds: 2500), () => setState(() => _tenue = true));

  @override
  void initState() {
    super.initState();
    _reloj.isActive;
  }

  @override
  void dispose() {
    _reloj.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
        opacity: _tenue && widget.tapa ? 0.25 : 1,
        duration: const Duration(milliseconds: 400),
        child: IconButton(
          tooltip: 'Enseñar los menús',
          style: IconButton.styleFrom(backgroundColor: const Color(0x66202423), foregroundColor: Colors.white),
          onPressed: widget.alTocar,
          icon: const Icon(Icons.fullscreen_exit),
        ),
      );
}

/// La barra de abajo para recorrer deprisa muchas páginas: al arrastrar se ven el número y la página en pequeño; al soltar, se va a ella.
class BarraPaginas extends StatefulWidget {
  const BarraPaginas({super.key, required this.doc, required this.pagina, required this.alIr, required this.alTocar, this.filtro});
  final Documento doc;
  final int pagina;
  final ValueChanged<int> alIr;

  /// Se está usando: que no se esconda todavía.
  final VoidCallback alTocar;
  final ColorFilter? filtro;

  static const alto = 52.0;

  @override
  State<BarraPaginas> createState() => _BarraPaginasState();
}

class _BarraPaginasState extends State<BarraPaginas> {
  int? _va;
  ui.Image? _foto;
  int _fotoDe = -1;
  Timer? _espera;

  @override
  void dispose() {
    _espera?.cancel();
    _foto?.dispose();
    super.dispose();
  }

  void _arrastra(double v) {
    final p = v.round();
    widget.alTocar();
    if (p == _va) return;
    setState(() => _va = p);
    // Solo cuando se para un momento: con prisa, basta el número.
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 90), () => unawaited(_fotografiar(p)));
  }

  Future<void> _fotografiar(int p) async {
    final t = widget.doc.tamano(p);
    const w = 360;
    try {
      final i = await widget.doc.dibujar(p, Offset.zero & t, w, math.max(1, (w * t.height / t.width).round()));
      if (!mounted || _va == null) return i.dispose();
      setState(() {
        _foto?.dispose();
        _foto = i;
        _fotoDe = p;
      });
    } catch (_) {
      // Sin la foto sigue el número.
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme, n = widget.doc.paginas, v = _va ?? widget.pagina;
    // En el móvil de pie, el sitio hace falta para la barra: a los extremos se llega arrastrando.
    final ancha = MediaQuery.sizeOf(context).width >= 480;
    final foto = _va != null && _foto != null && _fotoDe == _va ? _foto : null;
    return Column(children: [
      Expanded(
        child: IgnorePointer(
          child: _va == null
              ? null
              : Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Material(
                        elevation: 8,
                        color: c.surface,
                        borderRadius: BorderRadius.circular(14),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            // Siempre del mismo tamaño, para que no dé saltos mientras se arrastra.
                            SizedBox(
                              width: 180,
                              height: 240,
                              child: foto == null
                                  ? null
                                  : switch (widget.filtro) {
                                      final f? => ColorFiltered(colorFilter: f, child: RawImage(image: foto, fit: BoxFit.contain)),
                                      _ => RawImage(image: foto, fit: BoxFit.contain),
                                    },
                            ),
                            const SizedBox(height: 6),
                            Text('${v + 1}', style: Theme.of(context).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w700)),
                            Text('de $n', style: Theme.of(context).textTheme.titleMedium),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ),
      Material(
        color: c.surface.withValues(alpha: 0.94),
        child: SizedBox(
          height: BarraPaginas.alto,
          child: Row(children: [
            if (ancha) IconButton(tooltip: 'La primera', onPressed: v == 0 ? null : () => widget.alIr(0), icon: const Icon(Icons.first_page)),
            IconButton(tooltip: 'Una menos', onPressed: v == 0 ? null : () => widget.alIr(v - 1), icon: const Icon(Icons.remove)),
            Expanded(
              child: Slider(
                value: v.toDouble(),
                max: math.max(1, n - 1).toDouble(),
                semanticFormatterCallback: (x) => 'Página ${x.round() + 1}',
                onChangeStart: _arrastra,
                onChanged: _arrastra,
                onChangeEnd: (x) {
                  _espera?.cancel();
                  setState(() => _va = null);
                  widget.alIr(x.round());
                },
              ),
            ),
            SizedBox(width: 72, child: FittedBox(fit: BoxFit.scaleDown, child: Text('${v + 1} / $n', style: Theme.of(context).textTheme.titleMedium))),
            IconButton(tooltip: 'Una más', onPressed: v == n - 1 ? null : () => widget.alIr(v + 1), icon: const Icon(Icons.add)),
            if (ancha) IconButton(tooltip: 'La última', onPressed: v == n - 1 ? null : () => widget.alIr(n - 1), icon: const Icon(Icons.last_page)),
          ]),
        ),
      ),
    ]);
  }
}
