// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';

import 'package:flutter/material.dart';

import 'abridor.dart';
import 'ajustes.dart';
import 'apartados.dart';
import 'archivos.dart';
import 'carpeta.dart';
import 'casillas.dart';
import 'coleccion.dart';
import 'dibujo.dart';
import 'ficha.dart';
import 'ficha_ui.dart';
import 'movible.dart';
import 'renombrar.dart';
import 'tiempos.dart';

/// Pide un texto. null si se cancela.
Future<String?> pedirTexto(BuildContext context, String titulo,
    {String inicial = '', String si = 'Aceptar', String ayuda = '', bool vacio = false}) async {
  final c = TextEditingController(text: inicial)..selection = TextSelection(baseOffset: 0, extentOffset: inicial.length);
  final r = await dialogo<String>(
    context: context,
    builder: (d) => ListenableBuilder(
      listenable: c,
      builder: (d, _) {
        final vale = vacio || c.text.trim().isNotEmpty;
        void aceptar() => vale ? Navigator.pop(d, c.text.trim()) : null;
        return AlertDialog(
          title: Text(titulo),
          content: TextField(
            controller: c,
            autofocus: true,
            maxLength: 120,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(border: const OutlineInputBorder(), hintText: ayuda, helperText: inicial.isEmpty || ayuda.isEmpty ? null : ayuda, counterText: ''),
            onSubmitted: (_) => aceptar(),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
            FilledButton(onPressed: vale ? aceptar : null, child: Text(si)),
          ],
        );
      },
    ),
  );
  // La ventana aún se está cerrando y usa el control.
  WidgetsBinding.instance.addPostFrameCallback((_) => Future.delayed(const Duration(seconds: 1), c.dispose));
  return r;
}

Future<Coleccion?> nuevaColeccion(BuildContext context, Ajustes a) async {
  final n = await pedirTexto(context, 'Nueva colección', si: 'Crear', ayuda: 'Por ejemplo, Concierto de primavera');
  if (n == null) return null;
  final c = Coleccion(n);
  a.colecciones.insert(0, c);
  a.coleccionesCambiadas();
  return c;
}

/// Elige una colección o crea otra. null si se cancela.
Future<Coleccion?> elegirColeccion(BuildContext context, Ajustes a) async {
  if (a.colecciones.isEmpty) return nuevaColeccion(context, a);
  final r = await dialogo<Object>(
    context: context,
    builder: (d) => SimpleDialog(title: const Text('Añadir a una colección'), children: [
      for (final c in a.colecciones)
        ListTile(
          leading: const Dibujo('books'),
          title: Text(c.nombre),
          subtitle: Text(cuantas(c.piezas.length)),
          onTap: () => Navigator.pop(d, c),
        ),
      ListTile(leading: const Dibujo('plus'), title: const Text('Nueva colección…'), onTap: () => Navigator.pop(d, true)),
    ]),
  );
  if (r is Coleccion) return r;
  return r == null || !context.mounted ? null : nuevaColeccion(context, a);
}

Future<bool> renombrarColeccion(BuildContext context, Ajustes a, Coleccion c) async {
  final n = await pedirTexto(context, 'Cambiar el nombre', inicial: c.nombre);
  if (n == null) return false;
  c.nombre = n;
  a.coleccionesCambiadas();
  return true;
}

void duplicarColeccion(BuildContext context, Ajustes a, Coleccion c) {
  final otra = Coleccion('${c.nombre} (copia)', [for (final p in c.piezas) p.copia()..descanso = p.descanso], c.entre, c.empieza);
  a.colecciones.insert(a.colecciones.indexOf(c) + 1, otra);
  a.coleccionesCambiadas();
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Creada «${otra.nombre}».')));
}

/// true si se ha eliminado.
Future<bool> eliminarColeccion(BuildContext context, Abridor abridor, Coleccion c) async {
  if (!await confirmar(context, '¿Eliminar la colección?', 'Se eliminará la lista «${c.nombre}». Las partituras no se borran.', 'Eliminar')) {
    return false;
  }
  abridor.ajustes.colecciones.remove(c);
  abridor.ajustes.coleccionesCambiadas();
  for (final p in c.piezas) {
    p.partitura.ids.forEach(abridor.soltar);
  }
  return true;
}

/// «12 partituras · 42 min», y si alguna no tiene puesta la duración, cuántas.
String cuantasYDuran(Coleccion c, Ajustes a) {
  final (s, sin) = c.dura((p) => duraPieza(a, p));
  return [cuantas(c.piezas.length), if (s > 0) duracionLarga(s), if (s > 0 && sin > 0) 'sin contar $sin'].join(' · ');
}

String cuantas(int n) => n == 1 ? '1 partitura' : '$n partituras';

/// Las piezas de una colección, numeradas y en el orden en que se tocan.
class PantallaColeccion extends StatefulWidget {
  const PantallaColeccion({super.key, required this.abridor, required this.coleccion});
  final Abridor abridor;
  final Coleccion coleccion;

  @override
  State<PantallaColeccion> createState() => _PantallaColeccionState();
}

class _PantallaColeccionState extends State<PantallaColeccion> {
  Coleccion get c => widget.coleccion;
  Ajustes get _ajustes => widget.abridor.ajustes;
  final Set<Pieza> _elegidas = {};
  Set<String> _faltan = {};

  @override
  void initState() {
    super.initState();
    _mirar();
  }

  Future<void> _mirar() async {
    final faltan = <String>{};
    await Future.wait([
      for (final id in {for (final p in c.piezas) ...p.partitura.ids})
        widget.abridor.archivos.existe(id).then((si) => si ? null : faltan.add(id), onError: (_) => null),
    ]);
    if (mounted) setState(() => _faltan = faltan);
  }

  void _cambiar(VoidCallback f) {
    setState(f);
    _ajustes.coleccionesCambiadas();
  }

  void _tocar(int i) => widget.abridor.abrirColeccion(Navigator.of(context), EnColeccion(c, i));

  void _duplicar(List<Pieza> l) => _cambiar(() {
        for (final p in l) {
          c.piezas.insert(c.piezas.indexOf(p) + 1, p.copia());
        }
      });

  Future<void> _quitar(List<Pieza> l) async {
    final que = l.length == 1 ? '«${l.first.partitura.nombre}» dejará' : '${cuantas(l.length)} dejarán';
    if (!await confirmar(context, '¿Quitar de la colección?',
        '$que de estar en «${c.nombre}». Los archivos no se borran.', 'Quitar')) {
      return;
    }
    _cambiar(() {
      c.piezas.removeWhere(l.contains);
      _elegidas.removeAll(l);
    });
    for (final p in l) {
      p.partitura.ids.forEach(widget.abridor.soltar);
    }
  }

  Future<void> _ficha(List<Pieza> l) async {
    // La misma partitura puede estar varias veces.
    final varias = {for (final p in l) p.partitura.ids.first: p.partitura.nombre};
    if (await pedirFicha(context, _ajustes, [for (final MapEntry(:key, :value) in varias.entries) (key, value)]) && mounted) setState(() {});
  }

  Future<void> _nota(Pieza p) async {
    final n = await pedirTexto(context, 'Nota de «${p.partitura.nombre}»',
        inicial: p.nota, ayuda: 'Por ejemplo, Bis', vacio: true);
    if (n != null) _cambiar(() => p.nota = n);
  }

  Future<void> _renombrar() async {
    if (await renombrarColeccion(context, _ajustes, c) && mounted) setState(() {});
  }

  Future<void> _renombrarPieza(Pieza p) async {
    if (await renombrarArchivo(Navigator.of(context), widget.abridor, p.partitura.ids.first, p.partitura.nombre, alDeshacer: () => mounted ? unawaited(_mirar()) : null) && mounted) await _mirar();
  }

  Future<void> _numerar() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PantallaNumerar(abridor: widget.abridor, coleccion: c)));
    if (mounted) await _mirar();
  }

  Future<void> _ordenar() async {
    if (!await confirmar(context, '¿Ordenar por nombre?', 'Se perderá el orden que tiene ahora la colección.', 'Ordenar')) {
      return;
    }
    _cambiar(() => c.piezas.sort((a, b) => compararNombres(a.partitura.nombre, b.partitura.nombre)));
  }

  void _copiar() => duplicarColeccion(context, _ajustes, c);

  Future<void> _eliminar() async {
    final nav = Navigator.of(context);
    if (await eliminarColeccion(context, widget.abridor, c)) nav.pop();
  }

  void _marcar(Pieza p) => setState(() => _elegidas.contains(p) ? _elegidas.remove(p) : _elegidas.add(p));

  Future<void> _anadir() async {
    final nav = Navigator.of(context);
    final carpetas = _ajustes.carpetas;
    final r = await dialogo<Object>(
      context: context,
      builder: (d) => SimpleDialog(title: const Text('¿De dónde?'), children: [
        for (final u in carpetas)
          ListTile(
            leading: const Dibujo('file_folder'),
            title: Text(u.nombre.split(' › ').last),
            subtitle: Text(u.nombre),
            onTap: () => Navigator.pop(d, u),
          ),
        ListTile(
          leading: const Dibujo('open_file_folder'),
          title: const Text('Otra carpeta…'),
          onTap: () => Navigator.pop(d, 'carpeta'),
        ),
        ListTile(
          leading: const Dibujo('closed_book'),
          title: const Text('Archivos sueltos…'),
          onTap: () => Navigator.pop(d, 'archivos'),
        ),
        ListTile(leading: const Dibujo('escanear'), title: const Text('Escanear…'), onTap: () => Navigator.pop(d, 'escanear')),
      ]),
    );
    if (r == null) return;
    try {
      if (r == 'escanear') {
        final e = await widget.abridor.escanear(nav, para: c.nombre);
        if (e != null) _cambiar(() => c.piezas.add(Pieza(e)));
      } else if (r == 'archivos') {
        final l = [...?await widget.abridor.archivos.elegirArchivos()]
          ..sort((a, b) => compararNombres(a.nombre, b.nombre));
        if (l.isNotEmpty) _cambiar(() => c.piezas.addAll([for (final e in l) Pieza(Reciente([e.id], e.nombre))]));
      } else {
        final raiz = r is Ubicacion
            ? Elemento(r.id, r.nombre.split(' › ').last, carpeta: true)
            : await widget.abridor.elegirCarpeta(nav);
        if (raiz == null) return;
        await nav.push(MaterialPageRoute<void>(
            builder: (_) => PantallaCarpeta(abridor: widget.abridor, raiz: raiz, para: c)));
        if (mounted) setState(() {});
      }
      await _mirar();
    } catch (e) {
      avisar(nav, 'No se han podido añadir', e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final elegidas = [for (final p in c.piezas) if (_elegidas.contains(p)) p];
    final numeros = puestos(c.piezas);
    return ListenableBuilder(listenable: _ajustes, builder: (context, _) => PopScope(
        canPop: _elegidas.isEmpty,
        onPopInvokedWithResult: (ya, _) => ya ? null : setState(_elegidas.clear),
        child: ConApartados(actual: Apartado.inicio, enInicio: false, ir: (a) => widget.abridor.ir(Navigator.of(context), a), child: Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(children: [
          const Dibujo('books', tamano: 28),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.nombre, style: t.textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
              FittedBox(fit: BoxFit.scaleDown, child: Text(cuantasYDuran(c, _ajustes), style: t.textTheme.bodySmall)),
            ]),
          ),
        ]),
        actions: [
          BotonCasillas(_ajustes),
          IconButton(tooltip: 'Añadir partituras', icon: const Dibujo('plus'), onPressed: _anadir),
          BotonMenu<VoidCallback>(
            tooltip: 'Más opciones',
            onSelected: (f) => f(),
            itemBuilder: (_) => [
              for (final (d, x, f) in [
                ('pencil', 'Cambiar el nombre', _renombrar),
                if (c.piezas.isNotEmpty) ('mantelpiece_clock', 'Duración del concierto…', () => pedirTiempos(context, _ajustes, c)),
                if (c.piezas.isNotEmpty) ('input_numbers', 'Numerar los archivos…', _numerar),
                ('dos_hojas', 'Duplicar la colección', _copiar),
                if (c.piezas.isNotEmpty)
                  ('closed_book', 'Exportar a un PDF…', () => widget.abridor.exportar(Navigator.of(context), c)),
                if (c.piezas.isNotEmpty) ('printer', 'Imprimir…', () => widget.abridor.imprimirColeccion(Navigator.of(context), c)),
                ('card_index_dividers', 'Ordenar por nombre', _ordenar),
                ('wastebasket', 'Eliminar la colección', _eliminar),
              ])
                PopupMenuItem(value: f, child: Row(children: [Dibujo(d), const SizedBox(width: 12), Flexible(child: Text(x))])),
            ],
          ),
        ],
      ),
      // Como pie, los avisos salen por encima y no lo tapan.
      bottomNavigationBar: c.piezas.isEmpty ? null : Material(
              color: t.colorScheme.surfaceContainerHigh,
              child: SafeArea(top: false, child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: elegidas.isEmpty
                        ? [
                            FilledButton.icon(
                                onPressed: () => _tocar(0),
                                icon: const Icon(Icons.play_arrow),
                                label: const Text('Tocar desde el principio')),
                            OutlinedButton.icon(
                                onPressed: _numerar, icon: const Dibujo('input_numbers', tamano: 18), label: const Text('Numerar los archivos')),
                          ]
                        : [
                            Text('${elegidas.length} de ${c.piezas.length}'),
                            OutlinedButton.icon(
                                onPressed: () => _duplicar(elegidas),
                                icon: const Dibujo('dos_hojas', tamano: 18),
                                label: const Text('Repetir')),
                            OutlinedButton.icon(
                                onPressed: () => _ficha(elegidas), icon: const Dibujo('clipboard', tamano: 18), label: const Text('Ficha')),
                            if (widget.abridor.archivos.puedeCompartir)
                              OutlinedButton.icon(
                                  onPressed: () => widget.abridor
                                      .compartir(Navigator.of(context), [for (final p in elegidas) p.partitura]),
                                  icon: const Dibujo('outbox_tray', tamano: 18),
                                  label: const Text('Compartir')),
                            OutlinedButton.icon(
                                onPressed: () => _quitar(elegidas),
                                icon: const Dibujo('wastebasket', tamano: 18),
                                label: const Text('Quitar')),
                            IconButton(tooltip: 'Nada elegido', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close), onPressed: () => setState(_elegidas.clear)),
                          ]),
              ),
)),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: c.piezas.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const Text('Todavía no hay partituras.', textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                            onPressed: _anadir, icon: const Dibujo('plus', tamano: 18), label: const Text('Añadir partituras')),
                      ]),
                    ),
                  )
                : ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    padding: const EdgeInsets.only(bottom: 8),
                    itemCount: c.piezas.length,
                    // ignore: deprecated_member_use
                    onReorder: (de, a) => _cambiar(() => c.piezas.insert(a > de ? a - 1 : a, c.piezas.removeAt(de))),
                    itemBuilder: (_, i) => _fila(t, i, numeros[i]),
                  ),
          ),
        ]),
      ),
    ))));
  }

  /// En cuanto hay alguna duración, un descanso o una hora, se ve cuáles la tienen y cuáles faltan.
  bool get _conTiempos => c.empieza != null || c.entre > 0 || c.piezas.any((p) => p.descanso > 0 || duraPieza(_ajustes, p) > 0);

  Widget _suDuracion(ThemeData t, Pieza p) {
    final d = duraPieza(_ajustes, p), rojo = t.colorScheme.error;
    return Tooltip(
      message: d > 0 ? 'Cambiar la duración' : 'Le falta la duración: tócalo para ponerla',
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => unawaited(pedirDuracion(context, _ajustes, p)),
        child: SizedBox(
          width: 50,
          height: 44,
          child: Center(
            child: d > 0
                ? FittedBox(fit: BoxFit.scaleDown, child: Text(duracionTexto(d), style: t.textTheme.labelLarge))
                : Icon(Icons.more_time, size: 22, color: rojo),
          ),
        ),
      ),
    );
  }

  Widget _fila(ThemeData t, int i, (int, String) numero) {
    final p = c.piezas[i];
    final falta = p.partitura.ids.any(_faltan.contains);
    final rojo = t.colorScheme.error;
    return Material(
      key: ObjectKey(p),
      color: _elegidas.contains(p)
          ? t.colorScheme.secondaryContainer
          : i.isOdd
              ? t.colorScheme.surfaceContainerLow
              : t.colorScheme.surface,
      child: InkWell(
        // Al elegir una, un toque en las demás las añade.
        onTap: () => _elegidas.isEmpty ? _tocar(i) : _marcar(p),
        onLongPress: () => _marcar(p),
        child: Row(children: [
          Casilla(dibujoDe(p.partitura.nombre),
              siempre: _ajustes.casillas, eligiendo: _elegidas.isNotEmpty, elegida: _elegidas.contains(p), alTocar: () => _marcar(p)),
          SizedBox(
            width: 34,
            child: Text('${numero.$1}${numero.$2 == 'A' && p.letra == null ? '' : numero.$2}',
                textAlign: TextAlign.right, style: t.textTheme.titleMedium?.copyWith(color: t.colorScheme.primary)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.partitura.nombre,
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.bodyLarge?.copyWith(color: falta ? rojo : null)),
                if (falta || p.nota.isNotEmpty)
                  Text([if (falta) 'No se encuentra', if (p.nota.isNotEmpty) p.nota].join(' · '),
                      style: t.textTheme.bodySmall?.copyWith(color: falta ? rojo : null)),
                if (_ajustes.ficha(p.partitura.ids.first)?.resumen({if (_conTiempos) Columna.duracion}) case final x? when x.isNotEmpty)
                  Text(x, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.primary)),
              ]),
            ),
          ),
          if (_conTiempos) _suDuracion(t, p),
          if (p.descanso > 0) Tooltip(message: 'Descanso de ${p.descanso} min al acabarla', child: const Icon(Icons.free_breakfast_outlined, size: 20)),
          BotonMenu<VoidCallback>(
            tooltip: 'Opciones de la pieza ${i + 1}',
            onSelected: (f) => f(),
            itemBuilder: (_) => [
              for (final (d, x, f) in [
                ('dos_hojas', 'Repetir esta pieza', () => _duplicar([p])),
                ('clipboard', 'Ficha…', () => _ficha([p])),
                if (i > 0)
                  ('dos_hojas', p.version ? 'Es otra pieza, con su número' : 'Es otra versión de la anterior', () => _cambiar(() => p.version = !p.version)),
                ('memo', p.nota.isEmpty ? 'Poner una nota' : 'Cambiar la nota', () => _nota(p)),
                if (widget.abridor.archivos.puedeCompartir)
                  ('outbox_tray', 'Compartir…', () => widget.abridor.compartir(Navigator.of(context), [p.partitura])),
                ('printer', 'Imprimir…', () => widget.abridor.imprimir(Navigator.of(context), p.partitura)),
                if (p.partitura.ids.length == 1) ('pencil', 'Cambiar el nombre del archivo…', () => _renombrarPieza(p)),
                ('round_pushpin', 'Mostrar ubicación', () => widget.abridor.mostrarUbicacion(Navigator.of(context), p.partitura)),
                ('wastebasket', 'Quitar de la colección', () => _quitar([p])),
              ])
                PopupMenuItem(value: f, child: Row(children: [Dibujo(d), const SizedBox(width: 12), Flexible(child: Text(x))])),
            ],
          ),
          ReorderableDragStartListener(
            index: i,
            child: const Tooltip(
              message: 'Arrastra para cambiar el orden',
              child: Padding(padding: EdgeInsets.fromLTRB(4, 12, 14, 12), child: Icon(Icons.drag_handle)),
            ),
          ),
        ]),
      ),
    );
  }
}
