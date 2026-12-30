// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'ajustes.dart';
import 'movible.dart';

/// Las columnas de las listas de partituras, como en TotalTeca: se eligen, se ordenan arrastrando el título y se ensanchan
/// arrastrando la raya. [ancho], en una pantalla ancha; [justo], en un móvil.
enum Columna {
  nombre('Nombre', 0, 0),
  lugar('Carpeta', 200, 80),
  tipo('Tipo', 72, 54),
  tamano('Tamaño', 92, 90, derecha: true),
  fecha('Fecha', 104, 68, derecha: true),
  compositor('Autor', 140, 96, deFicha: true),
  instrumento('Instrumento', 120, 100, deFicha: true),
  genero('Estilo', 110, 74, deFicha: true),
  tonalidad('Tonalidad', 116, 86, deFicha: true),
  dificultad('Dificultad', 112, 86, deFicha: true),
  duracion('Duración', 100, 78, derecha: true, deFicha: true);

  const Columna(this.titulo, this.ancho, this.justo, {this.derecha = false, this.deFicha = false});
  final String titulo;
  final double ancho, justo;

  /// En una tabla, lo menos con lo que se lee: una fecha entera, o el título con la flecha del orden.
  double get estrecha => switch (this) { fecha => 86, _ => deFicha ? justo + 20 : justo };
  final bool derecha;

  /// Sale de lo apuntado en la ficha, no del archivo.
  final bool deFicha;
}

/// Lo que hay en cada lista antes de tocar nada. «Nombre» va siempre la primera y no se quita.
const columnasDe = {
  'carpeta': ([Columna.tipo, Columna.tamano, Columna.fecha, ..._deFicha], {..._deFicha}),
  'buscar': ([Columna.lugar, Columna.tipo, Columna.tamano, Columna.fecha, ..._deFicha], {..._deFicha}),
};
const _deFicha = [Columna.compositor, Columna.instrumento, Columna.genero, Columna.tonalidad, Columna.dificultad, Columna.duracion];

/// Cómo se han dejado las columnas de una lista.
class Disposicion {
  const Disposicion(this.orden, this.ocultas, [this.anchos = const {}]);
  factory Disposicion.normal(String lista) => Disposicion(columnasDe[lista]!.$1, columnasDe[lista]!.$2);

  final List<Columna> orden;
  final Set<Columna> ocultas;
  final Map<Columna, double> anchos;

  static const menor = 44.0, mayor = 600.0, nombreMenor = 190.0;

  List<Columna> get visibles => [for (final c in orden) if (!ocultas.contains(c)) c];
  double ancho(Columna c) => anchos[c] ?? c.ancho;

  /// Las que se ven, con su ancho. Si no caben, se estrechan todas: a los lados no hay que desplazarse.
  List<(Columna, double)> reparto(double disponible) {
    final l = visibles, suma = l.fold(0.0, (n, c) => n + ancho(c)), hay = disponible - nombreMenor;
    if (suma <= hay || suma == 0) return [for (final c in l) (c, ancho(c))];
    // Se quita primero lo que a cada una le sobra.
    double menos(Columna c) => ancho(c) < c.estrecha ? ancho(c) : c.estrecha;
    final justas = l.fold(0.0, (n, c) => n + menos(c));
    if (justas > hay) return [for (final c in l) (c, ancho(c) * (hay / suma).clamp(0.2, 1.0))];
    final k = (hay - justas) / (suma - justas);
    return [for (final c in l) (c, menos(c) + (ancho(c) - menos(c)) * k)];
  }

  /// Si caben en una tabla sin partir lo escrito. Si no, se ponen debajo del nombre, como en un móvil.
  bool cabe(double disponible) => visibles.fold(nombreMenor, (n, c) => n + c.estrecha) <= disponible;

  Disposicion ver(Columna c, bool si) => Disposicion(orden, si ? ({...ocultas}..remove(c)) : {...ocultas, c}, anchos);
  Disposicion con(Columna c, double ancho) => Disposicion(orden, ocultas, {...anchos, c: ancho.clamp(menor, mayor).toDouble()});

  /// [c], delante o detrás de [junto].
  Disposicion mover(Columna c, Columna junto, {required bool antes}) {
    if (c == junto || !orden.contains(c)) return this;
    final l = [...orden]..remove(c);
    // Delante de «Nombre» no va ninguna.
    final i = l.indexOf(junto);
    l.insert(i < 0 ? 0 : antes ? i : i + 1, c);
    return Disposicion(l, ocultas, anchos);
  }

  static Disposicion leer(String lista, Object? j) {
    final n = Disposicion.normal(lista), por = Columna.values.asNameMap();
    if (j is! Map) return n;
    List<Columna> de(Object? l) => [if (l is List) for (final x in l.toSet()) if (por[x] case final c? when n.orden.contains(c)) c];
    final orden = de(j['orden']);
    return Disposicion(
      // Las que se añadan en otra versión, al final y como vengan de fábrica.
      [...orden, for (final c in n.orden) if (!orden.contains(c)) c],
      {
        if (j['ocultas'] is List) ...de(j['ocultas']) else ...n.ocultas,
        for (final c in n.ocultas) if (!orden.contains(c)) c,
      },
      {
        if (j['anchos'] case final Map<dynamic, dynamic> m)
          for (final MapEntry(:key, :value) in m.entries)
            if ((por[key], value) case (final Columna c, final num v)) c: v.toDouble().clamp(menor, mayor).toDouble(),
      },
    );
  }

  Map<String, Object?> get json => {
        'orden': [for (final c in orden) c.name],
        'ocultas': [for (final c in ocultas) c.name],
        'anchos': {for (final MapEntry(:key, :value) in anchos.entries) key.name: value},
      };
}

/// Los títulos: tocar uno ordena por él y otra vez, al revés. Se arrastran para cambiarlos de sitio (con el dedo, manteniendo
/// antes) y la raya de la derecha los ensancha; dos toques en ella, a la medida de lo escrito.
class Titulos extends StatelessWidget {
  const Titulos(
      {super.key, required this.lista, required this.ajustes, required this.columnas, required this.orden, required this.alReves,
      required this.alOrdenar, this.textos});
  final String lista;
  final Ajustes ajustes;

  /// Las que se ven, con su ancho; sin «Nombre».
  final List<(Columna, double)> columnas;
  final Columna orden;
  final bool alReves;
  final ValueChanged<Columna> alOrdenar;

  /// Lo escrito en una columna, para ajustarla. null en un móvil: no se ensanchan.
  final Iterable<String> Function(Columna c)? textos;

  Disposicion get _d => ajustes.columnas(lista);

  void _ajustar(BuildContext context, Columna c) =>
      ajustes.ponerColumnas(lista, _d.con(c, anchoJusto(context, c, textos!(c))));

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    Widget titulo(Columna c, double? ancho) {
      final si = orden == c;
      final w = _Mover(
        lista: lista,
        columna: c,
        alSoltar: (x, antes) => ajustes.ponerColumnas(lista, _d.mover(x, c, antes: antes)),
        alMantener: () => elegirColumnas(context, ajustes, lista, textos: textos),
        child: InkWell(
          onTap: () => alOrdenar(c),
          child: Tooltip(
            message: 'Ordenar por ${c.titulo.toLowerCase()}',
            triggerMode: TooltipTriggerMode.manual,
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              alignment: c.derecha && textos != null ? Alignment.centerRight : Alignment.centerLeft,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(
                  child: Text(c.titulo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.textTheme.labelLarge?.copyWith(color: si ? t.colorScheme.primary : null)),
                ),
                if (si) Icon(alReves ? Icons.arrow_drop_down : Icons.arrow_drop_up, size: 20, color: t.colorScheme.primary),
              ]),
            ),
          ),
        ),
      );
      if (ancho == null) return Expanded(child: w);
      return SizedBox(
        width: ancho,
        height: 40,
        child: textos == null
            ? w
            : Stack(children: [
                Positioned.fill(child: w),
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: _Raya.zona,
                  // La raya es la izquierda de la columna: al llevarla hacia el nombre, crece.
                  child: _Raya(
                      ancho: ancho,
                      alCambiar: (x) => ajustes.ponerColumnas(lista, _d.con(c, x)),
                      alAjustar: () => _ajustar(context, c)),
                ),
              ]),
      );
    }

    return Row(children: [titulo(Columna.nombre, null), for (final (c, w) in columnas) titulo(c, w)]);
  }
}

/// Donde no caben los títulos: por cuál se ordena, y al tocarlo, los demás.
class OrdenarPor extends StatelessWidget {
  const OrdenarPor({super.key, required this.columnas, required this.orden, required this.alReves, required this.alOrdenar});
  final List<Columna> columnas;
  final Columna orden;
  final bool alReves;
  final ValueChanged<Columna> alOrdenar;

  @override
  Widget build(BuildContext context) => BotonMenu<Columna>(
        tooltip: 'Ordenar',
        onSelected: alOrdenar,
        itemBuilder: (_) => [
          for (final c in [Columna.nombre, ...columnas]) CheckedPopupMenuItem(value: c, checked: c == orden, child: Text(c.titulo)),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(alReves ? Icons.arrow_downward : Icons.arrow_upward, size: 16),
            const SizedBox(width: 4),
            Text(orden.titulo, style: Theme.of(context).textTheme.labelLarge),
          ]),
        ),
      );
}

double anchoJusto(BuildContext context, Columna c, Iterable<String> textos) {
  final t = Theme.of(context).textTheme, escala = MediaQuery.textScalerOf(context), gorda = MediaQuery.boldTextOf(context);
  double mide(String s, TextStyle? e) {
    final p = TextPainter(
        text: TextSpan(text: s, style: gorda ? e?.copyWith(fontWeight: FontWeight.bold) : e), textDirection: TextDirection.ltr, textScaler: escala, maxLines: 1)
      ..layout();
    final w = p.width;
    p.dispose();
    return w;
  }

  // Con sitio para la flecha del orden.
  var w = mide(c.titulo, t.labelLarge) + 22;
  for (final s in textos.toSet()) {
    final m = mide(s, t.bodySmall);
    if (m > w) w = m;
  }
  return w + 14;
}

class _Llevada {
  const _Llevada(this.lista, this.columna);
  final String lista;
  final Columna columna;
}

/// Un título que se puede llevar a otro sitio. «Nombre» no se mueve.
class _Mover extends StatefulWidget {
  const _Mover({required this.lista, required this.columna, required this.alSoltar, required this.alMantener, required this.child});
  final String lista;
  final Columna columna;
  final void Function(Columna c, bool antes) alSoltar;

  /// Con el dedo, mantener y soltar sin moverlo; con el ratón, el botón derecho.
  final VoidCallback alMantener;
  final Widget child;

  @override
  State<_Mover> createState() => _MoverState();
}

class _MoverState extends State<_Mover> {
  bool? _antes;
  Offset? _inicio;
  double _lejos = 0;
  bool get _fija => widget.columna == Columna.nombre;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final destino = DragTarget<_Llevada>(
      onWillAcceptWithDetails: (d) => d.data.lista == widget.lista && d.data.columna != widget.columna,
      onMove: (d) {
        final r = context.findRenderObject()! as RenderBox;
        final antes = !_fija && r.globalToLocal(d.offset).dx < r.size.width / 2;
        if (antes != _antes) setState(() => _antes = antes);
      },
      onLeave: (_) => setState(() => _antes = null),
      onAcceptWithDetails: (d) {
        final antes = _antes ?? !_fija;
        setState(() => _antes = null);
        widget.alSoltar(d.data.columna, antes);
      },
      builder: (context, l, _) => Stack(children: [
        widget.child,
        if (l.isNotEmpty && _antes != null)
          Positioned(
              top: 2, bottom: 2, left: _antes! ? 0 : null, right: _antes! ? null : 0, width: 3, child: ColoredBox(color: t.colorScheme.primary)),
      ]),
    );
    final conMenu = GestureDetector(onSecondaryTap: widget.alMantener, onLongPress: _fija ? widget.alMantener : null, child: destino);
    if (_fija) return conMenu;
    final data = _Llevada(widget.lista, widget.columna), mientras = Opacity(opacity: 0.4, child: widget.child);
    final va = Material(
      elevation: 4,
      color: t.colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(6),
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Text(widget.columna.titulo, style: t.textTheme.labelLarge)),
    );
    if (defaultTargetPlatform != TargetPlatform.android) {
      return Draggable<_Llevada>(
          data: data, axis: Axis.horizontal, dragAnchorStrategy: pointerDragAnchorStrategy, feedback: va, childWhenDragging: mientras, child: conMenu);
    }
    return Listener(
      onPointerDown: (d) {
        _inicio = d.position;
        _lejos = 0;
      },
      onPointerMove: (d) {
        final l = _inicio == null ? 0.0 : (d.position - _inicio!).distance;
        if (l > _lejos) _lejos = l;
      },
      child: LongPressDraggable<_Llevada>(
        data: data,
        axis: Axis.horizontal,
        delay: const Duration(milliseconds: 300),
        dragAnchorStrategy: pointerDragAnchorStrategy,
        feedback: va,
        childWhenDragging: mientras,
        onDragEnd: (d) => !d.wasAccepted && _lejos < 18 ? widget.alMantener() : null,
        child: destino,
      ),
    );
  }
}

/// Con los eventos del puntero, sin reconocedores: un temblor de un punto al tocar dos veces no cuenta como arrastre.
class _Raya extends StatefulWidget {
  const _Raya({required this.ancho, required this.alCambiar, required this.alAjustar});
  final double ancho;
  final ValueChanged<double> alCambiar;
  final VoidCallback alAjustar;
  static double get zona => defaultTargetPlatform == TargetPlatform.android ? 20 : 10;

  @override
  State<_Raya> createState() => _RayaState();
}

class _RayaState extends State<_Raya> {
  double? _x, _ancho;
  bool _movido = false;
  Duration? _ultimo;

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(EagerGestureRecognizer.new, (_) {}),
          },
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) {
              if (_ultimo case final u? when e.timeStamp - u <= const Duration(milliseconds: 500)) {
                _ultimo = null;
                _x = null;
                return widget.alAjustar();
              }
              _x = e.position.dx;
              _ancho = widget.ancho;
              _movido = false;
              _ultimo = e.timeStamp;
            },
            onPointerMove: (e) {
              final x = _x;
              if (x == null || !_movido && (e.position.dx - x).abs() < 5) return;
              _movido = true;
              _ultimo = null;
              widget.alCambiar(_ancho! - (e.position.dx - x));
            },
            onPointerUp: (_) => _x = null,
            onPointerCancel: (_) => _x = null,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(width: 1, margin: const EdgeInsets.symmetric(vertical: 8), color: Theme.of(context).colorScheme.outline),
            ),
          ),
        ),
      );
}

/// Qué columnas se ven y en qué orden. Se aplica al momento.
Future<void> elegirColumnas(BuildContext context, Ajustes ajustes, String lista, {Iterable<String> Function(Columna c)? textos}) =>
    dialogo<void>(
      context: context,
      builder: (d) => ListenableBuilder(
        listenable: ajustes,
        builder: (d, _) {
          final x = ajustes.columnas(lista), t = Theme.of(d), alto = MediaQuery.sizeOf(d).height;
          // En un móvil tumbado, los botones al lado y las filas más juntas: que no haya que desplazarse.
          final bajo = alto < 480;
          final fila = ((alto - (bajo ? 80 : 190)) / (x.orden.length + 1)).clamp(24.0, 46.0);
          void poner(Disposicion n) => ajustes.ponerColumnas(lista, n);
          void llevar(int i, int d) {
            final l = [...x.orden], c = l.removeAt(i);
            poner(Disposicion(l..insert(i + d, c), x.ocultas, x.anchos));
          }

          Widget boton(IconData i, String t, VoidCallback? f) => IconButton(
              tooltip: t, onPressed: f, icon: Icon(i, size: 20), padding: EdgeInsets.zero, constraints: BoxConstraints.tightFor(width: 38, height: fila),
              style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap));
          final botones = [
            TextButton(onPressed: () => poner(Disposicion.normal(lista)), child: const Text('Lo normal')),
            if (textos != null)
              TextButton(
                  onPressed: () => poner(x.visibles.fold(x, (n, c) => n.con(c, anchoJusto(context, c, textos(c))))),
                  child: const Text('Ajustar anchos')),
            FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Listo')),
          ];
          return AlertDialog(
            insetPadding: const EdgeInsets.all(12),
            titlePadding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: bajo ? 8 : 0),
            title: bajo ? null : const Text('Columnas'),
            content: SizedBox(
              width: bajo ? 340 + 170 : 340,
              height: fila * (x.orden.length + 1),
              child: Row(children: [
                Expanded(child: Column(children: [
                SizedBox(
                  height: fila,
                  child: Row(children: [
                    const SizedBox(width: 30),
                    const Checkbox(value: true, onChanged: null),
                    Expanded(child: Text('Nombre, siempre la primera', style: t.textTheme.bodyMedium)),
                  ]),
                ),
                Expanded(
                  child: ReorderableListView(
                    buildDefaultDragHandles: false,
                    physics: const NeverScrollableScrollPhysics(),
                    // ignore: deprecated_member_use
                    onReorder: (de, a) => llevar(de, (a > de ? a - 1 : a) - de),
                    children: [
                      for (final (i, c) in x.orden.indexed)
                        SizedBox(
                          key: ValueKey(c),
                          height: fila,
                          child: Row(children: [
                            ReorderableDragStartListener(
                                index: i, child: const SizedBox(width: 30, child: Center(child: Icon(Icons.drag_indicator, size: 22)))),
                            Checkbox(value: !x.ocultas.contains(c), onChanged: (v) => poner(x.ver(c, v!))),
                            Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => poner(x.ver(c, x.ocultas.contains(c))),
                                child: Align(alignment: Alignment.centerLeft, child: Text(c.titulo, style: t.textTheme.bodyLarge)),
                              ),
                            ),
                            boton(Icons.arrow_upward, 'Subir ${c.titulo}', i == 0 ? null : () => llevar(i, -1)),
                            boton(Icons.arrow_downward, 'Bajar ${c.titulo}', i == x.orden.length - 1 ? null : () => llevar(i, 1)),
                          ]),
                        ),
                    ],
                  ),
                ),
                ])),
                if (bajo)
                  SizedBox(
                    width: 170,
                    child: Column(children: [
                      Padding(padding: const EdgeInsets.only(top: 8), child: Text('Columnas', style: t.textTheme.titleLarge)),
                      const Spacer(),
                      for (final b in botones) Padding(padding: const EdgeInsets.only(bottom: 8), child: b),
                    ]),
                  ),
              ]),
            ),
            actionsPadding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            actions: bajo ? null : botones,
          );
        },
      ),
    );
