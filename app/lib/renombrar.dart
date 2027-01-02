// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'abridor.dart';
import 'ajustes.dart';
import 'archivos.dart';
import 'busqueda.dart' show claveArchivo;
import 'campo.dart';
import 'coleccion.dart';
import 'dibujo.dart';
import 'movible.dart';
import 'nombres.dart';

export 'nombres.dart';

/// Cambia el nombre de un archivo y lo apunta en todas las listas.
Future<Elemento> _cambiar(Abridor a, String id, String nombre, {required String antes}) async {
  final e = await a.archivos.renombrar(id, nombre);
  a.ajustes.renombrado(id, e, nombre: antes);
  a.indice.renombrado(id, e);
  return e;
}

/// Pregunta el nombre nuevo de un archivo. true si se ha cambiado. [alDeshacer]: si luego se vuelve atrás.
Future<bool> renombrarArchivo(NavigatorState nav, Abridor a, String id, String nombre, {VoidCallback? alDeshacer}) async {
  if (a.enLector(id)) {
    avisar(nav, 'No se le puede cambiar el nombre ahora', const FormatException('La tienes abierta en el atril: ciérrala antes.'));
    return false;
  }
  final (base, ext) = partir(nombre);
  final n = await dialogo<String>(context: nav.context, builder: (_) => _PedirNombre(base, ext, original: a.ajustes.nombreOriginal(id)));
  if (n == null || n == base) return false;
  try {
    final e = await _cambiar(a, id, '$n$ext', antes: nombre);
    if (nav.mounted) {
      ScaffoldMessenger.of(nav.context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(
            duration: const Duration(seconds: 8),
            content: Text('Ahora se llama «${e.nombre}»'),
            action: SnackBarAction(
                label: 'Deshacer',
                onPressed: () async {
                  try {
                    await _cambiar(a, e.id, nombre, antes: e.nombre);
                    alDeshacer?.call();
                  } catch (x) {
                    avisar(nav, 'No se ha podido deshacer', x);
                  }
                })));
    }
    return true;
  } catch (e) {
    avisar(nav, 'No se ha podido cambiar el nombre', e);
    return false;
  }
}

class _PedirNombre extends StatefulWidget {
  const _PedirNombre(this.nombre, this.extension, {this.original});
  final String nombre, extension;

  /// Cómo se llamaba al principio. null: no se le ha cambiado.
  final String? original;

  @override
  State<_PedirNombre> createState() => _PedirNombreState();
}

class _PedirNombreState extends State<_PedirNombre> {
  late final _c = TextEditingController(text: widget.nombre)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.nombre.length);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// La primera letra, siempre en mayúscula, salvo al volver al nombre que tenía.
  String get _nuevo => _c.text == _original ? _c.text : Mayusculas.primera.poner(nombreValido(_c.text));
  late final _original = widget.original == null ? null : partir(widget.original!).$1;
  void _aceptar() => _nuevo.isEmpty ? null : Navigator.pop(context, _nuevo);

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Cambiar el nombre del archivo'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
            controller: _c,
            autofocus: true,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.done,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(border: const OutlineInputBorder(), suffixText: widget.extension),
            onSubmitted: (_) => _aceptar(),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final m in [Mayusculas.palabras, Mayusculas.primera])
              OutlinedButton(
                  onPressed: () => setState(() => _c.text = m.poner(m == Mayusculas.primera ? _c.text.toLowerCase() : _c.text)),
                  child: Text(m.nombre)),
            if (_original case final o?)
              OutlinedButton.icon(
                  onPressed: () => setState(() => _c.text = o), icon: const Icon(Icons.undo, size: 18), label: const Text('El nombre original')),
          ]),
          const SizedBox(height: 8),
          Text('Solo cambia el nombre. Lo de dentro, tu copia anotada y las colecciones siguen igual.',
              style: Theme.of(context).textTheme.bodySmall),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(onPressed: _aceptar, child: const Text('Cambiar')),
        ],
      );
}

/// Hace los cambios. Si algo falla, para ahí: lo cambiado, cambiado está. Devuelve lo necesario para volver atrás.
Future<(List<Cambio> hechos, Object? fallo)> cambiarNombres(Abridor a, List<Cambio> l, {void Function(int)? alIr}) async {
  final hechos = <Cambio>[];
  final ids = {for (final c in l) c: c.id};
  // Si uno va a coger el nombre que otro todavía tiene, ese se aparta antes.
  final ocupa = {for (final c in l) c.antes.toLowerCase(): c};
  final apartados = <Cambio>[];
  try {
    for (final c in l) {
      final o = ocupa[c.despues.toLowerCase()];
      if (o != null && o != c && !apartados.contains(o)) {
        final (b, e) = partir(o.antes);
        ids[o] = (await _cambiar(a, ids[o]!, '$b ~$e', antes: o.antes)).id;
        apartados.add(o);
      }
    }
    for (final (i, c) in l.indexed) {
      alIr?.call(i);
      final e = await _cambiar(a, ids[c]!, c.despues, antes: c.antes);
      ids[c] = e.id;
      apartados.remove(c);
      hechos.add(Cambio(e.id, e.nombre, c.antes));
    }
    return (hechos, null);
  } catch (e) {
    for (final o in apartados) {
      try {
        await _cambiar(a, ids[o]!, o.antes, antes: o.antes);
      } catch (x) {
        debugPrint('Se queda con «~»: ${o.antes}: $x');
      }
    }
    return (hechos, e);
  }
}

enum _Que {
  numerar('Numerar'),
  quitar('Quitar el número'),
  original('Nombre original');

  const _Que(this.nombre);
  final String nombre;
}

/// Pone delante del nombre de cada archivo su número en la colección, viendo antes cómo queda.
class PantallaNumerar extends StatefulWidget {
  const PantallaNumerar({super.key, required this.abridor, required this.coleccion});
  final Abridor abridor;
  final Coleccion coleccion;

  @override
  State<PantallaNumerar> createState() => _PantallaNumerarState();
}

class _PantallaNumerarState extends State<PantallaNumerar> {
  ComoNumerar get _como => _a.ajustes.comoNumerar;
  void _poner(ComoNumerar c) => setState(() => _a.ajustes.comoNumerar = c);

  /// Qué se hace con los nombres.
  _Que _que = _Que.numerar;

  void _cambiaPieza(VoidCallback f) {
    setState(f);
    _a.ajustes.coleccionesCambiadas();
  }

  /// El número y la letra de una, en el sitio donde se ve cómo queda.
  Widget _suNumero(ThemeData t, Pieza p, (int, String) n, bool primera) {
    final cifras = '${n.$1}'.padLeft(_como.cifras.cifras, '0');
    return BotonMenu<VoidCallback>(
      tooltip: 'Su número y su letra',
      onSelected: _cambiaPieza,
      itemBuilder: (_) => [
        if (!primera) ...[
          CheckedPopupMenuItem(value: () => p.version = false, height: 40, checked: !p.version, child: const Text('Su propio número')),
          CheckedPopupMenuItem(value: () => p.version = true, height: 40, checked: p.version, child: const Text('El mismo que la anterior')),
          const PopupMenuDivider(height: 6),
        ],
        CheckedPopupMenuItem(value: () => p.letra = null, height: 40, checked: p.letra == null, child: const Text('La letra que le toque')),
        CheckedPopupMenuItem(value: () => p.letra = '', height: 40, checked: p.letra == '', child: const Text('Sin letra')),
        for (final x in const ['A', 'B', 'C', 'D', 'E', 'F'])
          CheckedPopupMenuItem(value: () => p.letra = x, height: 40, checked: p.letra == x, child: Text('Con la $x: $cifras$x')),
      ],
      child: Container(
        constraints: const BoxConstraints(minWidth: 64),
        padding: const EdgeInsets.fromLTRB(10, 7, 2, 7),
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: p.version || p.letra != null ? t.colorScheme.secondaryContainer : null,
            border: Border.all(color: t.colorScheme.outlineVariant)),
        child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('$cifras${n.$2}', style: t.textTheme.titleSmall?.copyWith(color: t.colorScheme.primary)),
          const Icon(Icons.arrow_drop_down, size: 20),
        ]),
      ),
    );
  }
  int? _van;

  Abridor get _a => widget.abridor;

  Future<void> _hacer(List<Cambio> l) async {
    final nav = Navigator.of(context);
    if (l.any((c) => _a.enLector(c.id))) {
      return avisar(nav, 'Ahora no se puede', const FormatException('Tienes una de estas partituras abierta en el atril: ciérrala antes.'));
    }
    final claves = {for (final c in l) claveArchivo(c.id)};
    final otras = [
      for (final o in _a.ajustes.colecciones)
        if (o != widget.coleccion && o.piezas.any((p) => p.partitura.ids.any((id) => claves.contains(claveArchivo(id))))) '«${o.nombre}»',
    ];
    final que = l.length == 1 ? 'el nombre de 1 archivo' : 'el nombre de ${l.length} archivos';
    if (!await confirmar(
        context,
        '¿Cambiar los nombres?',
        'Se cambiará $que en su carpeta. Lo de dentro no se toca, y desde aquí podrás volver a los nombres de antes.'
            '${otras.isEmpty ? '' : '\n\nTambién se verán con el nombre nuevo en ${otras.join(', ')}.'}',
        'Cambiar')) {
      return;
    }
    setState(() => _van = 0);
    final (hechos, fallo) = await cambiarNombres(_a, l, alIr: (i) => mounted ? setState(() => _van = i) : null);
    if (!nav.mounted) return;
    if (mounted) nav.pop();
    final hecho = hechos.length == 1 ? '1 archivo cambiado' : '${hechos.length} archivos cambiados';
    ScaffoldMessenger.of(nav.context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        duration: const Duration(seconds: 10),
        content: Text(fallo == null ? '$hecho de nombre.' : '$hecho. El siguiente no se ha podido: ${motivo(fallo)}'),
        action: hechos.isEmpty
            ? null
            : SnackBarAction(
                label: 'Deshacer',
                onPressed: () async {
                  final (h, f) = await cambiarNombres(_a, hechos);
                  if (!nav.mounted) return;
                  ScaffoldMessenger.of(nav.context).showSnackBar(SnackBar(
                      content: Text(f == null ? 'Vuelven a llamarse como antes.' : 'Solo se han podido devolver ${h.length}. ${motivo(f)}')));
                }),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), como = _como, ajustes = _a.ajustes;
    String? antes(Reciente r) => ajustes.nombreOriginal(r.ids.first);
    final l = switch (_que) {
      _Que.numerar => numerar(widget.coleccion, como),
      _Que.quitar => desnumerar(widget.coleccion),
      _Que.original => desnumerar(widget.coleccion, original: antes),
    };
    final vistas = <String>{}, piezas = [for (final p in widget.coleccion.piezas) if (vistas.add(p.partitura.clave)) p], n = puestos(piezas, letra: como.letra);
    final van = [for (final c in l) if (c.cambia) c];
    return PopScope(
      canPop: _van == null,
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: Row(children: [
            const Dibujo('pencil', tamano: 26),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Numerar los archivos', style: t.textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(widget.coleccion.nombre, style: t.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
          ]),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: FilledButton(
              onPressed: van.isEmpty || _van != null ? null : () => _hacer(van),
              child: Text(_van != null
                  ? 'Cambiando ${_van! + 1} de ${van.length}…'
                  : van.isEmpty
                      ? (_que == _Que.original ? 'Ya tienen el nombre original' : 'Ya se llaman así')
                      : 'Cambiar ${van.length == 1 ? '1 nombre' : '${van.length} nombres'}'),
            ),
          ),
        ),
        body: AbsorbPointer(
          absorbing: _van != null,
          child: LayoutBuilder(builder: (context, hueco) {
            final mandos = <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(children: [
                for (final x in _Que.values)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: ChoiceChip(
                        label: SizedBox(width: double.infinity, child: FittedBox(fit: BoxFit.scaleDown, child: Text(x.nombre, softWrap: false))),
                        selected: _que == x,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _que = x),
                      ),
                    ),
                  ),
              ]),
            ),
            if (_que == _Que.numerar) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
              child: LayoutBuilder(builder: (context, z) {
                final campos = <Widget>[
                  Campo<Numeracion>('Número', como.cifras.nombre, [for (final x in Numeracion.values) (x, x.nombre, '')], como.cifras,
                      (x) => _poner(como.con(cifras: x))),
                  Campo<bool>('Letra detrás', como.letra ? '${como.cifras.nombre}A' : 'Sin letra', const [
                    (false, 'Sin letra', 'Solo la llevan las que tienen otra versión'),
                    (true, 'Con letra', 'La A deja sitio para meter otra después: 01B'),
                  ], como.letra, (x) => _poner(como.con(letra: x))),
                  Campo<Espacios>('Espacios', como.espacios.nombre, [
                    for (final x in Espacios.values) (x, x.nombre, ComoNumerar(espacios: x).nombre('01', 'Vals de Ana')),
                  ], como.espacios, (x) => _poner(como.con(espacios: x))),
                  Campo<Mayusculas>('Mayúsculas', como.mayusculas.nombre, [for (final x in Mayusculas.values) (x, x.nombre, '')], como.mayusculas,
                      (x) => _poner(como.con(mayusculas: x))),
                ];
                final n = z.maxWidth >= 640 ? 4 : 2;
                return Wrap(spacing: 6, runSpacing: 6, children: [for (final c in campos) SizedBox(width: (z.maxWidth - (n - 1) * 6) / n - 0.01, child: c)]);
              }),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(spacing: 8, runSpacing: 6, children: [
                  FilterChip(
                      label: const Text('Sin tildes, ñ ni signos'), selected: como.sencillo, showCheckmark: false, visualDensity: VisualDensity.compact,
                      avatar: Icon(como.sencillo ? Icons.check_box : Icons.check_box_outline_blank, size: 18),
                      onSelected: (v) => _poner(como.con(sencillo: v))),
                  FilterChip(
                      label: const Text('Quitar su número de antes'), selected: como.quitar, showCheckmark: false, visualDensity: VisualDensity.compact,
                      avatar: Icon(como.quitar ? Icons.check_box : Icons.check_box_outline_blank, size: 18),
                      onSelected: (v) => _poner(como.con(quitar: v))),
                ]),
              ),
            ),
            ],
            ];
            final lista = ListView.builder(
                itemCount: l.length,
                itemBuilder: (_, i) {
                  final c = l[i];
                  return Container(
                    color: i.isOdd ? t.colorScheme.surfaceContainerLow : null,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(c.despues, style: t.textTheme.bodyLarge),
                          Text(c.pega ?? (c.cambia ? 'Ahora: ${c.antes}' : 'Se queda igual'),
                              style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                        ]),
                      ),
                      if (_que == _Que.numerar) ...[const SizedBox(width: 8), _suNumero(t, piezas[i], n[i], i == 0)],
                    ]),
                  );
                },
              );
            // Con el móvil tumbado, los mandos a un lado: debajo no quedaría sitio para la lista.
            return hueco.maxHeight < 420 && hueco.maxWidth > 560
                ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    SizedBox(width: math.min(360, hueco.maxWidth * 0.46), child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.topCenter, child: SizedBox(width: 360, child: Column(mainAxisSize: MainAxisSize.min, children: mandos)))),
                    const VerticalDivider(width: 1),
                    Expanded(child: lista),
                  ])
                : Column(children: [...mandos, const Divider(height: 1), Expanded(child: lista)]);
          }),
        ),
      ),
    );
  }
}
