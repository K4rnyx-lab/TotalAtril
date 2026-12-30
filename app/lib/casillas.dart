// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'package:flutter/material.dart';

import 'ajustes.dart';
import 'dibujo.dart';

/// Lo que va delante de cada archivo de una lista. Con las casillas siempre a la vista, la casilla y su dibujo; si no, solo el dibujo,
/// y al empezar a elegir (dejando pulsado uno) la casilla sale en su sitio: nada se mueve.
class Casilla extends StatelessWidget {
  const Casilla(this.dibujo, {super.key, required this.siempre, required this.eligiendo, required this.elegida, required this.alTocar});
  final String dibujo;
  final bool siempre, eligiendo, elegida;

  /// null en lo que no se puede elegir, como una carpeta.
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final f = alTocar, casilla = Checkbox(value: elegida, onChanged: f == null ? null : (_) => f());
    return siempre
        ? Row(mainAxisSize: MainAxisSize.min, children: [
            f == null ? const SizedBox(width: 48) : casilla,
            Dibujo(dibujo),
            const SizedBox(width: 10),
          ])
        : SizedBox(width: 48, child: Center(child: f != null && eligiendo ? casilla : Dibujo(dibujo)));
  }
}

/// Pone o quita las casillas de todas las listas.
class BotonCasillas extends StatelessWidget {
  const BotonCasillas(this.ajustes, {super.key});
  final Ajustes ajustes;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: ajustes.casillas ? 'Esconder las casillas' : 'Poner las casillas',
        isSelected: ajustes.casillas,
        icon: const Icon(Icons.check_box_outlined),
        selectedIcon: const Icon(Icons.check_box),
        onPressed: () => ajustes.casillas = !ajustes.casillas,
      );
}

/// «3 elegidas · 1,2 MB», con su ✕ para soltarlas todas.
class CuantasElegidas extends StatelessWidget {
  const CuantasElegidas(this.texto, {super.key, required this.quitar});
  final String texto;
  final VoidCallback quitar;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(tooltip: 'Nada elegido', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close), onPressed: quitar),
        Flexible(child: Text(texto)),
      ]);
}
