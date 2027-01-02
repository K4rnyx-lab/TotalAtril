// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'abridor.dart';
import 'acompanar.dart';
import 'ajustes.dart';
import 'archivos.dart';
import 'barra.dart';
import 'grabacion.dart';
import 'grabadora_ui.dart';
import 'mesa.dart';
import 'movible.dart';
import 'sesion.dart' show nombreObra;
import 'tocar.dart';

// Grabar con acompañamiento: elegirlo, sus opciones y, al acabar, la mezcla.

/// Deja [e] listo para tocar con él. false si no se puede leer.
Future<bool> ponerFondo(NavigatorState nav, Abridor ab, Elemento e) async {
  final g = ab.grabadora, a = ab.ajustes;
  if (g.activa) return false;
  try {
    await callarOidor(ab);
    g.dejarDeProbar();
    final ruta = await ab.archivos.preparar(e.id);
    if (esMidi(e.nombre)) await ab.bancos.poner();
    final d = await MotorTocar.actual.abrir(ruta);
    MotorTocar.actual.cerrar();
    final ya = a.acompanar(e.id);
    if (ya == null) {
      final p = esMidi(e.nombre) ? MotorPar.actual.pulso(ruta, Duration.zero) : null;
      if (p != null) a.ponerAcompanar(e.id, const ComoAcompanar().con(bpm: p.$1, tiempos: p.$2));
    } else if (ya.trozo && ya.a! > d) {
      a.ponerAcompanar(e.id, ya.entre(null, null));
    }
    g.ponerFondo(PistaFondo(e, ruta, d));
    await g.mirarSalida();
    return true;
  } catch (x) {
    avisar(nav, 'No se puede tocar con «${e.nombre}»', x);
    return false;
  }
}

/// Los audios de la carpeta de las grabaciones. null si se cancela.
Future<Elemento?> _elegirAudio(NavigatorState nav, Abridor ab) async {
  final a = ab.ajustes;
  if (a.grabaciones == null && !await elegirCarpetaGrabaciones(nav, ab)) return null;
  List<Elemento> l;
  try {
    l = [for (final e in await ab.archivos.listar(a.grabaciones!.id)) if (!e.carpeta && esAudio(e.nombre)) e]
      ..sort((x, y) => compararNombres(x.nombre, y.nombre));
  } catch (x) {
    avisar(nav, 'No se puede leer la carpeta', x);
    return null;
  }
  if (!nav.mounted) return null;
  return dialogo<Elemento>(
    context: nav.context,
    builder: (d) => AlertDialog(
      title: const Text('Con qué vas a tocar'),
      contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      content: SizedBox(
        width: 420,
        height: math.min(360, MediaQuery.sizeOf(d).height * 0.5),
        child: l.isEmpty
            ? Center(child: Text('En «${a.grabaciones!.nombre}» no hay audios ni MIDI.', textAlign: TextAlign.center))
            : ListView(children: [
                for (final e in l)
                  ListTile(
                    dense: true,
                    leading: Icon(esMidi(e.nombre) ? Icons.piano : Icons.music_note),
                    title: Text(e.nombre, maxLines: 2, overflow: TextOverflow.ellipsis),
                    onTap: () => Navigator.pop(d, e),
                  ),
              ]),
      ),
      actions: [
        TextButton(
            onPressed: () async {
              Navigator.pop(d);
              await elegirCarpetaGrabaciones(nav, ab);
            },
            child: const Text('Otra carpeta…')),
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
      ],
    ),
  );
}

/// El tono, la velocidad y los instrumentos del reproductor, sin repetir ningún trozo.
ComoTocar comoSuena(Ajustes a, PistaFondo f) => a.comoTocar(f.elemento.id).trozo(null, null).con(volumen: a.volumenOir);

/// Empieza a grabar con el acompañamiento elegido. Sin auriculares, avisa antes.
Future<void> grabarConFondo(NavigatorState nav, Abridor ab) async {
  final g = ab.grabadora, a = ab.ajustes, f = g.fondo!;
  await g.mirarSalida();
  if (!nav.mounted) return;
  if (!g.salida.conAuriculares) {
    final si = await dialogo<bool>(
      context: nav.context,
      builder: (d) => AlertDialog(
        title: const Text('No hay auriculares'),
        content: const Text('El acompañamiento sonará por el altavoz y el micrófono lo recogerá junto a tu instrumento. Después no se podrán separar.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Grabar así')),
        ],
      ),
    );
    if (si != true) return;
  }
  await g.oirse(a.oirme, a.comoGrabar);
  await g.empezar(a.comoGrabar,
      como: comoSuena(a, f), entrada: a.acompanar(f.elemento.id) ?? const ComoAcompanar(), retraso: a.retraso(g.claveRetraso) ?? g.salida.tipo.retraso);
}

/// Una barra con su nombre y su valor.
Widget filaBarra(String nombre, double v, String Function(double) texto, {double min = 0, required double max, required double paso, required ValueChanged<double>? f, ValueChanged<double>? alSoltar}) =>
    SizedBox(
      height: 40,
      child: Row(children: [
        SizedBox(width: 92, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(nombre))),
        Expanded(child: Barra(valor: v.clamp(min, max).toDouble(), min: min, max: max, paso: paso, nombre: nombre, texto: texto, alCambiar: f, alSoltar: alSoltar)),
        SizedBox(width: 62, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: Text(texto(v)))),
      ]),
    );

String _cien(double v) => '${(v * 100).round()} %';

/// El acompañamiento elegido, en la grabadora. Al tocarlo salen sus opciones.
class CampoFondo extends StatelessWidget {
  const CampoFondo(this.ab, {super.key});
  final Abridor ab;

  @override
  Widget build(BuildContext context) {
    final f = ab.grabadora.fondo;
    return Campo('Acompañamiento', f == null ? 'Ninguno: solo tu instrumento' : nombreObra(f.elemento.nombre), () async {
      if (f == null) {
        final nav = Navigator.of(context);
        final e = await _elegirAudio(nav, ab);
        if (e == null || !await ponerFondo(nav, ab, e) || !context.mounted) return;
      }
      await opcionesFondo(context, ab);
    });
  }
}

Future<void> opcionesFondo(BuildContext context, Abridor ab) async {
  await ventana<void>(context, 'Grabar con acompañamiento', ancho: 440, (_) => _OpcionesFondo(ab));
  ab.grabadora.dejarDeProbar();
}

class _OpcionesFondo extends StatefulWidget {
  const _OpcionesFondo(this.ab);
  final Abridor ab;

  @override
  State<_OpcionesFondo> createState() => _OpcionesFondoState();
}

class _OpcionesFondoState extends State<_OpcionesFondo> {
  Abridor get ab => widget.ab;
  Ajustes get a => ab.ajustes;
  Grabadora get g => ab.grabadora;
  int _cara = 0;
  final _toques = <DateTime>[];

  ComoAcompanar get _c => a.acompanar(g.fondo!.elemento.id) ?? const ComoAcompanar();
  void _poner(ComoAcompanar c) => a.ponerAcompanar(g.fondo!.elemento.id, c);
  ComoTocar get _t => a.comoTocar(g.fondo!.elemento.id);
  void _sonar(ComoTocar t) {
    a.ponerComoTocar(g.fondo!.elemento.id, t);
    _alMomento();
  }

  /// Lo que se cambia se oye mientras se prueba.
  void _alMomento() {
    if (g.probando) MotorTocar.actual.como(comoSuena(a, g.fondo!));
  }

  void _pulso() {
    final ya = DateTime.now();
    if (_toques.isNotEmpty && ya.difference(_toques.last) > const Duration(seconds: 2)) _toques.clear();
    _toques.add(ya);
    if (_toques.length > 9) _toques.removeAt(0);
    if (_toques.length < 3) return;
    final ms = ya.difference(_toques.first).inMilliseconds / (_toques.length - 1);
    // Se marca sobre lo que se oye, que puede ir más despacio.
    if (ms > 0) _poner(_c.con(bpm: (60000 / ms / _t.velocidad).round()));
  }

  Future<void> _medir() async {
    final nav = Navigator.of(context);
    await g.oirse(a.oirme, a.comoGrabar);
    await g.mirarSalida();
    if (!mounted) return;
    final si = await dialogo<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Medir el retraso'),
        content: Text('Sirve para que tu toma y el acompañamiento encajen solos.\n\n'
            '${g.salida.conAuriculares ? 'Pega un auricular al micrófono, con el volumen que uses para tocar' : 'Deja el aparato quieto, con el volumen a la mitad'}, '
            'y no hagas ruido. Sonarán ocho golpes. Se recuerda para «${g.salida.nombre}».'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Medir')),
        ],
      ),
    );
    if (si != true || !mounted) return;
    try {
      final clave = g.claveRetraso, ms = await g.medir(a.comoGrabar);
      if (ms != null) a.ponerRetraso(clave, ms.clamp(0, TomaCon.maxRetraso));
      avisoCorto(nav, ms == null ? 'No se han oído bien los golpes. Sube el volumen o acerca más el auricular.' : 'Medido: $ms milésimas.');
    } catch (e) {
      avisar(nav, 'No se ha podido medir', e);
    }
  }

  Future<void> _otro() async {
    final nav = Navigator.of(context);
    final e = await _elegirAudio(nav, ab);
    if (e != null) await ponerFondo(nav, ab, e);
  }

  Future<void> _probar() async {
    final nav = Navigator.of(context);
    if (g.probando) return g.dejarDeProbar();
    try {
      await g.mirarSalida();
      await g.oirse(a.oirme, a.comoGrabar);
      await g.probar(comoSuena(a, g.fondo!), _c.de);
    } catch (e) {
      avisar(nav, 'No se puede probar', e);
    }
  }

  Widget _musica(PistaFondo f) {
    final c = _c, t = _t, s = f.dura.inSeconds.toDouble();
    Duration en(double v) => Duration(seconds: v.round());
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Expanded(child: Campo('Audio o MIDI', f.elemento.nombre, _otro)),
        IconButton(
            tooltip: 'Sin acompañamiento',
            icon: const Icon(Icons.close),
            onPressed: () {
              Navigator.pop(context);
              g.ponerFondo(null);
            }),
      ]),
      const SizedBox(height: 8),
      filaBarra('Tono', t.semitonos.toDouble(), (v) => v == 0 ? 'Original' : '${v > 0 ? '+' : '−'}${v.abs().round()}',
          min: -12, max: 12, paso: 1, f: (v) => _sonar(t.con(semitonos: v.round()))),
      filaBarra('Velocidad', t.velocidad, _cien, min: ComoTocar.minVelocidad, max: ComoTocar.maxVelocidad, paso: 0.01, f: (v) => _sonar(t.con(velocidad: v))),
      const SizedBox(height: 6),
      SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: [ButtonSegment(value: false, label: rotulo('Entero')), ButtonSegment(value: true, label: rotulo('Un trozo'))],
        selected: {c.trozo},
        onSelectionChanged: s < 2 ? null : (v) => _poner(v.single ? c.entre(Duration.zero, en(s)) : c.entre(null, null)),
      ),
      // Siempre en su sitio, aunque no se usen.
      IgnorePointer(
        ignoring: !c.trozo,
        child: Opacity(
          opacity: c.trozo ? 1 : 0.4,
          child: Column(children: [
            filaBarra('Desde', (c.de ?? Duration.zero).inSeconds.toDouble(), (v) => duracion(en(v)),
                max: math.max(1, s), paso: 1, f: (v) => c.trozo ? _poner(c.entre(en(math.min(v, c.a!.inSeconds - 1)), c.a)) : null),
            filaBarra('Hasta', (c.a ?? f.dura).inSeconds.toDouble(), (v) => duracion(en(v)),
                max: math.max(1, s), paso: 1, f: (v) => c.trozo ? _poner(c.entre(c.de, en(math.max(v, c.de!.inSeconds + 1)))) : null),
          ]),
        ),
      ),
    ]);
  }

  Widget _entrada() {
    final c = _c, v = _t.velocidad, t = Theme.of(context).textTheme;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Text('Compases de entrada', style: t.labelLarge),
      const SizedBox(height: 2),
      fichas(c.compases, [for (final n in ComoAcompanar.entradas) (n, n == 0 ? 'Ninguno' : '$n')], (n) => _poner(c.con(compases: n))),
      const SizedBox(height: 8),
      IgnorePointer(
        ignoring: c.compases == 0,
        child: Opacity(
          opacity: c.compases == 0 ? 0.4 : 1,
          child: Column(children: [
            Text('Golpes en cada compás', style: t.labelLarge),
            const SizedBox(height: 2),
            fichas(c.tiempos, [for (final n in {...ComoAcompanar.losTiempos, c.tiempos}.toList()..sort()) (n, '$n')], (n) => _poner(c.con(tiempos: n))),
            const SizedBox(height: 8),
            filaBarra('Pulso', c.bpm.toDouble(), (v) => '${v.round()}',
                min: ComoAcompanar.minBpm.toDouble(), max: ComoAcompanar.maxBpm.toDouble(), paso: 1, f: (v) => _poner(c.con(bpm: v.round()))),
            Text(v == 1 ? 'Ponlo igual que la música.' : 'Es el de la música sin cambiar. Con tu velocidad sonará a ${(c.bpm * v).round()}.', style: t.bodySmall),
            const SizedBox(height: 4),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              OutlinedButton.icon(onPressed: _probar, icon: Icon(g.probando ? Icons.stop : Icons.play_arrow), label: Text(g.probando ? 'Parar' : 'Oírla')),
              const SizedBox(width: 8),
              OutlinedButton.icon(onPressed: _pulso, icon: const Icon(Icons.touch_app_outlined), label: const Text('Marcar el pulso')),
            ]),
          ]),
        ),
      ),
    ]);
  }

  Widget _volumenes() {
    final c = a.comoGrabar, s = g.salida, t = Theme.of(context).textTheme, r = a.retraso(g.claveRetraso);
    final color = s.conAuriculares ? null : Theme.of(context).colorScheme.error;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(s.conAuriculares ? Icons.headphones : Icons.volume_up, color: color),
        const SizedBox(width: 8),
        Flexible(
            child: Text(s.conAuriculares ? 'Suena por: ${s.nombre}' : 'Sin auriculares, el micrófono recogerá también la música.',
                maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: color))),
      ]),
      const SizedBox(height: 4),
      filaBarra('Lo que oyes', a.volumenOir, _cien, max: ComoTocar.maxVolumen, paso: 0.01, f: (v) {
        a.volumenOir = v;
        _alMomento();
      }),
      filaBarra('Oírte a ti', s.puedeOirse ? a.oirme : 0, _cien,
          max: 1,
          paso: 0.01,
          f: !s.puedeOirse
              ? null
              : (v) {
                  a.oirme = v;
                  if (g.probando && v > 0) MotorPar.actual.oirme(v);
                }),
      Text(s.puedeOirse ? 'No cambia lo que se graba.' : 'Solo con auriculares de cable: con los demás te oirías tarde.', style: t.bodySmall),
      const SizedBox(height: 8),
      Text('Lo que se graba', style: t.labelLarge),
      const SizedBox(height: 2),
      fichas(c.ganancia, const [(0, 'Como llega'), (6, '+6 dB'), (12, '+12 dB'), (18, '+18 dB')], (v) {
        final x = c.con(ganancia: v);
        a.comoGrabar = x;
        unawaited(g.cambiar(x));
      }),
      const SizedBox(height: 8),
      SizedBox(
        height: 44,
        child: ValueListenableBuilder(
          valueListenable: g.nivel,
          builder: (_, e, __) => Vumetros(e, canales: 1, vista: VistaGrabar.luces, numeros: false),
        ),
      ),
      const SizedBox(height: 8),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        OutlinedButton.icon(
            onPressed: g.midiendo ? null : _probar, icon: Icon(g.probando ? Icons.stop : Icons.play_arrow), label: Text(g.probando ? 'Parar' : 'Probar nivel')),
        const SizedBox(width: 8),
        OutlinedButton.icon(onPressed: g.midiendo ? null : _medir, icon: const Icon(Icons.timer_outlined), label: Text(g.midiendo ? 'Midiendo…' : 'Medir retraso')),
      ]),
      Text(r == null ? 'Retraso sin medir con esta salida.' : 'Retraso con esta salida: $r milésimas.', style: t.bodySmall),
    ]);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([a, g]),
        builder: (context, _) {
          final f = g.fondo;
          if (f == null) return const SizedBox.shrink();
          final todo = Column(mainAxisSize: MainAxisSize.min, children: [
            SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [for (final (i, n) in const ['Música', 'Entrada', 'Volúmenes'].indexed) ButtonSegment(value: i, label: rotulo(n))],
              selected: {_cara},
              onSelectionChanged: (v) => setState(() => _cara = v.single),
            ),
            const SizedBox(height: 12),
            // Las tres ocupan lo mismo: la ventana no cambia de tamaño.
            IndexedStack(index: _cara, alignment: Alignment.topCenter, children: [_musica(f), _entrada(), _volumenes()]),
          ]);
          // En lo estrecho se encoge entero: si no, las barras se quedan sin sitio.
          final hace = MediaQuery.textScalerOf(context).scale(350);
          return MediaQuery.sizeOf(context).width - 56 < hace ? FittedBox(child: SizedBox(width: hace, child: todo)) : todo;
        },
      );
}

/// Con la toma sin guardar: los dos volúmenes y el cuadre, que se oyen mientras se mueven.
class MezclaToma extends StatelessWidget {
  const MezclaToma(this.ab, {super.key});
  final Abridor ab;

  void _poner(TomaCon t) {
    MotorPar.actual.mezcla(t.mia, t.fondo, t.retraso);
    ab.grabadora.tocadaMezcla();
  }

  @override
  Widget build(BuildContext context) {
    final g = ab.grabadora, t = g.con!;
    void guardar(double _) => g.guardarMezcla();
    return Column(mainAxisSize: MainAxisSize.min, children: [
      filaBarra('Tú', t.mia, _cien, max: 2, paso: 0.01, f: (v) => _poner(t..mia = v), alSoltar: guardar),
      filaBarra('La música', t.fondo, _cien, max: 2, paso: 0.01, f: (v) => _poner(t..fondo = v), alSoltar: guardar),
      filaBarra('Cuadrar', t.retraso.toDouble(), (v) => '${v.round()} ms', max: TomaCon.maxRetraso.toDouble(), paso: 1, f: (v) => _poner(t..retraso = v.round()),
          alSoltar: (_) {
        g.guardarMezcla();
        // De una toma recuperada no se sabe con qué se oía.
        if (g.claveDeLaToma case final k?) ab.ajustes.ponerRetraso(k, t.retraso);
      }),
      Text(t.cuadre.falta ? 'Al acompañamiento le falta algún trozo: el aparato no daba abasto.' : 'Si entras tarde, sube «Cuadrar». Si entras pronto, bájalo.',
          style: Theme.of(context).textTheme.bodySmall),
    ]);
  }
}
