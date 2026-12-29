import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'abridor.dart';
import 'ajustes.dart';
import 'archivos.dart';
import 'buscar.dart';
import 'carpeta.dart';
import 'coleccion.dart';
import 'colecciones.dart';
import 'dibujo.dart';
import 'sesion.dart';

/// Lo primero que se ve: abrir, recientes, ubicaciones y unidades conectadas.
class Inicio extends StatefulWidget {
  const Inicio({super.key, required this.abridor});
  final Abridor abridor;

  @override
  State<Inicio> createState() => _InicioState();
}

class _InicioState extends State<Inicio> {
  Archivos get _archivos => widget.abridor.archivos;
  Ajustes get _ajustes => widget.abridor.ajustes;
  List<Unidad> _unidades = const [];

  /// Lo que no se encuentra ahora mismo, por ejemplo en un pendrive desconectado.
  Set<String> _faltan = {};
  bool _todos = false;
  bool _mirando = false;
  Timer? _reloj;
  late final AppLifecycleListener _vida;
  static const _primeros = 8;

  @override
  void initState() {
    super.initState();
    _vida = AppLifecycleListener(onResume: () => _mirar(todo: true), onPause: () => unawaited(_ajustes.guardar()));
    _mirar(todo: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.abridor.ofrecerRecuperar(Navigator.of(context)));
    });
    if (_archivos.tieneUnidades) _reloj = Timer.periodic(const Duration(seconds: 4), (_) => _mirar());
  }

  @override
  void dispose() {
    _reloj?.cancel();
    _vida.dispose();
    super.dispose();
  }

  static String _huella(List<Unidad> l) => l.map((u) => '${u.uuid} ${u.nombre} ${u.libre} ${u.capacidad}').join('\n');

  /// Las unidades, y si han cambiado (o con [todo]) también si los recientes siguen en su sitio.
  Future<void> _mirar({bool todo = false}) async {
    if (_mirando || !mounted || (!todo && !(ModalRoute.of(context)?.isCurrent ?? true))) return;
    _mirando = true;
    try {
      final u = await _archivos.unidades();
      final cambian = _huella(u) != _huella(_unidades);
      if (!todo && !cambian) return;
      if (mounted && cambian) setState(() => _unidades = u);
      final ids = {for (final r in _ajustes.recientes) ...r.ids, for (final x in _ajustes.ubicaciones) if (x.carpeta) x.id};
      final faltan = <String>{};
      await Future.wait([
        for (final id in ids)
          _archivos.existe(id).then((si) {
            if (!si) faltan.add(id);
          }),
      ]);
      if (mounted) setState(() => _faltan = faltan);
    } catch (e) {
      debugPrint('No se han podido mirar las unidades: $e');
    } finally {
      _mirando = false;
    }
  }

  // ---- Acciones -------------------------------------------------------------

  Future<void> _elegirCarpeta({Unidad? unidad}) async {
    final nav = Navigator.of(context);
    try {
      final c = await widget.abridor.elegirCarpeta(nav, unidad: unidad);
      if (c == null) return;
      _verCarpeta(nav, c);
    } catch (e) {
      avisar(nav, 'No se ha podido abrir la carpeta', e);
    }
  }

  void _verCarpeta(NavigatorState nav, Elemento c) => nav
      .push(MaterialPageRoute<void>(builder: (_) => PantallaCarpeta(abridor: widget.abridor, raiz: c)))
      .then((_) => _mirar(todo: true));

  void _irA(Ubicacion u) {
    final nav = Navigator.of(context);
    if (u.carpeta) {
      _verCarpeta(nav, Elemento(u.id, u.nombre.split(' › ').last, carpeta: true));
    } else {
      widget.abridor.elegir(nav, desde: u.id);
    }
  }

  Future<void> _quitar(Reciente r) async {
    if (!await confirmar(context, '¿Quitar de la lista?',
        '«${r.nombre}» dejará de salir en los recientes. El archivo no se borra.', 'Quitar')) {
      return;
    }
    _ajustes.quitarReciente(r);
    _soltar(r.ids);
  }

  Future<void> _quitarVarios(List<Reciente> l, String titulo) async {
    if (!await confirmar(context, titulo,
        'Se quitarán ${l.length} de la lista de recientes. Los archivos no se borran.', 'Quitar')) {
      return;
    }
    l.forEach(_ajustes.quitarReciente);
    _soltar([for (final r in l) ...r.ids]);
  }

  Future<void> _quitarUbicacion(Ubicacion u) async {
    if (!await confirmar(context, '¿Quitar de la lista?',
        '«${u.nombre}» dejará de salir en las ubicaciones. Lo que hay dentro no se borra.', 'Quitar')) {
      return;
    }
    _ajustes.quitarUbicacion(u);
    _soltar([u.id]);
  }

  void _soltar(List<String> ids) {
    for (final id in ids) {
      unawaited(widget.abridor.soltar(id));
    }
  }

  // ---- Pantalla -------------------------------------------------------------

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListenableBuilder(
            listenable: _ajustes,
            builder: (context, _) => LayoutBuilder(builder: (context, c) {
              final ancho = c.maxWidth >= 760;
              final bajo = c.maxHeight < 600;
              final derecha = [_cuadroColecciones(), _cuadroUbicaciones(), if (_archivos.tieneUnidades) _cuadroUnidades()];
              return SingleChildScrollView(
                padding: EdgeInsets.symmetric(horizontal: ancho ? 24 : 12, vertical: bajo ? 8 : 16),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1200),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      _cabecera(bajo || !ancho),
                      SizedBox(height: bajo ? 8 : 16),
                      _tarjetas(ancho),
                      const SizedBox(height: 12),
                      if (ancho)
                        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Expanded(child: _cuadroRecientes()),
                          const SizedBox(width: 12),
                          Expanded(child: _separados(derecha)),
                        ])
                      else
                        _separados([_cuadroRecientes(), ...derecha]),
                    ]),
                  ),
                ),
              );
            }),
          ),
        ),
      );

  static Widget _separados(List<Widget> l) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, w) in l.indexed) ...[if (i > 0) const SizedBox(height: 12), w],
      ]);

  Widget _cabecera(bool enLinea) {
    final t = Theme.of(context).textTheme;
    final logo = SvgPicture.asset('assets/totalatril.svg', width: enLinea ? 52 : 84, height: enLinea ? 52 : 84);
    final titulo = Text('TotalAtril', style: enLinea ? t.titleLarge : t.headlineMedium);
    const lema = Text('Tus partituras, para leer y anotar');
    return Stack(children: [
      if (enLinea)
        Padding(
          padding: const EdgeInsets.only(right: 48),
          child: Row(children: [
            logo,
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [titulo, lema])),
          ]),
        )
      else
        Center(child: Column(children: [logo, const SizedBox(height: 6), titulo, lema])),
      Positioned(
        right: 0,
        top: 0,
        child: IconButton(
          tooltip: 'Ajustes',
          icon: const Dibujo('artist_palette', tamano: 28),
          onPressed: () => showDialog<void>(context: context, builder: (_) => DialogoAjustes(archivos: _archivos, ajustes: _ajustes)),
        ),
      ),
    ]);
  }

  Widget _tarjetas(bool ancho) {
    final nav = Navigator.of(context);
    final l = [
      _tarjeta('open_book', 'Abrir partitura', 'Un PDF, o varias fotos que formen una partitura.',
          () => widget.abridor.elegir(nav)),
      _tarjeta('open_file_folder', 'Abrir carpeta', 'Recorre una carpeta, una tarjeta o un pendrive.', _elegirCarpeta),
      _tarjeta('magnifying_glass_tilted_left', 'Buscar', 'En todas tus carpetas a la vez, también duplicados.',
          () => nav.push(MaterialPageRoute<void>(builder: (_) => PantallaBuscar(abridor: widget.abridor)))),
      _tarjeta('mantelpiece_clock', 'Para tocar', 'Metrónomo, afinador, notas y decibelios.', () => widget.abridor.musica(nav)),
      _tarjeta('musical_notes', 'Ejemplo', 'Una partitura inventada para probar.', () => widget.abridor.ejemplo(nav)),
    ];
    return ancho
        ? IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, w) in l.indexed) ...[if (i > 0) const SizedBox(width: 12), Expanded(child: w)],
            ]),
          )
        : _separados(l);
  }

  ShapeBorder get _borde => RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      );

  Widget _tarjeta(String dibujo, String titulo, String texto, VoidCallback f) => Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        shape: _borde,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: f,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Dibujo(dibujo, tamano: 32),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, style: Theme.of(context).textTheme.titleMedium),
                    Text(texto, style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
            ]),
          ),
        ),
      );

  Widget _cuadro(String dibujo, String titulo, List<Widget> filas, {required String vacio, Widget? menu}) => Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        shape: _borde,
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 48,
            child: Row(children: [
              const SizedBox(width: 16),
              Dibujo(dibujo),
              const SizedBox(width: 12),
              Expanded(child: Text(titulo, style: Theme.of(context).textTheme.titleSmall)),
              ?menu,
            ]),
          ),
          const Divider(height: 1),
          if (filas.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(vacio)) else ...filas,
        ]),
      );

  Widget _fila(String dibujo, String titulo, String texto,
      {required bool falta, required VoidCallback abrir, required VoidCallback quitar}) {
    final rojo = Theme.of(context).colorScheme.error;
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      leading: Dibujo(dibujo),
      title: Text(titulo, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: falta ? rojo : null)),
      subtitle: Text([if (falta) 'No se encuentra', if (texto.isNotEmpty) texto].join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis,
          style: falta ? TextStyle(color: rojo) : null),
      trailing: IconButton(tooltip: 'Quitar de la lista', icon: const Icon(Icons.close, size: 20), onPressed: quitar),
      onTap: abrir,
    );
  }

  bool _falta(Reciente r) => r.ids.any(_faltan.contains);

  Widget _cuadroRecientes() {
    final l = _ajustes.recientes;
    final faltan = l.where(_falta).toList();
    return _cuadro(
      'mantelpiece_clock',
      'Archivos recientes',
      vacio: 'Aquí saldrán las últimas partituras que abras, por la página en la que las dejaste.',
      menu: l.isEmpty
          ? null
          : PopupMenuButton<VoidCallback>(
              tooltip: 'Más opciones',
              onSelected: (f) => f(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  enabled: faltan.isNotEmpty,
                  value: () => _quitarVarios(faltan, '¿Quitar las que no se encuentran?'),
                  child: const Text('Quitar las que no se encuentran'),
                ),
                PopupMenuItem(
                  value: () => _quitarVarios([...l], '¿Vaciar los recientes?'),
                  child: const Text('Vaciar la lista'),
                ),
              ],
            ),
      [
        for (final r in _todos ? l : l.take(_primeros))
          _fila(
            dibujoDe(r.nombre),
            r.nombre,
            [
              if (lugarDe(r.ids.first) case final s when s.isNotEmpty) s,
              if (r.paginas > 0) 'página ${r.pagina + 1} de ${r.paginas}',
            ].join(' · '),
            falta: _falta(r),
            abrir: () => widget.abridor.abrir(Navigator.of(context), Reciente(r.ids, r.nombre, sub: r.sub)),
            quitar: () => _quitar(r),
          ),
        if (l.length > _primeros)
          TextButton(
            onPressed: () => setState(() => _todos = !_todos),
            child: Text(_todos ? 'Ver menos' : 'Ver las ${l.length}'),
          ),
      ],
    );
  }

  void _verColeccion(Coleccion c) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => PantallaColeccion(abridor: widget.abridor, coleccion: c)));

  Future<void> _nuevaColeccion() async {
    final c = await nuevaColeccion(context, _ajustes);
    if (c != null && mounted) _verColeccion(c);
  }

  Widget _cuadroColecciones() => _cuadro(
        'books',
        'Colecciones',
        vacio: 'Agrupa partituras en orden para un concierto, un ensayo o una clase.',
        menu: IconButton(tooltip: 'Nueva colección', icon: const Dibujo('plus', tamano: 20), onPressed: _nuevaColeccion),
        [
          for (final c in _ajustes.colecciones)
            ListTile(
              dense: true,
              leading: const Dibujo('books'),
              title: Text(c.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyLarge),
              subtitle: Text(cuantas(c.piezas.length)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _verColeccion(c),
            ),
        ],
      );

  Widget _cuadroUbicaciones() => _cuadro(
        'round_pushpin',
        'Ubicaciones recientes',
        vacio: 'Aquí saldrán las carpetas, pendrives y nubes que uses.',
        [
          for (final u in _ajustes.ubicaciones)
            _fila(
              u.carpeta ? 'file_folder' : 'card_index_dividers',
              u.nombre.split(' › ').last,
              u.carpeta ? u.nombre : 'Elegir otra partitura de aquí',
              falta: _faltan.contains(u.id),
              abrir: () => _irA(u),
              quitar: () => _quitarUbicacion(u),
            ),
        ],
      );

  Widget _cuadroUnidades() => _cuadro(
        'pendrive',
        'Unidades conectadas',
        vacio: 'No se ha encontrado ninguna.',
        [
          for (final u in _unidades)
            ListTile(
              dense: true,
              contentPadding: const EdgeInsets.only(left: 16, right: 4),
              leading: Dibujo(u.principal ? 'disco_duro' : 'pendrive'),
              title: Text(u.nombre, style: Theme.of(context).textTheme.bodyLarge),
              subtitle: u.capacidad <= 0
                  ? null
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${tamanoTexto(u.libre)} libres de ${tamanoTexto(u.capacidad)}'),
                      const SizedBox(height: 4),
                      LinearProgressIndicator(value: math.max(0, 1 - u.libre / u.capacidad)),
                    ]),
              trailing: u.principal
                  ? const SizedBox(width: 12)
                  : IconButton(
                      tooltip: 'Quitar con seguridad (en los ajustes de Android)',
                      icon: const Dibujo('eject_button', tamano: 20),
                      onPressed: () => unawaited(_archivos.expulsar()),
                    ),
              onTap: () => _elegirCarpeta(unidad: u),
            ),
        ],
      );
}

/// Tema claro, oscuro o del sistema, color principal y carpeta de las anotadas.
class DialogoAjustes extends StatelessWidget {
  const DialogoAjustes({super.key, required this.archivos, required this.ajustes});
  final Archivos archivos;
  final Ajustes ajustes;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: ajustes,
        builder: (context, _) => AlertDialog(
          title: const Text('Ajustes'),
          contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final (m, t) in const [
                  (ThemeMode.system, 'Del sistema'),
                  (ThemeMode.light, 'Claro'),
                  (ThemeMode.dark, 'Oscuro'),
                ])
                  ChoiceChip(label: Text(t), selected: ajustes.tema == m, onSelected: (_) => ajustes.tema = m),
              ]),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final (id, nombre, color) in coloresTema)
                  ChoiceChip(
                    avatar: CircleAvatar(backgroundColor: color),
                    showCheckmark: false,
                    label: Text(nombre),
                    selected: ajustes.color == id,
                    side: ajustes.color == id ? BorderSide(color: color, width: 2) : null,
                    onSelected: (_) => ajustes.color = id,
                  ),
              ]),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: const Dibujo('file_folder'),
                title: const Text('Partituras anotadas'),
                subtitle: Text(ajustes.anotadas?.nombre ?? 'Sin carpeta todavía'),
                trailing: TextButton(
                  onPressed: () async {
                    final nav = Navigator.of(context);
                    try {
                      await elegirCarpetaAnotadas(archivos, ajustes);
                    } catch (e) {
                      avisar(nav, 'No se ha podido elegir la carpeta', e);
                    }
                  },
                  child: Text(ajustes.anotadas == null ? 'Elegir' : 'Cambiar'),
                ),
              ),
              const SizedBox(height: 4),
              const Text('Al abrir una partitura, empezar:'),
              const SizedBox(height: 4),
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final (v, t) in const [(false, 'Por la primera página'), (true, 'Por donde la dejé')])
                  ChoiceChip(label: Text(t), selected: ajustes.seguir == v, onSelected: (_) => ajustes.seguir = v),
              ]),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Recordar el ajuste de cada partitura'),
                subtitle: const Text('Las nuevas se ajustan solas a los pentagramas o a la letra.'),
                value: ajustes.recordarVista,
                onChanged: (v) => ajustes.recordarVista = v,
              ),
              const Text('Si una partitura tiene copia anotada:'),
              const SizedBox(height: 4),
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final (v, t) in const [
                  (null, 'Preguntar siempre'),
                  (true, 'Abrir la anotada'),
                  (false, 'Abrir el original'),
                ])
                  ChoiceChip(
                    label: Text(t),
                    selected: ajustes.abrirAnotada == v,
                    onSelected: (_) => ajustes.abrirAnotada = v,
                  ),
              ]),
            ]),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Listo'))],
        ),
      );
}
