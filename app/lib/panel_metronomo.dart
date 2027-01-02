// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'barra.dart';
import 'abridor.dart' show motivo;
import 'ajustes.dart';
import 'aparatos.dart';
import 'mesa.dart';
import 'metronomo.dart';
import 'sonido.dart';
import 'movible.dart';

/// Los tiempos del compás. Se encienden al sonar y, tocándolos, cambian de fuerte a medio, suave o callado.
class Tiempos extends StatefulWidget {
  const Tiempos(this.metronomo, {super.key, this.tocable = true, this.tamano = 34});
  final Metronomo metronomo;
  final bool tocable;
  final double tamano;

  @override
  State<Tiempos> createState() => _TiemposState();
}

class _TiemposState extends State<Tiempos> with SingleTickerProviderStateMixin {
  late final Ticker _reloj = createTicker(_mirar);
  int _ultimo = -1, _tiempo = -1;

  @override
  void initState() {
    super.initState();
    widget.metronomo.addListener(_cambia);
    _cambia();
  }

  @override
  void dispose() {
    widget.metronomo.removeListener(_cambia);
    _reloj.dispose();
    super.dispose();
  }

  void _cambia() {
    if (widget.metronomo.suena && !_reloj.isActive) {
      _ultimo = Sonido.actual.golpe()?.$1 ?? -1;
      _reloj.start();
    } else if (!widget.metronomo.suena) {
      _reloj.stop();
      _tiempo = -1;
    }
    setState(() {});
  }

  void _mirar(Duration _) {
    final g = Sonido.actual.golpe();
    if (g == null || g.$1 == _ultimo) return;
    _ultimo = g.$1;
    // En los compases callados no hay pistas.
    final x = g.$4 == Tramo.callado.index ? -1 : g.$2;
    if (x != _tiempo) setState(() => _tiempo = x);
  }

  /// Los mismos colores que las lámparas; el azul, el de la aplicación.
  Color _color(int i, int a, ColorScheme c) {
    final x = colorTiempo(i, a, widget.metronomo.estudio);
    return x == colorTiempo(1, 1, const Estudio()) ? c.primary : x;
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.metronomo, c = Theme.of(context).colorScheme, a = m.pulso.acentos;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: widget.tamano / 5,
      runSpacing: 4,
      children: [
        for (var i = 0; i < a.length; i++)
          Semantics(
            button: widget.tocable,
            label: 'Tiempo ${i + 1}, ${const ['callado', 'suave', 'medio', 'fuerte'][a[i]]}',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: !widget.tocable
                  ? null
                  : () => m.pulso = m.pulso.con(acentos: [for (var k = 0; k < a.length; k++) k == i ? (a[k] + 3) % 4 : a[k]]),
              child: SizedBox.square(
                dimension: widget.tamano,
                child: Center(
                  child: Container(
                    key: ValueKey('tiempo $i'),
                    width: widget.tamano * const [0.55, 0.62, 0.8, 1][a[i]],
                    height: widget.tamano * const [0.55, 0.62, 0.8, 1][a[i]],
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i == _tiempo && m.suena
                          ? _color(i, a[i], c)
                          : a[i] == 0
                              ? null
                              : c.secondaryContainer,
                      border: Border.all(color: i == _tiempo && m.suena ? Colors.transparent : c.outline),
                    ),
                    child: widget.tamano < 24
                        ? null
                        : Text('${i + 1}',
                            textScaler: TextScaler.noScaling,
                            style: TextStyle(
                                fontSize: widget.tamano * 0.38,
                                color: i == _tiempo && m.suena
                                    ? (ThemeData.estimateBrightnessForColor(_color(i, a[i], c)) == Brightness.dark ? Colors.white : Colors.black)
                                    : c.onSecondaryContainer)),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Lanza o para el metrónomo, y dice si no hay altavoz.
void alternarMetronomo(BuildContext context, Metronomo m) {
  try {
    m.alternar();
  } catch (e) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se oye el metrónomo: ${motivo(e)}')));
  }
}

/// Escribir los BPM con el teclado.
Future<void> escribirBpm(BuildContext context, Metronomo m) async {
  final n = await dialogo<int>(context: context, builder: (_) => _EscribirBpm(m.pulso.bpm));
  if (n != null) m.pulso = m.pulso.con(bpm: n);
}

class _EscribirBpm extends StatefulWidget {
  const _EscribirBpm(this.bpm);
  final int bpm;

  @override
  State<_EscribirBpm> createState() => _EscribirBpmState();
}

class _EscribirBpmState extends State<_EscribirBpm> {
  late final _c = TextEditingController(text: '${widget.bpm}')..selection = TextSelection(baseOffset: 0, extentOffset: '${widget.bpm}'.length);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  int? get _vale => switch (int.tryParse(_c.text)) { final n? when n >= Pulso.minimo && n <= Pulso.maximo => n, _ => null };

  @override
  Widget build(BuildContext context) {
    final n = _vale;
    return AlertDialog(
      insetPadding: const EdgeInsets.all(12),
      title: const Text('Escribe el tempo'),
      content: TextField(
        controller: _c,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.headlineMedium,
        decoration: InputDecoration(
            suffixText: 'BPM',
            border: const OutlineInputBorder(),
            helperText: n == null ? null : nombreTempo(n),
            errorText: n == null ? 'De ${Pulso.minimo} a ${Pulso.maximo}' : null),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => n == null ? null : Navigator.pop(context, n),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: n == null ? null : () => Navigator.pop(context, n), child: const Text('Poner')),
      ],
    );
  }
}

/// Los BPM en grande, con sus botones. Tocando el número se escribe.
class NumeroBpm extends StatefulWidget {
  const NumeroBpm(this.metronomo, {super.key});
  final Metronomo metronomo;

  @override
  State<NumeroBpm> createState() => _NumeroBpmState();
}

class _NumeroBpmState extends State<NumeroBpm> {
  Timer? _repite;
  Metronomo get m => widget.metronomo;

  @override
  void dispose() {
    _repite?.cancel();
    super.dispose();
  }

  void _sumar(int d) => m.pulso = m.pulso.con(bpm: m.pulso.bpm + d);

  /// Manteniendo pulsado corre solo.
  Widget _mas(String x, String t, int d) => GestureDetector(
        onLongPressStart: (_) => _repite = Timer.periodic(const Duration(milliseconds: 90), (_) => _sumar(d)),
        onLongPressEnd: (_) => _repite?.cancel(),
        onLongPressCancel: () => _repite?.cancel(),
        child: IconButton.filledTonal(
            tooltip: t,
            onPressed: () => _sumar(d),
            icon: SizedBox.square(
                dimension: 24, child: Center(child: FittedBox(child: Text(x, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)))))),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: m,
        builder: (context, _) {
          final t = Theme.of(context), p = m.pulso;
          return Row(children: [
            _mas('−5', 'Cinco menos', -5),
            _mas('−', 'Más lento', -1),
            Expanded(
              child: Tooltip(
                message: 'Escribir el tempo',
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => escribirBpm(context, m),
                  child: SizedBox(
                    height: 58,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Expanded(
                        child: FittedBox(
                          child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                            Text('${p.bpm}', style: t.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w700, height: 1.05)),
                            const SizedBox(width: 5),
                            Text('BPM', style: t.textTheme.titleMedium),
                            const SizedBox(width: 5),
                            Icon(Icons.keyboard_outlined, size: 18, color: t.colorScheme.primary),
                          ]),
                        ),
                      ),
                      FittedBox(child: Text('${p.datos.figura} = ${p.bpm}', style: t.textTheme.bodySmall)),
                    ]),
                  ),
                ),
              ),
            ),
            _mas('+', 'Más rápido', 1),
            _mas('+5', 'Cinco más', 5),
          ]);
        },
      );
}

/// Empezar o parar, y marcar el tempo con el dedo.
class MarchaMetronomo extends StatefulWidget {
  const MarchaMetronomo(this.metronomo, {super.key});
  final Metronomo metronomo;

  @override
  State<MarchaMetronomo> createState() => _MarchaMetronomoState();
}

class _MarchaMetronomoState extends State<MarchaMetronomo> {
  final _toques = Toques();
  final _reloj = Stopwatch()..start();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.metronomo,
        builder: (context, _) {
          final m = widget.metronomo;
          return Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => alternarMetronomo(context, m),
                icon: Icon(m.suena ? Icons.stop : Icons.play_arrow),
                label: Text(m.suena ? 'Parar' : 'Empezar'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
                onPressed: () {
                  if (_toques.tocar(_reloj.elapsedMilliseconds) case final b?) m.pulso = m.pulso.con(bpm: b);
                },
                child: const FittedBox(child: Text('Marca el tempo aquí')),
              ),
            ),
          ]);
        },
      );
}

/// Compás, subdivisión, sonido y volumen. Vale para su pantalla y para el menú de la partitura.
class OpcionesMetronomo extends StatelessWidget {
  const OpcionesMetronomo(this.metronomo, {super.key});
  final Metronomo metronomo;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: metronomo,
        builder: (context, _) {
          final m = metronomo, p = m.pulso;
          final partes = p.datos.compuesto
              ? const [(1, 'Ninguna'), (3, 'En 3'), (6, 'En 6')]
              : const [(1, 'Ninguna'), (2, 'En 2'), (3, 'Tresillo'), (4, 'En 4')];
          return Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(
                child: Elegir<String>('Tempo', nombreTempo(p.bpm), [
                  for (final (i, x) in tempos.indexed) (x.$1, '${x.$1}  ${x.$2}–${i + 1 < tempos.length ? tempos[i + 1].$2 - 1 : Pulso.maximo}'),
                ], (n) => m.pulso = p.con(bpm: tempos.firstWhere((x) => x.$1 == n).$3), texto: nombreTempo(p.bpm)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Elegir<String>('Compás', p.compas, [for (final c in compases) (c.nombre, c.nombre)],
                    (n) => m.pulso = p.enCompas(compases.firstWhere((c) => c.nombre == n))),
              ),
            ]),
            const SizedBox(height: 9),
            Row(children: [
              Expanded(child: Elegir<int>('Subdivisión', p.partes, partes, (n) => m.pulso = p.con(partes: n))),
              const SizedBox(width: 8),
              Expanded(
                child: Elegir<int>('Sonido', m.timbre, const [(0, 'Madera'), (1, 'Electrónico'), (2, 'Campana')], (i) => m.timbre = i),
              ),
            ]),
            SizedBox(
              height: 42,
              child: Row(children: [
                Tooltip(message: 'Volumen', child: Icon(m.volumen == 0 ? Icons.volume_off : Icons.volume_up, size: 20)),
                Expanded(child: Barra(nombre: 'Volumen', texto: (v) => '${(v * 100).round()} %', valor: m.volumen, paso: 0.05, alCambiar: (v) => m.volumen = v)),
                TextButton.icon(
                  onPressed: () => dialogo<void>(context: context, builder: (_) => _Subir(m)),
                  icon: const Icon(Icons.trending_up, size: 20),
                  label: Text(m.subida == null ? 'Subir solo' : 'Hasta ${m.subida!.hasta}'),
                ),
                IconButton(
                  tooltip: 'Entrada, compases callados y vibración',
                  isSelected: !m.estudio.nada,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => opcionesEstudio(context, m),
                  icon: const Icon(Icons.tune),
                ),
              ]),
            ),
          ]);
        },
      );
}

/// Compás de entrada, compases callados y vibración.
Future<void> opcionesEstudio(BuildContext context, Metronomo m) => ventana<void>(context, 'Opciones del metrónomo', (_) => _Estudiar(m));

class _Estudiar extends StatefulWidget {
  const _Estudiar(this.m);
  final Metronomo m;

  @override
  State<_Estudiar> createState() => _EstudiarState();
}

class _EstudiarState extends State<_Estudiar> {
  bool _sinVibrador = false;

  Future<void> _vibrar(bool si) async {
    final m = widget.m;
    // Se prueba al ponerlo: así se nota, y se sabe si el aparato puede.
    final puede = !si || await Sonido.actual.vibrar(3).catchError((Object _) => false);
    if (!mounted) return;
    m.estudio = m.estudio.con(vibrar: si && puede);
    setState(() => _sinVibrador = !puede);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.m,
        builder: (context, _) {
          final m = widget.m, e = m.estudio, t = Theme.of(context).textTheme;
          Widget parte(String x, String y, Widget w) => Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(children: [
                  Text(x, style: t.titleSmall),
                  Text(y, style: t.bodySmall, textAlign: TextAlign.center),
                  const SizedBox(height: 6),
                  w,
                ]),
              );
          final luces = [
            parte('Luces de los tiempos', 'También en el destello y en los números.',
                fichas(e.luces, [for (final x in LucesTiempos.values) (x, x.nombre)], (v) => m.estudio = m.estudio.con(luces: v))),
            // Siempre en su sitio: si no, al elegir se mueve todo.
            parte('Color del primero', 'Los demás, en azul.', Wrap(spacing: 6, runSpacing: 4, alignment: WrapAlignment.center, children: [
                for (final (i, n, x) in Estudio.colores)
                  ChoiceChip(
                    avatar: DecoratedBox(
                        decoration: BoxDecoration(
                            color: Color(x), shape: BoxShape.circle, border: Border.all(color: Theme.of(context).colorScheme.outline))),
                    label: Text(n),
                    selected: e.color == i,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    onSelected: e.luces == LucesTiempos.primero ? (_) => m.estudio = m.estudio.con(color: i) : null,
                  ),
              ])),
          ];
          return Column(mainAxisSize: MainAxisSize.min, children: [
            ...luces,
            parte('Compás de entrada', 'Suena distinto y te da tiempo a colocarte.',
                fichas(e.entrada, Estudio.entradas, (v) => m.estudio = m.estudio.con(entrada: v))),
            parte('Compases callados', 'Se calla a ratos para que lleves tú el pulso.',
                fichas((e.suenan, e.callan), Estudio.turnos, (v) => m.estudio = m.estudio.con(turno: v))),
            parte(
                'Vibración',
                _sinVibrador ? 'Este aparato no tiene vibrador.' : 'Se nota cada tiempo. Con el volumen a cero, solo vibra.',
                fichas(e.vibrar, const [(false, 'No'), (true, 'Vibrar')], _vibrar)),
          ]);
        },
      );
}

/// Para estudiar un pasaje: el tempo sube poco a poco.
class _Subir extends StatefulWidget {
  const _Subir(this.m);
  final Metronomo m;

  @override
  State<_Subir> createState() => _SubirState();
}

class _SubirState extends State<_Subir> {
  late var _s = widget.m.subida ?? Subida(5, 4, (widget.m.pulso.bpm + 20).clamp(Pulso.minimo, Pulso.maximo));

  Widget _cuanto(String t, int v, String que, void Function(int) f, int paso, int de, int a) => Row(children: [
        Expanded(child: Text(t)),
        IconButton(tooltip: '$t: menos', onPressed: v - paso < de ? null : () => setState(() => f(v - paso)), icon: const Icon(Icons.remove)),
        SizedBox(width: 92, child: Text('$v $que', textAlign: TextAlign.center)),
        IconButton(tooltip: '$t: más', onPressed: v + paso > a ? null : () => setState(() => f(v + paso)), icon: const Icon(Icons.add)),
      ]);

  @override
  Widget build(BuildContext context) => AlertDialog(
        insetPadding: const EdgeInsets.all(12),
        title: const Text('Subir el tempo solo'),
        content: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: 290,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _cuanto('Sube', _s.mas, 'BPM', (v) => _s = Subida(v, _s.cada, _s.hasta), 1, 1, 20),
              _cuanto('Cada', _s.cada, _s.cada == 1 ? 'compás' : 'compases', (v) => _s = Subida(_s.mas, v, _s.hasta), 1, 1, 32),
              _cuanto('Hasta', _s.hasta, 'BPM', (v) => _s = Subida(_s.mas, _s.cada, v), 5, Pulso.minimo, Pulso.maximo),
              Text('Empieza en ${widget.m.pulso.bpm} BPM.', style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () {
                widget.m.subida = null;
                Navigator.pop(context);
              },
              child: Text(widget.m.subida == null ? 'Cancelar' : 'Quitar')),
          FilledButton(
              onPressed: _s.hasta <= widget.m.pulso.bpm
                  ? null
                  : () {
                      widget.m.subida = _s;
                      Navigator.pop(context);
                    },
              child: const Text('Activar')),
        ],
      );
}

/// Tiempos, número y barra.
class TempoMetronomo extends StatelessWidget {
  const TempoMetronomo(this.metronomo, {super.key});
  final Metronomo metronomo;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Tooltip(message: 'Toca un tiempo para hacerlo fuerte, medio, suave o callarlo', child: Tiempos(metronomo)),
        const SizedBox(height: 4),
        NumeroBpm(metronomo),
        SizedBox(
          height: 34,
          child: ListenableBuilder(
            listenable: metronomo,
            builder: (context, _) => Barra(
              nombre: 'Pulso',
              texto: (v) => '${v.round()}',
              valor: metronomo.pulso.bpm.toDouble(),
              min: Pulso.minimo.toDouble(),
              max: Pulso.maximo.toDouble(),
              paso: 1,
              alCambiar: (v) => metronomo.pulso = metronomo.pulso.con(bpm: v.round()),
            ),
          ),
        ),
      ]);
}

/// El del menú de la partitura, en una o dos columnas de 320.
class PanelMetronomo extends StatelessWidget {
  const PanelMetronomo(this.metronomo, {super.key, required this.columnas});
  final Metronomo metronomo;
  final int columnas;

  @override
  Widget build(BuildContext context) {
    final tempo = SizedBox(
      width: 320,
      child: Column(mainAxisSize: MainAxisSize.min, children: [TempoMetronomo(metronomo), MarchaMetronomo(metronomo)]),
    );
    final resto = SizedBox(width: 320, child: Padding(padding: const EdgeInsets.only(top: 6), child: OpcionesMetronomo(metronomo)));
    return SizedBox(
      width: columnas == 2 ? 664 : 320,
      child: Wrap(spacing: 24, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [tempo, resto]),
    );
  }
}

/// La pantalla del metrónomo: el aparato y todos sus mandos.
class MesaMetronomo extends StatelessWidget {
  const MesaMetronomo(this.metronomo, this.ajustes, {super.key, required this.entera});
  final Metronomo metronomo;
  final Ajustes ajustes;
  final bool entera;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([ajustes, metronomo]),
        builder: (context, _) {
          final m = ajustes.musica;
          void cambio(VoidCallback f) {
            f();
            ajustes.musicaCambiada();
          }

          final aparato = MetronomoVivo(metronomo, vista: m.vistaMetronomo, destello: m.destello, alTocar: () => alternarMetronomo(context, metronomo));
          final elegir = Row(children: [
            Expanded(
              child: SegmentedButton<VistaMetronomo>(
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: [for (final v in VistaMetronomo.values) ButtonSegment(value: v, label: rotulo(v.nombre))],
                selected: {m.vistaMetronomo},
                onSelectionChanged: (v) => cambio(() => m.vistaMetronomo = v.single),
              ),
            ),
            const SizedBox(width: 8),
            FilterChip(
              avatar: const Icon(Icons.flash_on, size: 18),
              label: const Text('Destello'),
              tooltip: 'Toda la pantalla se enciende en cada tiempo',
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              selected: m.destello,
              onSelected: (v) => cambio(() => m.destello = v),
            ),
          ]);
          if (entera) {
            return Column(children: [
              Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 6), child: aparato)),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: LayoutBuilder(
                  builder: (context, c) => c.maxWidth > 640
                      ? Row(children: [
                          Expanded(child: NumeroBpm(metronomo)),
                          const SizedBox(width: 16),
                          Expanded(child: MarchaMetronomo(metronomo)),
                        ])
                      : Column(children: [Tiempos(metronomo), NumeroBpm(metronomo), MarchaMetronomo(metronomo)]),
                ),
              ),
            ]);
          }
          return Mesa(
            parte: 0.6,
            aparato: aparato,
            bajo: MarchaMetronomo(metronomo),
            mandos: Column(mainAxisSize: MainAxisSize.min, children: [
              TempoMetronomo(metronomo),
              const SizedBox(height: 7),
              OpcionesMetronomo(metronomo),
              elegir,
            ]),
          );
        },
      );
}

/// Una lista desplegable con su título.
Widget listaConTitulo<T>(String titulo, T valor, List<(T, String)> l, void Function(T) f) => InputDecorator(
        decoration: InputDecoration(
            labelText: titulo, border: const OutlineInputBorder(), isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: valor,
            isExpanded: true,
            menuMaxHeight: 420,
            items: [for (final (v, t) in l) DropdownMenuItem(value: v, child: Text(t, overflow: TextOverflow.ellipsis))],
            onChanged: (v) => f(v as T),
          ),
        ),
      );
