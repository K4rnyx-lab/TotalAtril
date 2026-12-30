// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'package:flutter/material.dart';

import 'dibujo.dart';
import 'fondos.dart';

/// Los sitios de la aplicación a los que se va con un botón grande.
enum Apartado {
  inicio('Inicio', 'house'),
  buscar('Buscar', 'magnifying_glass_tilted_left'),
  lector('Atril', 'atril'),
  apuntes('Notas', 'notas'),
  metronomo('Metrónomo', 'metronomo'),
  afinador('Afinador', 'afinador'),
  notas('De oído', 'de_oido'),
  audio('Audio', 'audio'),
  decibelios('Decibelios', 'studio_microphone'),

  /// Los cinco anteriores en un solo botón, donde no caben todos.
  musica('Kit musical', 'diapason'),
  ajustes('Ajustes', 'artist_palette'),
  ayuda('Ayuda', 'red_question_mark'),

  /// Ajustes y Ayuda en el móvil, como en TotalTeca.
  mas('Más', 'mas');

  const Apartado(this.nombre, this.dibujo);
  final String nombre, dibujo;

  bool get esMusica => index >= metronomo.index && index <= decibelios.index;
}

/// Pone los botones de los apartados junto a una pantalla: a la izquierda si es apaisada, como en TotalTeca; de pie, arriba si es grande y abajo en el móvil.
class ConApartados extends StatefulWidget {
  const ConApartados({super.key, required this.actual, required this.ir, required this.child, this.enInicio = true});
  final Apartado actual;

  /// false: una carpeta o una colección, que son de Inicio pero desde ellas se vuelve a él.
  final bool enInicio;
  final ValueChanged<Apartado> ir;
  final Widget child;

  @override
  State<ConApartados> createState() => _ConApartadosState();
}

class _ConApartadosState extends State<ConApartados> {
  // Al girar cambia de sitio, sin perder lo que se estaba haciendo.
  final _dentro = GlobalKey();

  Future<void> _mas() async {
    final a = await showModalBottomSheet<Apartado>(
      context: context,
      showDragHandle: true,
      builder: (h) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final a in const [Apartado.ajustes, Apartado.ayuda]) ListTile(leading: Dibujo(a.dibujo), title: Text(a.nombre), onTap: () => Navigator.pop(h, a)),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (a != null && mounted) widget.ir(a);
  }

  @override
  Widget build(BuildContext context) {
    final m = MediaQuery.of(context), z = m.size;
    final grande = z.width >= 700 && z.height >= 560, lado = z.width > z.height, arriba = grande && !lado;
    final escribiendo = !arriba && m.viewInsets.bottom > 0;
    // En Inicio luce más; en las listas se tapa para que se lea bien.
    final hijo = KeyedSubtree(
        key: _dentro, child: SobreFondo(velo: widget.actual == Apartado.inicio && widget.enInicio ? 0.12 : 0.82, child: widget.child));
    if (escribiendo) return hijo;
    final sitio = lado && grande ? 84.0 : arriba || lado ? 72.0 : 64.0;
    final grupos = grande
        ? const [
            [Apartado.inicio, Apartado.buscar, Apartado.lector, Apartado.apuntes],
            [Apartado.metronomo, Apartado.afinador, Apartado.notas, Apartado.audio, Apartado.decibelios],
            [Apartado.ajustes, Apartado.ayuda],
          ]
        : widget.actual.esMusica
            ? const [
                [Apartado.inicio, Apartado.lector],
                [Apartado.metronomo, Apartado.afinador, Apartado.notas, Apartado.audio, Apartado.decibelios],
              ]
            : const [
                [Apartado.inicio, Apartado.buscar, Apartado.lector, Apartado.apuntes, Apartado.musica, Apartado.mas],
              ];
    final c = Theme.of(context).colorScheme, oscuro = c.brightness == Brightness.dark;
    final fondo = oscuro ? c.primaryContainer : c.primary, frente = oscuro ? c.onPrimaryContainer : c.onPrimary;
    Widget grupo(List<Apartado> g) => DecoratedBox(
          decoration: BoxDecoration(color: frente.withAlpha(0x1c), borderRadius: BorderRadius.circular(10)),
          child: Flex(direction: lado ? Axis.vertical : Axis.horizontal, children: [
            for (final a in g)
              Expanded(child: _Boton(a, a == widget.actual, frente, a == widget.actual && !a.esMusica && widget.enInicio ? null : a == Apartado.mas ? _mas : () => widget.ir(a))),
          ]),
        );
    final barra = Material(
      color: fondo,
      child: SafeArea(
        top: arriba || lado,
        bottom: !arriba,
        right: !lado,
        child: SizedBox(
          width: lado ? sitio : null,
          height: lado ? null : sitio,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Flex(direction: lado ? Axis.vertical : Axis.horizontal, children: [
              for (final (i, g) in grupos.indexed) ...[
                if (i > 0) const SizedBox(width: 8, height: 6),
                Expanded(flex: g.length, child: grupo(g)),
              ],
            ]),
          ),
        ),
      ),
    );
    final p = m.padding;
    final resto = MediaQuery(
      // Lo que tapa la barra ya no es cosa de la pantalla.
      data: m
          .copyWith(size: lado ? Size(z.width - sitio - p.left, z.height) : Size(z.width, z.height - sitio - (arriba ? p.top : p.bottom)))
          .removePadding(removeTop: arriba, removeBottom: !arriba && !lado, removeLeft: lado)
          .removeViewPadding(removeTop: arriba, removeBottom: !arriba && !lado, removeLeft: lado),
      child: hijo,
    );
    return Flex(direction: lado ? Axis.horizontal : Axis.vertical, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (arriba || lado) barra,
      Expanded(child: resto),
      if (!arriba && !lado) barra,
    ]);
  }
}

class _Boton extends StatelessWidget {
  const _Boton(this.a, this.puesto, this.frente, this.f);
  final Apartado a;
  final bool puesto;
  final Color frente;
  final VoidCallback? f;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: puesto,
        child: Tooltip(
          message: a == Apartado.notas ? 'De oído: una nota para afinar o cantar' : a.nombre,
          excludeFromSemantics: true,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: f,
              child: DecoratedBox(
                decoration: BoxDecoration(color: puesto ? frente.withAlpha(0x38) : null, borderRadius: BorderRadius.circular(10)),
                child: Column(children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(3, 4, 3, 0),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            IconTheme.merge(data: IconThemeData(color: frente), child: Dibujo(a.dibujo, tamano: 28)),
                            const SizedBox(height: 2),
                            Text(a.nombre, softWrap: false, style: TextStyle(color: frente, fontSize: 12, fontWeight: FontWeight.w600)),
                          ]),
                        ),
                      ),
                    ),
                  ),
                  // La raya ámbar de TotalTeca, en el que se está.
                  Container(
                      height: 3, width: 34, margin: const EdgeInsets.only(bottom: 2), color: puesto ? const Color(0xfff59e0b) : Colors.transparent),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// Un botón grande suelto, con su dibujo encima del nombre.
class BotonGrande extends StatelessWidget {
  const BotonGrande(this.dibujo, this.nombre, this.f, {super.key, this.tooltip});
  final String dibujo, nombre;
  final String? tooltip;
  final VoidCallback f;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip ?? nombre,
      child: Material(
        color: c.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: f,
          child: SizedBox(
            width: 84,
            height: 78,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Dibujo(dibujo, tamano: 34),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(nombre, softWrap: false, style: Theme.of(context).textTheme.labelLarge)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
