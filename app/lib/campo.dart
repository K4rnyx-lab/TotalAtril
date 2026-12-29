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
    final t = Theme.of(context), c = t.colorScheme, no = alElegir == null;
    final dentro = Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
          color: c.surfaceContainerLow, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.outlineVariant)),
      child: Row(children: [
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.labelSmall?.copyWith(color: c.onSurfaceVariant)),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(valor, maxLines: 1, style: t.textTheme.titleSmall)),
          ]),
        ),
        if (!no) Icon(Icons.arrow_drop_down, color: c.onSurfaceVariant),
      ]),
    );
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
