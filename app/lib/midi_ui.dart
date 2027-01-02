// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'barra.dart';
import 'abridor.dart';
import 'archivos.dart';
import 'grabacion.dart' show Dejado, esMidi;
import 'mesa.dart';
import 'midi.dart';
import 'movible.dart';
import 'tocar.dart';

/// El volumen de cada instrumento de un MIDI. [poner] recibe cómo queda; [alSoltar], cuando hay que guardarlo.
Future<void> mezclaMidi(BuildContext context, Oidor o, {required VoidCallback alSoltar}) =>
    ventana<void>(context, 'Instrumentos', (_) => _Mezcla(o, alSoltar), ancho: 480);

class _Mezcla extends StatefulWidget {
  const _Mezcla(this.o, this.alSoltar);
  final Oidor o;
  final VoidCallback alSoltar;

  @override
  State<_Mezcla> createState() => _MezclaState();
}

class _MezclaState extends State<_Mezcla> {
  Oidor get o => widget.o;

  /// Cómo estaba antes de dejar uno solo.
  Map<int, double>? _antes;

  double _de(int i) => o.como.partes[i] ?? 1;
  bool _solo(int i) => o.partes.length > 1 && _de(i) > 0 && [for (var k = 0; k < o.partes.length; k++) if (k != i) _de(k)].every((v) => v == 0);

  void _poner(Map<int, double> m, {bool guardar = true}) {
    o.cambiar(o.como.mezcla(m));
    if (guardar) widget.alSoltar();
  }

  void _dejarSolo(int i) {
    if (_solo(i)) {
      _poner(_antes ?? const {});
      _antes = null;
      return;
    }
    _antes ??= {...o.como.partes};
    final v = _de(i);
    _poner({for (var k = 0; k < o.partes.length; k++) k: k != i ? 0 : v == 0 ? 1 : v});
  }

  /// Los nombres corrientes encogen si hace falta; los larguísimos se cortan, que si no, no se leerían.
  Widget _texto(String x, TextStyle? e) {
    final t = Text(x, maxLines: 1, overflow: TextOverflow.ellipsis, style: e);
    return x.length > 32 ? t : FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: t);
  }

  Widget _fila(ThemeData t, int i) {
    final p = o.partes[i], v = _de(i), solo = _solo(i), c = t.colorScheme;
    return SizedBox(
      height: 76,
      child: Column(children: [
        SizedBox(
          height: 40,
          child: Row(children: [
            IconButton(
              tooltip: v == 0 ? 'Que suene ${p.titulo}' : 'Callar ${p.titulo}',
              isSelected: v == 0,
              color: v == 0 ? c.error : c.primary,
              icon: Icon(v == 0 ? Icons.volume_off : Icons.volume_up),
              onPressed: () => _poner({...o.como.partes, i: v == 0 ? 1 : 0}),
            ),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Flexible(child: _texto(p.titulo, t.textTheme.titleSmall)),
                if (!p.titulo.toLowerCase().contains(p.instrumento.toLowerCase())) Flexible(child: _texto(p.instrumento, t.textTheme.bodySmall)),
              ]),
            ),
            const SizedBox(width: 4),
            Tooltip(
              message: solo ? 'Que vuelvan a sonar los demás' : 'Oír solo ${p.titulo}',
              child: ChoiceChip(label: const Text('Solo'), selected: solo, showCheckmark: false, visualDensity: VisualDensity.compact, onSelected: o.partes.length < 2 ? null : (_) => _dejarSolo(i)),
            ),
          ]),
        ),
        SizedBox(
          height: 32,
          child: Row(children: [Expanded(child: Barra(
            valor: v.clamp(0, 2),
            max: 2,
            paso: 0.01,
            nombre: p.titulo,
            texto: (x) => '${(x * 100).round()} %',
            alCambiar: (x) => _poner({...o.como.partes, i: x}, guardar: false),
            alSoltar: (_) => widget.alSoltar(),
          )), SizedBox(width: 52, child: FittedBox(fit: BoxFit.scaleDown, child: Text('${(v * 100).round()} %', style: t.textTheme.labelLarge)))]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: o,
        builder: (context, _) {
          final t = Theme.of(context), n = o.partes.length, alto = MediaQuery.sizeOf(context).height - 210;
          return Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              height: math.max(150, math.min(n * 76.0, alto)),
              child: Material(type: MaterialType.transparency, child: Scrollbar(child: ListView.builder(padding: EdgeInsets.zero, itemExtent: 76, itemCount: n, itemBuilder: (_, i) => _fila(t, i)))),
            ),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: o.como.partes.isEmpty
                  ? null
                  : () {
                      _antes = null;
                      _poner(const {});
                    },
              icon: const Icon(Icons.settings_backup_restore),
              label: const Text('Todos como vienen'),
            ),
          ]);
        },
      );
}

/// Con qué sonidos se tocan los MIDI.
Future<void> sonidosMidi(BuildContext context, Abridor ab) => ventana<void>(context, 'Sonidos de los MIDI', (_) => _Sonidos(ab), ancho: 460);

class _Sonidos extends StatefulWidget {
  const _Sonidos(this.ab);
  final Abridor ab;

  @override
  State<_Sonidos> createState() => _SonidosState();
}

class _SonidosState extends State<_Sonidos> {
  Bancos get b => widget.ab.bancos;

  Future<void> _cambiado() async {
    final o = widget.ab.oidor, nav = Navigator.of(context);
    try {
      await b.poner();
      if (o.ruta case final r? when esMidi(r)) await o.reabrir();
    } catch (e) {
      avisar(nav, 'No se pueden usar esos sonidos', e);
    }
  }

  Future<void> _elegir(BancoSonidos x) async {
    if (!b.hay(x)) return x == BancoSonidos.propio ? _traer() : _bajar(x);
    widget.ab.ajustes.bancoMidi = x;
    await _cambiado();
  }

  Future<void> _traer() async {
    final nav = Navigator.of(context);
    try {
      final e = await widget.ab.archivos.elegirCopia();
      if (e == null) return;
      await b.traer(await widget.ab.archivos.preparar(e.id));
      widget.ab.ajustes.bancoMidi = BancoSonidos.propio;
      if (mounted) await _cambiado();
    } catch (x) {
      avisar(nav, 'No se pueden usar esos sonidos', x);
    }
  }

  Future<void> _bajar(BancoSonidos x) async {
    final nav = Navigator.of(context);
    final si = await dialogo<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Descargar estos sonidos?'),
        content: Text('Ocupan ${tamanoTexto(x.tamano)}. Mejor con wifi. Se pueden quitar cuando quieras.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Descargar')),
        ],
      ),
    );
    if (si != true) return;
    try {
      await b.bajar(x);
      widget.ab.ajustes.bancoMidi = x;
      if (mounted) await _cambiado();
    } on Dejado {
      return;
    } catch (e) {
      avisar(nav, 'No se han podido descargar', e);
    }
  }

  Future<void> _quitar(BancoSonidos x) async {
    final nav = Navigator.of(context), usado = b.usado == x;
    final si = await dialogo<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Quitar estos sonidos?'),
        content: Text('Se libera su sitio en el aparato. Los MIDI sonarán con los normales.${x == BancoSonidos.propio ? ' El archivo del que vinieron se queda como está.' : ''}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Quitar')),
        ],
      ),
    );
    if (si != true) return;
    try {
      await b.quitar(x);
      if (usado && mounted) await _cambiado();
    } catch (e) {
      avisar(nav, 'No se han podido quitar', e);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([b, widget.ab.ajustes]),
        builder: (context, _) {
          final t = Theme.of(context), a = widget.ab.ajustes;
          return Column(mainAxisSize: MainAxisSize.min, children: [
            for (final x in BancoSonidos.values)
              ListTile(
                contentPadding: EdgeInsets.zero,
                enabled: b.baja == null,
                selected: b.usado == x,
                leading: Icon(b.usado == x ? Icons.radio_button_checked : Icons.radio_button_off),
                title: Text(x.nombre),
                subtitle: Text('${x.que}${x.tamano > 0 ? ' ${tamanoTexto(x.tamano)}.' : ''}'),
                onTap: () => unawaited(_elegir(x)),
                trailing: x == BancoSonidos.dentro
                    ? const SizedBox(width: 48)
                    : b.hay(x)
                        ? IconButton(tooltip: 'Quitar: ${x.nombre}', onPressed: b.baja == null ? () => unawaited(_quitar(x)) : null, icon: const Icon(Icons.delete_outline))
                        : IconButton(
                            tooltip: x == BancoSonidos.propio ? 'Elegir el archivo' : 'Descargar: ${x.nombre}',
                            onPressed: b.baja == null ? () => unawaited(_elegir(x)) : null,
                            icon: Icon(x == BancoSonidos.propio ? Icons.folder_open : Icons.download)),
              ),
            // Guarda su sitio aunque no se descargue nada: así no se mueve lo demás.
            SizedBox(
              height: 40,
              child: b.baja == null
                  ? null
                  : Row(children: [
                      Expanded(child: LinearProgressIndicator(value: b.baja == 0 ? null : b.baja)),
                      const SizedBox(width: 10),
                      Text('${(b.baja! * 100).round()} %', style: t.textTheme.labelLarge),
                      TextButton(onPressed: b.dejar, child: const Text('Cancelar')),
                    ]),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Eco de sala'),
              subtitle: const Text('Sin él suena más seco.'),
              value: a.salaMidi,
              onChanged: (v) {
                a.salaMidi = v;
                unawaited(b.poner().catchError((Object e) => debugPrint('Sin sonidos: $e')));
              },
            ),
          ]);
        },
      );
}
