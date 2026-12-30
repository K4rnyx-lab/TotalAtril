// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'package:flutter/material.dart';

import 'dibujo.dart';
import 'movible.dart';

/// Las páginas en el orden en que se tocan, con repeticiones y saltos. Vacío: el de la partitura.
List<int> leerOrden(Object? j) => j is List ? [for (final x in j.take(ordenMayor)) if (x is int && x >= 0) x] : const [];
const ordenMayor = 500;

/// El puesto de la página [p] en [orden]: el más cercano a [cerca], y mejor hacia delante. -1 si no está.
int puestoDe(List<int> orden, int p, int cerca) {
  for (var i = cerca < 0 ? 0 : cerca; i < orden.length; i++) {
    if (orden[i] == p) return i;
  }
  return orden.lastIndexOf(p);
}

/// Se tocan los números en el orden en que se leen. null si se cancela; vacío, el de la partitura.
Future<List<int>?> pedirOrden(BuildContext context, int paginas, List<int> antes) => dialogo<List<int>>(
      context: context,
      builder: (d) {
        var l = [...antes];
        final baja = ScrollController();
        return StatefulBuilder(builder: (d, pon) {
          final t = Theme.of(d), bajo = MediaQuery.sizeOf(d).height < 520;
          void anadir(Iterable<int> x) {
            pon(() => l = [...l, ...x].take(ordenMayor).toList());
            WidgetsBinding.instance.addPostFrameCallback((_) => baja.hasClients ? baja.jumpTo(baja.position.maxScrollExtent) : null);
          }

          final puesto = Container(
            height: bajo ? 170 : 150,
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(border: Border.all(color: t.colorScheme.outline), borderRadius: BorderRadius.circular(12)),
            child: l.isEmpty
                ? Center(child: Text('Todas seguidas, como en la partitura.', textAlign: TextAlign.center, style: t.textTheme.bodyMedium))
                : SingleChildScrollView(
                    controller: baja,
                    child: Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final (i, p) in l.indexed)
                        InputChip(
                          key: ValueKey(i),
                          label: Text('${p + 1}'),
                          visualDensity: VisualDensity.compact,
                          // La que vuelve atrás o se salta algo se distingue.
                          backgroundColor: i > 0 && p != l[i - 1] + 1 ? t.colorScheme.secondaryContainer : null,
                          deleteButtonTooltipMessage: 'Quitar la ${p + 1} del puesto ${i + 1}',
                          onDeleted: () => pon(() => l = [...l]..removeAt(i)),
                        ),
                    ]),
                  ),
          );
          final numeros = ConstrainedBox(
            constraints: BoxConstraints(maxHeight: bajo ? 170 : 220),
            child: SingleChildScrollView(
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (var p = 0; p < paginas; p++)
                  SizedBox(
                    width: 50,
                    height: 44,
                    child: Tooltip(
                      message: 'Añadir la página ${p + 1}',
                      child: FilledButton.tonal(style: FilledButton.styleFrom(padding: EdgeInsets.zero), onPressed: () => anadir([p]), child: Text('${p + 1}')),
                    ),
                  ),
              ]),
            ),
          );
          final botones = Wrap(spacing: 4, children: [
            TextButton(onPressed: () => anadir([for (var p = 0; p < paginas; p++) p]), child: const Text('Añadir todas')),
            TextButton(onPressed: l.isEmpty ? null : () => pon(() => l = l.sublist(0, l.length - 1)), child: const Text('Quitar la última')),
          ]);
          final partes = [
            const Text('Toca las páginas en el orden en que se leen.'),
            const SizedBox(height: 8),
            numeros,
          ];
          Widget columna(List<Widget> x) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: x);
          return AlertDialog(
            insetPadding: bajo ? const EdgeInsets.all(8) : const EdgeInsets.all(20),
            titlePadding: bajo ? const EdgeInsets.fromLTRB(24, 12, 24, 0) : null,
            title: const Text('Repeticiones: orden de las páginas'),
            contentPadding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
            content: SizedBox(
              width: bajo ? 700 : 420,
              child: bajo
                  ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: columna(partes)),
                      const SizedBox(width: 16),
                      Expanded(child: columna([puesto, botones])),
                    ])
                  : columna([...partes, const SizedBox(height: 12), puesto, botones]),
            ),
            actionsPadding: bajo ? const EdgeInsets.fromLTRB(24, 0, 24, 10) : null,
            actions: [
              TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
              if (antes.isNotEmpty)
                TextButton(
                    onPressed: () async {
                      if (await confirmar(d, '¿Quitar este orden?', 'Las páginas pasarán seguidas, como en la partitura.', 'Quitar') && d.mounted) {
                        Navigator.pop(d, const <int>[]);
                      }
                    },
                    child: const Text('Quitar')),
              FilledButton(onPressed: l.isEmpty && antes.isNotEmpty ? null : () => Navigator.pop(d, l), child: const Text('Aceptar')),
            ],
          );
        });
      },
    );
