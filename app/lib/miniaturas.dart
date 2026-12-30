// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'documento.dart';
import 'pintores.dart';
import 'trazos.dart';
import 'vista.dart';

/// Todas las páginas a la vista, con lo anotado. Devuelve la que se toca.
Future<int?> elegirPagina(BuildContext context, Documento doc, Anotaciones anotaciones, int actual, ColorFilter? papel) =>
    showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 1000),
      builder: (_) => FractionallySizedBox(
          heightFactor: 0.9, child: _Miniaturas(doc: doc, anotaciones: anotaciones, actual: actual, papel: papel)),
    );

class _Miniaturas extends StatefulWidget {
  const _Miniaturas({required this.doc, required this.anotaciones, required this.actual, required this.papel});
  final Documento doc;
  final Anotaciones anotaciones;
  final int actual;
  final ColorFilter? papel;

  @override
  State<_Miniaturas> createState() => _MiniaturasState();
}

class _MiniaturasState extends State<_Miniaturas> {
  static const _ancho = 170.0, _hueco = 12.0;
  ScrollController? _sitio;

  @override
  void dispose() {
    _sitio?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final columnas = ((c.maxWidth - _hueco) / (_ancho + _hueco)).ceil().clamp(2, 8);
        final w = (c.maxWidth - _hueco * (columnas + 1)) / columnas;
        final t = widget.doc.tamano(0);
        final alto = w * (t.height / t.width).clamp(0.5, 1.6) + 26;
        // La página en la que se está sale ya a la vista.
        _sitio ??= ScrollController(
            initialScrollOffset: ((widget.actual ~/ columnas) * (alto + _hueco) - c.maxHeight / 3).clamp(0, double.infinity));
        return GridView.builder(
          controller: _sitio,
          padding: const EdgeInsets.fromLTRB(_hueco, 0, _hueco, _hueco),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columnas, mainAxisExtent: alto, mainAxisSpacing: _hueco, crossAxisSpacing: _hueco),
          itemCount: widget.doc.paginas,
          itemBuilder: (_, i) => _Miniatura(
              doc: widget.doc, anotaciones: widget.anotaciones, pagina: i, actual: i == widget.actual, papel: widget.papel),
        );
      });
}

class _Miniatura extends StatefulWidget {
  const _Miniatura(
      {required this.doc, required this.anotaciones, required this.pagina, required this.actual, required this.papel});
  final Documento doc;
  final Anotaciones anotaciones;
  final int pagina;
  final bool actual;
  final ColorFilter? papel;

  @override
  State<_Miniatura> createState() => _MiniaturaState();
}

class _MiniaturaState extends State<_Miniatura> {
  final _lienzo = Lienzo();
  ui.Image? _imagen;
  Size? _hecha;

  @override
  void dispose() {
    _imagen?.dispose();
    _lienzo.dispose();
    super.dispose();
  }

  Future<void> _dibujar(Size s, double dpr) async {
    if (_hecha == s) return;
    _hecha = s;
    final t = widget.doc.tamano(widget.pagina);
    try {
      final i = await widget.doc.dibujar(widget.pagina, Offset.zero & t, (s.width * dpr).round(), (s.height * dpr).round());
      if (!mounted) return i.dispose();
      setState(() {
        _imagen?.dispose();
        _imagen = i;
        _lienzo
          ..imagen = i
          ..encaje = Encaje(Offset.zero & t, Offset.zero & s);
      });
    } catch (_) {
      // Se queda en blanco: al ir a ella ya dirá qué pasa.
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme, t = widget.doc.tamano(widget.pagina);
    return Semantics(
      button: true,
      label: 'Página ${widget.pagina + 1}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => Navigator.pop(context, widget.pagina),
        child: Column(children: [
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: t.width / t.height,
                child: Container(
                  decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: widget.actual ? c.primary : c.outlineVariant, width: widget.actual ? 3 : 1)),
                  child: LayoutBuilder(builder: (context, z) {
                    _dibujar(z.biggest, MediaQuery.devicePixelRatioOf(context));
                    if (_imagen == null) return const SizedBox();
                    final w = CustomPaint(
                      size: z.biggest,
                      painter: PintorHoja(_lienzo),
                      foregroundPainter: PintorTrazos(_lienzo, () => widget.anotaciones.dePagina(widget.pagina)),
                    );
                    return widget.papel == null ? w : ColorFiltered(colorFilter: widget.papel!, child: w);
                  }),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('${widget.pagina + 1}',
                style: TextStyle(fontWeight: widget.actual ? FontWeight.bold : null, color: widget.actual ? c.primary : null)),
          ),
        ]),
      ),
    );
  }
}
