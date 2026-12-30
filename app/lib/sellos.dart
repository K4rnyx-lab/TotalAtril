// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:ui';

import 'figuras.dart';

part 'sellos_datos.dart';

/// Un signo musical para poner con un toque. Los [id] se guardan en los archivos: no se cambian.
class Sello {
  Sello(this.id, this.nombre, this.ancho, this.alto, this._dibujo);
  final String id, nombre;

  /// En espacios del pentagrama.
  final double ancho, alto;
  final String _dibujo;

  /// Los contornos, de 0 a 1 dentro de su recuadro.
  late final List<Camino> _caminos = () {
    final l = <Camino>[];
    for (final m in RegExp(r'([MLC])([^MLC]+)').allMatches(_dibujo)) {
      final n = [for (final x in m[2]!.split(' ')) double.parse(x)];
      final p = [for (var i = 0; i < n.length; i += 2) Offset(n[i], n[i + 1])];
      switch (m[1]) {
        case 'M':
          l.add(Camino(p.first, cerrado: true));
        case 'L':
          l.last.recta(p.first);
        default:
          l.last.curva(p[0], p[1], p[2]);
      }
    }
    return l;
  }();

  List<Camino> contornos(Offset a, Offset b) =>
      [for (final c in _caminos) c.pasar((p) => Offset(a.dx + (b.dx - a.dx) * p.dx, a.dy + (b.dy - a.dy) * p.dy))];

  /// Lo que ocupa centrado en [p], con los espacios del pentagrama de [espacio] puntos.
  Rect en(Offset p, double espacio) => Rect.fromCenter(center: p, width: ancho * espacio, height: alto * espacio);
}

final gruposSellos = <(String, List<Sello>)>[
  for (final (g, l) in _datos) (g, [for (final (id, n, w, h, d) in l) Sello(id, n, w, h, d)]),
];
final sellos = <String, Sello>{for (final (_, l) in gruposSellos) for (final s in l) s.id: s};
