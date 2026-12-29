import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'abridor.dart';
import 'ajustes.dart';
import 'archivos.dart';
import 'coleccion.dart';
import 'colecciones.dart';
import 'dibujo.dart';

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
      Columna.nombre || Columna.lugar => 0,
      Columna.tipo => _tipo(a).compareTo(_tipo(b)),
      Columna.tamano => a.tamano.compareTo(b.tamano),
      Columna.fecha => (a.fecha ?? sin).compareTo(b.fecha ?? sin),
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
            if (!l[k].carpeta) _marcar(l[k], si);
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
    _cargar();
  }

  @override
  void dispose() {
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
          if (!e.nombre.startsWith('.') && (e.carpeta || esPartitura(e.nombre))) e,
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

  void _tocar(Elemento e) => e.carpeta
      ? _ir(() => _camino.add(e))
      : widget.abridor.abrir(Navigator.of(context), _reciente(e));

  Reciente _reciente(Elemento e) => Reciente([e.id], e.nombre, sub: [...widget.sub, for (final c in _camino.skip(1)) c.nombre]);

  @override
  Widget build(BuildContext context) {
    final l = _lista?.where((e) => coincide(e.nombre, _filtro.text) && (e.carpeta || _clase.vale(e.nombre))).toList()
      ?..sort(_comparar);
    final ancha = MediaQuery.sizeOf(context).width >= 620;
    final esquema = Theme.of(context).colorScheme;
    return PopScope(
      canPop: _camino.length == 1,
      onPopInvokedWithResult: (salio, _) {
        if (!salio) _ir(_camino.removeLast);
      },
      child: Scaffold(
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
          actions: [
            IconButton(
              tooltip: 'Volver a Inicio',
              icon: const Icon(Icons.home),
              onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
            ),
          ],
        ),
        bottomNavigationBar: _elegidas.isEmpty ? null : _pie(esquema),
        body: SafeArea(child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _filtro,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                border: const OutlineInputBorder(),
                prefixIcon: const Padding(padding: EdgeInsets.all(10), child: Dibujo('magnifying_glass_tilted_left', tamano: 20)),
                hintText: 'Buscar en esta carpeta',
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
                child: Wrap(spacing: 6, runSpacing: 4, children: [
                  for (final c in _Clase.values)
                    ChoiceChip(
                      label: Text(c.nombre),
                      selected: _clase == c,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _clase = c),
                    ),
                ]),
              ),
              if (l != null) Text(cuantas(l.where((e) => !e.carpeta).length), style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
          const SizedBox(height: 6),
          if (l != null && l.isNotEmpty) _cabecera(l, ancha),
          Expanded(
            child: _error != null
                ? _mensaje('No se puede leer esta carpeta. Si está en un pendrive o una tarjeta, comprueba que está '
                    'conectado.', reintentar: true)
                : l == null
                    ? const Center(child: CircularProgressIndicator())
                    : l.isEmpty
                        ? _mensaje(_lista!.isEmpty
                            ? 'Aquí no hay partituras: ni PDF, ni imágenes, ni otras carpetas.'
                            : 'Nada coincide con lo que buscas.')
                        : ListView.builder(
                            itemCount: l.length,
                            itemBuilder: (_, i) {
                              return _fila(l, i, ancha);
                            },
                          ),
          ),
        ])),
      ),
    );
  }

  static const _anchoTipo = 84.0, _anchoTamano = 92.0, _anchoFecha = 104.0, _anchoMenu = 40.0;

  static String _fecha(DateTime? f) =>
      f == null ? '' : '${'${f.day}'.padLeft(2, '0')}/${'${f.month}'.padLeft(2, '0')}/${f.year}';

  /// Tocar una columna ordena por ella; otra vez, al revés.
  Widget _cabecera(List<Elemento> l, bool ancha) {
    final t = Theme.of(context);
    final archivos = l.where((e) => !e.carpeta).toList();
    final marcados = archivos.where((e) => _elegidas.containsKey(e.id)).length;
    Widget columna(Columna c, String nombre, {double? ancho, bool derecha = false}) {
      final si = _ajustes.orden == c;
      final w = InkWell(
        onTap: () => setState(() => _ajustes.ordenarPor(c)),
        child: Tooltip(
          message: 'Ordenar por ${nombre.toLowerCase()}',
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            alignment: derecha ? Alignment.centerRight : Alignment.centerLeft,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(
                child: Text(nombre,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.textTheme.labelLarge?.copyWith(color: si ? t.colorScheme.primary : null)),
              ),
              if (si) Icon(_ajustes.alReves ? Icons.arrow_drop_down : Icons.arrow_drop_up, size: 20, color: t.colorScheme.primary),
            ]),
          ),
        ),
      );
      return ancho == null ? Expanded(child: w) : SizedBox(width: ancho, child: w);
    }

    return Material(
      color: t.colorScheme.surfaceContainerHigh,
      child: Row(children: [
        Tooltip(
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
        columna(Columna.nombre, 'Nombre'),
        columna(Columna.tipo, 'Tipo', ancho: ancha ? _anchoTipo : 54),
        columna(Columna.tamano, 'Tamaño', ancho: ancha ? _anchoTamano : 90, derecha: ancha),
        columna(Columna.fecha, 'Fecha', ancho: ancha ? _anchoFecha : 68, derecha: ancha),
        if (ancha) const SizedBox(width: _anchoMenu),
      ]),
    );
  }

  List<PopupMenuEntry<VoidCallback>> _menu(List<Elemento> l, Elemento e) {
    final nav = Navigator.of(context), a = widget.abridor;
    return [
      for (final (d, x, f) in [
        if (e.carpeta) ('open_file_folder', 'Abrir', () => _tocar(e)) else ('open_book', 'Abrir', () => _tocar(e)),
        if (!e.carpeta && a.archivos.puedeCompartir) ('outbox_tray', 'Compartir…', () => unawaited(a.compartir(nav, [_reciente(e)]))),
        ('round_pushpin', 'Mostrar ubicación', () => unawaited(a.mostrarUbicacion(nav, _reciente(e)))),
        if (!e.carpeta)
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

  /// Con el botón derecho del ratón, el mismo menú donde está el puntero.
  Future<void> _menuEn(Offset p, List<Elemento> l, Elemento e) async {
    final caja = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final f = await showMenu<VoidCallback>(
        context: context, position: RelativeRect.fromRect(p & Size.zero, Offset.zero & caja.size), items: _menu(l, e));
    f?.call();
  }

  Widget _fila(List<Elemento> l, int i, bool ancha) {
    final e = l[i], t = Theme.of(context);
    final si = _elegidas.containsKey(e.id);
    final tam = e.tamano > 0 && !e.carpeta ? tamanoTexto(e.tamano) : '';
    final menor = t.textTheme.bodySmall;
    Widget dato(String x, double ancho) => SizedBox(
        width: ancho, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text(x, textAlign: TextAlign.right, style: menor)));
    return Material(
      color: si
          ? t.colorScheme.secondaryContainer
          : i.isOdd
              ? t.colorScheme.surfaceContainerLow
              : t.colorScheme.surface,
      child: InkWell(
        onTap: () => !e.carpeta && (widget.para != null || HardwareKeyboard.instance.isControlPressed) ? _casilla(l, e) : _tocar(e),
        onSecondaryTapDown: (d) => _menuEn(d.globalPosition, l, e),
        onLongPress: e.carpeta ? null : () => _casilla(l, e),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(children: [
            if (e.carpeta) const SizedBox(width: 48) else Checkbox(value: si, onChanged: (_) => _casilla(l, e)),
            Dibujo(e.carpeta ? 'file_folder' : dibujoDe(e.nombre)),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e.nombre, style: t.textTheme.bodyLarge),
                  if (!ancha && !e.carpeta)
                    Text([_tipo(e), if (tam.isNotEmpty) tam, if (e.fecha != null) _fecha(e.fecha)].join(' · '), style: menor),
                ]),
              ),
            ),
            if (ancha) ...[
              SizedBox(width: _anchoTipo, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text(_tipo(e), style: menor))),
              dato(tam, _anchoTamano),
              dato(_fecha(e.fecha), _anchoFecha),
            ],
            SizedBox(
              width: _anchoMenu,
              child: PopupMenuButton<VoidCallback>(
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
                Text('${_elegidas.length == 1 ? '1 elegida' : '${_elegidas.length} elegidas'}${bytes > 0 ? ' · ${tamanoTexto(bytes)}' : ''}'),
                FilledButton.icon(
                    onPressed: _aColeccion,
                    icon: const Dibujo('books', tamano: 18),
                    label: Text(widget.para == null ? 'Añadir a una colección' : 'Añadir')),
                if (widget.para == null && widget.abridor.archivos.puedeCompartir)
                  OutlinedButton.icon(
                      onPressed: () => widget.abridor
                          .compartir(Navigator.of(context), [for (final p in _elegidas.values) p.partitura]),
                      icon: const Dibujo('outbox_tray', tamano: 18),
                      label: const Text('Compartir')),
                TextButton(onPressed: () => setState(_elegidas.clear), child: const Text('Nada elegido')),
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
  imagen('Imágenes');

  const _Clase(this.nombre);
  final String nombre;

  bool vale(String n) => this == todo || n.toLowerCase().endsWith('.pdf') == (this == pdf);
}
