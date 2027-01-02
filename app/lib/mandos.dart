// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ajustes.dart';
import 'archivos.dart';
import 'dibujo.dart';
import 'movible.dart';
import 'panel_metronomo.dart' show listaConTitulo;

/// Lo que se puede hacer con un toque en el bloqueo de concierto o con un pedal.
enum Accion {
  nada('Nada', Icons.block),
  anterior('Página anterior', Icons.chevron_left),
  siguiente('Página siguiente', Icons.chevron_right),
  primera('Primera página', Icons.first_page),
  ultima('Última página', Icons.last_page),
  elegir('Elegir página', Icons.grid_view),
  metronomo('Metrónomo', Icons.av_timer),
  salto('Seguir el salto', Icons.repeat),
  piezaAnterior('Pieza anterior', Icons.skip_previous),
  piezaSiguiente('Pieza siguiente', Icons.skip_next);

  const Accion(this.nombre, this.icono);
  final String nombre;
  final IconData icono;
}

// ---- Pedal ------------------------------------------------------------------

/// Las teclas que mandan los pedales sin configurar nada.
final _atras = {
  LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.pageUp, LogicalKeyboardKey.backspace, //
};
final _adelante = {
  LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.pageDown, //
  LogicalKeyboardKey.space, LogicalKeyboardKey.enter, LogicalKeyboardKey.numpadEnter,
};

/// Un pedal: la tecla que manda (null, las de siempre) y lo que hace.
class Pedal {
  const Pedal(this.accion, {this.tecla, this.nombre = ''});
  final Accion accion;
  final int? tecla;
  final String nombre;

  static Pedal leer(Object? j, Pedal si) => j is! Map
      ? si
      : Pedal(Accion.values.asNameMap()[j['accion']] ?? si.accion,
          tecla: j['tecla'] is int ? j['tecla'] as int : null, nombre: j['nombre'] is String ? j['nombre'] as String : '');
  Map<String, Object?> get json => {'accion': accion.name, 'tecla': ?tecla, if (tecla != null) 'nombre': nombre};

  Pedal con(Accion a) => Pedal(a, tecla: tecla, nombre: nombre);
}

/// Los dos pedales. Funcionan como un teclado, así que vale cualquiera.
class Pedales {
  const Pedales([this.izquierdo = _izq, this.derecho = _der]);
  final Pedal izquierdo, derecho;
  static const _izq = Pedal(Accion.anterior), _der = Pedal(Accion.siguiente);

  static Pedales leer(Object? j) => j is! Map ? const Pedales() : Pedales(Pedal.leer(j['izquierdo'], _izq), Pedal.leer(j['derecho'], _der));
  Map<String, Object?> get json => {'izquierdo': izquierdo.json, 'derecho': derecho.json};

  bool get deFabrica => mapEquals(izquierdo.json, _izq.json) && mapEquals(derecho.json, _der.json);
  Pedal operator [](bool derecha) => derecha ? derecho : izquierdo;
  Pedales con(bool derecha, Pedal p) {
    // La misma tecla no puede ser de los dos.
    Pedal otro(Pedal o) => p.tecla != null && o.tecla == p.tecla ? Pedal(o.accion) : o;
    return derecha ? Pedales(otro(izquierdo), p) : Pedales(p, otro(derecho));
  }

  /// Cuál es el de esta tecla: true, el derecho. null si no es de ninguno.
  bool? cual(LogicalKeyboardKey k) {
    if (derecho.tecla == k.keyId) return true;
    if (izquierdo.tecla == k.keyId) return false;
    if (derecho.tecla == null && _adelante.contains(k)) return true;
    if (izquierdo.tecla == null && _atras.contains(k)) return false;
    return null;
  }

  Accion? accion(LogicalKeyboardKey k) => switch (cual(k)) {
        final bool d => this[d].accion,
        // Con el pedal en otras teclas, las del teclado siguen pasando página.
        null => _adelante.contains(k) ? Accion.siguiente : _atras.contains(k) ? Accion.anterior : null,
      };

  /// Se le ha enseñado: también si es el volumen, que si no cambiaría.
  bool aprendida(LogicalKeyboardKey k) => derecho.tecla == k.keyId || izquierdo.tecla == k.keyId;
}

/// El nombre de una tecla, en castellano si es de las corrientes.
String nombreTecla(LogicalKeyboardKey k) =>
    {
      LogicalKeyboardKey.arrowLeft: 'Flecha izquierda',
      LogicalKeyboardKey.arrowRight: 'Flecha derecha',
      LogicalKeyboardKey.arrowUp: 'Flecha arriba',
      LogicalKeyboardKey.arrowDown: 'Flecha abajo',
      LogicalKeyboardKey.pageUp: 'Retroceder página',
      LogicalKeyboardKey.pageDown: 'Avanzar página',
      LogicalKeyboardKey.space: 'Espacio',
      LogicalKeyboardKey.enter: 'Intro',
      LogicalKeyboardKey.numpadEnter: 'Intro',
      LogicalKeyboardKey.backspace: 'Retroceso',
      LogicalKeyboardKey.tab: 'Tabulador',
      LogicalKeyboardKey.home: 'Inicio',
      LogicalKeyboardKey.end: 'Fin',
      LogicalKeyboardKey.audioVolumeUp: 'Subir volumen',
      LogicalKeyboardKey.audioVolumeDown: 'Bajar volumen',
      LogicalKeyboardKey.mediaPlayPause: 'Reproducir',
      LogicalKeyboardKey.mediaTrackNext: 'Pista siguiente',
      LogicalKeyboardKey.mediaTrackPrevious: 'Pista anterior',
    }[k] ??
    (k.keyLabel.trim().isEmpty ? 'Tecla ${k.keyId.toRadixString(16)}' : k.keyLabel);

Future<void> configurarPedal(BuildContext context, Ajustes ajustes, Archivos archivos) =>
    dialogo<void>(context: context, builder: (_) => _DialogoPedal(ajustes, archivos));

class _DialogoPedal extends StatefulWidget {
  const _DialogoPedal(this.ajustes, this.archivos);
  final Ajustes ajustes;
  final Archivos archivos;

  @override
  State<_DialogoPedal> createState() => _DialogoPedalState();
}

class _DialogoPedalState extends State<_DialogoPedal> {
  bool? _aprende; // el que espera su tecla
  bool? _pisado; // el que se enciende
  Timer? _apagar;
  static const _pide = 'Pisa el pedal: aquí se enciende el suyo.';
  String _dice = _pide;

  @override
  void dispose() {
    _apagar?.cancel();
    super.dispose();
  }

  KeyEventResult _tecla(FocusNode n, KeyEvent e) {
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.goBack) return KeyEventResult.ignored;
    if (e is! KeyDownEvent) return KeyEventResult.handled;
    final a = widget.ajustes, x = nombreTecla(k);
    setState(() {
      if (_aprende case final d?) {
        a.pedales = a.pedales.con(d, Pedal(a.pedales[d].accion, tecla: k.keyId, nombre: x));
        _aprende = null;
      }
      _pisado = a.pedales.cual(k);
      _dice = switch (_pisado) {
        final bool d => 'Manda «$x»: ${a.pedales[d].accion.nombre.toLowerCase()}.',
        null => 'Manda «$x», que aún no es de ninguno. Toca en el dibujo el pedal que has pisado y vuelve a pisarlo.',
      };
    });
    _apagar?.cancel();
    _apagar = Timer(const Duration(milliseconds: 900), () => mounted ? setState(() => _pisado = null) : null);
    return KeyEventResult.handled;
  }

  void _ensenar(bool d) => setState(() {
        _aprende = _aprende == d ? null : d;
        _dice = _aprende == null ? _pide : 'Pisa ahora el pedal ${d ? 'derecho' : 'izquierdo'}.';
      });

  Widget _pedal(bool d) {
    final p = widget.ajustes.pedales[d], espera = _aprende == d, luce = _pisado == d;
    return Semantics(
      button: true,
      label: 'Pedal ${d ? 'derecho' : 'izquierdo'}',
      child: Material(
        color: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(width: 3, color: espera ? const Color(0xffffb300) : luce ? const Color(0xff2bff7a) : const Color(0xff4a5054))),
        child: InkWell(
          canRequestFocus: false,
          onTap: () => _ensenar(d),
          child: Ink(
            width: 160,
            height: 112,
            decoration: const BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xff3b4145), Color(0xff1c2022)])),
            child: Stack(children: [
              for (var i = 0; i < 6; i++)
                Positioned(left: 12, right: 12, bottom: 10.0 + i * 7, child: Container(height: 2, color: const Color(0x33ffffff))),
              Positioned(
                top: 10,
                right: 12,
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: espera ? const Color(0xffffb300) : luce ? const Color(0xff2bff7a) : const Color(0xff202423),
                    border: Border.all(color: Colors.white24),
                    boxShadow: [if (luce || espera) BoxShadow(color: luce ? const Color(0xaa2bff7a) : const Color(0xaaffb300), blurRadius: 12, spreadRadius: 2)],
                  ),
                ),
              ),
              Positioned(
                left: 12,
                right: 32,
                top: 8,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(d ? 'Derecho' : 'Izquierdo', style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 2),
                  SizedBox(
                    height: 18,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(espera ? 'Esperando…' : p.tecla == null ? 'Las teclas de siempre' : p.nombre,
                          style: const TextStyle(color: Color(0xffd5dbde), fontSize: 13)),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.ajustes, t = Theme.of(context).textTheme;
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: Focus(
        autofocus: true,
        onKeyEvent: _tecla,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: _enColumnas(context, [
              Text('Pedal Bluetooth', style: t.titleLarge),
              const SizedBox(height: 8),
              Row(children: [
                const Expanded(child: Text('Primero, empareja el pedal con el aparato, como un teclado.')),
                if (widget.archivos.puedeBluetooth)
                  TextButton.icon(
                      onPressed: () => unawaited(widget.archivos.bluetooth()),
                      icon: const Icon(Icons.bluetooth),
                      label: const Text('Emparejar')),
              ]),
              const SizedBox(height: 8),
              // Siempre del mismo alto: al pisar no se mueve nada.
              SizedBox(
                height: 60,
                child: Center(child: Text(_dice, textAlign: TextAlign.center, maxLines: 3, style: t.titleSmall)),
              ),
              const SizedBox(height: 6),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [_pedal(false), _pedal(true)]),
              const SizedBox(height: 14),
            ], [
              for (final d in const [false, true]) ...[
                listaConTitulo<Accion>('El ${d ? 'derecho' : 'izquierdo'}', a.pedales[d].accion, [for (final x in Accion.values) (x, x.nombre)],
                    (x) => setState(() => a.pedales = a.pedales.con(d, a.pedales[d].con(x)))),
                const SizedBox(height: 10),
              ],
              Text('Si no responde, toca su dibujo y písalo: la aplicación aprende su tecla.',
                  textAlign: TextAlign.center, style: t.bodySmall),
              const SizedBox(height: 10),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                TextButton(
                    onPressed: a.pedales.deFabrica
                        ? null
                        : () async {
                            if (!await confirmar(context, '¿Dejar el pedal como de fábrica?',
                                'Se olvidan las teclas aprendidas y lo que hace cada pedal.', 'Como de fábrica')) {
                              return;
                            }
                            if (mounted) setState(() => a.pedales = const Pedales());
                          },
                    child: const Text('Como de fábrica')),
                FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Hecho')),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Una columna o, con el móvil tumbado, dos.
Widget _enColumnas(BuildContext context, List<Widget> a, List<Widget> b) {
  Widget columna(List<Widget> l) => SizedBox(width: 336, child: Column(mainAxisSize: MainAxisSize.min, children: l));
  return MediaQuery.sizeOf(context).height < 520
      ? Row(mainAxisSize: MainAxisSize.min, children: [columna(a), const SizedBox(width: 24), columna(b)])
      : columna([...a, ...b]);
}

// ---- Bloqueo de concierto ---------------------------------------------------

/// Lo que hace cada una de las nueve partes de la pantalla, por filas.
class Zonas {
  const Zonas([this.l = _lados]);
  final List<Accion> l;

  static const _a = Accion.anterior, _s = Accion.siguiente, _e = Accion.elegir, _n = Accion.nada;
  static const _lados = [_a, _e, _s, _a, _n, _s, _a, _n, _s];
  static const preparadas = [
    ('A los lados', Zonas(_lados)),
    ('Arriba y abajo', Zonas([_a, _a, _a, _s, _s, _s, _s, _s, _s])),
    ('Casi todo, adelante', Zonas([_a, _e, _s, _a, _s, _s, _a, _s, _s])),
  ];

  /// [lado]: el ancho de los lados, de 0 a 1.
  static int en(double x, double y, [double lado = 0.3]) => (y * 3).floor().clamp(0, 2) * 3 + (x < lado ? 0 : x > 1 - lado ? 2 : 1);

  Accion operator [](int i) => l[i];
  Zonas con(int i, Accion a) => Zonas([...l]..[i] = a);

  static Zonas leer(Object? j) {
    if (j is! List || j.length != 9) return const Zonas();
    final v = Accion.values.asNameMap();
    return Zonas([for (final (i, x) in j.indexed) v[x] ?? _lados[i]]);
  }

  List<String> get json => [for (final x in l) x.name];

  /// Las partes iguales y seguidas, juntas en rectángulos: columna, fila, ancho y alto.
  Iterable<(Accion, int, int, int, int)> get bloques sync* {
    final hecho = List.filled(9, false);
    for (var i = 0; i < 9; i++) {
      if (hecho[i]) continue;
      final x = i % 3, y = i ~/ 3;
      bool vale(int c, int f) => !hecho[f * 3 + c] && l[f * 3 + c] == l[i];
      var alto = 1, ancho = 1;
      while (y + alto < 3 && vale(x, y + alto)) {
        alto++;
      }
      while (x + ancho < 3 && [for (var f = y; f < y + alto; f++) vale(x + ancho, f)].every((v) => v)) {
        ancho++;
      }
      for (var f = y; f < y + alto; f++) {
        hecho.fillRange(f * 3 + x, f * 3 + x + ancho, true);
      }
      yield (l[i], x, y, ancho, alto);
    }
  }
}

/// Lo demás que se elige del bloqueo de concierto.
enum RelojConcierto {
  no('No'),
  hora('La hora'),
  todo('La hora y lo que queda');

  const RelojConcierto(this.nombre);
  final String nombre;
}

class OpcionesConcierto {
  const OpcionesConcierto({this.lado = 0.3, this.salir = 900, this.arrastrar = true, this.ampliar = false, this.mover = true, this.audio = false, this.vibrar = false, this.ensenar = true, this.reloj = RelojConcierto.no});

  /// El ancho de cada lado, de 0 a 1.
  final double lado;

  /// Milisegundos con el dedo quieto en el centro para quitar el bloqueo.
  final int salir;

  /// También se pasa la hoja arrastrándola.
  final bool arrastrar;

  /// Con dos dedos.
  final bool ampliar;

  /// La hoja se mueve con el dedo cuando no se ve entera.
  final bool mover;

  /// La barrita del audio que suena se puede usar y mover.
  final bool audio;
  final bool vibrar;

  /// Al poner el bloqueo se ve un momento lo que hace cada parte.
  final bool ensenar;

  /// Arriba, mientras se toca.
  final RelojConcierto reloj;

  static const anchos = [(0.2, 'Estrechos'), (0.3, 'Normales'), (0.4, 'Anchos')], esperas = [(900, '1 segundo'), (2000, '2 segundos'), (3000, '3 segundos')];

  OpcionesConcierto con({double? lado, int? salir, bool? arrastrar, bool? ampliar, bool? mover, bool? audio, bool? vibrar, bool? ensenar, RelojConcierto? reloj}) => OpcionesConcierto(
      lado: lado ?? this.lado,
      salir: salir ?? this.salir,
      arrastrar: arrastrar ?? this.arrastrar,
      ampliar: ampliar ?? this.ampliar,
      mover: mover ?? this.mover,
      audio: audio ?? this.audio,
      vibrar: vibrar ?? this.vibrar,
      ensenar: ensenar ?? this.ensenar,
      reloj: reloj ?? this.reloj);

  static OpcionesConcierto leer(Object? j) => j is! Map
      ? const OpcionesConcierto()
      : OpcionesConcierto(
          lado: anchos.any((x) => x.$1 == j['lado']) ? j['lado'] as double : 0.3,
          salir: esperas.any((x) => x.$1 == j['salir']) ? j['salir'] as int : 900,
          arrastrar: j['arrastrar'] != false,
          ampliar: j['ampliar'] == true,
          mover: j['mover'] != false,
          audio: j['audio'] == true,
          vibrar: j['vibrar'] == true,
          ensenar: j['ensenar'] != false,
          reloj: RelojConcierto.values.asNameMap()[j['reloj']] ?? RelojConcierto.no);
  Map<String, Object?> get json => {
        'lado': lado, 'salir': salir, 'arrastrar': arrastrar, 'ampliar': ampliar, 'mover': mover, 'audio': audio, 'vibrar': vibrar, 'ensenar': ensenar, 'reloj': reloj.name, //
      };
}

/// Al poner el bloqueo se enseña un momento qué hace cada parte.
class AvisoZonas extends StatelessWidget {
  const AvisoZonas(this.zonas, {super.key, this.lado = 0.3, required this.alAcabar});
  final Zonas zonas;
  final double lado;
  final VoidCallback alAcabar;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 1, end: 0),
          duration: const Duration(milliseconds: 3200),
          curve: const Interval(0.8, 1),
          onEnd: alAcabar,
          builder: (_, v, w) => Opacity(opacity: v, child: w),
          child: LayoutBuilder(builder: (_, c) {
            final xs = [0.0, lado, 1 - lado, 1.0];
            return Stack(children: [
              for (final (a, x, y, ancho, alto) in zonas.bloques)
                if (a != Accion.nada)
                  Positioned(
                    left: xs[x] * c.maxWidth + 4,
                    top: y * c.maxHeight / 3 + 4,
                    width: (xs[x + ancho] - xs[x]) * c.maxWidth - 8,
                    height: alto * c.maxHeight / 3 - 8,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                          color: const Color(0xb3123a6b),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white70, width: 1.5)),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Padding(padding: const EdgeInsets.all(8), child: _Letrero(a, 34, Colors.white)),
                        ),
                      ),
                    ),
                  ),
              // En un aviso de los de abajo taparía lo que se toca.
              Center(
                child: Container(
                  width: (1 - lado * 2) * c.maxWidth - 16,
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                  decoration: BoxDecoration(color: const Color(0xe6202423), borderRadius: BorderRadius.circular(12)),
                  child: const Text('Para salir, mantén aquí el dedo', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 14)),
                ),
              ),
            ]);
          }),
        ),
      );
}

class _Letrero extends StatelessWidget {
  const _Letrero(this.a, this.tamano, this.color);
  final Accion a;
  final double tamano;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(a.icono, size: tamano, color: color),
        Text(a.nombre.replaceFirst(' ', '\n'), textAlign: TextAlign.center, style: TextStyle(color: color, fontSize: 13, height: 1.15)),
      ]);
}

Future<void> configurarZonas(BuildContext context, Ajustes ajustes) {
  var opciones = false;
  return dialogo<void>(
      context: context,
      builder: (_) => StatefulBuilder(builder: (context, pon) => ListenableBuilder(
        listenable: ajustes,
        builder: (context, _) {
          final op = ajustes.concierto;
          void cambia(OpcionesConcierto o) => ajustes.concierto = o;
          final hecho = FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Hecho'));
          final pestanas = SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Las partes'), icon: Icon(Icons.grid_on)),
                ButtonSegment(value: true, label: Text('Más opciones'), icon: Icon(Icons.tune)),
              ],
              selected: {opciones},
              showSelectedIcon: false,
              onSelectionChanged: (x) => pon(() => opciones = x.first));
          final c = Theme.of(context).colorScheme, t = Theme.of(context).textTheme, z = ajustes.zonas;
          final bajo = MediaQuery.sizeOf(context).height < 520;
          final arriba = [
            Text('Toques en concierto', style: t.titleLarge),
            const SizedBox(height: 8),
            pestanas,
            const SizedBox(height: 10),
            const Text('Con el bloqueo puesto, qué hace cada parte de la pantalla. Toca una para cambiarla.', textAlign: TextAlign.center),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 4, alignment: WrapAlignment.center, children: [
              for (final (n, x) in Zonas.preparadas)
                ChoiceChip(
                    label: Text(n),
                    selected: listEquals(x.l, z.l),
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => ajustes.zonas = x),
            ]),
            const SizedBox(height: 10),
          ];
          final abajo = [
            Text('Para quitar el bloqueo, mantén siempre el dedo en el centro.', textAlign: TextAlign.center, style: t.bodySmall),
            const SizedBox(height: 8),
            hecho,
          ];
          final mapa = Container(
            width: bajo ? 336 : 290,
            height: bajo ? 270 : 372,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(color: const Color(0xff202423), borderRadius: BorderRadius.circular(16)),
            child: Column(children: [
              for (var f = 0; f < 3; f++)
                Expanded(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (var i = f * 3; i < f * 3 + 3; i++)
                      Expanded(
                        flex: ((i % 3 == 1 ? 1 - op.lado * 2 : op.lado) * 10).round(),
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: Material(
                            color: z[i] == Accion.nada ? c.surfaceContainerHighest : c.secondaryContainer,
                            borderRadius: BorderRadius.circular(10),
                            child: BotonMenu<Accion>(
                              tooltip: 'Parte ${i + 1}: ${z[i].nombre}',
                              onSelected: (a) => ajustes.zonas = ajustes.zonas.con(i, a),
                              itemBuilder: (_) => [
                                for (final a in Accion.values)
                                  PopupMenuItem(
                                    value: a,
                                    height: 44,
                                    child: Row(children: [
                                      Icon(a.icono),
                                      const SizedBox(width: 12),
                                      Expanded(child: Text(a.nombre)),
                                      if (a == z[i]) const Icon(Icons.check, size: 20),
                                    ]),
                                  ),
                              ],
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Padding(
                                      padding: const EdgeInsets.all(4),
                                      child: _Letrero(z[i], 28, z[i] == Accion.nada ? c.onSurfaceVariant : c.onSecondaryContainer)),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ]),
                ),
            ]),
          );
          return Dialog(
            insetPadding: const EdgeInsets.all(12),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                // Las dos pestañas miden lo mismo: al cambiar no se mueve nada.
                child: Stack(alignment: Alignment.topCenter, children: [
                  Visibility(
                    visible: !opciones,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: bajo ? _enColumnas(context, [...arriba, ...abajo], [mapa]) : _enColumnas(context, [...arriba, mapa, const SizedBox(height: 8)], abajo),
                  ),
                  if (opciones)
                    Positioned.fill(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: _enColumnas(context, [
                          Text('Toques en concierto', style: t.titleLarge),
                          const SizedBox(height: 8),
                          pestanas,
                          SizedBox(height: bajo ? 6 : 14),
                          listaConTitulo<double>('Los lados de la pantalla', op.lado, OpcionesConcierto.anchos, (x) => cambia(op.con(lado: x))),
                          SizedBox(height: bajo ? 6 : 12),
                          listaConTitulo<int>('Para salir, mantener el dedo en el centro', op.salir, OpcionesConcierto.esperas,
                              (x) => cambia(op.con(salir: x))),
                          SizedBox(height: bajo ? 6 : 12),
                          listaConTitulo<RelojConcierto>('Reloj mientras se toca', op.reloj, [for (final r in RelojConcierto.values) (r, r.nombre)],
                              (x) => cambia(op.con(reloj: x))),
                          const SizedBox(height: 6),
                          if (bajo) hecho,
                        ], [
                          for (final (n, d, si, f) in [
                            ('Pasar la hoja también arrastrando', 'Si no, solo con los toques y el pedal.', op.arrastrar, (bool v) => op.con(arrastrar: v)),
                            ('Mover la hoja con el dedo', 'Cuando no se ve entera. Si no, se queda quieta.', op.mover, (bool v) => op.con(mover: v)),
                            ('Ampliar con dos dedos', 'Si no, la hoja se queda siempre ajustada.', op.ampliar, (bool v) => op.con(ampliar: v)),
                            ('Usar la barrita del audio', 'Sus botones, y moverla por la pantalla.', op.audio, (bool v) => op.con(audio: v)),
                            ('Vibrar al tocar', 'Para saber que ha hecho caso.', op.vibrar, (bool v) => op.con(vibrar: v)),
                            ('Recordar las partes al empezar', 'Se ven un momento encima de la hoja.', op.ensenar, (bool v) => op.con(ensenar: v)),
                          ])
                            SwitchListTile(
                                dense: true,
                                visualDensity: bajo ? const VisualDensity(vertical: -4) : null,
                                contentPadding: EdgeInsets.zero,
                                title: Text(n, style: t.bodyLarge),
                                subtitle: bajo && (n.startsWith('Ampliar') || n.startsWith('Vibrar') || n.startsWith('Recordar')) ? null : Text(d),
                                value: si,
                                onChanged: (v) => cambia(f(v))),
                        ]),
                      ),
                    ),
                  // En el mismo sitio que en la otra pestaña.
                  if (opciones && !bajo) Positioned(left: 0, right: 0, bottom: 0, child: Center(child: hecho)),
                ]),
              ),
            ),
          );
        },
      )));
}
