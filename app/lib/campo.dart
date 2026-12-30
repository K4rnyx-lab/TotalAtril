// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'package:flutter/material.dart';

import 'movible.dart';

/// Una opción que siempre ocupa lo mismo: su título, lo elegido y, al tocarla, el menú con (valor, nombre, explicación).
/// Sin [alElegir], apagada.
class Campo<T> extends StatelessWidget {
  const Campo(this.titulo, this.valor, this.opciones, this.actual, this.alElegir, {super.key});
  final String titulo, valor;
  final List<(T, String, String)> opciones;
  final T actual;
  final ValueChanged<T>? alElegir;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), no = alElegir == null;
    final dentro = CajaCampo(titulo, valor, flecha: !no);
    if (no) return Opacity(opacity: 0.5, child: dentro);
    return BotonMenu<T>(
      tooltip: titulo,
      onSelected: alElegir!,
      itemBuilder: (_) => [
        for (final (v, n, ayuda) in opciones)
          CheckedPopupMenuItem(
            value: v,
            height: ayuda.isEmpty ? 44 : 54,
            checked: v == actual,
            child: ayuda.isEmpty
                ? Text(n)
                : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(n),
                    Text(ayuda, style: t.textTheme.bodySmall),
                  ]),
          ),
      ],
      child: dentro,
    );
  }
}

/// Solo el recuadro: el título, pequeño, y debajo lo elegido.
class CajaCampo extends StatelessWidget {
  const CajaCampo(this.titulo, this.valor, {super.key, this.flecha = true, this.delante});
  final String titulo, valor;
  final bool flecha;
  final Widget? delante;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), c = t.colorScheme;
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
          color: c.surfaceContainerLow, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.outlineVariant)),
      child: Row(children: [
        if (delante case final d?) ...[d, const SizedBox(width: 8)],
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.labelSmall?.copyWith(color: c.onSurfaceVariant)),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(valor, maxLines: 1, style: t.textTheme.titleSmall)),
          ]),
        ),
        if (flecha) Icon(Icons.arrow_drop_down, color: c.onSurfaceVariant),
      ]),
    );
  }
}
