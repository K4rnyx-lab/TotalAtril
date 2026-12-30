// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'movible.dart';

/// Reparte la pantalla entre el aparato y sus mandos. Se ve todo a la vez: nada se desplaza ni cambia de sitio.
class Mesa extends StatelessWidget {
  const Mesa({super.key, required this.aparato, required this.mandos, this.bajo, this.parte = 0.55});
  final Widget aparato, mandos;

  /// Pegado al aparato, también con la pantalla tumbada.
  final Widget? bajo;

  /// Lo más que ocupan los mandos con la pantalla de pie.
  final double parte;

  /// Lo que no cabe se encoge entero, en vez de cortarse.
  static Widget encajar(Widget w, double ancho, {double? hasta}) => SizedBox(
        // Con sitio de sobra, los mandos crecen un poco.
        width: hasta == null ? null : math.min(hasta, ancho * 1.35),
        child: FittedBox(
          fit: hasta == null ? BoxFit.scaleDown : BoxFit.contain,
          child: SizedBox(width: ancho, child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.35, child: w)),
        ),
      );

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: LayoutBuilder(builder: (context, c) {
          final debajo = [
            if (bajo case final b?) ...[const SizedBox(height: 6), encajar(b, 336)],
          ];
          if (c.maxWidth > c.maxHeight * 1.15) {
            return Row(children: [
              Expanded(child: Column(children: [Expanded(child: aparato), ...debajo])),
              const SizedBox(width: 14),
              Expanded(child: Center(child: encajar(mandos, (c.maxWidth / 2 - 7).clamp(336, 440), hasta: c.maxWidth / 2 - 7))),
            ]);
          }
          return Column(children: [
            Expanded(child: aparato),
            ...debajo,
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: c.maxHeight * parte),
              child: encajar(mandos, math.max(336, math.min(c.maxWidth, 480)), hasta: c.maxWidth),
            ),
          ]);
        }),
      );
}

/// Una ventana con todo a la vista.
Future<T?> ventana<T>(BuildContext context, String titulo, WidgetBuilder dentro, {double ancho = 420}) => dialogo<T>(
      context: context,
      builder: (context) {
        final z = MediaQuery.sizeOf(context);
        return Dialog(
          insetPadding: const EdgeInsets.all(12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(titulo, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
              const SizedBox(height: 10),
              Flexible(child: Mesa.encajar(Builder(builder: dentro), math.min(ancho, z.width - 56))),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cerrar')),
              ),
            ]),
          ),
        );
      },
    );

/// El nombre de un botón partido: si no cabe se encoge, no se corta.
Widget rotulo(String x) => FittedBox(fit: BoxFit.scaleDown, child: Text(x, softWrap: false));

/// Fichas para elegir una.
Widget fichas<T>(T valor, List<(T, String)> l, void Function(T) f) => Wrap(spacing: 6, runSpacing: 4, alignment: WrapAlignment.center, children: [
      for (final (v, t) in l)
        ChoiceChip(
            label: Text(t), selected: v == valor, showCheckmark: false, visualDensity: VisualDensity.compact, onSelected: (_) => f(v)),
    ]);

/// Lo elegido, con su título. Al tocarlo salen todas las opciones juntas, sin lista que haya que correr.
class Elegir<T> extends StatelessWidget {
  const Elegir(this.titulo, this.valor, this.opciones, this.alElegir, {super.key, this.texto});
  final String titulo;
  final T valor;
  final List<(T, String)> opciones;
  final void Function(T) alElegir;

  /// Lo que se lee sin abrirlo, si es más corto que la opción.
  final String? texto;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => ventana<void>(
            context,
            titulo,
            (context) => fichas<T>(valor, opciones, (v) {
                  Navigator.pop(context);
                  alElegir(v);
                })),
        child: InputDecorator(
          decoration: InputDecoration(
              labelText: titulo, border: const OutlineInputBorder(), isDense: true, contentPadding: const EdgeInsets.fromLTRB(10, 9, 4, 9)),
          child: Row(children: [
            Expanded(
                child: Text(texto ?? opciones.firstWhere((o) => o.$1 == valor, orElse: () => opciones.first).$2,
                    maxLines: 1, overflow: TextOverflow.ellipsis)),
            const Icon(Icons.arrow_drop_down, size: 20),
          ]),
        ),
      );
}
