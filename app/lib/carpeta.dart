// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'abridor.dart';
import 'ajustes.dart';
import 'apartados.dart';
import 'apuntes_ui.dart';
import 'archivos.dart';
import 'coleccion.dart';
import 'casillas.dart';
import 'columnas.dart';
import 'colecciones.dart';
import 'dibujo.dart';
import 'ficha.dart';
import 'ficha_ui.dart';
import 'grabacion.dart';
import 'grabadora_ui.dart';
import 'movible.dart';
import 'renombrar.dart';

/// Las partituras y subcarpetas de una carpeta.
class PantallaCarpeta extends StatefulWidget {
  const PantallaCarpeta({super.key, required this.abridor, required this.raiz, this.para, this.sub = const []});
  final Abridor abridor;
  final Elemento raiz;

  /// Las carpetas desde el sitio elegido hasta [raiz], si se llega buscando.
  final List<String> sub;

  /// Se viene a elegir partituras para esta colección.
  final Coleccion? para;

  @override
  State<PantallaCarpeta> createState() => _PantallaCarpetaState();
}

class _PantallaCarpetaState extends State<PantallaCarpeta> {
  late final List<Elemento> _camino = [widget.raiz];
  final _filtro = TextEditingController();
  List<Elemento>? _lista;
  Object? _error;
  int _turno = 0;

  /// Lo elegido, también en otras subcarpetas, en el orden en que se eligió. La clave es la dirección.
  final Map<String, Pieza> _elegidas = {};
  final Map<String, int> _tamanos = {};
  String? _ultima;
  _Clase _clase = _Clase.todo;
  Ajustes get _ajustes => widget.abridor.ajustes;

  static String _tipo(Elemento e) => e.carpeta ? 'Carpeta' : e.nombre.split('.').last.toUpperCase();

  int _comparar(Elemento a, Elemento b) {
    // Las carpetas, siempre delante.
    if (a.carpeta != b.carpeta) return a.carpeta ? -1 : 1;
    final sin = DateTime(0);
    final n = switch (_ajustes.orden) {
      Columna.tipo => _tipo(a).compareTo(_tipo(b)),
      Columna.tamano => a.tamano.compareTo(b.tamano),
      Columna.fecha => (a.fecha ?? sin).compareTo(b.fecha ?? sin),
      Columna.nombre || Columna.lugar => 0,
      // Las que no lo tienen puesto, al final siempre.
      final c => Ficha.comparar(_ajustes.ficha(a.id), _ajustes.ficha(b.id), c, alReves: _ajustes.alReves) * (_ajustes.alReves ? -1 : 1),
    };
    final r = n != 0 ? n : compararNombres(a.nombre, b.nombre);
    return _ajustes.alReves ? -r : r;
  }

  void _marcar(Elemento e, bool si) {
    if (si) {
      _elegidas[e.id] ??= Pieza(_reciente(e));
      _tamanos[e.id] = e.tamano;
    } else {
      _elegidas.remove(e.id);
    }
  }

  /// Con Mayúsculas, todas las que hay desde la última.
  void _casilla(List<Elemento> l, Elemento e) => setState(() {
        final si = !_elegidas.containsKey(e.id);
        final i = l.indexWhere((x) => x.id == _ultima), j = l.indexOf(e);
        if (HardwareKeyboard.instance.isShiftPressed && i >= 0) {
          for (var k = i < j ? i : j; k <= (i < j ? j : i); k++) {
            if (!l[k].carpeta && !_suena(l[k])) _marcar(l[k], si);
          }
        } else {
          _marcar(e, si);
        }
        _ultima = e.id;
      });

  Future<void> _aColeccion() async {
    final c = widget.para ?? await elegirColeccion(context, _ajustes);
    if (c == null || !mounted) return;
    final n = _elegidas.length;
    c.piezas.addAll([for (final p in _elegidas.values) p.copia()]);
    _ajustes.coleccionesCambiadas();
    setState(_elegidas.clear);
    final m = ScaffoldMessenger.of(context);
    if (widget.para != null) Navigator.of(context).pop();
    m
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('${n == 1 ? 'Añadida 1 partitura' : 'Añadidas $n partituras'} a «${c.nombre}».')));
  }

  @override
  void initState() {
    super.initState();
    _ajustes.addListener(_alAjustar);
    _cargar();
  }

  void _alAjustar() => mounted ? setState(() {}) : null;

  @override
  void dispose() {
    _ajustes.removeListener(_alAjustar);
    _filtro.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    final turno = ++_turno;
    setState(() {
      _lista = null;
      _error = null;
    });
    try {
      final l = [
        for (final e in await widget.abridor.archivos.listar(_camino.last.id))
          if (!e.nombre.startsWith('.') && (e.carpeta || esPartitura(e.nombre) || _suena(e) && widget.para == null)) e,
      ];
      if (mounted && turno == _turno) setState(() => _lista = l);
    } catch (e) {
      if (mounted && turno == _turno) setState(() => _error = e);
    }
  }

  void _ir(void Function() cambio) {
    cambio();
    _filtro.clear();
    _cargar();
  }

  static String _cuantos(List<Elemento> l) {
    final m = l.where(_suena).length, n = l.where((e) => !e.carpeta).length - m;
    return [if (n > 0 || m == 0) cuantas(n), if (m > 0) '$m MIDI'].join(' · ');
  }

  void _tocar(Elemento e) => e.carpeta
      ? _ir(() => _camino.add(e))
      : _suena(e)
          ? unawaited(widget.abridor.audio(Navigator.of(context),
              vista: VistaAudio.reproductor, oir: e, lista: [for (final x in _aLaVista ?? const <Elemento>[]) if (_suena(x)) x]))
          : widget.abridor.abrir(Navigator.of(context), _reciente(e));

  /// Un MIDI no es una partitura: se escucha, y no va a las colecciones.
  static bool _suena(Elemento e) => !e.carpeta && esMidi(e.nombre);

  List<Elemento>? get _aLaVista => _lista?.where((e) => coincide(e.nombre, _filtro.text) && (e.carpeta || _clase.vale(e.nombre))).toList()
    ?..sort(_comparar);

  Reciente _reciente(Elemento e) => Reciente([e.id], e.nombre, sub: [...widget.sub, for (final c in _camino.skip(1)) c.nombre]);

  @override
  Widget build(BuildContext context) {
    final l = _aLaVista;
    final esquema = Theme.of(context).colorScheme;
    return PopScope(
      canPop: _camino.length == 1 && (_elegidas.isEmpty || widget.para != null),
      onPopInvokedWithResult: (salio, _) {
        if (salio) return;
        // Dentro de otra carpeta se conserva lo elegido.
        _camino.length == 1 ? setState(_elegidas.clear) : _ir(_camino.removeLast);
      },
      child: ConApartados(actual: Apartado.inicio, enInicio: false, ir: (a) => widget.abridor.ir(Navigator.of(context), a), child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: Row(children: [
            const Dibujo('open_file_folder', tamano: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (widget.para case final c?)
                  Text('Elige partituras para «${c.nombre}»',
                      style: Theme.of(context).textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(_camino.map((e) => e.nombre).join(' › '), style: Theme.of(context).textTheme.titleMedium, maxLines: 2),
              ]),
            ),
          ]),
          actions: [if (widget.para == null) BotonCasillas(_ajustes)],
        ),
        bottomNavigationBar: _elegidas.isEmpty ? null : _pie(esquema),
        body: SafeArea(child: LayoutBuilder(builder: (context, caja) {
          final ancha = caja.maxWidth >= 620 && _ajustes.columnas('carpeta').cabe(caja.maxWidth - 48 - _anchoMenu);
          final columnas = ancha
              ? _ajustes.columnas('carpeta').reparto(caja.maxWidth - 48 - _anchoMenu)
              : [for (final c in _ajustes.columnas('carpeta').visibles) (c, c.justo)];
          return Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _filtro,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                border: const OutlineInputBorder(),
                prefixIcon: const Padding(padding: EdgeInsets.all(10), child: Dibujo('magnifying_glass_tilted_left', tamano: 20)),
                hintText: 'Buscar aquí',
                suffixIcon: _filtro.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Quitar la búsqueda',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(_filtro.clear),
                      ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Expanded(
                child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  for (final c in _Clase.values)
                    if (c != _Clase.midi || _clase == c || (_lista?.any(_suena) ?? false))
                    ChoiceChip(
                      label: Text(c.nombre),
                      selected: _clase == c,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _clase = c),
                    ),
                  if (l != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Text(_cuantos(l), style: Theme.of(context).textTheme.bodySmall)),
                ]),
              ),
              IconButton(
                  tooltip: 'Columnas',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => elegirColumnas(context, _ajustes, 'carpeta', textos: ancha && l != null ? (c) => _textos(l, c) : null),
                  icon: const Icon(Icons.view_column_outlined)),
            ]),
          ),
          const SizedBox(height: 6),
          if (l != null && l.isNotEmpty) _cabecera(l, ancha, columnas),
          Expanded(
            child: _error != null
                ? _mensaje('No se puede leer esta carpeta. Si está en un pendrive o una tarjeta, comprueba que está '
                    'conectado.', reintentar: true)
                : l == null
                    ? const Center(child: CircularProgressIndicator())
                    : l.isEmpty
                        ? _mensaje(_lista!.isEmpty
                            ? 'Aquí no hay partituras: ni PDF, ni imágenes, ni letras, ni MIDI, ni otras carpetas.'
                            : 'Nada coincide con lo que buscas.')
                        : ListView.builder(
                            itemCount: l.length,
                            itemBuilder: (_, i) {
                              return _fila(l, i, ancha, columnas);
                            },
                          ),
          ),
        ]);
        })),
      )),
    );
  }

  static const _anchoMenu = 40.0;
  bool get _siempre => _ajustes.casillas || widget.para != null;
  bool get _conCasillas => _siempre || _elegidas.isNotEmpty;

  String _dato(Elemento e, Columna c) => switch (c) {
        Columna.tipo => _tipo(e),
        Columna.tamano => e.tamano > 0 && !e.carpeta ? tamanoTexto(e.tamano) : '',
        Columna.fecha => _fecha(e.fecha),
        _ => e.carpeta ? '' : _ajustes.ficha(e.id)?.dato(c) ?? '',
      };
  Iterable<String> _textos(List<Elemento> l, Columna c) => l.map((e) => _dato(e, c));

  static String _fecha(DateTime? f) =>
      f == null ? '' : '${'${f.day}'.padLeft(2, '0')}/${'${f.month}'.padLeft(2, '0')}/${f.year}';

  Widget _cabecera(List<Elemento> l, bool ancha, List<(Columna, double)> columnas) {
    final t = Theme.of(context);
    final archivos = l.where((e) => !e.carpeta && !_suena(e)).toList();
    final marcados = archivos.where((e) => _elegidas.containsKey(e.id)).length;
    return Material(
      color: t.colorScheme.surfaceContainerHigh,
      child: Row(children: [
        if (!_conCasillas) const SizedBox.square(dimension: 48) else Tooltip(
          message: marcados == 0 ? 'Elegir todas' : 'Quitar todas',
          child: Checkbox(
            tristate: true,
            value: marcados == 0 ? false : marcados == archivos.length ? true : null,
            onChanged: archivos.isEmpty
                ? null
                : (_) => setState(() {
                      for (final e in archivos) {
                        _marcar(e, marcados == 0);
                      }
                    }),
          ),
        ),
        if (!ancha && columnas.fold(0.0, (n, c) => n + MediaQuery.textScalerOf(context).scale(c.$2)) > (MediaQuery.sizeOf(context).width - 144).clamp(0, 400)) ...[
          const Spacer(),
          OrdenarPor(
              columnas: _ajustes.columnas('carpeta').orden,
              orden: _ajustes.orden,
              alReves: _ajustes.alReves,
              alOrdenar: (c) => setState(() => _ajustes.ordenarPor(c))),
        ] else Expanded(
          child: Titulos(
            lista: 'carpeta',
            ajustes: _ajustes,
            columnas: columnas,
            orden: _ajustes.orden,
            alReves: _ajustes.alReves,
            alOrdenar: (c) => setState(() => _ajustes.ordenarPor(c)),
            textos: ancha ? (c) => _textos(l, c) : null,
          ),
        ),
        if (ancha) const SizedBox(width: _anchoMenu),
      ]),
    );
  }

  List<PopupMenuEntry<VoidCallback>> _menu(List<Elemento> l, Elemento e) {
    final nav = Navigator.of(context), a = widget.abridor, suena = _suena(e), con = suena ? _ajustes.partituraDe(e.id) : null;
    return [
      for (final (d, x, f) in [
        if (e.carpeta) ('open_file_folder', 'Abrir', () => _tocar(e)) else if (suena) ('audio', 'Escuchar', () => _tocar(e)) else ('open_book', 'Abrir', () => _tocar(e)),
        if (suena)
          (
            'musical_score',
            con == null ? 'Unir a una partitura…' : 'Su partitura…',
            () => unawaited(unirA(nav, a, con, esto: 'El audio', abrir: () => a.abrir(nav, Reciente([...con!.ids], con.nombre)), poner: (r) => _ajustes.unirAudio(e.id, r)))
          ),
        if (!e.carpeta && a.archivos.puedeCompartir) ('outbox_tray', 'Compartir…', () => unawaited(a.compartir(nav, [_reciente(e)]))),
        if (!e.carpeta && !suena) ('printer', 'Imprimir o guardar en PDF…', () => unawaited(a.imprimir(nav, _reciente(e)))),
        if (!e.carpeta && !suena) ('clipboard', 'Ficha…', () => unawaited(pedirFicha(context, _ajustes, [(e.id, e.nombre)]))),
        if (!e.carpeta) ('pencil', 'Cambiar el nombre…', () => unawaited(_renombrar(e))),
        ('round_pushpin', 'Mostrar ubicación', () => unawaited(a.mostrarUbicacion(nav, _reciente(e)))),
        if (!e.carpeta && !suena)
          (
            'books',
            widget.para == null ? 'Añadir a una colección…' : 'Elegir o quitar',
            () {
              if (widget.para != null) return _casilla(l, e);
              setState(() {
                _elegidas.clear();
                _marcar(e, true);
              });
              unawaited(_aColeccion());
            }
          ),
      ])
        PopupMenuItem(value: f, child: Row(children: [Dibujo(d), const SizedBox(width: 12), Flexible(child: Text(x))])),
    ];
  }

  Future<void> _renombrar(Elemento e) async {
    if (!await renombrarArchivo(Navigator.of(context), widget.abridor, e.id, e.nombre, alDeshacer: () => mounted ? unawaited(_cargar()) : null) || !mounted) return;
    // Lo elegido con el nombre de antes ya no está.
    setState(() => _elegidas.remove(e.id));
    await _cargar();
  }

  /// Con el botón derecho del ratón, el mismo menú donde está el puntero.
  Future<void> _menuEn(Offset p, List<Elemento> l, Elemento e) async {
    final f = await desplegar<VoidCallback>(context, p & Size.zero, _menu(l, e));
    f?.call();
  }

  Widget _fila(List<Elemento> l, int i, bool ancha, List<(Columna, double)> columnas) {
    final e = l[i], t = Theme.of(context);
    final si = _elegidas.containsKey(e.id);
    final menor = t.textTheme.bodySmall;
    return Material(
      color: si
          ? t.colorScheme.secondaryContainer
          : i.isOdd
              ? t.colorScheme.surfaceContainerLow
              : t.colorScheme.surface,
      child: InkWell(
        onTap: () => !e.carpeta && !_suena(e) && (widget.para != null || _elegidas.isNotEmpty || HardwareKeyboard.instance.isControlPressed) ? _casilla(l, e) : _tocar(e),
        onSecondaryTapDown: (d) => _menuEn(d.globalPosition, l, e),
        onLongPress: e.carpeta || _suena(e) ? null : () => _casilla(l, e),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(children: [
            Casilla(e.carpeta ? 'file_folder' : dibujoDe(e.nombre),
                siempre: _siempre, eligiendo: _elegidas.isNotEmpty, elegida: si, alTocar: e.carpeta || _suena(e) ? null : () => _casilla(l, e)),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e.nombre, style: t.textTheme.bodyLarge),
                  if (!ancha && !e.carpeta && columnas.isNotEmpty)
                    Text([for (final (c, _) in columnas) if (_dato(e, c) case final x when x.isNotEmpty) x].join(' · '), style: menor),
                  // La ficha, siempre a la vista; menos lo que ya salga en las columnas.
                  if (!e.carpeta)
                    if (_ajustes.ficha(e.id)?.resumen({for (final (c, _) in columnas) c}) case final x? when x.isNotEmpty)
                      Text(x, style: menor?.copyWith(color: t.colorScheme.primary)),
                ]),
              ),
            ),
            if (ancha)
              for (final (c, w) in columnas)
                SizedBox(
                  width: w,
                  child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(_dato(e, c), textAlign: c.derecha ? TextAlign.right : TextAlign.left, style: menor)),
                ),
            SizedBox(
              width: _anchoMenu,
              child: BotonMenu<VoidCallback>(
                tooltip: 'Opciones de ${e.nombre}',
                padding: EdgeInsets.zero,
                onSelected: (f) => f(),
                itemBuilder: (_) => _menu(l, e),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _pie(ColorScheme c) {
    final bytes = _elegidas.keys.fold(0, (n, id) => n + (_tamanos[id] ?? 0));
    return Material(
      color: c.surfaceContainerHigh,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                CuantasElegidas(quitar: () => setState(_elegidas.clear),
                    '${_elegidas.length == 1 ? '1 elegida' : '${_elegidas.length} elegidas'}${bytes > 0 ? ' · ${tamanoTexto(bytes)}' : ''}'),
                FilledButton.icon(
                    onPressed: _aColeccion,
                    icon: const Dibujo('books', tamano: 18),
                    label: Text(widget.para == null ? 'Añadir a una colección' : 'Añadir')),
                if (widget.para == null)
                  OutlinedButton.icon(
                      onPressed: () => unawaited(pedirFicha(
                          context, _ajustes, [for (final p in _elegidas.values) (p.partitura.ids.first, p.partitura.nombre)])),
                      icon: const Dibujo('clipboard', tamano: 18),
                      label: const Text('Ficha')),
                if (widget.para == null && widget.abridor.archivos.puedeCompartir)
                  OutlinedButton.icon(
                      onPressed: () => widget.abridor
                          .compartir(Navigator.of(context), [for (final p in _elegidas.values) p.partitura]),
                      icon: const Dibujo('outbox_tray', tamano: 18),
                      label: const Text('Compartir')),
              ]),
        ),
      ),
    );
  }

  Widget _mensaje(String t, {bool reintentar = false}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(t, textAlign: TextAlign.center),
            if (reintentar) ...[
              const SizedBox(height: 12),
              FilledButton(onPressed: _cargar, child: const Text('Volver a intentarlo')),
            ],
          ]),
        ),
      );
}

/// Qué archivos se enseñan.
enum _Clase {
  todo('Todo'),
  pdf('PDF'),
  imagen('Imágenes'),
  letra('Letras'),
  midi('MIDI');

  const _Clase(this.nombre);
  final String nombre;

  bool vale(String n) => this == todo || this == (n.toLowerCase().endsWith('.pdf') ? pdf : esLetra(n) ? letra : esMidi(n) ? midi : imagen);
}
