import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'abridor.dart' show motivo;
import 'aparatos.dart';
import 'metronomo.dart';
import 'sonido.dart';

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
    if (g.$2 != _tiempo) setState(() => _tiempo = g.$2);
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
                          ? (i == 0 ? c.error : c.primary)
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
                                color: i == _tiempo && m.suena ? c.onPrimary : c.onSecondaryContainer)),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Todo lo del metrónomo. Vale para su pantalla y para el menú de la partitura.
class PanelMetronomo extends StatefulWidget {
  const PanelMetronomo(this.metronomo, {super.key, required this.columnas, this.aparato = false});
  final Metronomo metronomo;

  /// Con el metrónomo de madera delante.
  final bool aparato;

  /// Una o dos columnas de 300.
  final int columnas;

  @override
  State<PanelMetronomo> createState() => _PanelMetronomoState();
}

class _PanelMetronomoState extends State<PanelMetronomo> {
  final _toques = Toques();
  final _reloj = Stopwatch()..start();
  Timer? _repite;

  Metronomo get m => widget.metronomo;

  @override
  void dispose() {
    _repite?.cancel();
    super.dispose();
  }

  void _sumar(int d) => m.pulso = m.pulso.con(bpm: m.pulso.bpm + d);

  /// Manteniendo pulsado corre solo.
  Widget _mas(IconData i, String t, int d) => GestureDetector(
        onLongPressStart: (_) => _repite = Timer.periodic(const Duration(milliseconds: 70), (_) => _sumar(d)),
        onLongPressEnd: (_) => _repite?.cancel(),
        onLongPressCancel: () => _repite?.cancel(),
        child: IconButton.filledTonal(tooltip: t, onPressed: () => _sumar(d), icon: Icon(i)),
      );

  void _alternar() {
    try {
      m.alternar();
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se oye el metrónomo: ${motivo(e)}')));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: m, builder: (context, _) => _todo(context));

  Widget _todo(BuildContext context) {
    final t = Theme.of(context), p = m.pulso;
    final tempo = SizedBox(
      width: 300,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (widget.aparato) ...[
          MetronomoDeMadera(m, alTocar: _alternar, alto: (MediaQuery.sizeOf(context).height * 0.36).clamp(150, 300)),
          const SizedBox(height: 10),
        ],
        Tiempos(m),
        const SizedBox(height: 6),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _mas(Icons.remove, 'Más lento', -1),
          Expanded(
            child: Column(children: [
              FittedBox(child: Text('${p.bpm}', style: t.textTheme.displayMedium)),
              Text('${p.datos.figura} = ${p.bpm}', style: t.textTheme.bodySmall, textAlign: TextAlign.center),
            ]),
          ),
          _mas(Icons.add, 'Más rápido', 1),
        ]),
        Slider(
          value: p.bpm.toDouble(),
          min: Pulso.minimo.toDouble(),
          max: Pulso.maximo.toDouble(),
          label: '${p.bpm}',
          onChanged: (v) => m.pulso = p.con(bpm: v.round()),
        ),
        Wrap(spacing: 8, runSpacing: 6, alignment: WrapAlignment.center, children: [
          FilledButton.icon(
            onPressed: _alternar,
            icon: Icon(m.suena ? Icons.stop : Icons.play_arrow),
            label: Text(m.suena ? 'Parar' : 'Empezar'),
          ),
          OutlinedButton(
            onPressed: () {
              if (_toques.tocar(_reloj.elapsedMilliseconds) case final b?) m.pulso = p.con(bpm: b);
            },
            child: const Text('Marca el tempo aquí'),
          ),
        ]),
      ]),
    );
    final resto = SizedBox(
      width: 300,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: listaConTitulo<String>(
                'Tempo', nombreTempo(p.bpm), [for (final x in tempos) (x.$1, x.$1)],
                (n) => m.pulso = p.con(bpm: tempos.firstWhere((x) => x.$1 == n).$3)),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 110,
            child: listaConTitulo<String>('Compás', p.compas, [for (final c in compases) (c.nombre, c.nombre)],
                (n) => m.pulso = p.enCompas(compases.firstWhere((c) => c.nombre == n))),
          ),
        ]),
        const SizedBox(height: 10),
        const Text('Subdivisión'),
        const SizedBox(height: 4),
        _opciones([
          for (final (n, x) in p.datos.compuesto
              ? const [(1, 'Ninguna'), (3, 'En 3'), (6, 'En 6')]
              : const [(1, 'Ninguna'), (2, 'En 2'), (3, 'Tresillo'), (4, 'En 4')])
            (x, p.partes == n, () => m.pulso = p.con(partes: n)),
        ]),
        const SizedBox(height: 10),
        const Text('Sonido'),
        const SizedBox(height: 4),
        _opciones([
          for (final (i, x) in const ['Madera', 'Electrónico', 'Campana'].indexed) (x, m.timbre == i, () => m.timbre = i),
        ]),
        Row(children: [
          const Icon(Icons.volume_down, size: 20),
          Expanded(child: Slider(value: m.volumen, onChanged: (v) => m.volumen = v)),
          const Icon(Icons.volume_up, size: 20),
        ]),
        Text('Toca un tiempo para hacerlo fuerte, medio, suave o callarlo.', style: t.textTheme.bodySmall),
      ]),
    );
    return SizedBox(
      width: widget.columnas == 2 ? 624 : 300,
      child: Wrap(spacing: 24, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [tempo, resto]),
    );
  }

  static Widget _opciones(List<(String, bool, VoidCallback)> l) => Wrap(spacing: 6, runSpacing: 4, children: [
        for (final (t, si, f) in l)
          ChoiceChip(
              label: Text(t), selected: si, showCheckmark: false, visualDensity: VisualDensity.compact, onSelected: (_) => f()),
      ]);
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
