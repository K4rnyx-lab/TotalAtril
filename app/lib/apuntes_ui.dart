// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'abridor.dart';
import 'ajustes.dart';
import 'apartados.dart';
import 'apuntes.dart';
import 'archivos.dart';
import 'dibujo.dart';
import 'colocar_fotos.dart';
import 'fotos_nota.dart';
import 'grabacion.dart' show esAudio;
import 'movible.dart';
import 'sesion.dart' show nombreObra;
import 'sincro_ui.dart';
import 'tinta.dart';

Color? papelDe(BuildContext context, ColorNota c) => Theme.of(context).brightness == Brightness.dark ? c.oscuro : c.claro;

String cuandoFue(DateTime d) {
  final hoy = DateTime.now(), dias = DateTime(hoy.year, hoy.month, hoy.day).difference(DateTime(d.year, d.month, d.day)).inDays;
  return switch (dias) {
    0 => 'Hoy, ${d.hour}:${'${d.minute}'.padLeft(2, '0')}',
    1 => 'Ayer',
    _ => '${d.day}/${d.month}/${d.year}',
  };
}

/// Lo que se dice de una nota en una sola línea.
String resumenDe(Apunte a) => [
      if (a.lista case final l?) 'Lista · ${a.hechos} de ${l.length}',
      cuandoFue(a.cambiado),
      if (a.partitura case final r?) 'con «${nombreObra(r.nombre)}»',
    ].join(' · ');

typedef OpcionesNota = List<(String, String, VoidCallback)>;

/// Lo que se puede hacer con una nota desde una lista.
OpcionesNota opcionesDe(BuildContext context, Abridor ab, Apunte a, {bool enEditor = false}) {
  final n = ab.ajustes.apuntes, nav = Navigator.of(context);
  if (a.tirado != null) {
    return [
      ('counterclockwise_arrows_button', 'Recuperar', () => n.cambiar(a, () => a.tirado = null)),
      ('wastebasket', 'Eliminar para siempre…', () => unawaited(_eliminar(nav, n, [a]))),
    ];
  }
  return [
    if (!enEditor) ('pencil', 'Abrir', () => unawaited(abrirApunte(nav, ab, a))),
    if (!enEditor) ('round_pushpin', a.fijado ? 'Quitar de arriba' : 'Fijar arriba', () => n.cambiar(a, () => a.fijado = !a.fijado)),
    if (!enEditor) ('artist_palette', 'Color…', () => unawaited(elegirColor(context, n, a))),
    if (!enEditor) ('clipboard', 'Etiquetas…', () => unawaited(elegirEtiquetas(context, n, a))),
    if (!enEditor) ('partitura', a.partitura == null ? 'Unir a una partitura…' : 'Su partitura…', () => unawaited(unirPartitura(nav, ab, a))),
    ('dos_hojas', 'Duplicar', () => n.cambiar(a.copia())),
    if (!a.sinTexto) ('page_facing_up', 'Copiar el texto', () => unawaited(_copiar(nav, a))),
    if (!a.vacio) ('printer', 'Imprimir o guardar en PDF…', () => unawaited(ab.imprimirNota(nav, a))),
    if (ab.archivos.puedeCompartir && !a.vacio) ('outbox_tray', 'Compartir…', () => unawaited(_compartir(nav, ab, a))),
    ('card_index_dividers', a.archivado ? 'Sacar del archivo' : 'Archivar', () {
      n.cambiar(a, () => a.archivado = !a.archivado);
      if (enEditor) nav.pop();
    }),
    ('wastebasket', 'Llevar a la papelera…', () async {
      if (await _tirar(nav, n, a) && enEditor && nav.mounted) nav.pop();
    }),
  ];
}

Future<void> _copiar(NavigatorState nav, Apunte a) async {
  await Clipboard.setData(ClipboardData(text: a.entero));
  if (nav.mounted) avisoCorto(nav, 'Copiado.');
}

enum _Como {
  pdf('page_facing_up', 'En PDF, en hojas DIN A4'),
  texto('clipboard', 'Solo el texto'),
  mano('pencil', 'Lo escrito a mano, como imagen'),
  fotos('camera', 'Las fotos');

  const _Como(this.dibujo, this.nombre);
  final String dibujo, nombre;
}

Future<void> _compartir(NavigatorState nav, Abridor ab, Apunte a) async {
  final como = await dialogo<_Como>(
    context: nav.context,
    builder: (d) => AlertDialog(
      title: const Text('Compartir la nota'),
      contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final x in _Como.values)
          if (switch (x) { _Como.pdf => true, _Como.texto => !a.sinTexto, _Como.mano => a.tinta.isNotEmpty, _Como.fotos => a.fotos.isNotEmpty })
            ListTile(leading: Dibujo(x.dibujo), title: Text(x.nombre), onTap: () => Navigator.pop(d, x)),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar'))],
    ),
  );
  if (como == null) return;
  final n = ab.ajustes.apuntes;
  try {
    switch (como) {
      case _Como.pdf:
        await ab.compartirNota(a);
      case _Como.texto:
        await ab.archivos.enviarTexto(a.entero, a.nombre);
      case _Como.mano:
        await ab.archivos.enviar([await imagenTinta(a, await Directory.systemTemp.createTemp('nota'))]);
      case _Como.fotos:
        await ab.archivos.enviar([for (final f in a.fotos) n.rutaFoto(f)]);
    }
  } catch (e) {
    avisar(nav, 'No se ha podido compartir', e);
  }
}

Future<bool> _tirar(NavigatorState nav, Apuntes n, Apunte a) async {
  if (!await confirmar(nav.context, '¿Llevar a la papelera?', '«${a.nombre}» se queda en la papelera hasta que la elimines de ahí.', 'Llevar')) return false;
  n.cambiar(a, () => a.tirado = DateTime.now());
  return true;
}

Future<void> _eliminar(NavigatorState nav, Apuntes n, List<Apunte> l) async {
  if (await confirmar(nav.context, l.length == 1 ? '¿Eliminar esta nota?' : '¿Vaciar la papelera?',
      l.length == 1 ? '«${l.single.nombre}» no se podrá recuperar.' : 'Se eliminan ${l.length} notas y no se podrán recuperar.', 'Eliminar')) {
    n.borrar(l);
  }
}

Future<void> elegirColor(BuildContext context, Apuntes n, Apunte a) => dialogo<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Color de la nota'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [Wrap(spacing: 10, runSpacing: 10, children: [
          for (final c in ColorNota.values)
            Tooltip(
              message: c.nombre,
              child: Semantics(
                button: true,
                selected: a.color == c,
                child: InkResponse(
                  onTap: () {
                    n.cambiar(a, () => a.color = c);
                    Navigator.pop(d);
                  },
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: papelDe(d, c),
                        border: Border.all(width: a.color == c ? 3 : 1, color: a.color == c ? Theme.of(d).colorScheme.primary : Theme.of(d).colorScheme.outline)),
                    child: c == ColorNota.ninguno ? const Icon(Icons.format_color_reset_outlined) : a.color == c ? const Icon(Icons.check) : null,
                  ),
                ),
              ),
            ),
        ]),
          if (a.lista == null) ...[
            const SizedBox(height: 14),
            FilterChip(
              avatar: const Icon(Icons.view_headline, size: 18),
              label: const Text('Con rayas, como un cuaderno'),
              selected: a.rayado,
              onSelected: (si) {
                n.cambiar(a, () => a.rayado = si);
                Navigator.pop(d);
              },
            ),
          ],
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cerrar'))],
      ),
    );

/// Marcar las que ya hay o escribir una nueva.
Future<void> elegirEtiquetas(BuildContext context, Apuntes n, Apunte a) async {
  final c = TextEditingController();
  await dialogo<void>(
    context: context,
    builder: (d) => StatefulBuilder(builder: (d, pinta) {
      void nueva() {
        final x = conMayuscula(c.text.trim());
        if (x.isEmpty) return;
        final ya = n.etiquetas.where((e) => sinAcentos(e) == sinAcentos(x)).firstOrNull ?? x;
        if (!a.etiquetas.contains(ya)) n.cambiar(a, () => a.etiquetas.add(ya));
        c.clear();
        pinta(() {});
      }

      return AlertDialog(
        title: const Text('Etiquetas'),
        content: SizedBox(
          width: 340,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: c,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => nueva(),
              decoration: InputDecoration(
                  labelText: 'Etiqueta nueva', border: const OutlineInputBorder(), isDense: true, suffixIcon: IconButton(tooltip: 'Añadir', icon: const Icon(Icons.add), onPressed: nueva)),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final e in {...n.etiquetas, ...a.etiquetas})
                    FilterChip(
                      label: Text(e),
                      selected: a.etiquetas.contains(e),
                      onSelected: (si) => pinta(() => n.cambiar(a, () => si ? a.etiquetas.add(e) : a.etiquetas.remove(e))),
                    ),
                ]),
              ),
            ),
          ]),
        ),
        actions: [
          FilledButton(
              onPressed: () {
                nueva();
                Navigator.pop(d);
              },
              child: const Text('Listo')),
        ],
      );
    }),
  );
}

String conMayuscula(String x) => x.isEmpty ? x : x[0].toUpperCase() + x.substring(1);

Future<void> unirPartitura(NavigatorState nav, Abridor ab, Apunte a) =>
    unirA(nav, ab, a.partitura, esto: 'La nota', abrir: () => abrirSuya(nav, ab, a), poner: (r) => ab.ajustes.apuntes.cambiar(a, () => a.partitura = r));

/// Une algo (una nota, un audio) a una partitura de las usadas o a otra, la abre o la separa. [ya], la que tiene.
Future<void> unirA(NavigatorState nav, Abridor ab, Reciente? ya,
    {required String esto, required Future<void> Function() abrir, required void Function(Reciente?) poner}) async {
  final abierta = ab.abierta, vistas = <String>{?ya?.clave};
  final l = [
    for (final r in [?abierta, ...ab.ajustes.recientes, ...ab.ajustes.favoritas])
      if (!esAudio(r.nombre) && vistas.add(r.clave)) r,
  ];
  final que = await dialogo<Object>(
    context: nav.context,
    builder: (d) => AlertDialog(
      title: Text(ya == null ? 'Unir a una partitura' : 'Su partitura'),
      contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (ya != null) ...[
            ListTile(leading: const Dibujo('partitura'), title: Text(nombreObra(ya.nombre)), subtitle: const Text('Abrir'), onTap: () => Navigator.pop(d, 'abrir')),
            ListTile(leading: const Icon(Icons.link_off), title: const Text('Separar de la partitura…'), onTap: () => Navigator.pop(d, 'separar')),
            const Divider(),
          ],
          ListTile(leading: const Dibujo('open_file_folder'), title: Text(ya == null ? 'Elegir un archivo…' : 'Cambiar por otro archivo…'), onTap: () => Navigator.pop(d, 'elegir')),
          if (l.isNotEmpty)
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final r in l)
                  ListTile(
                    dense: true,
                    leading: Dibujo(dibujoDe(r.nombre)),
                    title: Text(r.nombre, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: r.clave == abierta?.clave ? const Text('La que está abierta') : null,
                    onTap: () => Navigator.pop(d, r),
                  ),
              ]),
            ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar'))],
    ),
  );
  if (!nav.mounted) return;
  try {
    switch (que) {
      case 'abrir':
        await abrir();
      case 'separar':
        if (await confirmar(nav.context, '¿Separar de la partitura?', '$esto y la partitura se quedan como están, pero sin unir.', 'Separar')) {
          poner(null);
          for (final id in ya?.ids ?? const <String>[]) {
            unawaited(ab.soltar(id));
          }
        }
      case 'elegir':
        final e = (await ab.archivos.elegirArchivos())?.firstOrNull;
        if (e != null) poner(Reciente([e.id], e.nombre));
      case final Reciente r:
        poner(Reciente([...r.ids], r.nombre, sub: r.sub));
    }
  } catch (e) {
    avisar(nav, 'No se ha podido elegir la partitura', e);
  }
}

Future<void> abrirSuya(NavigatorState nav, Abridor ab, Apunte a) async {
  final r = a.partitura;
  if (r == null) return;
  if (ab.abierta?.clave == r.clave) return ab.ir(nav, Apartado.lector);
  await ab.abrir(nav, Reciente([...r.ids], r.nombre, sub: r.sub), seguir: true);
}

/// La nota viene de otro aparato y aquí no se sabe dónde está su partitura: se busca o se pregunta.
Future<void> unirLejos(NavigatorState nav, Abridor ab, Apunte a) async {
  final n = a.partituraLejos!;
  if (ab.conocida(n) case final r?) {
    ab.ajustes.apuntes.cambiar(a, () => a.partitura = r);
    return abrirSuya(nav, ab, a);
  }
  if (await confirmar(nav.context, '¿Dónde está «${nombreObra(n)}»?', 'La nota se unió a esa partitura en otro aparato. Elígela aquí para poder abrirla.', 'Elegir…') && nav.mounted) {
    await unirPartitura(nav, ab, a);
  }
}

const _enApunte = RouteSettings(name: 'apunte');

/// La que solo está escrita a mano se abre por su hoja.
Future<void> abrirApunte(NavigatorState nav, Abridor ab, Apunte a) => a.sinTexto && a.tinta.isNotEmpty
    ? escribirAMano(nav, ab, a)
    : nav.push(MaterialPageRoute<void>(settings: _enApunte, builder: (_) => NotaAbierta(abridor: ab, apunte: a, child: PantallaApunte(abridor: ab, apunte: a))));

Future<void> escribirAMano(NavigatorState nav, Abridor ab, Apunte a, {bool desdeNota = false}) => nav.push(MaterialPageRoute<void>(
    settings: _enApunte,
    builder: (_) => NotaAbierta(abridor: ab, apunte: a, child: PantallaTinta(
          apuntes: ab.ajustes.apuntes,
          apunte: a,
          alFoto: (b, hoja) async {
            final antes = {...a.fotos};
            // Con alguna ya puesta, se puede venir solo a moverlas.
            final c = await dondeFoto(b, ab);
            if (c == null || !await anadirFotos(nav, ab, a, c) || !nav.mounted) return;
            await colocarFotos(nav, ab, a, fotos: [for (final f in a.fotos) if (!antes.contains(f)) f], aMano: hoja);
          },
          alColocar: (hoja) => colocarFotos(nav, ab, a, aMano: hoja),
          imprimir: () => unawaited(ab.imprimirNota(nav, a)),
          compartir: ab.archivos.puedeCompartir ? () => unawaited(_compartir(nav, ab, a)) : null,
          conTexto: desdeNota ? null : () => nav.pushReplacement(MaterialPageRoute<void>(settings: _enApunte, builder: (_) => NotaAbierta(abridor: ab, apunte: a, child: PantallaApunte(abridor: ab, apunte: a, enfocar: false)))),
        ))));

Future<void> colocarFotos(NavigatorState nav, Abridor ab, Apunte a, {List<String> fotos = const [], int? aMano}) =>
    nav.push(MaterialPageRoute<void>(settings: _enApunte, builder: (_) => PantallaColocar(abridor: ab, apunte: a, fotos: fotos, aMano: aMano)));

/// Una nota que empieza por una foto. [boton]: donde sale el menú.
Future<void> nuevaConFoto(BuildContext boton, Abridor ab, {Reciente? de, List<String> etiquetas = const [], DeFoto? donde}) async {
  final nav = Navigator.of(boton), a = Apunte(etiquetas: [...etiquetas], partitura: de == null ? null : Reciente([...de.ids], de.nombre, sub: de.sub));
  final c = donde ?? await dondeFoto(boton, ab);
  if (c != null && await anadirFotos(nav, ab, a, c) && nav.mounted) await abrirApunte(nav, ab, a);
}

/// Una hoja nueva, con el papel de la última vez.
Future<void> nuevaAMano(NavigatorState nav, Abridor ab, {Reciente? de, List<String> etiquetas = const []}) => escribirAMano(
    nav, ab, Apunte(papel: ab.ajustes.apuntes.pluma.papel, etiquetas: [...etiquetas], partitura: de == null ? null : Reciente([...de.ids], de.nombre, sub: de.sub)));

Future<void> nuevoApunte(NavigatorState nav, Abridor ab, {bool lista = false, Reciente? de, List<String> etiquetas = const []}) => abrirApunte(
    nav,
    ab,
    Apunte(
        lista: lista ? [Punto('')] : null, etiquetas: [...etiquetas], partitura: de == null ? null : Reciente([...de.ids], de.nombre, sub: de.sub)));

// ---- Todas las notas --------------------------------------------------------

class PantallaApuntes extends StatefulWidget {
  const PantallaApuntes({super.key, required this.abridor, this.solo});
  final Abridor abridor;

  /// Solo las de esta partitura.
  final Reciente? solo;

  @override
  State<PantallaApuntes> createState() => _PantallaApuntesState();
}

class _PantallaApuntesState extends State<PantallaApuntes> {
  Abridor get _ab => widget.abridor;
  Apuntes get _n => _ab.ajustes.apuntes;
  final _texto = TextEditingController();
  late Reciente? _solo = widget.solo;
  SitioNotas _sitio = SitioNotas.notas;
  final Set<String> _etiquetas = {};
  ColorNota? _color;
  bool? _listas;
  Offset _dedo = Offset.zero;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  Future<void> _menu(Apunte a) async {
    final f = await desplegar<VoidCallback>(context, _dedo & Size.zero, _entradas(opcionesDe(context, _ab, a)));
    f?.call();
  }

  Future<void> _filtrar(BuildContext boton) async {
    final r = boton.findRenderObject()! as RenderBox;
    Widget fila(Widget icono, String x, bool si) => Row(children: [icono, const SizedBox(width: 12), Expanded(child: Text(x)), const SizedBox(width: 8), Marca(si)]);
    final colores = {for (final a in _n.todos) a.color}.where((c) => c != ColorNota.ninguno).toList()..sort((x, y) => x.index - y.index);
    final f = await desplegar<VoidCallback>(context, r.localToGlobal(Offset.zero) & r.size, [
      PopupMenuItem(height: 44, value: () => _listas = _listas == true ? null : true, child: fila(const Icon(Icons.checklist), 'Solo listas', _listas == true)),
      PopupMenuItem(height: 44, value: () => _listas = _listas == false ? null : false, child: fila(const Icon(Icons.notes), 'Solo textos', _listas == false)),
      for (final e in _n.etiquetas)
        PopupMenuItem(height: 44, value: () => _etiquetas.remove(e) || _etiquetas.add(e), child: fila(const Icon(Icons.label_outline), e, _etiquetas.contains(e))),
      for (final c in colores)
        PopupMenuItem(height: 44, value: () => _color = _color == c ? null : c, child: fila(Icon(Icons.circle, color: papelDe(context, c)), c.nombre, _color == c)),
    ]);
    if (f != null && mounted) setState(f);
  }

  Widget _tarjeta(Apunte a, bool lista) {
    final t = Theme.of(context), c = t.colorScheme, papel = papelDe(context, a.color);
    final puntos = a.lista, ver = lista ? 3 : 8;
    // Lo que queda por hacer, primero.
    final l = puntos == null ? const <Punto>[] : [...puntos.where((p) => !p.hecho), ...puntos.where((p) => p.hecho)];
    return Card(
      key: ValueKey(a.id),
      margin: EdgeInsets.zero,
      elevation: 0,
      color: papel ?? c.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: papel == null ? c.outlineVariant : Color.lerp(papel, c.outline, 0.35)!)),
      child: Stack(children: [
        InkWell(
        onTap: () => a.tirado == null ? unawaited(abrirApunte(Navigator.of(context), _ab, a)) : unawaited(_menu(a)),
        onLongPress: () => _menu(a),
        onSecondaryTap: () => _menu(a),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (a.titulo.trim().isNotEmpty)
              Padding(
                padding: EdgeInsets.only(right: a.fijado ? 26 : 8, bottom: 4),
                child: Text(a.titulo.trim(), maxLines: 3, overflow: TextOverflow.ellipsis, style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              ),
            if (a.fotos.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(right: 8, bottom: 6),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    height: lista ? 90 : 130,
                    child: Row(children: [
                      for (final (i, f) in a.fotos.take(2).indexed) ...[
                        if (i > 0) const SizedBox(width: 3),
                        Expanded(
                          child: Stack(fit: StackFit.expand, children: [
                            FotoNota(_n.rutaFoto(f)),
                            if (i == 1 && a.fotos.length > 2)
                              ColoredBox(color: Colors.black45, child: Center(child: Text('+${a.fotos.length - 2}', style: const TextStyle(color: Colors.white, fontSize: 22)))),
                          ]),
                        ),
                      ],
                    ]),
                  ),
                ),
              ),
            if (a.tinta.isNotEmpty) Padding(padding: const EdgeInsets.only(right: 8, bottom: 4), child: VistaTinta(a, alto: lista ? 90 : 170)),
            if (a.texto.trim().isNotEmpty)
              Padding(padding: const EdgeInsets.only(right: 8), child: Text(a.texto.trim(), maxLines: ver, overflow: TextOverflow.ellipsis, style: t.textTheme.bodyMedium)),
            for (final p in l.take(ver))
              InkWell(
                onTap: a.tirado != null ? null : () => _n.cambiar(a, () => p.hecho = !p.hecho, true),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(p.hecho ? Icons.check_box_outlined : Icons.check_box_outline_blank, size: 20, color: c.onSurfaceVariant),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(p.texto,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: t.textTheme.bodyMedium?.copyWith(decoration: p.hecho ? TextDecoration.lineThrough : null, color: p.hecho ? c.onSurfaceVariant : null))),
                  ]),
                ),
              ),
            if (l.length > ver) Text('y ${l.length - ver} más', style: t.textTheme.bodySmall),
            if (a.vacio) Text('Nota vacía', style: t.textTheme.bodyMedium?.copyWith(fontStyle: FontStyle.italic)),
            const SizedBox(height: 4),
            Row(children: [
              Expanded(
                child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  if (a.partitura case final r?)
                    _Sello(Icons.music_note, nombreObra(r.nombre), a.tirado != null ? null : () => unawaited(abrirSuya(Navigator.of(context), _ab, a)))
                  else if (a.partituraLejos case final n?)
                    _Sello(Icons.music_off_outlined, nombreObra(n), a.tirado != null ? null : () => unawaited(unirLejos(Navigator.of(context), _ab, a))),
                  for (final e in a.etiquetas) _Sello(Icons.label_outline, e),
                  Text(cuandoFue(a.tirado ?? a.cambiado), style: t.textTheme.bodySmall),
                ]),
              ),
              BotonMenu<VoidCallback>(tooltip: 'Opciones de ${a.nombre}', onSelected: (f) => f(), itemBuilder: (_) => _entradas(opcionesDe(context, _ab, a))),
            ]),
          ]),
        ),
        ),
        if (a.fijado) const Positioned(top: 8, right: 8, child: IgnorePointer(child: Dibujo('round_pushpin', tamano: 18))),
      ]),
    );
  }

  /// En columnas de distinto alto, cada nota en la que va más corta.
  Widget _columnas(List<Apunte> l, double ancho) {
    final n = !_n.tarjetas ? 1 : (ancho / 230).floor().clamp(ancho < 330 ? 1 : 2, 6), cols = List.generate(n, (_) => <Widget>[]), altos = List.filled(n, 0.0);
    for (final a in l) {
      var i = 0;
      for (var k = 1; k < n; k++) {
        if (altos[k] < altos[i] - 1) i = k;
      }
      final caben = ancho / n / 7.5;
      altos[i] += 60 +
          (a.fotos.isEmpty ? 0 : 136) +
          (a.tinta.isEmpty ? 0 : math.min(170, fondoTinta(a.tinta) * ancho / n / a.papel.ancho)) +
          (a.titulo.isEmpty ? 0 : 26) +
          20 * math.min(8, a.texto.split('\n').fold<int>(0, (s, x) => s + math.max(1, (x.length / caben).ceil()))) +
          30 * math.min(8, a.lista?.length ?? 0);
      cols[i].add(Padding(padding: const EdgeInsets.only(bottom: 10), child: _tarjeta(a, !_n.tarjetas)));
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final (i, x) in cols.indexed) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: Column(children: x))],
    ]);
  }

  @override
  Widget build(BuildContext context) => ConApartados(
        actual: Apartado.apuntes,
        ir: (a) => _ab.ir(Navigator.of(context), a),
        child: Listener(
          onPointerDown: (e) => _dedo = e.position,
          child: ListenableBuilder(
            listenable: _n,
            builder: (context, _) {
              final t = Theme.of(context), nav = Navigator.of(context), tirar = _sitio == SitioNotas.papelera, ancho = MediaQuery.sizeOf(context).width;
              final l = _n.en(_sitio, busca: _texto.text, etiquetas: _etiquetas, color: _color, de: _solo, listas: _listas);
              final hayFiltro = _etiquetas.isNotEmpty || _color != null || _listas != null || _solo != null;
              final arriba = tirar ? const <Apunte>[] : l.where((a) => a.fijado).toList(), otras = tirar ? l : l.where((a) => !a.fijado).toList();
              final chips = [
                if (_solo case final r?) ('De «${nombreObra(r.nombre)}»', () => _solo = null),
                for (final e in _etiquetas) (e, () => _etiquetas.remove(e)),
                if (_color case final c?) (c.nombre, () => _color = null),
                if (_listas case final x?) (x ? 'Solo listas' : 'Solo textos', () => _listas = null),
              ];
              Widget rotulo(String x) => Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 8), child: Text(x, style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.primary)));
              return Scaffold(
                backgroundColor: Colors.transparent,
                appBar: AppBar(
                  titleSpacing: 0,
                  scrolledUnderElevation: 0,
                  title: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: SegmentedButton<SitioNotas>(
                      showSelectedIcon: false,
                      style: const ButtonStyle(visualDensity: VisualDensity.compact),
                      segments: [for (final s in SitioNotas.values) ButtonSegment(value: s, label: Text(s.nombre, softWrap: false))],
                      selected: {_sitio},
                      onSelectionChanged: (s) => setState(() => _sitio = s.single),
                    ),
                  ),
                  actions: [
                    BotonNube(_ab),
                    IconButton(
                        tooltip: _n.tarjetas ? 'Ver una debajo de otra' : 'Ver en tarjetas',
                        icon: Icon(_n.tarjetas ? Icons.view_agenda_outlined : Icons.grid_view),
                        onPressed: () => _n.tarjetas = !_n.tarjetas),
                    BotonMenu<OrdenNotas>(
                      tooltip: 'Ordenar',
                      onSelected: (o) => _n.orden = o,
                      itemBuilder: (_) => [
                        for (final o in OrdenNotas.values)
                          PopupMenuItem(value: o, height: 44, child: Row(children: [Expanded(child: Text(o.nombre)), const SizedBox(width: 12), Marca(_n.orden == o)])),
                      ],
                      child: const SizedBox(width: 44, height: 44, child: Icon(Icons.sort)),
                    ),
                  ],
                ),
                body: SafeArea(
                  child: Column(children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 8, 6),
                      child: Row(children: [
                        Expanded(
                          child: TextField(
                            controller: _texto,
                            onChanged: (_) => setState(() {}),
                            textInputAction: TextInputAction.search,
                            decoration: InputDecoration(
                              isDense: true,
                              filled: true,
                              fillColor: t.colorScheme.surface,
                              border: const OutlineInputBorder(),
                              prefixIcon: const Icon(Icons.search),
                              hintText: 'Buscar en las notas',
                              suffixIcon: _texto.text.isEmpty ? null : IconButton(tooltip: 'Borrar lo escrito', icon: const Icon(Icons.close), onPressed: () => setState(_texto.clear)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Builder(
                          builder: (b) => Badge(
                            isLabelVisible: hayFiltro,
                            label: Text('${chips.length}'),
                            child: IconButton(tooltip: 'Ver solo…', icon: const Icon(Icons.filter_list), onPressed: () => unawaited(_filtrar(b))),
                          ),
                        ),
                      ]),
                    ),
                    if (chips.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Wrap(spacing: 6, runSpacing: 4, children: [
                            for (final (n, quitar) in chips)
                              InputChip(
                                  label: Text(n, overflow: TextOverflow.ellipsis),
                                  visualDensity: VisualDensity.compact,
                                  deleteButtonTooltipMessage: 'Quitar',
                                  onDeleted: () => setState(quitar)),
                          ]),
                        ),
                      ),
                    if (tirar && l.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
                        child: Row(children: [
                          const Expanded(child: Text('Aquí se quedan hasta que las elimines.')),
                          TextButton(onPressed: () => unawaited(_eliminar(nav, _n, _n.en(SitioNotas.papelera))), child: const Text('Vaciar…')),
                        ]),
                      ),
                    Expanded(
                      child: l.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  _texto.text.isNotEmpty || hayFiltro && _solo == null
                                      ? 'No hay ninguna así.'
                                      : switch (_sitio) {
                                          SitioNotas.notas when _solo != null => 'Esta partitura aún no tiene notas.',
                                          SitioNotas.notas => 'Digitaciones, el orden de un concierto, cuerdas que comprar…\nEmpieza una nota o una lista.',
                                          SitioNotas.archivo => 'Aquí quedan las que archives: no estorban, pero se pueden buscar.',
                                          SitioNotas.papelera => 'La papelera está vacía.',
                                        },
                                  textAlign: TextAlign.center,
                                  style: t.textTheme.bodyLarge,
                                ),
                              ),
                            )
                          : LayoutBuilder(
                              builder: (context, z) => Scrollbar(
                                child: SingleChildScrollView(
                                  key: PageStorageKey(_sitio),
                                  primary: true,
                                  // Que los botones de abajo no tapen la última.
                                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 84),
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(maxWidth: _n.tarjetas ? 1400 : 760),
                                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                        if (arriba.isNotEmpty) ...[rotulo('Fijadas'), _columnas(arriba, z.maxWidth - 24), if (otras.isNotEmpty) rotulo('Otras')],
                                        if (otras.isNotEmpty) _columnas(otras, z.maxWidth - 24),
                                      ]),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ]),
                ),
                floatingActionButton: _sitio != SitioNotas.notas
                    ? null
                    : Row(mainAxisSize: MainAxisSize.min, children: [
                        // En el móvil no caben los cuatro con su nombre: los dos últimos lo llevan siempre que se pueda.
                        for (final (i, (icono, x, f)) in <(IconData, String, void Function(BuildContext))>[
                          (Icons.photo_camera_outlined, 'Foto', (b) => unawaited(nuevaConFoto(b, _ab, de: _solo, etiquetas: [..._etiquetas]))),
                          (Icons.draw_outlined, 'A mano', (_) => unawaited(nuevaAMano(nav, _ab, de: _solo, etiquetas: [..._etiquetas]))),
                          (Icons.checklist, 'Lista', (_) => unawaited(nuevoApunte(nav, _ab, lista: true, de: _solo, etiquetas: [..._etiquetas]))),
                          (Icons.add, 'Nota', (_) => unawaited(nuevoApunte(nav, _ab, de: _solo, etiquetas: [..._etiquetas]))),
                        ].indexed) ...[
                          if (i > 0) const SizedBox(width: 8),
                          Builder(
                            builder: (b) => ancho >= (i < 2 ? 560 : 370)
                                ? FloatingActionButton.extended(heroTag: null, onPressed: () => f(b), icon: Icon(icono), label: Text(x))
                                : FloatingActionButton(heroTag: null, tooltip: x, onPressed: () => f(b), child: Icon(icono)),
                          ),
                        ],
                      ]),
              );
            },
          ),
        ),
      );
}

List<PopupMenuEntry<VoidCallback>> _entradas(OpcionesNota l) => [
      for (final (d, x, f) in l) PopupMenuItem(value: f, height: 44, child: Row(children: [Dibujo(d), const SizedBox(width: 12), Flexible(child: Text(x))])),
    ];

class _Sello extends StatelessWidget {
  const _Sello(this.icono, this.texto, [this.f]);
  final IconData icono;
  final String texto;
  final VoidCallback? f;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Material(
      color: c.onSurface.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: f,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icono, size: 14),
            const SizedBox(width: 4),
            Flexible(child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelMedium)),
          ]),
        ),
      ),
    );
  }
}

// ---- Una nota ---------------------------------------------------------------

/// Se guarda sola según se escribe. Si al salir está vacía, no se queda.
class PantallaApunte extends StatefulWidget {
  const PantallaApunte({super.key, required this.abridor, required this.apunte, this.enfocar = true});

  /// Si es nueva, empezar escribiendo.
  final bool enfocar;
  final Abridor abridor;
  final Apunte apunte;

  @override
  State<PantallaApunte> createState() => _PantallaApunteState();
}

class _Linea {
  _Linea(this.p) : c = TextEditingController(text: p.texto);
  final Punto p;
  final TextEditingController c;
  final foco = FocusNode();
  void soltar() {
    c.dispose();
    foco.dispose();
  }
}

class _PantallaApunteState extends State<PantallaApunte> {
  Apunte get _a => widget.apunte;
  Apuntes get _n => widget.abridor.ajustes.apuntes;
  late final _titulo = TextEditingController(text: _a.titulo), _texto = TextEditingController(text: _a.texto);
  final _focoTexto = FocusNode();
  late List<_Linea> _lineas = _hacer();
  late final bool _nueva = !_n.todos.contains(_a);
  bool _verHechos = true;

  List<_Linea> _hacer() => [for (final p in _a.lista ?? const <Punto>[]) _Linea(p)];

  @override
  void initState() {
    super.initState();
    _n.addListener(_pinta);
    if (_nueva && widget.enfocar) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) (_a.lista == null ? _focoTexto : _lineas.first.foco).requestFocus();
      });
    }
  }

  void _pinta() => mounted ? setState(() {}) : null;

  @override
  void dispose() {
    _n.removeListener(_pinta);
    // Fuera de este dibujado: otras pantallas están escuchando.
    final a = _a, n = _n;
    if (a.vacio && n.todos.contains(a) && a.tirado == null) scheduleMicrotask(() => n.borrar([a]));
    _titulo.dispose();
    _texto.dispose();
    _focoTexto.dispose();
    for (final l in _lineas) {
      l.soltar();
    }
    super.dispose();
  }

  void _aMano() {
    FocusScope.of(context).unfocus();
    if (_a.tinta.isEmpty) _a.papel = _n.pluma.papel;
    unawaited(escribirAMano(Navigator.of(context), widget.abridor, _a, desdeNota: true));
  }

  void _escrito(void Function() f) => _n.cambiar(_a, f, true);

  void _rehacer(void Function() f) {
    final viejas = _lineas;
    _escrito(f);
    _texto.text = _a.texto;
    setState(() => _lineas = _hacer());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final l in viejas) {
        l.soltar();
      }
    });
  }

  void _anadir([_Linea? tras]) {
    final l = _Linea(Punto('')), i = tras == null ? _lineas.length : _lineas.indexOf(tras) + 1;
    _escrito(() => _a.lista!.insert(tras == null ? _a.lista!.length : _a.lista!.indexOf(tras.p) + 1, l.p));
    setState(() => _lineas.insert(i, l));
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? l.foco.requestFocus() : null);
  }

  Future<void> _quitar(_Linea l) async {
    if (l.p.texto.trim().isNotEmpty && !await confirmar(context, '¿Quitar de la lista?', '«${l.p.texto.trim()}» dejará de estar en esta lista.', 'Quitar')) return;
    if (!mounted) return;
    _escrito(() => _a.lista!.remove(l.p));
    setState(() => _lineas.remove(l));
    WidgetsBinding.instance.addPostFrameCallback((_) => l.soltar());
  }

  /// Varias líneas pegadas de una vez: una para cada una.
  void _cambia(_Linea l, String x) {
    if (!x.contains('\n')) return _escrito(() => l.p.texto = x);
    final partes = x.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (partes.isEmpty) return l.c.clear();
    l.c.text = partes.first;
    _escrito(() => l.p.texto = partes.first);
    var tras = l;
    for (final s in partes.skip(1)) {
      final n = _Linea(Punto(s));
      _escrito(() => _a.lista!.insert(_a.lista!.indexOf(tras.p) + 1, n.p));
      _lineas.insert(_lineas.indexOf(tras) + 1, n);
      tras = n;
    }
    // El Intro de un teclado de verdad.
    if (x.endsWith('\n')) return _anadir(tras);
    setState(() {});
  }

  void _mover(List<_Linea> vista, int de, int a) {
    if (de == a) return;
    final l = vista[de], junto = vista[a];
    setState(() {
      _lineas.remove(l);
      _lineas.insert(_lineas.indexOf(junto) + (a > de ? 1 : 0), l);
    });
    _escrito(() => _a.lista = [for (final x in _lineas) x.p]);
  }

  Widget _fila(_Linea l, {int? asa}) {
    final c = Theme.of(context).colorScheme;
    return Row(key: ObjectKey(l), children: [
      if (asa != null)
        ReorderableDragStartListener(
            index: asa, child: const Tooltip(message: 'Arrastra para cambiar el orden', child: SizedBox(width: 34, height: 44, child: Icon(Icons.drag_indicator, size: 20))))
      else
        const SizedBox(width: 34),
      Checkbox(value: l.p.hecho, onChanged: (v) => _escrito(() => l.p.hecho = v ?? false)),
      Expanded(
        child: TextField(
          controller: l.c,
          focusNode: l.foco,
          minLines: 1,
          maxLines: null,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.next,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(decoration: l.p.hecho ? TextDecoration.lineThrough : null, color: l.p.hecho ? c.onSurfaceVariant : null),
          decoration: const InputDecoration(border: InputBorder.none, isDense: true, hintText: 'Elemento'),
          onChanged: (x) => _cambia(l, x),
          // Con Intro, el siguiente. Sin nada escrito, se acaba.
          onEditingComplete: () => l.c.text.trim().isEmpty ? l.foco.unfocus() : _anadir(l),
        ),
      ),
      IconButton(tooltip: 'Quitar de la lista', icon: const Icon(Icons.close, size: 20), onPressed: () => unawaited(_quitar(l))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), nav = Navigator.of(context), papel = papelDe(context, _a.color) ?? t.colorScheme.surface;
    final quedan = [for (final l in _lineas) if (!l.p.hecho) l], hechas = [for (final l in _lineas) if (l.p.hecho) l];
    const lado = EdgeInsets.symmetric(horizontal: 16);
    // Con la pantalla tumbada taparía lo demás.
    final unaGrande = _a.fotos.length == 1 && MediaQuery.sizeOf(context).height > 560;
    return Scaffold(
      backgroundColor: papel,
      appBar: AppBar(
        backgroundColor: papel,
        scrolledUnderElevation: 0,
        leading: const BackButton(),
        title: Text(_a.lista == null ? 'Nota' : 'Lista'),
        actions: [
          IconButton(
              tooltip: _a.fijado ? 'Quitar de arriba' : 'Fijar arriba',
              isSelected: _a.fijado,
              icon: const Icon(Icons.push_pin_outlined),
              selectedIcon: const Icon(Icons.push_pin),
              onPressed: () => _n.cambiar(_a, () => _a.fijado = !_a.fijado)),
          BotonMenu<VoidCallback>(tooltip: 'Más opciones', onSelected: (f) => f(), itemBuilder: (_) => _entradas(opcionesDe(context, widget.abridor, _a, enEditor: true))),
          const SizedBox(width: 4),
        ],
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 52,
            child: Row(children: [
              const SizedBox(width: 6),
              IconButton(tooltip: 'Color', icon: const Icon(Icons.palette_outlined), onPressed: () => unawaited(elegirColor(context, _n, _a))),
              IconButton(tooltip: 'Etiquetas', icon: const Icon(Icons.label_outline), onPressed: () => unawaited(elegirEtiquetas(context, _n, _a))),
              IconButton(tooltip: _a.partitura == null ? 'Unir a una partitura' : 'Su partitura', icon: const Icon(Icons.library_music_outlined), onPressed: () => unawaited(unirPartitura(nav, widget.abridor, _a))),
              IconButton(
                  tooltip: _a.lista == null ? 'Convertir en lista con casillas' : 'Convertir en texto',
                  icon: Icon(_a.lista == null ? Icons.checklist : Icons.notes),
                  onPressed: () => _rehacer(_a.lista == null ? _a.aLista : _a.aTexto)),
              IconButton(tooltip: 'Escribir a mano', icon: const Icon(Icons.draw_outlined), onPressed: _aMano),
              Builder(
                  builder: (b) => IconButton(
                      tooltip: 'Añadir una foto',
                      icon: const Icon(Icons.add_a_photo_outlined),
                      onPressed: () async {
                        FocusScope.of(context).unfocus();
                        final c = await dondeFoto(b, widget.abridor);
                        if (c != null) await anadirFotos(nav, widget.abridor, _a, c);
                      })),
              if (MediaQuery.sizeOf(context).width >= 380) Expanded(
                  child: Padding(
                      padding: const EdgeInsets.only(right: 14),
                      child: FittedBox(
                          fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: Text('Guardada · ${cuandoFue(_a.cambiado)}', softWrap: false, style: t.textTheme.bodySmall)))),
            ]),
          ),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: CustomScrollView(slivers: [
              if (_a.fotos.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  sliver: SliverGrid.extent(
                    maxCrossAxisExtent: unaGrande ? 760 : 260,
                    childAspectRatio: unaGrande ? 1.7 : 1.25,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                    children: [
                      for (final (i, f) in _a.fotos.indexed)
                        Tooltip(
                          key: ValueKey(f),
                          message: 'Ver la foto',
                          child: InkWell(
                            onTap: () => unawaited(nav.push(MaterialPageRoute<void>(settings: _enApunte, builder: (_) => PantallaFotos(abridor: widget.abridor, apunte: _a, primera: i)))),
                            child: ClipRRect(borderRadius: BorderRadius.circular(10), child: FotoNota(_n.rutaFoto(f))),
                          ),
                        ),
                    ],
                  ),
                ),
              if (_a.fotos.isNotEmpty)
                SliverToBoxAdapter(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: TextButton.icon(
                          onPressed: () {
                            FocusScope.of(context).unfocus();
                            unawaited(colocarFotos(nav, widget.abridor, _a));
                          },
                          icon: const Icon(Icons.photo_size_select_large, size: 20),
                          label: const Text('Colocar en la hoja')),
                    ),
                  ),
                ),
              SliverPadding(
                padding: lado,
                sliver: SliverToBoxAdapter(
                  child: TextField(
                    controller: _titulo,
                    minLines: 1,
                    maxLines: 3,
                    keyboardType: TextInputType.text,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.next,
                    style: t.textTheme.titleLarge,
                    decoration: const InputDecoration(border: InputBorder.none, hintText: 'Título'),
                    onChanged: (x) => _escrito(() => _a.titulo = x),
                  ),
                ),
              ),
              if (_a.lista == null)
                SliverPadding(
                  padding: lado,
                  sliver: SliverToBoxAdapter(
                    child: CustomPaint(
                      painter: _a.rayado ? _Rayas(MediaQuery.textScalerOf(context).scale(16) * 1.8, t.colorScheme.onSurface.withValues(alpha: 0.22)) : null,
                      child: TextField(
                        controller: _texto,
                        focusNode: _focoTexto,
                        minLines: _a.rayado ? 14 : 8,
                        maxLines: null,
                        textCapitalization: TextCapitalization.sentences,
                        style: t.textTheme.bodyLarge?.copyWith(fontSize: 16, height: _a.rayado ? 1.8 : null),
                        strutStyle: _a.rayado ? const StrutStyle(fontSize: 16, height: 1.8, forceStrutHeight: true) : null,
                        decoration: InputDecoration(border: InputBorder.none, hintText: 'Escribe aquí', isCollapsed: _a.rayado),
                        onChanged: (x) => _escrito(() => _a.texto = x),
                      ),
                    ),
                  ),
                )
              else ...[
                SliverReorderableList(
                  itemCount: quedan.length,
                  itemBuilder: (_, i) => Material(key: ObjectKey(quedan[i]), type: MaterialType.transparency, child: _fila(quedan[i], asa: i)),
                  proxyDecorator: (w, _, _) => Material(elevation: 4, color: papel, child: w),
                  // ignore: deprecated_member_use
                  onReorder: (de, a) => _mover(quedan, de, a > de ? a - 1 : a),
                ),
                SliverToBoxAdapter(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 30),
                      child: TextButton.icon(onPressed: () => _anadir(quedan.lastOrNull), icon: const Icon(Icons.add), label: const Text('Añadir elemento')),
                    ),
                  ),
                ),
                if (hechas.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: InkWell(
                      onTap: () => setState(() => _verHechos = !_verHechos),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                        child: Row(children: [
                          Icon(_verHechos ? Icons.expand_less : Icons.expand_more),
                          const SizedBox(width: 10),
                          Text('Hechos (${hechas.length})', style: t.textTheme.titleSmall),
                        ]),
                      ),
                    ),
                  ),
                  if (_verHechos) SliverList.list(children: [for (final l in hechas) _fila(l)]),
                ],
              ],
              if (_a.tinta.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  sliver: SliverToBoxAdapter(
                    child: Tooltip(message: 'Seguir escribiendo a mano', child: GestureDetector(onTap: _aMano, child: VistaTinta(_a, alto: double.infinity))),
                  ),
                ),
              if (_a.partitura != null || _a.partituraLejos != null || _a.etiquetas.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  sliver: SliverToBoxAdapter(
                    child: Wrap(spacing: 8, runSpacing: 8, children: [
                      if (_a.partitura case final r?)
                        _Sello(Icons.music_note, nombreObra(r.nombre), () => unawaited(abrirSuya(nav, widget.abridor, _a)))
                      else if (_a.partituraLejos case final n?)
                        _Sello(Icons.music_off_outlined, nombreObra(n), () => unawaited(unirLejos(nav, widget.abridor, _a))),
                      for (final e in _a.etiquetas) _Sello(Icons.label_outline, e, () => unawaited(elegirEtiquetas(context, _n, _a))),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Una raya debajo de cada renglón.
class _Rayas extends CustomPainter {
  _Rayas(this.alto, this.color);
  final double alto;
  final Color color;

  @override
  void paint(Canvas c, Size z) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var y = alto; y <= z.height + 1; y += alto) {
      c.drawLine(Offset(0, y - alto * 0.12), Offset(z.width, y - alto * 0.12), p);
    }
  }

  @override
  bool shouldRepaint(_Rayas o) => o.alto != alto || o.color != color;
}
