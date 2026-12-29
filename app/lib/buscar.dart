import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'abridor.dart';
import 'ajustes.dart';
import 'apartados.dart';
import 'archivos.dart';
import 'busqueda.dart';
import 'carpeta.dart';
import 'coleccion.dart';
import 'columnas.dart';
import 'colecciones.dart';
import 'dibujo.dart';
import 'indice.dart';
import 'panel_metronomo.dart' show listaConTitulo;
import 'movible.dart';
import 'renombrar.dart';

/// Buscar en todas las carpetas a la vez.
class PantallaBuscar extends StatefulWidget {
  const PantallaBuscar({super.key, required this.abridor});
  final Abridor abridor;

  @override
  State<PantallaBuscar> createState() => _PantallaBuscarState();
}

class _PantallaBuscarState extends State<PantallaBuscar> {
  Indice get _indice => widget.abridor.indice;
  Ajustes get _ajustes => widget.abridor.ajustes;
  var _f = Filtros();
  final _texto = TextEditingController(), _ext = TextEditingController();

  /// En pantallas estrechas, las opciones ocupan el sitio de los resultados.
  bool _verOpciones = false;

  /// Sin escribir nada, enseñarlo todo.
  bool _todas = false;
  Columna _orden = Columna.nombre;
  bool _alReves = false;

  List<Hallado> _lista = const [];
  List<_Grupo>? _grupos;
  bool _comparando = false;
  Timer? _espera, _apunte;
  final _focoExt = FocusNode();
  int _turno = 0;
  final Map<String, Hallado> _elegidas = {};
  String? _ultima;

  @override
  void initState() {
    super.initState();
    _indice.addListener(_buscarLuego);
    _ajustes.addListener(_alAjustar);
    if (_indice.haciendo == null) unawaited(_indice.actualizar());
  }

  void _alAjustar() => mounted ? setState(() {}) : null;

  @override
  void dispose() {
    _ajustes.removeListener(_alAjustar);
    _indice.removeListener(_buscarLuego);
    // Las carpetas se terminan de mirar aunque se salga. Leer por dentro, no: frenaría a la partitura que se abra.
    if (_indice.leyendo) scheduleMicrotask(_indice.parar);
    _espera?.cancel();
    _apunte?.cancel();
    _texto.dispose();
    _ext.dispose();
    _focoExt.dispose();
    super.dispose();
  }

  void _buscarLuego() {
    if (!mounted) return;
    setState(() {});
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 160), _buscar);
  }

  void _cambiar(VoidCallback f) {
    f();
    _buscarLuego();
  }

  void _escrito(String t) {
    _f.texto = t;
    _apunte?.cancel();
    // Se apunta en el historial al dejar de escribir, no letra a letra.
    _apunte = Timer(const Duration(seconds: 3), _apuntar);
    _buscarLuego();
  }

  void _apuntar() {
    if (_lista.isNotEmpty) _ajustes.buscado(_f.texto);
  }

  bool get _nada => _f.vacios && !_todas;

  Future<void> _buscar() async {
    final turno = ++_turno;
    if (_nada) {
      return setState(() {
        _lista = const [];
        _grupos = null;
        _comparando = false;
      });
    }
    final l = filtrar(_indice.todo, _f, _indice);
    List<_Grupo>? g;
    if (_f.duplicados) {
      final contenido = _f.criterios.contains(Criterio.contenido);
      if (contenido) setState(() => _comparando = true);
      final r = await repetidos(l, _f.criterios, _indice.iguales);
      if (!mounted || turno != _turno) return;
      g = [for (final x in r) _Grupo(x, aConservar(x, _indice), contenido)]..sort((a, b) => _signo(b.sobra.compareTo(a.sobra)));
    } else {
      l.sort(_comparar);
    }
    setState(() {
      _comparando = false;
      _grupos = g;
      _lista = g == null ? l : [for (final x in g) ...x.l];
    });
  }

  int _signo(int n) => _alReves ? -n : n;

  int _comparar(Hallado a, Hallado b) {
    if (a.e.carpeta != b.e.carpeta) return a.e.carpeta ? -1 : 1;
    final sin = DateTime(0);
    final n = switch (_orden) {
      Columna.nombre => 0,
      Columna.lugar => a.carpeta.compareTo(b.carpeta),
      Columna.tipo => a.extension.compareTo(b.extension),
      Columna.tamano => a.e.tamano.compareTo(b.e.tamano),
      Columna.fecha => (a.e.fecha ?? sin).compareTo(b.e.fecha ?? sin),
      Columna.compositor || Columna.instrumento || Columna.genero => _porFicha(_dato(a, _orden), _dato(b, _orden)),
    };
    return _signo(n != 0 ? n : a.orden != b.orden ? a.orden.compareTo(b.orden) : a.clave.compareTo(b.clave));
  }

  /// Las que no lo tienen puesto, al final siempre.
  int _porFicha(String a, String b) =>
      a.isEmpty != b.isEmpty ? _signo(a.isEmpty ? 1 : -1) : sinAcentos(a).compareTo(sinAcentos(b));

  String _dato(Hallado h, Columna c) {
    final e = h.e;
    return switch (c) {
      Columna.nombre => e.nombre,
      Columna.lugar => _donde(h),
      Columna.tipo => e.carpeta ? 'Carpeta' : h.extension.toUpperCase(),
      Columna.tamano => e.tamano > 0 && !e.carpeta ? tamanoTexto(e.tamano) : '',
      Columna.fecha => e.fecha == null || e.carpeta
          ? ''
          : '${'${e.fecha!.day}'.padLeft(2, '0')}/${'${e.fecha!.month}'.padLeft(2, '0')}/${e.fecha!.year}',
      Columna.compositor => _indice.ficha(h)?.compositor ?? '',
      Columna.instrumento => _indice.ficha(h)?.instrumento ?? '',
      Columna.genero => _indice.ficha(h)?.genero ?? '',
    };
  }

  void _ordenarPor(Columna c) => _cambiar(() {
        _alReves = c == _orden && !_alReves;
        _orden = c;
      });

  void _usar(Filtros f) => _cambiar(() {
        _f = Filtros.leer(f.json); // una copia: cambiarla no toca la guardada
        _texto.text = _f.texto;
        _ext.text = _f.extensiones;
        _verOpciones = false;
      });

  void _limpiar() {
    _todas = false;
    _usar(Filtros());
  }

  // ---- Qué se puede hacer con cada una --------------------------------------

  Reciente _reciente(Hallado h) => Reciente([h.e.id], h.e.nombre, sub: h.sub);

  void _tocar(Hallado h) {
    _apuntar();
    final nav = Navigator.of(context);
    if (h.e.carpeta) {
      unawaited(nav.push(MaterialPageRoute<void>(
          builder: (_) => PantallaCarpeta(abridor: widget.abridor, raiz: h.e, sub: [...h.sub, h.e.nombre]))));
    } else {
      unawaited(widget.abridor.abrir(nav, _reciente(h)));
    }
  }

  void _casilla(Hallado h) => setState(() {
        final si = !_elegidas.containsKey(h.clave);
        void poner(Hallado x) => si ? _elegidas[x.clave] = x : _elegidas.remove(x.clave);
        final i = _lista.indexWhere((x) => x.clave == _ultima), j = _lista.indexOf(h);
        if (HardwareKeyboard.instance.isShiftPressed && i >= 0 && j >= 0) {
          for (var k = i < j ? i : j; k <= (i < j ? j : i); k++) {
            if (!_lista[k].e.carpeta) poner(_lista[k]);
          }
        } else {
          poner(h);
        }
        _ultima = h.clave;
      });

  Future<void> _aColeccion(List<Hallado> l) async {
    final c = await elegirColeccion(context, _ajustes);
    if (c == null || !mounted) return;
    c.piezas.addAll([for (final h in l) Pieza(_reciente(h))]);
    _ajustes.coleccionesCambiadas();
    _cambiar(_elegidas.clear);
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
          SnackBar(content: Text('${l.length == 1 ? 'Añadida 1 partitura' : 'Añadidas ${l.length} partituras'} a «${c.nombre}».')));
  }

  Future<void> _ficha(List<Hallado> l) async {
    final si = await dialogo<bool>(context: context, builder: (_) => DialogoFicha(ajustes: _ajustes, l: l));
    if (si == true && mounted) _cambiar(() {});
  }

  void _favorita(Hallado h) => _cambiar(() {
        final f = _ajustes.ficha(h.e.id) ?? Ficha();
        _ajustes.ponerFicha(h.e.id, f..favorita = !f.favorita);
      });

  Future<void> _guardar() async {
    final n = (await pedirTexto(context, 'Guardar esta búsqueda', inicial: _f.texto.trim(), si: 'Guardar'))?.trim();
    if (n == null || n.isEmpty || !mounted) return;
    if (_ajustes.busquedas.containsKey(n) &&
        !await confirmar(context, 'Ya hay una búsqueda «$n»', '¿Cambiarla por la de ahora?', 'Cambiar')) {
      return;
    }
    if (!mounted) return;
    _ajustes.busquedas[n] = Filtros.leer(_f.json);
    _ajustes.busquedasCambiadas();
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text('Guardada como «$n». La tienes al abrir Buscar.')));
  }

  Future<void> _otraCarpeta() async {
    if (await widget.abridor.elegirCarpeta(Navigator.of(context)) != null && mounted) unawaited(_indice.actualizar());
  }

  List<PopupMenuEntry<VoidCallback>> _menu(Hallado h) {
    final nav = Navigator.of(context), a = widget.abridor, fav = _ajustes.ficha(h.e.id)?.favorita ?? false;
    return [
      for (final (d, x, f) in <(String, String, VoidCallback)>[
        (h.e.carpeta ? 'open_file_folder' : 'open_book', 'Abrir', () => _tocar(h)),
        if (h.e.carpeta && h.raiz.isNotEmpty)
          (
            'magnifying_glass_tilted_left',
            'Buscar solo aquí dentro',
            () => _cambiar(() {
                  _f
                    ..lugares = {h.raiz}
                    ..dentroDe = [...h.sub, h.e.nombre];
                })
          ),
        if (!h.e.carpeta) ...[
          ('memo', 'Ficha…', () => unawaited(_ficha([h]))),
          ('star', fav ? 'Quitar de favoritas' : 'Poner en favoritas', () => _favorita(h)),
          ('books', 'Añadir a una colección…', () => unawaited(_aColeccion([h]))),
          if (a.archivos.puedeCompartir) ('outbox_tray', 'Compartir…', () => unawaited(a.compartir(nav, [_reciente(h)]))),
          ('printer', 'Imprimir o guardar en PDF…', () => unawaited(a.imprimir(nav, _reciente(h)))),
          ('pencil', 'Cambiar el nombre…', () => unawaited(renombrarArchivo(nav, a, h.e.id, h.e.nombre))),
        ],
        ('round_pushpin', 'Mostrar ubicación', () => unawaited(a.mostrarUbicacion(nav, _reciente(h)))),
      ])
        PopupMenuItem(value: f, child: Row(children: [Dibujo(d), const SizedBox(width: 12), Flexible(child: Text(x))])),
    ];
  }

  Future<void> _menuEn(Offset p, Hallado h) async {
    (await desplegar<VoidCallback>(context, p & Size.zero, _menu(h)))
        ?.call();
  }

  // ---- La pantalla ----------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), m = MediaQuery.of(context), ancho = m.size.width, conPanel = ancho >= 840 && m.size.height >= 480;
    // Con un móvil tumbado, el teclado deja una rendija: solo caben la casilla y lo encontrado.
    final rendija = m.viewInsets.bottom > 0 && m.size.height - m.viewInsets.bottom < 300;
    final escribeExt = rendija && conPanel && _focoExt.hasFocus;
    final opciones = _verOpciones && !conPanel;
    final resultados = Column(children: [
      _barra(conPanel, rendija),
      if (!opciones && !rendija) _puestos(),
      if (!rendija) _estado(t),
      Expanded(
        child: opciones
            ? _opciones()
            : _nada
                ? _principio(t)
                : _resultados(t, conPanel ? ancho - 330 : ancho, rendija),
      ),
      if (opciones)
        Padding(
          padding: const EdgeInsets.all(8),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(onPressed: () => setState(() => _verOpciones = false), child: Text(_nada ? 'Listo' : 'Ver ${_cuenta()}')),
          ),
        ),
    ]);
    return PopScope(
      canPop: !opciones,
      onPopInvokedWithResult: (salio, _) {
        if (!salio) setState(() => _verOpciones = false);
      },
      child: ConApartados(actual: Apartado.buscar, ir: (a) => widget.abridor.ir(Navigator.of(context), a), child: Scaffold(
        appBar: rendija
            ? null
            : AppBar(
          scrolledUnderElevation: 0, // si no, cambia de color al mover las opciones
          titleSpacing: 0,
          title: const Row(children: [
            Dibujo('magnifying_glass_tilted_left', tamano: 26),
            SizedBox(width: 10),
            Text('Buscar'),
          ]),
          actions: [
            if (!_f.vacios)
              IconButton(tooltip: 'Guardar esta búsqueda…', icon: const Icon(Icons.bookmark_add_outlined), onPressed: _guardar),
            IconButton(
                tooltip: 'Mirar otra vez las carpetas',
                icon: const Icon(Icons.refresh),
                onPressed: _indice.haciendo == null ? () => unawaited(_indice.actualizar()) : null),
            IconButton(tooltip: 'Cómo se escribe', icon: const Icon(Icons.help_outline), onPressed: _ayuda),
          ],
        ),
        bottomNavigationBar: _elegidas.isEmpty || opciones ? null : _pie(t.colorScheme),
        body: SafeArea(
          // Siempre con la misma forma: si no, al girar se pierde lo que se escribe y vuelve a salir el teclado.
          child: Row(children: [
            if (conPanel)
              Visibility(
                key: const ValueKey('panel'),
                visible: !rendija || escribeExt,
                maintainState: true,
                child: SizedBox(width: 330, child: Material(color: t.colorScheme.surfaceContainerLow, child: _opciones())),
              ),
            Expanded(key: const ValueKey('resultados'), child: resultados),
          ]),
        ),
      )),
    );
  }

  Widget _barra(bool conPanel, bool rendija) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _texto,
              autofocus: true,
              onChanged: _escrito,
              onSubmitted: (_) => _apuntar(),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                isDense: true,
                border: const OutlineInputBorder(),
                hintText: 'Nombre, compositor…',
                suffixText: rendija && !_nada ? _cuenta() : null,
                suffixIcon: _texto.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Borrar lo escrito',
                        icon: const Icon(Icons.close),
                        onPressed: () => _cambiar(() {
                              _texto.clear();
                              _f.texto = '';
                            })),
              ),
            ),
          ),
          if (!conPanel) ...[
            const SizedBox(width: 8),
            Badge(
              isLabelVisible: _f.puestos.isNotEmpty,
              label: Text('${_f.puestos.length}'),
              // El sitio es para lo que se escribe: el nombre, solo si sobra.
              child: MediaQuery.sizeOf(context).width < 480
                  ? IconButton.filledTonal(tooltip: 'Opciones', onPressed: _alternarOpciones, icon: const Icon(Icons.tune))
                  : FilledButton.tonalIcon(
                      onPressed: _alternarOpciones, icon: const Icon(Icons.tune, size: 20), label: const Text('Opciones')),
            ),
          ],
        ]),
      );

  void _alternarOpciones() {
    FocusScope.of(context).unfocus();
    setState(() => _verOpciones = !_verOpciones);
  }

  /// Lo que está puesto, para quitarlo de un toque.
  Widget _puestos() {
    final l = _f.puestos;
    if (l.isEmpty) return const SizedBox();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final (n, quitar) in l)
            InputChip(
              label: Text(n),
              visualDensity: VisualDensity.compact,
              deleteButtonTooltipMessage: 'Quitar',
              onDeleted: () => _cambiar(() {
                quitar();
                _ext.text = _f.extensiones;
              }),
            ),
          TextButton(onPressed: _limpiar, child: const Text('Limpiar todo')),
        ]),
      ),
    );
  }

  /// Lo que se está leyendo, y los sitios que no están.
  Widget _estado(ThemeData t) {
    final porLeer = _f.campos.contains(Campo.dentro)
        ? _indice.todo.where((h) => h.raiz.isNotEmpty && Clase.de(h).conTexto && !_indice.leido(h) && !_indice.falta(h.raiz)).toList()
        : const <Hallado>[];
    final faltan = [for (final u in _indice.sitios) if (_indice.falta(u.id)) u.nombre.split(' › ').last];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_indice.haciendo case final x?) ...[
        const LinearProgressIndicator(minHeight: 3),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            Expanded(child: Text(x, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall)),
            TextButton(onPressed: _indice.parar, child: const Text('Parar')),
          ]),
        ),
      ] else if (porLeer.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
            Text('Falta leer por dentro ${cuantas(porLeer.length)}. Se hace una sola vez.', style: t.textTheme.bodySmall),
            FilledButton.tonal(onPressed: () => unawaited(_indice.leerDentro(porLeer)), child: const Text('Leer ahora')),
          ]),
        ),
      if (faltan.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
          child: Text('No se puede mirar ${faltan.join(', ')}: ¿está conectado? Sale lo de la última vez.',
              style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.error)),
        ),
    ]);
  }

  String _cuenta() {
    if (_grupos case final g?) {
      final sobra = g.fold(0, (n, x) => n + x.sobra);
      return g.isEmpty ? 'ningún repetido' : '${g.length} ${g.length == 1 ? 'grupo' : 'grupos'} · sobran ${tamanoTexto(sobra)}';
    }
    final c = _lista.where((h) => h.e.carpeta).length;
    return [cuantas(_lista.length - c), if (c > 0) c == 1 ? '1 carpeta' : '$c carpetas'].join(' y ');
  }

  /// Antes de buscar: lo más pedido con un toque, dónde se busca, lo guardado y lo último.
  Widget _principio(ThemeData t) {
    final sitios = _indice.sitios, c = t.colorScheme;
    Widget titulo(String x) => Padding(padding: const EdgeInsets.only(top: 16, bottom: 6), child: Text(x, style: t.textTheme.titleSmall));
    if (sitios.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Dibujo('file_folder', tamano: 88),
            const SizedBox(height: 16),
            Text('¿Dónde están tus partituras?', style: t.textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 6),
            const Text('Dime en qué carpeta y las buscaré ahí y en todas sus subcarpetas.', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.icon(onPressed: _otraCarpeta, icon: const Dibujo('file_folder', tamano: 20), label: const Text('Elegir carpeta')),
          ]),
        ),
      );
    }
    final rapidas = <(String, String, String, VoidCallback)>[
      ('books', 'Todas', 'Todas tus partituras', () => _cambiar(() => _todas = true)),
      ('star', 'Favoritas', 'Las que has marcado con la estrella', () => _usar(Filtros()..favoritas = true)),
      ('memo', 'Anotadas', 'Las que tienen anotaciones tuyas', () => _usar(Filtros()..anotadas = Anotadas.con)),
      ('mantelpiece_clock', 'Este mes', 'Nuevas o cambiadas en el último mes', () => _usar(Filtros()..cuando = Cuando.mes)),
      ('closed_book', 'Solo PDF', 'Sin fotos ni carpetas', () => _usar(Filtros()..clases = {Clase.pdf})),
      ('framed_picture', 'Solo fotos', 'Las que son una imagen', () => _usar(Filtros()..clases = {Clase.imagen})),
      ('page_facing_up', 'Solo letras', 'Canciones en Word o en texto', () => _usar(Filtros()..clases = {Clase.letra})),
      ('card_index_dividers', 'En colección', 'Las que están en alguna colección', () => _usar(Filtros()..enColeccion = true)),
      ('dos_hojas', 'Repetidas', 'La misma partitura en dos sitios. No se borra nada', () => _usar(Filtros()..duplicados = true)),
    ];
    final toque = [
      titulo('Ver de un toque'),
      LayoutBuilder(builder: (context, k) {
        final n = k.maxWidth >= 760 ? 9 : MediaQuery.sizeOf(context).width >= 600 ? 5 : 3;
        return Column(children: [
          for (var i = 0; i < rapidas.length; i += n)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
              child: Row(children: [
                for (final (j, (d, x, y, f)) in rapidas.skip(i).take(n).indexed) ...[
                  if (j > 0) const SizedBox(width: 8),
                  Expanded(child: BotonGrande(d, x, f, tooltip: y)),
                ],
                // La última fila, con los botones del mismo tamaño.
                for (var j = rapidas.length; j < i + n; j++) ...const [SizedBox(width: 8), Expanded(child: SizedBox())],
              ]),
            ),
        ]);
      }),
    ], donde = [
      Row(children: [
        Expanded(child: titulo('Dónde buscar')),
        TextButton.icon(onPressed: _otraCarpeta, icon: const Dibujo('plus', tamano: 18), label: const Text('Añadir carpeta')),
      ]),
      for (final u in sitios)
        Card(
          margin: const EdgeInsets.only(bottom: 6),
          elevation: 0,
          color: c.surfaceContainerLow,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: c.outlineVariant)),
          clipBehavior: Clip.antiAlias,
          child: Tooltip(
            message: 'Ver solo las de aquí',
            child: InkWell(
              onTap: () => _usar(Filtros()..lugares = {u.id}),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(children: [
                  const Dibujo('file_folder', tamano: 30),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(u.nombre.split(RegExp(r' › |[/\\]')).last, style: t.textTheme.titleMedium),
                      if (u.nombre.contains(' › '))
                        Text(u.nombre.substring(0, u.nombre.lastIndexOf(' › ')), style: t.textTheme.bodySmall?.copyWith(color: c.onSurfaceVariant)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  if (_indice.falta(u.id))
                    Text('No está', style: TextStyle(color: c.error))
                  else
                    Column(children: [
                      Text('${_indice.cuantos(u.id)}', style: t.textTheme.titleLarge?.copyWith(color: c.primary, fontWeight: FontWeight.bold)),
                      Text(_indice.cuantos(u.id) == 1 ? 'partitura' : 'partituras', style: t.textTheme.labelSmall),
                    ]),
                ]),
              ),
            ),
          ),
        ),
    ];
    return LayoutBuilder(
      builder: (context, z) => ListView(padding: const EdgeInsets.symmetric(horizontal: 16), children: [
      // Con el móvil tumbado, a los lados: todo a la vista.
      if (z.maxHeight < 330 && z.maxWidth >= 600)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: toque)),
          const SizedBox(width: 20),
          Expanded(flex: 2, child: Column(children: donde)),
        ])
      else ...[...toque, ...donde],
      if (_ajustes.busquedas.isNotEmpty) ...[
        titulo('Búsquedas guardadas'),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final MapEntry(:key, :value) in _ajustes.busquedas.entries)
            InputChip(
              avatar: const Icon(Icons.bookmark, size: 18),
              label: Text(key),
              onPressed: () => _usar(value),
              deleteButtonTooltipMessage: 'Quitar',
              onDeleted: () async {
                if (!await confirmar(context, 'Quitar «$key»', 'Se quita la búsqueda guardada. Las partituras no se tocan.', 'Quitar')) return;
                _ajustes.busquedas.remove(key);
                _ajustes.busquedasCambiadas();
                if (mounted) setState(() {});
              },
            ),
        ]),
      ],
      if (_ajustes.historial.isNotEmpty) ...[
        titulo('Últimas búsquedas'),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final x in _ajustes.historial.take(12))
            ActionChip(avatar: const Icon(Icons.history, size: 18), label: Text(x), onPressed: () => _usar(Filtros()..texto = x)),
          TextButton(
              onPressed: () async {
                if (!await confirmar(context, 'Borrar las últimas búsquedas', 'Se borra la lista entera.', 'Borrar')) return;
                _ajustes.historial.clear();
                _ajustes.busquedasCambiadas();
                if (mounted) setState(() {});
              },
              child: const Text('Borrar la lista')),
        ]),
      ],
      Center(
        child: TextButton.icon(
            onPressed: _ayuda, icon: const Icon(Icons.help_outline, size: 20), label: const Text('Trucos para afinar la búsqueda')),
      ),
      const SizedBox(height: 12),
    ]));
  }

  static const _ejemplos = [
    ('sonata piano', 'Las dos palabras, en cualquier orden.'),
    ('"claro de luna"', 'La frase exacta.'),
    ('sonata -piano', 'Con «sonata», pero sin «piano».'),
    ('vals O mazurca', 'Cualquiera de las dos.'),
    ('*.pdf', 'Solo los PDF.'),
    ('bach *.jpg', 'Las fotos JPG que tengan «bach».'),
    ('mari*', 'Palabras que empiezan por «mari».'),
    ('vals*.pdf', 'El nombre empieza por «vals» y acaba en .pdf.'),
    ('*.jp?g', 'El «?» vale por una letra.'),
    ('bach -*.png', 'Con «bach», pero sin los PNG.'),
  ];

  Widget _ejemplo(String x, String y, [VoidCallback? antes]) => InkWell(
        onTap: () {
          antes?.call();
          _usar(Filtros()..texto = x);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            SizedBox(width: 128, child: Text(x, style: const TextStyle(fontWeight: FontWeight.w600))),
            Expanded(child: Text(y)),
          ]),
        ),
      );

  Future<void> _ayuda() => dialogo<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Cómo se escribe'),
          scrollable: true,
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('No importan las tildes ni las mayúsculas. Toca un ejemplo para probarlo.'),
            const SizedBox(height: 6),
            for (final (x, y) in _ejemplos) _ejemplo(x, y, () => Navigator.pop(c)),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cerrar'))],
        ),
      );

  // ---- Opciones -------------------------------------------------------------

  Widget _opciones() {
    final t = Theme.of(context), sitios = _indice.sitios;
    Widget titulo(String x) => Padding(padding: const EdgeInsets.only(top: 14, bottom: 6), child: Text(x, style: t.textTheme.titleSmall));
    // Quitar la última opción de un grupo dejaría la búsqueda sin nada: no se deja.
    Widget varias<T>(List<T> todos, Set<T> si, String Function(T) nombre, String Function(T) ayuda) =>
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final x in todos)
            Tooltip(
              message: ayuda(x),
              child: FilterChip(
                avatar: Marca(si.contains(x)),
                label: Text(nombre(x)),
                visualDensity: VisualDensity.compact,
                selected: si.contains(x),
                onSelected: (v) => _cambiar(() => v ? si.add(x) : si.length > 1 ? si.remove(x) : null),
              ),
            ),
        ]);
    Widget lista<T>(String n, T v, List<(T, String)> l, void Function(T) f) =>
        Padding(padding: const EdgeInsets.only(top: 10), child: listaConTitulo<T>(n, v, l, (x) => _cambiar(() => f(x))));
    Widget delaFicha(String n, String v, String Function(Ficha) de, void Function(String) f) {
      final l = <String, String>{for (final x in _ajustes.fichas) if (de(x).trim().isNotEmpty) sinAcentos(de(x)).trim(): de(x).trim()};
      if (l.isEmpty) return const SizedBox();
      final orden = l.values.toList()..sort(compararNombres);
      final puesto = l[sinAcentos(v).trim()] ?? '';
      return lista<String>(n, puesto, [('', 'Cualquiera'), for (final x in orden) (x, x)], f);
    }

    String fecha(DateTime? d) => d == null ? 'Elegir' : '${d.day}/${d.month}/${d.year}';
    Future<void> elegirFecha(DateTime? d, void Function(DateTime) f) async {
      final x = await showDatePicker(
          context: context, initialDate: d ?? DateTime.now(), firstDate: DateTime(1990), lastDate: DateTime.now().add(const Duration(days: 1)));
      if (x != null && mounted) _cambiar(() => f(x));
    }

    const tamanos = [(0, 'Sin límite'), (100, '100 KB'), (500, '500 KB'), (1024, '1 MB'), (5120, '5 MB'), (20480, '20 MB'), (102400, '100 MB')];
    return ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 16), children: [
      titulo('Mirar lo escrito en'),
      varias(Campo.values, _f.campos, (c) => c.titulo, (c) => c.ayuda),
      titulo('Qué enseñar'),
      varias(Clase.values, _f.clases, (c) => c.titulo, (_) => ''),
      const SizedBox(height: 10),
      TextField(
        controller: _ext,
        focusNode: _focoExt,
        onChanged: (x) => _cambiar(() => _f.extensiones = x),
        decoration: const InputDecoration(
            isDense: true, border: OutlineInputBorder(), labelText: 'Extensiones', hintText: 'pdf, jpg', helperText: 'Con un guion delante, las quita: -png'),
      ),
      if (sitios.isNotEmpty) ...[
        titulo('En qué carpetas'),
        for (final u in sitios)
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(u.nombre),
            subtitle: Text(cuantas(_indice.cuantos(u.id))),
            value: _f.lugares?.contains(u.id) ?? true,
            onChanged: (v) => _cambiar(() {
              final l = _f.lugares ?? {for (final x in sitios) x.id};
              v! ? l.add(u.id) : l.remove(u.id);
              // Con todas marcadas entra también lo abierto hace poco.
              _f
                ..lugares = sitios.every((x) => l.contains(x.id)) ? null : l
                ..dentroDe = const [];
            }),
          ),
        Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: _otraCarpeta, child: const Text('Añadir carpeta…'))),
      ],
      titulo('Solo las que sean'),
      Wrap(spacing: 6, runSpacing: 4, children: [
        for (final (n, si, f) in [
          ('Favoritas', _f.favoritas, () => _f.favoritas = !_f.favoritas),
          ('En colecciones', _f.enColeccion, () => _f.enColeccion = !_f.enColeccion),
          ('Solo duplicados', _f.duplicados, () => _f.duplicados = !_f.duplicados),
        ])
          FilterChip(avatar: Marca(si), label: Text(n), selected: si, visualDensity: VisualDensity.compact, onSelected: (_) => _cambiar(f)),
      ]),
      if (_f.duplicados) ...[
        titulo('Son iguales si coinciden en'),
        for (final c in Criterio.values)
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(c.titulo),
            subtitle: Text(c.ayuda),
            value: _f.criterios.contains(c),
            onChanged: (v) => _cambiar(() => v! ? _f.criterios.add(c) : _f.criterios.length > 1 ? _f.criterios.remove(c) : null),
          ),
      ],
      const SizedBox(height: 4),
      lista<Anotadas>('Anotaciones', _f.anotadas, [for (final x in Anotadas.values) (x, x.titulo)], (x) => _f.anotadas = x),
      delaFicha('Compositor', _f.compositor, (x) => x.compositor, (x) => _f.compositor = x),
      delaFicha('Instrumento', _f.instrumento, (x) => x.instrumento, (x) => _f.instrumento = x),
      delaFicha('Género', _f.genero, (x) => x.genero, (x) => _f.genero = x),
      lista<Cuando>('Fecha', _f.cuando, [for (final x in Cuando.values) (x, x.titulo)], (x) => _f.cuando = x),
      if (_f.cuando == Cuando.entre)
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
          const Text('Del'),
          TextButton(onPressed: () => elegirFecha(_f.desde, (d) => _f.desde = d), child: Text(fecha(_f.desde))),
          const Text('al'),
          TextButton(onPressed: () => elegirFecha(_f.hasta, (d) => _f.hasta = d), child: Text(fecha(_f.hasta))),
        ]),
      Row(children: [
        Expanded(child: lista<int>('Tamaño desde', _f.minimo, tamanos, (x) => _f.minimo = x)),
        const SizedBox(width: 10),
        Expanded(child: lista<int>('Tamaño hasta', _f.maximo, tamanos, (x) => _f.maximo = x)),
      ]),
      const SizedBox(height: 8),
      TextButton(onPressed: _f.vacios ? null : _limpiar, child: const Text('Limpiar todo')),
    ]);
  }

  // ---- Resultados -----------------------------------------------------------

  /// Con un solo sitio, no se repite su nombre en cada fila: solo la subcarpeta.
  String _donde(Hallado h) {
    final s = _indice.sitios;
    return _grupos == null && s.length == 1 && s.first.id == h.raiz ? h.sub.join(' › ') : h.lugar;
  }

  Widget _resultados(ThemeData t, double ancho, bool rendija) {
    final tabla = ancho >= 700, disposicion = _ajustes.columnas('buscar');
    final columnas = tabla ? disposicion.reparto(ancho - 48 - 40) : [for (final c in disposicion.visibles) (c, 0.0)];
    Iterable<String> textos(Columna c) => _lista.map((h) => _dato(h, c));
    final boton = IconButton(
        tooltip: 'Columnas',
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 40, height: 40),
        onPressed: () => elegirColumnas(context, _ajustes, 'buscar', textos: tabla ? textos : null),
        icon: const Icon(Icons.view_column_outlined));
    if (_comparando) {
      return const Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        CircularProgressIndicator(),
        SizedBox(height: 12),
        Text('Comparando los archivos por dentro…'),
      ]));
    }
    final filas = <Object>[
      if (_grupos case final g?)
        for (final x in g) ...[x, ...x.l]
      else
        ..._lista,
    ];
    final archivos = _lista.where((h) => !h.e.carpeta).toList(), marcados = archivos.where((h) => _elegidas.containsKey(h.clave)).length;
    final consulta = Consulta(_f.texto);
    return Column(children: [
      if (!rendija) Material(
        color: t.colorScheme.surfaceContainerHigh,
        child: Row(children: [
          Tooltip(
            message: marcados == 0 ? 'Elegir todas' : 'Quitar todas',
            child: Checkbox(
              tristate: true,
              value: marcados == 0 ? false : marcados == archivos.length ? true : null,
              // Con los repetidos, elegirlas todas no tiene sentido.
              onChanged: archivos.isEmpty || _grupos != null && marcados == 0
                  ? null
                  : (_) => setState(() => marcados == 0
                      ? _elegidas.addAll({for (final h in archivos) h.clave: h})
                      : _elegidas.removeWhere((k, _) => archivos.any((h) => h.clave == k))),
            ),
          ),
          if (tabla && _grupos == null)
            Expanded(
              child: Titulos(
                  lista: 'buscar', ajustes: _ajustes, columnas: columnas, orden: _orden, alReves: _alReves, alOrdenar: _ordenarPor, textos: textos),
            )
          else ...[
            Expanded(child: Text(_cuenta(), style: t.textTheme.labelLarge)),
            if (_grupos == null)
              BotonMenu<Columna>(
                tooltip: 'Ordenar',
                onSelected: _ordenarPor,
                itemBuilder: (_) => [
                  for (final c in [Columna.nombre, ...disposicion.orden]) CheckedPopupMenuItem(value: c, checked: c == _orden, child: Text(c.titulo)),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(_alReves ? Icons.arrow_downward : Icons.arrow_upward, size: 16),
                    const SizedBox(width: 4),
                    Text(_orden.titulo, style: t.textTheme.labelLarge),
                  ]),
                ),
              ),
          ],
          if (_grupos == null) boton,
        ]),
      ),
      Expanded(
        child: filas.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                      _indice.haciendo != null
                          ? 'Todavía nada. Sigo mirando…'
                          : _f.duplicados
                              ? 'No hay repetidos con estos criterios.'
                              : 'Nada coincide con lo que buscas.${_f.puestos.isEmpty ? '' : ' Prueba a quitar alguna opción.'}',
                      textAlign: TextAlign.center),
                ),
              )
            : ListView.builder(
                itemCount: filas.length,
                itemBuilder: (_, i) => switch (filas[i]) {
                  final _Grupo g => _cabezaGrupo(t, g),
                  final Hallado h => _fila(t, h, i, tabla, consulta, columnas),
                  _ => const SizedBox(),
                },
              ),
      ),
      if (tabla && _grupos == null && !rendija)
        Padding(padding: const EdgeInsets.all(4), child: Text(_cuenta(), style: t.textTheme.bodySmall)),
    ]);
  }

  Widget _cabezaGrupo(ThemeData t, _Grupo g) => Container(
        color: t.colorScheme.surfaceContainerHighest,
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${g.l.length} iguales · sobran ${tamanoTexto(g.sobra)}', style: t.textTheme.titleSmall),
          Text(g.dice, style: t.textTheme.bodySmall),
        ]),
      );

  Widget _fila(ThemeData t, Hallado h, int i, bool tabla, Consulta q, List<(Columna, double)> visibles) {
    final e = h.e, si = _elegidas.containsKey(h.clave), menor = t.textTheme.bodySmall;
    final f = _indice.ficha(h);
    // Si no es por el nombre, por qué sale.
    final motivo = _f.campos.contains(Campo.anotaciones) ? q.trozo(h.nombre, _indice.escrito(h)) : null;
    final dentro = motivo == null && _f.campos.contains(Campo.dentro) ? q.trozo(h.nombre, _indice.dentro(h)) : null;
    final g = _grupos?.where((g) => identical(g.guardar.$1, h)).firstOrNull;
    final columnas = tabla && _grupos == null;
    return Material(
      color: si ? t.colorScheme.secondaryContainer : i.isOdd ? t.colorScheme.surfaceContainerLow : t.colorScheme.surface,
      child: InkWell(
        onTap: () => !e.carpeta && HardwareKeyboard.instance.isControlPressed ? _casilla(h) : _tocar(h),
        onLongPress: e.carpeta ? null : () => _casilla(h),
        onSecondaryTapDown: (d) => _menuEn(d.globalPosition, h),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(children: [
            if (e.carpeta) const SizedBox(width: 48) else Checkbox(value: si, onChanged: (_) => _casilla(h)),
            Expanded(
              child: Row(children: [
                Dibujo(e.carpeta ? 'file_folder' : h.anotada ? 'memo' : dibujoDe(e.nombre)),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text.rich(TextSpan(children: [
                        TextSpan(text: e.nombre),
                        if (f?.favorita ?? false)
                          const WidgetSpan(
                              alignment: PlaceholderAlignment.middle, child: Icon(Icons.star, size: 17, color: Color(0xfff59e0b))),
                      ]), style: t.textTheme.bodyLarge),
                      if (!columnas && (_grupos != null || visibles.any((c) => c.$1 == Columna.lugar)) && _donde(h).isNotEmpty) Text(_donde(h), style: menor),
                      if (!columnas && !e.carpeta)
                        // La carpeta ya va encima y la ficha, debajo.
                        if ([
                          for (final (c, _) in visibles)
                            if (const [Columna.tipo, Columna.tamano, Columna.fecha].contains(c))
                              if (_dato(h, c) case final x when x.isNotEmpty) x,
                        ].join(' · ') case final x when x.isNotEmpty)
                          Text(x, style: menor),
                      if (f != null)
                        if ([f.compositor, f.instrumento, f.genero, f.etiquetas].where((x) => x.isNotEmpty).join(' · ') case final x
                            when x.isNotEmpty)
                          Text(x, style: menor?.copyWith(color: t.colorScheme.primary)),
                      if (motivo != null) Text('Escribiste: $motivo', style: menor?.copyWith(fontStyle: FontStyle.italic)),
                      if (dentro != null) Text('Dentro pone: $dentro', style: menor?.copyWith(fontStyle: FontStyle.italic)),
                      if (g != null)
                        Text('Yo conservaría esta: ${g.guardar.$2}.',
                            style: menor?.copyWith(color: t.colorScheme.primary, fontWeight: FontWeight.bold)),
                    ]),
                  ),
                ),
              ]),
            ),
            if (columnas)
              for (final (c, w) in visibles)
                SizedBox(
                  width: w,
                  child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(_dato(h, c), textAlign: c.derecha ? TextAlign.right : TextAlign.left, style: menor)),
                ),
            SizedBox(
              width: 40,
              child: BotonMenu<VoidCallback>(
                  tooltip: 'Opciones de ${e.nombre}', padding: EdgeInsets.zero, onSelected: (f) => f(), itemBuilder: (_) => _menu(h)),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _pie(ColorScheme c) {
    final l = _elegidas.values.toList();
    return Material(
      color: c.surfaceContainerHigh,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Wrap(spacing: 8, runSpacing: 6, alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('${l.length == 1 ? '1 elegida' : '${l.length} elegidas'} · ${tamanoTexto(l.fold(0, (n, h) => n + h.e.tamano))}'),
            FilledButton.icon(
                onPressed: () => unawaited(_aColeccion(l)), icon: const Dibujo('books', tamano: 18), label: const Text('A una colección')),
            OutlinedButton.icon(onPressed: () => unawaited(_ficha(l)), icon: const Dibujo('memo', tamano: 18), label: const Text('Ficha')),
            if (widget.abridor.archivos.puedeCompartir)
              OutlinedButton.icon(
                  onPressed: () => widget.abridor.compartir(Navigator.of(context), [for (final h in l) _reciente(h)]),
                  icon: const Dibujo('outbox_tray', tamano: 18),
                  label: const Text('Compartir')),
            TextButton(onPressed: () => setState(_elegidas.clear), child: const Text('Nada elegido')),
          ]),
        ),
      ),
    );
  }
}

/// Un grupo de repetidos, y en qué coinciden y en qué no.
class _Grupo {
  _Grupo(this.l, this.guardar, this._contenido);
  final List<Hallado> l;
  final (Hallado, String) guardar;
  final bool _contenido;

  /// Lo que ocupan las que no hacen falta.
  int get sobra => l.fold(0, (n, h) => n + h.e.tamano) - guardar.$1.e.tamano;

  late final dice = () {
    bool mismo(Object? Function(Hallado) f) => l.every((h) => f(h) == f(l.first));
    final fechas = [for (final h in l) ?h.e.fecha?.millisecondsSinceEpoch]..sort();
    final si = <String>[], no = <String>[];
    void ver(String n, bool v) => (v ? si : no).add(n);
    ver('nombre', mismo((h) => h.nombre));
    ver('tamaño', mismo((h) => h.e.tamano));
    ver('fecha', fechas.length == l.length && fechas.last - fechas.first <= 2000);
    ver('extensión', mismo((h) => h.extension));
    if (_contenido) si.add('contenido');
    return [
      if (si.isNotEmpty) 'Mismo: ${si.join(', ')}.',
      if (no.isNotEmpty) 'Distinto: ${no.join(', ')}.',
      if (!_contenido) 'Contenido sin comparar.',
    ].join(' ');
  }();
}

/// Compositor, instrumento, etiquetas… de una partitura o de varias a la vez.
class DialogoFicha extends StatefulWidget {
  const DialogoFicha({super.key, required this.ajustes, required this.l});
  final Ajustes ajustes;
  final List<Hallado> l;

  @override
  State<DialogoFicha> createState() => _DialogoFichaState();
}

class _DialogoFichaState extends State<DialogoFicha> {
  bool get _una => widget.l.length == 1;
  late final _f = _una ? widget.ajustes.ficha(widget.l.single.e.id) ?? Ficha() : Ficha();
  late final _c = [for (final x in [_f.otros, _f.compositor, _f.instrumento, _f.genero, _f.etiquetas]) TextEditingController(text: x)];
  late bool _favorita = _f.favorita;

  @override
  void dispose() {
    for (final c in _c) {
      c.dispose();
    }
    super.dispose();
  }

  void _guardar() {
    final x = [for (final c in _c) c.text.trim()];
    for (final h in widget.l) {
      final f = _una ? Ficha() : Ficha.leer(widget.ajustes.ficha(h.e.id)?.json);
      // Con varias, lo que se deja en blanco no se toca.
      String poner(int i, String antes) => _una || x[i].isNotEmpty ? x[i] : antes;
      f
        ..otros = poner(0, f.otros)
        ..compositor = poner(1, f.compositor)
        ..instrumento = poner(2, f.instrumento)
        ..genero = poner(3, f.genero)
        ..etiquetas = poner(4, f.etiquetas)
        ..favorita = _una ? _favorita : _favorita || f.favorita;
      widget.ajustes.ponerFicha(h.e.id, f);
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(_una ? 'Ficha' : 'Ficha de ${widget.l.length} partituras'),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_una ? widget.l.single.e.nombre : 'Lo que dejes en blanco se queda como está en cada una.'),
          for (final (i, (n, a)) in const [
            ('Otros nombres', 'Moonlight, Sonata n.º 14'),
            ('Compositor', ''),
            ('Instrumento', 'Laúd, piano…'),
            ('Género', 'Pasodoble, clásica…'),
            ('Etiquetas', 'Separadas por comas'),
          ].indexed)
            if (!(i == 0 && !_una))
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: TextField(
                  controller: _c[i],
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(isDense: true, border: const OutlineInputBorder(), labelText: n, hintText: a),
                ),
              ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('Favorita'),
            value: _favorita,
            onChanged: (v) => setState(() => _favorita = v!),
          ),
          Text('Se guarda en la app. El archivo no se toca.', style: Theme.of(context).textTheme.bodySmall),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(onPressed: _guardar, child: const Text('Guardar')),
        ],
      );
}
