// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';

import 'package:flutter/material.dart';

import 'ajustes.dart';
import 'coleccion.dart';
import 'dibujo.dart';
import 'ficha.dart';
import 'nombres.dart' show puestos;
import 'movible.dart';

int duraPieza(Ajustes a, Pieza p) => a.ficha(p.partitura.ids.first)?.duracion ?? 0;

/// Los segundos de aquí al final. null si no hay ninguna duración puesta.
int? quedanDe(Ajustes a, EnColeccion en) {
  final (s, _) = en.coleccion.dura((p) => duraPieza(a, p), desde: en.puesto);
  return [for (final p in en.coleccion.piezas.skip(en.puesto)) duraPieza(a, p)].every((x) => x == 0) ? null : s;
}

String _corto(String nombre) => nombre.replaceFirst(RegExp(r'\.[^.\s]{1,5}$'), '');

String horaTexto(int minutos) => '${minutos ~/ 60 % 24}:${'${minutos % 60}'.padLeft(2, '0')}';

/// La hora y, si se sabe, lo que se lleva y lo que queda.
class RelojDeConcierto extends StatefulWidget {
  const RelojDeConcierto({super.key, required this.todo, required this.aqui, this.desde, this.quedan, this.trozo});
  final bool todo;
  final DateTime? desde;
  final int? quedan;

  /// Cuándo se empezó esta pieza: lo que queda va bajando.
  final DateTime aqui;

  /// En dos trozos, uno a cada lado de la cámara: 0 la hora y lo que se lleva, 1 lo que queda. null: todo junto.
  final int? trozo;

  static const estilo = TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600);

  List<String> get _partes {
    final h = DateTime.now(), d = desde, q = quedan;
    final queda = q == null ? null : q - h.difference(aqui).inSeconds;
    return [
      if (trozo != 1) horaTexto(h.hour * 60 + h.minute),
      if (trozo != 1 && todo && d != null && h.difference(d).inMinutes > 0) 'llevas ${duracionLarga(h.difference(d).inMinutes * 60)}',
      if (trozo != 0 && todo && queda != null) queda < 60 ? 'queda menos de 1 min' : 'quedan ${duracionLarga(queda)}',
    ];
  }

  String get texto => _partes.join('  ·  ');

  @override
  State<RelojDeConcierto> createState() => _RelojDeConciertoState();
}

class _RelojDeConciertoState extends State<RelojDeConcierto> {
  late final Timer _t = Timer.periodic(const Duration(seconds: 5), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _t.isActive;
  }

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final x = widget.texto;
    if (x.isEmpty) return const SizedBox();
    return DecoratedBox(
      decoration: BoxDecoration(color: const Color(0xb3202423), borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            x,
            maxLines: 1,
            style: RelojDeConcierto.estilo,
          ),
        ),
      ),
    );
  }
}

/// Pregunta cuánto dura una pieza, escribiéndolo o midiéndolo. false: se ha cancelado.
Future<bool> pedirDuracion(BuildContext context, Ajustes a, Pieza p, {String? cuantas}) async {
  final s = await dialogo<int>(context: context, builder: (_) => _PedirDuracion(_corto(p.partitura.nombre), duraPieza(a, p), cuantas));
  if (s == null) return false;
  final id = p.partitura.ids.first;
  a.ponerFicha(id, (a.ficha(id) ?? Ficha())..duracion = s);
  return true;
}

class _PedirDuracion extends StatefulWidget {
  const _PedirDuracion(this.nombre, this.antes, this.cuantas);
  final String nombre;
  final int antes;

  /// «2 de 5», si se van poniendo una detrás de otra.
  final String? cuantas;

  @override
  State<_PedirDuracion> createState() => _PedirDuracionState();
}

class _PedirDuracionState extends State<_PedirDuracion> {
  late final _c = TextEditingController(text: duracionTexto(widget.antes));
  final _mide = Stopwatch();
  Timer? _t;

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _medir() {
    if (_mide.isRunning) {
      _mide.stop();
      _t?.cancel();
    } else {
      if (_mide.elapsed == Duration.zero) _c.text = '0:00';
      _mide.start();
      _t = Timer.periodic(const Duration(milliseconds: 250), (_) => setState(() => _c.text = _va));
    }
    setState(() {});
  }

  String get _va => _mide.elapsed.inSeconds == 0 ? '0:00' : duracionTexto(_mide.elapsed.inSeconds);

  int? get _s => _c.text == '0:00' ? 0 : leerDuracion(_c.text);

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.cuantas == null ? 'Duración' : 'Duración (${widget.cuantas})'),
        content: SizedBox(
          width: 320,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.nombre, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            TextField(
              controller: _c,
              readOnly: _mide.isRunning,
              keyboardType: TextInputType.datetime,
              decoration: InputDecoration(
                  border: const OutlineInputBorder(), labelText: 'Minutos y segundos: 3:45', errorText: _s == null ? 'Así: 3:45' : null),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _s == null ? null : Navigator.pop(context, _s),
            ),
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
                onPressed: _medir,
                icon: Icon(_mide.isRunning ? Icons.stop : Icons.timer_outlined),
                label: Text(_mide.isRunning ? 'Parar' : _mide.elapsed == Duration.zero ? 'Medirla mientras la tocas' : 'Seguir midiendo')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(widget.cuantas == null ? 'Cancelar' : 'Dejarlo')),
          FilledButton(onPressed: _s == null || _mide.isRunning ? null : () => Navigator.pop(context, _s), child: const Text('Guardar')),
        ],
      );
}

/// Lo que se tarda entre piezas, los descansos y a qué hora se empieza; dice cuánto dura y a qué hora acaba.
Future<void> pedirTiempos(BuildContext context, Ajustes a, Coleccion c) => dialogo<void>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, pon) {
        void cambia(VoidCallback f) {
          pon(f);
          a.coleccionesCambiadas();
        }

        final t = Theme.of(d).textTheme, n = puestos(c.piezas), descansos = [for (final (i, p) in c.piezas.indexed) if (p.descanso > 0) (i, p)];
        final (s, sin) = c.dura((p) => duraPieza(a, p));
        final e = c.empieza;
        // El descanso va detrás de la última versión de una pieza y nunca al final.
        final libres = [
          for (final (i, p) in c.piezas.indexed)
            if (i + 1 < c.piezas.length && !c.piezas[i + 1].version && p.descanso == 0) i
        ];
        Widget mando(String x, String valor, VoidCallback? menos, VoidCallback? mas, {String? quitar, VoidCallback? alQuitar}) => Row(children: [
              Expanded(child: Text(x, maxLines: 2, overflow: TextOverflow.ellipsis)),
              IconButton(tooltip: 'Menos', visualDensity: VisualDensity.compact, icon: const Icon(Icons.remove), onPressed: menos),
              SizedBox(width: 62, child: Text(valor, textAlign: TextAlign.center, style: t.titleSmall)),
              IconButton(tooltip: 'Más', visualDensity: VisualDensity.compact, icon: const Icon(Icons.add), onPressed: mas),
              if (alQuitar != null) IconButton(tooltip: quitar, visualDensity: VisualDensity.compact, icon: const Icon(Icons.close), onPressed: alQuitar),
            ]);
        final bajo = MediaQuery.sizeOf(d).height < 520;
        final total = [
          Text(s == 0 ? 'Sin duraciones' : duracionLarga(s), style: t.headlineSmall),
          if (e != null && s > 0) Text('De ${horaTexto(e)} a ${horaTexto(e + (s / 60).ceil())}', style: t.titleMedium),
          if (sin > 0)
            TextButton.icon(
              style: TextButton.styleFrom(
                  foregroundColor: Theme.of(d).colorScheme.error, visualDensity: VisualDensity.compact, padding: const EdgeInsets.only(right: 8)),
              icon: const Icon(Icons.more_time, size: 20),
              label: Text(sin == 1 ? 'Falta la duración de 1: ponerla' : 'Faltan las de $sin: ponerlas'),
              onPressed: () async {
                final faltan = [
                  for (final (i, p) in c.piezas.indexed)
                    // De las versiones de una misma pieza, basta con la de una.
                    if (!p.version && [p, ...c.piezas.skip(i + 1).takeWhile((x) => x.version)].every((x) => duraPieza(a, x) == 0)) (i, p)
                ];
                for (final (k, (_, p)) in faltan.indexed) {
                  if (!d.mounted || !await pedirDuracion(d, a, p, cuantas: faltan.length > 1 ? '${k + 1} de ${faltan.length}' : null)) break;
                  if (d.mounted) pon(() {});
                }
              },
            ),
          SizedBox(height: bajo ? 2 : 8),
          mando('Entre una pieza y otra', c.entre == 0 ? 'Nada' : duracionTexto(c.entre), c.entre == 0 ? null : () => cambia(() => c.entre -= 15),
              c.entre >= 600 ? null : () => cambia(() => c.entre += 15)),
          Row(children: [
            Expanded(child: Text(e == null ? 'Hora de empezar' : 'Empieza a las ${horaTexto(e)}')),
            TextButton(
                onPressed: () async {
                  final r = await showTimePicker(
                      context: d,
                      initialTime: e == null ? const TimeOfDay(hour: 20, minute: 0) : TimeOfDay(hour: e ~/ 60, minute: e % 60),
                      helpText: 'Hora de empezar',
                      cancelText: 'Cancelar',
                      confirmText: 'Aceptar');
                  if (r != null && d.mounted) cambia(() => c.empieza = r.hour * 60 + r.minute);
                },
                child: Text(e == null ? 'Poner' : 'Cambiar')),
            if (e != null)
              IconButton(tooltip: 'Quitar la hora', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close), onPressed: () => cambia(() => c.empieza = null)),
          ]),
        ];
        final pausas = [
          Text('Descansos', style: t.titleSmall),
          if (descansos.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('Ninguno.', style: t.bodyMedium)),
          Flexible(
            child: SingleChildScrollView(
              child: Column(children: [
                for (final (i, p) in descansos)
                  mando('Tras la ${n[i].$1}. ${_corto(p.partitura.nombre)}', '${p.descanso} min', p.descanso <= 5 ? null : () => cambia(() => p.descanso -= 5),
                      p.descanso >= 180 ? null : () => cambia(() => p.descanso += 5),
                      quitar: 'Quitar el descanso', alQuitar: () => cambia(() => p.descanso = 0)),
              ]),
            ),
          ),
          if (libres.isNotEmpty)
            TextButton.icon(
              icon: const Dibujo('plus', tamano: 18),
              label: const Text('Añadir un descanso'),
              onPressed: () async {
                final i = await dialogo<int>(
                  context: d,
                  builder: (x) => SimpleDialog(title: const Text('¿Detrás de cuál?'), children: [
                    for (final i in libres) ListTile(title: Text('${n[i].$1}. ${_corto(c.piezas[i].partitura.nombre)}'), onTap: () => Navigator.pop(x, i)),
                  ]),
                );
                if (i != null && d.mounted) cambia(() => c.piezas[i].descanso = 15);
              },
            ),
        ];
        Widget columna(List<Widget> l) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: l);
        return AlertDialog(
          insetPadding: bajo ? const EdgeInsets.all(12) : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          title: const Text('Duración del concierto'),
          contentPadding: const EdgeInsets.fromLTRB(24, 8, 16, 0),
          content: SizedBox(
            width: bajo ? 700 : 420,
            child: bajo
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: columna(total)), const SizedBox(width: 20), Expanded(child: columna(pausas))])
                : columna([...total, const SizedBox(height: 4), ...pausas]),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Hecho'))],
        );
      }),
    );
