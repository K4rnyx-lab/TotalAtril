// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'abridor.dart';
import 'ajustes.dart';
import 'apartados.dart';
import 'apuntes.dart';
import 'apuntes_ui.dart';
import 'archivos.dart';
import 'barras.dart';
import 'carpeta.dart';
import 'coleccion.dart';
import 'colecciones.dart';
import 'dibujo.dart';
import 'grabacion.dart' show esAudio;
import 'grabadora_ui.dart' show VistaAudio;
import 'guardar.dart';
import 'sesion.dart';
import 'fondos.dart';
import 'mandos.dart';
import 'movible.dart';
import 'ficha.dart';
import 'fotos_nota.dart' show DeFoto;
import 'ficha_ui.dart';
import 'renombrar.dart';
import 'respaldo_ui.dart';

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
  bool _drive = false;

  /// Lo que no se encuentra ahora mismo, por ejemplo en un pendrive desconectado.
  Set<String> _faltan = {};

  /// La pestaña que se ve en cada cuadro.
  final Map<String, int> _pestanas = {};
  bool _mirando = false;

  /// Las grabaciones, de la más nueva a la más antigua.
  List<Elemento> _audios = const [];
  bool _delante = true;

  /// Las listas que ahora enseñan solo lo que lleva estrella.
  final Set<String> _soloFavoritos = {};
  Timer? _reloj;
  late final AppLifecycleListener _vida;

  @override
  void initState() {
    super.initState();
    _vida = AppLifecycleListener(onResume: () => _mirar(todo: true), onPause: () {
      unawaited(_ajustes.guardar());
      unawaited(_ajustes.apuntes.guardar());
    });
    _mirar(todo: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.abridor.ofrecerRecuperar(Navigator.of(context)));
    });
    if (_archivos.tieneUnidades) _reloj = Timer.periodic(const Duration(seconds: 4), (_) => _mirar());
  }

  /// Al volver de otra pantalla puede haber grabaciones nuevas.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final si = ModalRoute.of(context)?.isCurrent ?? true;
    if (si && !_delante) unawaited(_mirarAudios());
    _delante = si;
  }

  Future<void> _mirarAudios() async {
    final c = _ajustes.grabaciones?.id;
    var l = const <Elemento>[];
    if (c != null) {
      try {
        l = [for (final e in await _archivos.listar(c)) if (!e.carpeta && esAudio(e.nombre)) e]
          ..sort((x, y) => (y.fecha ?? DateTime(0)).compareTo(x.fecha ?? DateTime(0)));
      } catch (e) {
        debugPrint('No se han podido mirar las grabaciones: $e');
      }
    }
    if (mounted && c == _ajustes.grabaciones?.id) setState(() => _audios = l.take(40).toList());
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
      if (todo) unawaited(_mirarAudios());
      final u = await _archivos.unidades(), drive = await _archivos.tieneDrive();
      if (mounted && drive != _drive) setState(() => _drive = drive);
      final cambian = _huella(u) != _huella(_unidades);
      if (!todo && !cambian) return;
      if (mounted && cambian) setState(() => _unidades = u);
      final ids = {for (final r in _ajustes.recientes) ...r.ids, for (final r in _ajustes.favoritas) ...r.ids, for (final x in _ajustes.carpetas) x.id};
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
        '«${u.nombre}» dejará de salir en las carpetas recientes. Lo que hay dentro no se borra.', 'Quitar')) {
      return;
    }
    _ajustes.quitarUbicacion(u);
    _soltar([u.id]);
  }

  Future<void> _quitarUbicaciones(List<Ubicacion> l, String titulo) async {
    if (!await confirmar(context, titulo,
        'Se quitarán ${l.length} de las carpetas recientes. Lo que hay dentro no se borra y las tuyas se quedan.', 'Quitar')) {
      return;
    }
    l.forEach(_ajustes.quitarUbicacion);
    _soltar([for (final u in l) u.id]);
  }

  Future<void> _quitarTuya(Ubicacion u) async {
    if (!await confirmar(context, '¿Quitar de tus carpetas?', '«${u.nombre}» dejará de estar fijada. Lo que hay dentro no se borra.', 'Quitar')) {
      return;
    }
    _ajustes.quitarTuya(u);
    _soltar([u.id]);
  }

  Future<void> _anadirTuya() async {
    final nav = Navigator.of(context);
    try {
      final c = await widget.abridor.elegirCarpeta(nav);
      if (c == null) return;
      final u = _ajustes.ubicaciones.where((x) => x.id == c.id).firstOrNull;
      if (u != null) _ajustes.fijarUbicacion(u);
    } catch (e) {
      avisar(nav, 'No se ha podido añadir la carpeta', e);
    }
  }

  void _soltar(List<String> ids) {
    for (final id in ids) {
      unawaited(widget.abridor.soltar(id));
    }
  }

  // ---- Pantalla -------------------------------------------------------------

  /// Todo Inicio cabe en la pantalla, como en TotalTeca: solo se desplaza cada lista por dentro.
  @override
  Widget build(BuildContext context) => PopScope(
      // En el ordenador se sale con la X de la ventana.
      canPop: false,
      onPopInvokedWithResult: (ya, _) => ya ? null : unawaited(_salir()),
      child: Listener(onPointerDown: (e) => _dedo = e.position, child: ConApartados(
      actual: Apartado.inicio,
      ir: (a) => widget.abridor.ir(Navigator.of(context), a),
      child: Scaffold(
        body: SafeArea(
          child: ListenableBuilder(
            listenable: Listenable.merge([_ajustes, _ajustes.apuntes]),
            builder: (context, _) => LayoutBuilder(builder: (context, c) {
              final ancho = c.maxWidth >= 700, bajo = c.maxHeight < 560;
              final escala = MediaQuery.textScalerOf(context).scale(10) / 10;
              // Con la letra muy grande o una ventana mínima no cabe: entonces sí se desplaza.
              final alto = math.max(c.maxHeight, (ancho ? 270 : 360) * escala);
              return SingleChildScrollView(
                child: Container(
                  height: alto,
                  padding: EdgeInsets.symmetric(horizontal: ancho ? 20 : 12, vertical: bajo ? 6 : 12),
                  child: LayoutBuilder(builder: (context, z) => _colocar(ancho, bajo, c.maxWidth > c.maxHeight, z)),
                ),
              );
            }),
          ),
        ),
      ))));

  Widget _cabecera(bool enLinea, {bool grande = false}) {
    final t = Theme.of(context).textTheme;
    final logo = SvgPicture.asset('assets/totalatril.svg', width: enLinea ? 44 : grande ? 108 : 76, height: enLinea ? 44 : grande ? 108 : 76);
    final titulo = Text('TotalAtril 2027', style: enLinea ? t.titleLarge : grande ? t.displaySmall : t.headlineMedium);
    final lema = Text('Atril Y Kit Digital Del Músico', style: enLinea ? t.bodyMedium : grande ? t.titleLarge : t.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis);
    if (!enLinea) {
      return Column(children: [logo, const SizedBox(height: 4), titulo, lema]);
    }
    return Row(children: [
      logo,
      const SizedBox(width: 10),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [titulo, FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: lema)])),
    ]);
  }

  Widget _tarjetas(bool ancho, bool bajo) {
    final nav = Navigator.of(context);
    final z = MediaQuery.sizeOf(context), movil = z.shortestSide < 560, estrecha = z.width < 1000 && !bajo, ultima = _ajustes.recientes.firstOrNull;
    _Tarjeta t(String d, String nombre, String corto, String texto, VoidCallback? f) => _Tarjeta(d, movil ? corto : nombre, texto, _borde, _papel(0.9), f, bajo: bajo, pila: estrecha);
    final l = [
      t('seguir', 'Seguir tocando', 'Seguir', ultima == null ? 'La última que abriste.' : 'Página ${ultima.pagina + 1} de ${ultima.nombre.replaceFirst(RegExp(r'\.\w{1,5}$'), '')}',
          ultima == null ? null : () => widget.abridor.ir(nav, Apartado.lector)),
      t('partitura', 'Abrir partitura', 'Partitura', 'Una para tocar ya.', () => widget.abridor.elegir(nav)),
      t('open_file_folder', 'Abrir carpeta', 'Carpeta', 'Ver lo que tiene.', _elegirCarpeta),
      t('escanear', 'Escanear', 'Escanear', 'Cámara o impresora.', () => unawaited(widget.abridor.escanearYAbrir(nav))),
      t('grabar', 'Grabar', 'Grabar', 'Con el micrófono.', () => unawaited(widget.abridor.audio(nav))),
    ];
    Widget fila(List<Widget> l) => IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (i, w) in l.indexed) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: w)],
          ]),
        );
    return fila(l);
  }

  /// Como en TotalTeca: los cuadros miden siempre lo mismo, tengan mucho o nada, y no llenan la pantalla.
  /// Solo encogen si no caben.
  Widget _colocar(bool ancho, bool bajo, bool tumbado, BoxConstraints z) {
    final escala = MediaQuery.textScalerOf(context).scale(10) / 10;
    const h = SizedBox(width: 12), v = SizedBox(height: 12), titulo = 50.0;
    final linea = 56 * math.max(1.0, escala), grande = ancho && !tumbado && z.maxHeight >= 640 * escala;
    // En las pantallas grandes, más elementos a la vista en vez de dejar hueco.
    final pisos = tumbado ? 1 : 2, hueco = z.maxHeight - (grande ? 330 : 230) * math.max(1.0, escala) - 60 - (pisos - 1) * 12;
    final filas = ((hueco / pisos - titulo) / linea).floor().clamp(4, tumbado && z.maxHeight < 860 ? 5 : 7);
    // Lo que se ha usado y dónde está; lo que se ha preparado o grabado.
    final re = _conFavoritos(_recientes()), ub = _ubicaciones(), si = _sitios(), co = _colecciones(), au = _conFavoritos(_grabadas(), audio: true), no = _notas();
    final dos = [[re, ub, si], [co, au, no]];
    // De [filas] elementos a la vista.
    Widget fila(List<List<_Lista>> l, int filas) {
      final alto = titulo + linea * filas;
      return Flexible(
        flex: alto.round(),
        child: SizedBox(
          height: alto,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (i, x) in l.indexed) ...[if (i > 0) h, Expanded(child: _cuadro(x))],
          ]),
        ),
      );
    }

    final List<Widget> cuadros;
    if (bajo && ancho) {
      cuadros = [fila(dos, 4)];
    } else if (!ancho) {
      final libre = z.maxHeight - 146 * math.max(1.0, escala) - 36, n = ((libre - titulo * 3) / linea).floor();
      cuadros = n < 5
          // No hay sitio para tres.
          ? [fila([[re, ub, si, co, au, no]], math.max(4, ((libre - titulo) / linea).floor()))]
          : [
              fila([[re, ub]], math.min(4, (n + 2) ~/ 3)), v,
              fila([[si, no]], math.min(4, (n + 1) ~/ 3)), v,
              fila([[co, au]], math.min(4, n ~/ 3)),
            ];
    } else {
      cuadros = tumbado ? [fila(dos, filas)] : [fila([[re, ub]], filas), v, fila([[si, no], [co, au]], filas)];
    }
    return Center(
      child: SizedBox(
        width: math.min(!ancho ? 460 : tumbado && !bajo ? 1300 : 940, z.maxWidth),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (bajo && ancho)
            _todoEnFila()
          else ...[
            // El nombre se tiene que leer sobre cualquier fondo.
            Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                    color: FondoElegido.de(context) == Fondo.ninguno ? null : _papel(0.8), borderRadius: BorderRadius.circular(12)),
                child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 18, 6),
                    child: SizedBox(width: ancho ? null : 320, child: _cabecera(!ancho || bajo, grande: grande))),
              ),
            ),
            SizedBox(height: grande ? 28 : ancho ? 18 : 12),
            _tarjetas(ancho, bajo),
          ],
          SizedBox(height: grande ? 20 : ancho && !bajo ? 18 : 12),
          ...cuadros,
        ]),
      ),
    );
  }

  Widget _botonEstrella(String titulo, String que) {
    final solo = _soloFavoritos.contains(titulo);
    return IconButton(
      tooltip: solo ? 'Ver todos' : que,
      isSelected: solo,
      icon: const Icon(Icons.star_border, size: 24),
      selectedIcon: const Dibujo('star', tamano: 22),
      onPressed: () => setState(() => solo ? _soloFavoritos.remove(titulo) : _soloFavoritos.add(titulo)),
    );
  }

  /// Con el botón de la estrella, que cambia la lista por sus favoritos. Salen aunque ya no estén entre los recientes.
  _Lista _conFavoritos(_Lista l, {bool audio = false}) {
    final solo = _soloFavoritos.contains(l.titulo);
    final boton = _botonEstrella(l.titulo, 'Ver solo los favoritos');
    if (!solo) return _Lista(l.dibujo, l.corto, l.titulo, l.filas, vacio: l.vacio, menu: l.menu, mover: l.mover, estrella: boton);
    final suyas = _ajustes.favoritas.where((x) => esAudio(x.nombre) == audio).toList();
    return _Lista(
      l.dibujo,
      l.corto,
      l.titulo,
      vacio: 'Deja pulsada una ${audio ? 'grabación' : 'partitura'} y elige «Poner en favoritos». Llevará una estrella a la derecha.',
      estrella: boton,
      menu: audio ? l.menu : null,
      mover: (de, a) => _ajustes.moverFavorita(_ajustes.favoritas.indexOf(suyas[de]), _ajustes.favoritas.indexOf(suyas[a])),
      [
        for (final x in suyas)
          _fila(
            key: ValueKey(x.ids.first),
            dibujoDe(x.nombre),
            x.nombre,
            [_ajustes.ficha(x.ids.first)?.resumen() ?? '', lugarDe(x.ids.first)].where((s) => s.isNotEmpty).join(' · '),
            falta: _falta(x),
            estrella: true,
            abrir: () => audio ? _oir(_deFavorito(x)) : _abrirReciente(x),
            quitar: () => _quitarFavorita(x),
            opciones: () => audio ? _deAudio(_deFavorito(x)) : _deReciente(x, favorita: true),
          ),
      ],
    );
  }

  Elemento _deFavorito(Reciente r) => _audios.where((e) => mismoArchivo(e.id, r.ids.first)).firstOrNull ?? Elemento(r.ids.first, r.nombre);

  bool _conEstrella(String id) => _ajustes.ficha(id)?.favorita ?? false;

  void _oir(Elemento e) => unawaited(widget.abridor.audio(Navigator.of(context), vista: VistaAudio.reproductor, oir: e));

  List<(String, String, VoidCallback)> _deAudio(Elemento e) {
    final nav = Navigator.of(context), a = widget.abridor, r = Reciente([e.id], e.nombre), falta = _faltan.contains(e.id), con = _ajustes.partituraDe(e.id);
    return [
      if (!falta) ...[
        ('audio', 'Escuchar', () => _oir(e)),
        if (!_conEstrella(e.id)) ('star', 'Poner en favoritos', () => _ponerFavorita(r, true)),
        if (con != null) ('open_book', 'Abrir su partitura', () => unawaited(a.abrir(nav, Reciente([...con.ids], con.nombre)))),
        if (_archivos.puedeCompartir) ('outbox_tray', 'Compartir…', () => unawaited(a.compartir(nav, [r]))),
      ],
      if (_conEstrella(e.id)) ('star', 'Quitar de favoritos…', () => unawaited(_quitarFavorita(r))),
    ];
  }

  _Lista _notas() => _Lista(
        'notas',
        'Notas',
        'Notas',
        vacio: 'Digitaciones, el orden de un concierto, cuerdas que comprar… Empieza una con el +.',
        menu: BotonMenu<int>(
          tooltip: 'Empezar una nota',
          onSelected: (x) => unawaited(x > 2 ? nuevaConFoto(context, widget.abridor, donde: x == 3 ? DeFoto.camara : DeFoto.galeria) : x == 2 ? nuevaAMano(Navigator.of(context), widget.abridor) : nuevoApunte(Navigator.of(context), widget.abridor, lista: x == 1)),
          itemBuilder: (_) => [
            const PopupMenuItem(value: 0, child: Row(children: [Dibujo('notas'), SizedBox(width: 12), Text('Nota de texto')])),
            const PopupMenuItem(value: 1, child: Row(children: [Dibujo('clipboard'), SizedBox(width: 12), Text('Lista con casillas')])),
            const PopupMenuItem(value: 2, child: Row(children: [Dibujo('pencil'), SizedBox(width: 12), Text('Escrita a mano')])),
            if (widget.abridor.archivos.puedeFoto) const PopupMenuItem(value: 3, child: Row(children: [Dibujo('camera'), SizedBox(width: 12), Text('Con una foto nueva')])),
            const PopupMenuItem(value: 4, child: Row(children: [Dibujo('open_file_folder'), SizedBox(width: 12), Text('Con fotos que ya tengo')])),
          ],
          child: const SizedBox(width: 44, height: 44, child: Center(child: Dibujo('plus', tamano: 20))),
        ),
        [
          for (final a in _ajustes.apuntes.en(SitioNotas.notas).take(40))
            _fila(
              key: ValueKey(a.id),
              a.fijado ? 'round_pushpin' : a.lista == null ? 'notas' : 'clipboard',
              a.nombre,
              resumenDe(a),
              falta: false,
              abrir: () => unawaited(abrirApunte(Navigator.of(context), widget.abridor, a)),
              opciones: () => opcionesDe(context, widget.abridor, a),
            ),
        ],
      );

  _Lista _grabadas() => _Lista(
        'audio',
        'Audio',
        'Audio',
        vacio: _ajustes.grabaciones == null
            ? 'Aquí saldrán tus grabaciones. Toca «Grabar» para hacer la primera.'
            : 'Aún no hay grabaciones en «${_ajustes.grabaciones!.nombre}».',
        menu: IconButton(
            tooltip: 'Grabar',
            icon: const Dibujo('plus', tamano: 20),
            onPressed: () => unawaited(widget.abridor.audio(Navigator.of(context)))),
        [
          for (final e in _audios)
            _fila(
              'audio',
              partir(e.nombre).$1,
              [
                partir(e.nombre).$2.replaceFirst('.', '').toUpperCase(),
                tamanoTexto(e.tamano),
                if (e.fecha case final f?) '${f.day}/${f.month}/${f.year}',
                if (_ajustes.partituraDe(e.id) case final r?) 'con «${nombreObra(r.nombre)}»',
              ].join(' · '),
              falta: false,
              estrella: _conEstrella(e.id),
              abrir: () => _oir(e),
              opciones: () => _deAudio(e),
            ),
        ],
      );

  void _ponerFavorita(Reciente r, bool si) =>
      _ajustes.ponerFicha(r.ids.first, (_ajustes.ficha(r.ids.first) ?? Ficha())..favorita = si, nombre: r.nombre);

  Future<void> _quitarFavorita(Reciente r) async {
    if (!await confirmar(context, '¿Quitar de favoritos?', '«${r.nombre}» dejará de llevar la estrella. El archivo no se borra.', 'Quitar')) return;
    _ponerFavorita(r, false);
    _soltar(r.ids);
  }

  /// Tumbado en el móvil: el nombre y los tres botones, en una fila.
  Widget _todoEnFila() => SizedBox(
        height: 52,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(width: 214, child: _cabecera(true)),
          const SizedBox(width: 8),
          Expanded(child: _tarjetas(true, true)),
        ]),
      );

  /// El de los cuadros: deja ver un poco el fondo.
  Color _papel(double tapa) {
    final c = Theme.of(context).colorScheme;
    return FondoElegido.de(context) == Fondo.ninguno ? c.surfaceContainerLow : c.surface.withValues(alpha: tapa);
  }

  ShapeBorder get _borde => RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      );

  /// Una lista con su título, o varias en pestañas. Llena el hueco que le den y se desplaza por dentro.
  Widget _cuadro(List<_Lista> listas) {
    final cuadro = '${listas.length} ${listas.first.titulo}', k = (_pestanas[cuadro] ?? 0).clamp(0, listas.length - 1), l = listas[k], c = Theme.of(context).colorScheme, t = Theme.of(context).textTheme;
    return _Sombra(Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: _papel(0.8),
      shape: _borde,
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 48,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (listas.length == 1) ...[
              const SizedBox(width: 14),
              Dibujo(l.dibujo),
              const SizedBox(width: 10),
              Expanded(child: Align(alignment: Alignment.centerLeft, child: Text(l.titulo, style: t.titleSmall))),
            ] else
              for (final (i, x) in listas.indexed)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == k,
                    child: Tooltip(
                      message: x.titulo,
                      child: InkWell(
                        onTap: () => setState(() => _pestanas[cuadro] = i),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                              color: i == k ? c.secondaryContainer : null,
                              border: Border(bottom: BorderSide(width: 3, color: i == k ? c.primary : Colors.transparent))),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(4, 4, 4, 1),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Column(children: [Dibujo(x.dibujo, tamano: 20), Text(x.corto, style: t.labelMedium)]),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            // Mide lo mismo en todas las pestañas: no se mueven al cambiar de una a otra.
            if (listas.any((x) => x.estrella != null)) SizedBox(
                  width: 42,
                  // Siempre a la vista, aunque en esta pestaña no haya nada que marcar.
                  child: l.estrella ?? const IconButton(tooltip: 'Aquí no hay favoritos', onPressed: null, icon: Icon(Icons.star_border, size: 24))),
            SizedBox(width: listas.length > 1 || l.menu != null ? 46 : 0, child: l.menu),
          ]),
        ),
        const Divider(height: 1),
        Expanded(
          child: l.apartados != null
              ? _ConBarra(key: ValueKey(l.titulo), (c) => CustomScrollView(key: PageStorageKey(l.titulo), controller: c, slivers: l.apartados!))
              : l.filas.isEmpty
              ? SingleChildScrollView(padding: const EdgeInsets.all(16), child: Text(l.vacio))
              : l.mover == null || l.filas.length < 2
                  ? _ConBarra(key: ValueKey(l.titulo), (c) => ListView(key: PageStorageKey(l.titulo), controller: c, padding: EdgeInsets.zero, children: l.filas))
                  : _ConBarra(key: ValueKey(l.titulo), (c) => ReorderableListView(
                      scrollController: c,
                      key: PageStorageKey(l.titulo),
                      padding: EdgeInsets.zero,
                      buildDefaultDragHandles: false,
                      // ignore: deprecated_member_use
                      onReorder: (de, a) => l.mover!(de, a > de ? a - 1 : a),
                      children: [
                        // Solo con el asa: al dejar pulsada la fila salen sus opciones.
                        for (final (i, f) in l.filas.indexed)
                          _conAsa(i, f),
                      ],
                    )),
        ),
      ]),
    ));
  }

  Widget _conAsa(int i, Widget f) => Row(key: f.key ?? ValueKey(i), children: [
        Expanded(child: f),
        ReorderableDragStartListener(
          index: i,
          child: const Tooltip(
            message: 'Arrastra para cambiar el orden',
            child: Padding(padding: EdgeInsets.fromLTRB(2, 12, 12, 12), child: Icon(Icons.drag_handle)),
          ),
        ),
      ]);

  Widget _fila(String dibujo, String titulo, String texto,
      {Key? key, required bool falta, required VoidCallback abrir, VoidCallback? quitar, required _Opciones opciones, Widget? antes, bool estrella = false}) {
    final rojo = Theme.of(context).colorScheme.error;
    return _conMenu(key, opciones, ListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      minVerticalPadding: 2,
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      leading: Dibujo(dibujo),
      title: Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: falta ? rojo : null)),
      subtitle: Text([if (falta) 'No se encuentra', if (texto.isNotEmpty) texto].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis,
          style: falta ? TextStyle(color: rojo) : null),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        // El dibujo de la izquierda sigue diciendo qué tipo de archivo es.
        if (estrella) const Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: Tooltip(message: 'Favorito', child: Dibujo('star', tamano: 20))),
        ?antes,
        if (quitar != null)
          IconButton(tooltip: 'Quitar de la lista', icon: const Icon(Icons.close, size: 20), onPressed: quitar)
        else
          BotonMenu<VoidCallback>(tooltip: 'Opciones de $titulo', onSelected: (f) => f(), itemBuilder: (_) => _entradas(opciones())),
      ]),
      onTap: abrir,
      onLongPress: () => _desplegar(opciones()),
    ));
  }

  /// Con el botón derecho, donde está el ratón. Con el dedo, dejándolo pulsado.
  Widget _conMenu(Key? key, _Opciones opciones, Widget fila) =>
      GestureDetector(key: key, onSecondaryTapUp: (_) => _desplegar(opciones()), child: fila);

  Future<void> _desplegar(List<(String, String, VoidCallback)> l) async {
    final f = await desplegar<VoidCallback>(context, _dedo & Size.zero, _entradas(l));
    f?.call();
  }

  List<PopupMenuEntry<VoidCallback>> _entradas(List<(String, String, VoidCallback)> l) => [
        for (final (d, x, f) in l)
          PopupMenuItem(value: f, child: Row(children: [Dibujo(d), const SizedBox(width: 12), Flexible(child: Text(x))])),
      ];

  Future<void> _aColeccion(Reciente r) async {
    final c = await elegirColeccion(context, _ajustes);
    if (c == null || !mounted) return;
    c.piezas.add(Pieza(Reciente(r.ids, r.nombre, sub: r.sub)));
    _ajustes.coleccionesCambiadas();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Añadida a «${c.nombre}».')));
  }

  Future<void> _compartirColeccion(Coleccion c) => widget.abridor.compartir(Navigator.of(context), [for (final p in c.piezas) p.partitura]);

  void _abrirReciente(Reciente r) => unawaited(widget.abridor.abrir(Navigator.of(context), Reciente(r.ids, r.nombre, sub: r.sub)));

  List<(String, String, VoidCallback)> _deReciente(Reciente r, {bool favorita = false}) {
    final nav = Navigator.of(context), a = widget.abridor, estrella = _ajustes.ficha(r.ids.first)?.favorita ?? false;
    return [
      if (!_falta(r)) ...[
        ('open_book', 'Abrir', () => _abrirReciente(r)),
        if (r.ids.length == 1) ('clipboard', 'Ficha…', () => unawaited(pedirFicha(context, _ajustes, [(r.ids.first, r.nombre)]))),
        if (!estrella && r.ids.length == 1) ('star', 'Poner en favoritos', () => _ponerFavorita(r, true)),
        ('books', 'Añadir a una colección…', () => unawaited(_aColeccion(r))),
        if (a.archivos.puedeCompartir) ('outbox_tray', 'Compartir…', () => unawaited(a.compartir(nav, [r]))),
        ('printer', 'Imprimir o guardar en PDF…', () => unawaited(a.imprimir(nav, r))),
        if (r.ids.length == 1) ('pencil', 'Cambiar el nombre…', () => unawaited(renombrarArchivo(nav, a, r.ids.first, r.nombre))),
        ('round_pushpin', 'Mostrar ubicación', () => unawaited(a.mostrarUbicacion(nav, r))),
      ],
      if (estrella) ('star', 'Quitar de favoritos…', () => unawaited(_quitarFavorita(r))),
      if (!favorita) ('wastebasket', 'Quitar de la lista…', () => unawaited(_quitar(r))),
    ];
  }

  List<(String, String, VoidCallback)> _deUbicacion(Ubicacion u) => [
        ('open_file_folder', 'Abrir', () => _irA(u)),
        if (u.carpeta && !_ajustes.esTuya(u)) ('round_pushpin', 'Fijar en tus carpetas', () => _ajustes.fijarUbicacion(u)),
        ('wastebasket', 'Quitar de la lista…', () => unawaited(_quitarUbicacion(u))),
      ];

  List<(String, String, VoidCallback)> _deTuya(Ubicacion u) {
    final i = _ajustes.tuyas.indexOf(u);
    return [
      ('open_file_folder', 'Abrir', () => _irA(u)),
      if (i > 0) ('up_arrow', 'Subir', () => _ajustes.moverTuya(i, i - 1)),
      if (i < _ajustes.tuyas.length - 1) ('down_arrow', 'Bajar', () => _ajustes.moverTuya(i, i + 1)),
      ('wastebasket', 'Quitar de tus carpetas…', () => unawaited(_quitarTuya(u))),
    ];
  }

  List<(String, String, VoidCallback)> _deUnidad(Unidad u) => [
        ('open_file_folder', 'Abrir', () => unawaited(_elegirCarpeta(unidad: u))),
        ('counterclockwise_arrows_button', 'Actualizar la lista', () => unawaited(_mirar(todo: true))),
        if (!u.principal) ('eject_button', 'Quitar con seguridad…', () => unawaited(_archivos.expulsar())),
      ];

  bool _falta(Reciente r) => r.ids.any(_faltan.contains);

  _Lista _recientes() {
    final l = _ajustes.recientes;
    final faltan = l.where(_falta).toList();
    return _Lista(
      'mantelpiece_clock',
      'Archivos recientes',
      'Archivos recientes',
      vacio: 'Aquí saldrán las últimas partituras que abras, por la página en la que las dejaste.',
      menu: l.isEmpty
          ? null
          : BotonMenu<VoidCallback>(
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
        for (final r in l)
          _fila(
            dibujoDe(r.nombre),
            r.nombre,
            [
              if (_ajustes.ficha(r.ids.first)?.resumen() case final s? when s.isNotEmpty) s,
              if (lugarDe(r.ids.first) case final s when s.isNotEmpty) s,
              if (r.paginas > 0) 'página ${r.pagina + 1} de ${r.paginas}',
            ].join(' · '),
            falta: _falta(r),
            estrella: r.ids.length == 1 && _conEstrella(r.ids.first),
            abrir: () => _abrirReciente(r),
            quitar: () => _quitar(r),
            opciones: () => _deReciente(r),
          ),
      ],
    );
  }

  void _verColeccion(Coleccion c) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => PantallaColeccion(abridor: widget.abridor, coleccion: c)));

  List<(String, String, VoidCallback)> _deColeccion(Coleccion c) => [
        ('books', 'Abrir', () => _verColeccion(c)),
        if (c.piezas.isNotEmpty) ...[
          ('open_book', 'Tocar desde el principio', () => unawaited(widget.abridor.abrirColeccion(Navigator.of(context), EnColeccion(c, 0)))),
          if (_archivos.puedeCompartir) ('outbox_tray', 'Compartir…', () => unawaited(_compartirColeccion(c))),
        ],
        ('pencil', 'Cambiar el nombre…', () => unawaited(renombrarColeccion(context, _ajustes, c))),
        ('dos_hojas', 'Duplicar', () => duplicarColeccion(context, _ajustes, c)),
        ('wastebasket', 'Eliminar…', () => unawaited(eliminarColeccion(context, widget.abridor, c))),
      ];

  /// Donde se ha tocado: ahí sale el menú.
  Offset _dedo = Offset.zero;

  Future<void> _salir() async {
    final hechas = widget.abridor.sinGuardar;
    if (await confirmar(context, '¿Salir de TotalAtril?',
        hechas == null ? 'No hay cambios sin guardar.' : 'Hay anotaciones sin guardar en «$hechas». Si sales, la próxima vez podrás recuperarlas.', 'Salir')) {
      await _ajustes.guardar();
      await _ajustes.apuntes.guardar();
      await SystemNavigator.pop();
    }
  }

  Future<void> _nuevaColeccion() async {
    final c = await nuevaColeccion(context, _ajustes);
    if (c != null && mounted) _verColeccion(c);
  }

  _Lista _colecciones() => _Lista(
        'books',
        'Colecciones',
        'Colecciones',
        vacio: 'Agrupa partituras en orden para un concierto, un ensayo o una clase.',
        menu: IconButton(tooltip: 'Nueva colección', icon: const Dibujo('plus', tamano: 20), onPressed: _nuevaColeccion),
        mover: _ajustes.moverColeccion,
        [
          for (final c in _ajustes.colecciones)
            _conMenu(ObjectKey(c), () => _deColeccion(c), ListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              minVerticalPadding: 2,
              leading: const Dibujo('books'),
              title: Text(c.nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyLarge),
              subtitle: Text(cuantasYDuran(c, _ajustes)),
              contentPadding: const EdgeInsets.only(left: 16, right: 4),
              trailing: BotonMenu<VoidCallback>(tooltip: 'Opciones de ${c.nombre}', onSelected: (f) => f(), itemBuilder: (_) => _entradas(_deColeccion(c))),
              onTap: () => _verColeccion(c),
              onLongPress: () => _desplegar(_deColeccion(c)),
            )),
        ],
      );

  _Lista _ubicaciones() {
    const titulo = 'Carpetas recientes';
    final solo = _soloFavoritos.contains(titulo);
    final l = solo ? _ajustes.tuyas : _ajustes.ubicaciones, faltan = l.where((u) => u.carpeta && _faltan.contains(u.id)).toList();
    return _Lista(
      'open_file_folder',
      'Carpetas recientes',
      'Carpetas recientes',
      vacio: solo ? 'Toca la chincheta de una carpeta para fijarla y que salga aquí.' : 'Aquí saldrán las últimas carpetas, pendrives y nubes que uses.',
      estrella: _botonEstrella(titulo, 'Ver solo las fijadas'),
      menu: l.isEmpty || solo
          ? null
          : BotonMenu<VoidCallback>(
              tooltip: 'Más opciones',
              onSelected: (f) => f(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  enabled: faltan.isNotEmpty,
                  value: () => _quitarUbicaciones(faltan, '¿Quitar las que no se encuentran?'),
                  child: const Text('Quitar las que no se encuentran'),
                ),
                PopupMenuItem(value: () => _quitarUbicaciones([...l], '¿Vaciar las recientes?'), child: const Text('Vaciar la lista')),
              ],
            ),
      [
        for (final u in l)
          _fila(
            key: ValueKey(u.id),
            esNube(u.id) ? 'nube' : u.carpeta ? 'file_folder' : 'card_index_dividers',
            u.nombre.split(' › ').last,
            u.carpeta ? u.nombre : 'Elegir otra partitura de aquí',
            falta: _faltan.contains(u.id),
            abrir: () => _irA(u),
            quitar: solo ? null : () => _quitarUbicacion(u),
            opciones: () => solo ? _deTuya(u) : _deUbicacion(u),
            antes: !u.carpeta
                ? null
                : IconButton(
                    tooltip: _ajustes.esTuya(u) ? 'Quitar de tus carpetas' : 'Fijar en tus carpetas',
                    isSelected: _ajustes.esTuya(u),
                    icon: const Icon(Icons.push_pin_outlined, size: 20),
                    selectedIcon: const Icon(Icons.push_pin, size: 20),
                    onPressed: () => _ajustes.esTuya(u) ? unawaited(_quitarTuya(u)) : _ajustes.fijarUbicacion(u)),
          ),
      ],
    );
  }

  /// Las carpetas fijadas, las unidades y las nubes, cada cosa con su título, que se puede plegar.
  _Lista _sitios() {
    final c = Theme.of(context).colorScheme, t = Theme.of(context).textTheme;
    final nubes = _ajustes.ubicaciones.where((u) => esNube(u.id)).toList(), tuyas = [
      for (final u in _ajustes.tuyas)
        _fila(
          key: ValueKey(u.id),
          esNube(u.id) ? 'nube' : 'file_folder',
          u.nombre.split(' › ').last,
          u.nombre,
          falta: _faltan.contains(u.id),
          abrir: () => _irA(u),
          quitar: () => _quitarTuya(u),
          opciones: () => _deTuya(u),
        ),
    ];
    List<Widget> apartado(String clave, String titulo, int cuantas, String vacio, Widget Function() lista, {Widget? fija}) {
      final plegado = _ajustes.plegados.contains(clave);
      return [
        SliverToBoxAdapter(
          child: Semantics(
            button: true,
            expanded: !plegado,
            child: InkWell(
              onTap: () => _ajustes.plegar(clave),
              child: Container(
                color: c.surfaceContainerHighest.withValues(alpha: 0.75),
                padding: const EdgeInsets.fromLTRB(16, 5, 12, 5),
                child: Row(children: [
                  Expanded(
                      child: Text(cuantas == 0 ? titulo : '$titulo ($cuantas)',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelLarge?.copyWith(fontWeight: FontWeight.w700, color: c.primary))),
                  Icon(plegado ? Icons.expand_more : Icons.expand_less, size: 22, color: c.primary),
                ]),
              ),
            ),
          ),
        ),
        if (!plegado && fija != null) SliverToBoxAdapter(child: fija),
        if (!plegado)
          cuantas == 0 ? SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 8), child: Text(vacio, style: t.bodySmall))) : lista(),
      ];
    }

    return _Lista(
      'round_pushpin',
      'Tus sitios',
      'Tus sitios',
      const [],
      vacio: '',
      menu: IconButton(tooltip: 'Añadir una carpeta', icon: const Dibujo('plus', tamano: 20), onPressed: _anadirTuya),
      apartados: [
        ...apartado(
          'carpetas',
          'Tus carpetas',
          tuyas.length,
          'Añádelas con el + o con la chincheta de las carpetas recientes.',
          () => tuyas.length < 2
              ? SliverList.list(children: tuyas)
              : SliverReorderableList(
                  itemCount: tuyas.length,
                  itemBuilder: (_, i) => _conAsa(i, tuyas[i]),
                  proxyDecorator: (w, _, _) => Material(elevation: 4, child: w),
                  // ignore: deprecated_member_use
                  onReorder: (de, a) => _ajustes.moverTuya(de, a > de ? a - 1 : a),
                ),
        ),
        if (_archivos.tieneUnidades)
          ...apartado('unidades', 'Unidades conectadas', _unidades.length, 'No se ha encontrado ninguna.', () => SliverList.list(children: _conectadas())),
        ...apartado(
          'nube',
          'En la nube',
          nubes.length,
          'Al abrir una partitura de Drive, Dropbox u otra nube, quedará aquí para volver.',
          fija: _drive
              ? ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  minVerticalPadding: 2,
                  contentPadding: const EdgeInsets.only(left: 16, right: 12),
                  leading: const Dibujo('nube'),
                  title: Text('Abrir de Google Drive…', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyLarge),
                  subtitle: const Text('También Ordenadores y Compartido', maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () => unawaited(_deDrive()),
                )
              : null,
          () => SliverList.list(children: [
            for (final u in nubes)
              _fila(
                key: ValueKey(u.id),
                'nube',
                u.nombre.split(' › ').last,
                u.carpeta ? u.nombre : 'Elegir otra partitura de aquí',
                falta: _faltan.contains(u.id),
                abrir: () => _irA(u),
                quitar: () => _quitarUbicacion(u),
                opciones: () => _deUbicacion(u),
              ),
          ]),
        ),
      ],
    );
  }

  /// Google solo enseña «Mi unidad» en el selector de Android. Lo demás, desde su aplicación.
  Future<void> _deDrive() async {
    final r = await dialogo<bool>(
      context: context,
      builder: (d) {
        final t = Theme.of(d).textTheme, baja = MediaQuery.sizeOf(d).height < 480;
        Widget parte(String titulo, String texto, String boton, IconData i, bool v) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(titulo, style: t.titleSmall),
              const SizedBox(height: 2),
              Text(texto, style: t.bodyMedium),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(onPressed: () => Navigator.pop(d, v), icon: Icon(i, size: 20), label: Text(boton)),
            ]);
        return AlertDialog(
          title: const Text('Abrir de Google Drive'),
          content: SizedBox(
            width: baja ? 640 : 440,
            child: Flex(direction: baja ? Axis.horizontal : Axis.vertical, mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final w in [parte('Ordenadores y Compartido', 'Google solo los enseña en su aplicación. Busca allí la partitura, toca sus tres puntos, «Abrir con» y TotalAtril.', 'Ir a Drive',
                  Icons.open_in_new, true),
              const SizedBox(width: 20, height: 16),
              parte('Mi unidad', 'Está en el selector de Android, en su menú de la izquierda.', 'Elegir archivo', Icons.folder_open, false)]) if (baja && w is! SizedBox) Expanded(child: w) else w,
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar'))],
        );
      },
    );
    if (r == null || !mounted) return;
    if (!r) return widget.abridor.elegir(Navigator.of(context));
    if (!await _archivos.abrirDrive() && mounted) avisar(Navigator.of(context), 'No se puede abrir Drive', 'Ábrelo desde la pantalla de tu aparato.');
  }

  List<Widget> _conectadas() => [
          for (final u in _unidades)
            _conMenu(null, () => _deUnidad(u), ListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              minVerticalPadding: 2,
              onLongPress: () => _desplegar(_deUnidad(u)),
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
            )),
      ];
}

/// Dibujo, texto y qué hace.
typedef _Opciones = List<(String, String, VoidCallback)> Function();

/// Con la barra a la vista en cuanto hay más de lo que cabe.
class _ConBarra extends StatefulWidget {
  const _ConBarra(this.lista, {super.key});
  final Widget Function(ScrollController) lista;

  @override
  State<_ConBarra> createState() => _ConBarraState();
}

class _ConBarraState extends State<_ConBarra> {
  final _c = ScrollController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scrollbar(controller: _c, thumbVisibility: true, child: widget.lista(_c));
}

/// Lo que hay en cada cuadro de Inicio.
class _Lista {
  const _Lista(this.dibujo, this.corto, this.titulo, this.filas, {required this.vacio, this.menu, this.mover, this.apartados, this.estrella});
  final String dibujo;

  /// El de la pestaña y el del cuadro.
  final String corto, titulo;
  final List<Widget> filas;
  final String vacio;
  final Widget? menu;

  /// Si se pueden ordenar arrastrando: de dónde y a dónde.
  final void Function(int, int)? mover;

  /// El botón de ver solo los favoritos.
  final Widget? estrella;

  /// En vez de [filas], partes con su título.
  final List<Widget>? apartados;
}

/// Todos los fondos a la vez, en pequeño. Al tocar uno se pone enseguida, y se ve detrás.
Future<void> elegirFondo(BuildContext context, Ajustes ajustes) => dialogo<void>(
      context: context,
      builder: (context) => ListenableBuilder(
        listenable: ajustes,
        builder: (context, _) {
          final z = MediaQuery.sizeOf(context), tumbado = z.width > z.height, c = Theme.of(context).colorScheme;
          final n = tumbado ? 5 : 3, filas = (Fondo.values.length / n).ceil();
          final libre = z.height - 170, w = math.min((math.min(z.width, tumbado ? 720.0 : 520.0) - 60 - (n - 1) * 8) / n, 150.0);
          final alto = math.min(w * (tumbado ? 0.66 : 1.05), (libre - filas * 26) / filas);
          return Dialog(
            insetPadding: const EdgeInsets.all(12),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('Fondo', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: w * n + (n - 1) * 8,
                      child: Wrap(spacing: 8, runSpacing: 6, children: [
                        for (final f in Fondo.values)
                          Semantics(
                            button: true,
                            selected: ajustes.fondo == f,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => ajustes.fondo = f,
                              child: SizedBox(
                                width: w,
                                child: Column(children: [
                                  Container(
                                    width: w,
                                    height: alto,
                                    clipBehavior: Clip.antiAlias,
                                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(10)),
                                    foregroundDecoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                            width: ajustes.fondo == f ? 4 : 1, color: ajustes.fondo == f ? c.primary : c.outlineVariant)),
                                    child: VistaFondo(f, miniatura: true),
                                  ),
                                  SizedBox(
                                      height: 19,
                                      child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(f.nombre,
                                              style: TextStyle(fontSize: 13, fontWeight: ajustes.fondo == f ? FontWeight.bold : null)))),
                                ]),
                              ),
                            ),
                          ),
                      ]),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Hecho')),
              ]),
            ),
          );
        },
      ),
    );

/// Tema claro, oscuro o del sistema, color principal y carpeta de las anotadas.
class DialogoAjustes extends StatelessWidget {
  const DialogoAjustes({super.key, required this.archivos, required this.ajustes, this.abridor});

  /// Para las copias de seguridad.
  final Abridor? abridor;
  final Archivos archivos;
  final Ajustes ajustes;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: ajustes,
        builder: (context, _) {
          final z = MediaQuery.sizeOf(context), dos = z.width >= 700 && z.height < 700;
          final t = Theme.of(context).textTheme, c = Theme.of(context).colorScheme;
          Widget titulo(String x) => Padding(padding: const EdgeInsets.only(top: 10, bottom: 4), child: Text(x, style: t.labelLarge));
          // Una sola fila por ajuste, con todas las opciones a la vista.
          Widget tira<T>(T valor, List<(T, String)> l, void Function(T) f) => SegmentedButton<T>(
                segments: [
                  for (final (v, x) in l)
                    ButtonSegment(value: v, label: FittedBox(fit: BoxFit.scaleDown, child: Text(x, maxLines: 1))),
                ],
                selected: {valor},
                showSelectedIcon: false,
                expandedInsets: EdgeInsets.zero,
                style: const ButtonStyle(
                    visualDensity: VisualDensity.compact, padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 6))),
                onSelectionChanged: (x) => f(x.first),
              );
          final carpeta = [
            titulo('Carpeta de las partituras anotadas'),
            Row(children: [
              const Dibujo('file_folder', tamano: 26),
              const SizedBox(width: 10),
              Expanded(child: Text(ajustes.anotadas?.nombre ?? 'Sin carpeta todavía', style: t.bodySmall, maxLines: 3, overflow: TextOverflow.ellipsis)),
              TextButton(
                onPressed: () async {
                  final nav = Navigator.of(context);
                  try {
                    await elegirCarpetaAnotadas(archivos, ajustes, (n) => preguntarDentro(nav, n));
                  } catch (e) {
                    avisar(nav, 'No se ha podido elegir la carpeta', e);
                  }
                },
                child: Text(ajustes.anotadas == null ? 'Elegir' : 'Cambiar'),
              ),
            ]),
          ];
          // En una sola fila, para que todo siga a la vista.
          final respaldo = [
            if (abridor case final ab?)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('Copia de seguridad', style: t.labelLarge))),
                  for (final (x, f) in [('Guardar', guardarRespaldo), ('Recuperar', recuperarDeRespaldo)])
                    TextButton(
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 10)),
                      onPressed: ab.datos == null
                          ? null
                          : () {
                              final nav = Navigator.of(context)..pop();
                              unawaited(f(nav, ab));
                            },
                      child: Text(x),
                    ),
                ]),
              ),
          ];
          final aspecto = [
            titulo('Tema'),
            tira(ajustes.tema, const [(ThemeMode.system, 'Del sistema'), (ThemeMode.light, 'Claro'), (ThemeMode.dark, 'Oscuro')],
                (v) => ajustes.tema = v),
            titulo('Color: ${coloresTema.firstWhere((x) => x.$1 == ajustes.color).$2}'),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              for (final (id, nombre, color) in coloresTema)
                Tooltip(
                  message: nombre,
                  child: InkResponse(
                    onTap: () => ajustes.color = id,
                    radius: 28,
                    child: Container(
                      width: 44,
                      height: 44,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                          shape: BoxShape.circle, border: Border.all(width: 3, color: ajustes.color == id ? c.primary : Colors.transparent)),
                      child: CircleAvatar(
                          backgroundColor: color,
                          child: ajustes.color == id ? const Icon(Icons.check, color: Colors.white, size: 20) : null),
                    ),
                  ),
                ),
            ]),
            // El fondo y los iconos, en la misma fila.
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  titulo('Fondo'),
                  Tooltip(
                    message: 'Elegir el fondo',
                    child: Material(
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: c.outline)),
                      child: InkWell(
                        onTap: () => unawaited(elegirFondo(context, ajustes)),
                        child: SizedBox(
                          height: 40,
                          child: Row(children: [
                            SizedBox(width: 56, height: 40, child: VistaFondo(ajustes.fondo, miniatura: true)),
                            const SizedBox(width: 8),
                            Expanded(
                                child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(ajustes.fondo.nombre))),
                            const Icon(Icons.arrow_drop_down),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
              const SizedBox(width: 12),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                titulo('Iconos'),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final (v, x) in const [(true, 'Iconos de colores'), (false, 'Iconos clásicos')]) ...[
                    if (!v) const SizedBox(width: 6),
                    Semantics(
                      selected: ajustes.iconosColores == v,
                      child: Tooltip(
                        message: x,
                        child: Material(
                          color: ajustes.iconosColores == v ? c.secondaryContainer : Colors.transparent,
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                              side: BorderSide(width: 2, color: ajustes.iconosColores == v ? c.primary : c.outlineVariant)),
                          child: InkWell(
                            onTap: () => ajustes.iconosColores = v,
                            child: SizedBox(
                              width: 62,
                              height: 40,
                              child: EstiloIconos(
                                colores: v,
                                child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                  Dibujo('house', tamano: 22), SizedBox(width: 4), Dibujo('books', tamano: 22), //
                                ]),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ]),
              ]),
            ]),
            if (defaultTargetPlatform == TargetPlatform.android) ...[
              titulo('Barras de Android (hora, wifi, botones)'),
              tira(ajustes.barras, [for (final b in BarrasSistema.values) (b, b.nombre)], (v) => ajustes.barras = v),
            ],
            if (!dos) ...carpeta,
            ...respaldo,
          ];
          final leer = [
            titulo('Al abrir una partitura, empezar'),
            tira(ajustes.seguir, const [(false, 'Primera página'), (true, 'Donde la dejé')], (v) => ajustes.seguir = v),
            titulo('Si tiene copia anotada, abrir'),
            tira<bool?>(ajustes.abrirAnotada, const [(null, 'Preguntar'), (true, 'La anotada'), (false, 'El original')],
                (v) => ajustes.abrirAnotada = v),
            titulo('Para pasar página sin manos o en concierto'),
            // Los dos a la vez, para que la letra les quede igual.
            SizedBox(
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.fitWidth,
                child: Row(children: [
                  for (final (x, icono, f) in [
                    ('Pedal Bluetooth', Icons.bluetooth, () => configurarPedal(context, ajustes, archivos)),
                    ('Toques en concierto', Icons.touch_app, () => configurarZonas(context, ajustes)),
                  ]) ...[
                    if (icono == Icons.touch_app) const SizedBox(width: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 10)),
                      onPressed: () => unawaited(f()),
                      icon: Icon(icono, size: 18),
                      label: Text(x),
                    ),
                  ],
                ]),
              ),
            ),
            const SizedBox(height: 4),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text('Recordar cómo ajusto cada partitura', softWrap: false)),
              value: ajustes.recordarVista,
              onChanged: (v) => ajustes.recordarVista = v,
            ),
            if (dos) ...carpeta,
          ];
          Widget columna(List<Widget> l) => SizedBox(
              width: 340, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: l));
          // Todo a la vista: en dos columnas con el móvil tumbado y, si aún falta sitio, más pequeño.
          return Dialog(
            insetPadding: const EdgeInsets.all(12),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                // Tumbado, el botón va al lado del título: abajo quitaría letra a todo lo demás.
                if (dos)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('Ajustes', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(width: 40),
                    FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Listo')),
                  ])
                else
                  Text('Ajustes', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: dos
                        ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [columna(aspecto), const SizedBox(width: 24), columna(leer)])
                        : columna([...aspecto, const SizedBox(height: 4), ...leer]),
                  ),
                ),
                if (!dos) ...[
                  const SizedBox(height: 6),
                  FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Listo')),
                ],
              ]),
            ),
          );
        },
      );
}

/// Un botón grande de Inicio: con su explicación o, si no hay sitio, el dibujo encima del nombre.
class _Tarjeta extends StatelessWidget {
  const _Tarjeta(this.dibujo, this.titulo, this.texto, this.borde, this.color, this.f, {required this.bajo, required this.pila});
  final String dibujo, titulo, texto;
  final ShapeBorder borde;
  final Color color;
  /// null: no hay nada que hacer todavía, y sale apagado.
  final VoidCallback? f;
  final bool bajo, pila;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    // Encoge antes que partir una palabra.
    Widget nombre(TextStyle? e) => FittedBox(fit: BoxFit.scaleDown, child: Text(titulo, softWrap: false, style: e));
    return _Sombra(Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: color,
      shape: borde,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: f,
        child: Tooltip(
          message: texto,
          child: Opacity(opacity: f == null ? 0.45 : 1, child: Padding(
            padding: EdgeInsets.symmetric(horizontal: bajo || pila ? 4 : 10, vertical: bajo ? 4 : 10),
            child: pila || bajo
                ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Dibujo(dibujo, tamano: bajo ? 22 : 28),
                    SizedBox(height: bajo ? 1 : 4),
                    nombre(t.titleSmall),
                  ])
                : Row(children: [
                    Dibujo(dibujo, tamano: 28),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        nombre(t.titleMedium),
                        Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
                      ]),
                    ),
                  ]),
          )),
        ),
      ),
    ));
  }
}

/// Sombra solo por fuera: el papel deja ver el fondo y, por debajo, la sombra lo ensuciaría.
class _Sombra extends StatelessWidget {
  const _Sombra(this.child);
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: const _PintorSombra(), child: child);
}

class _PintorSombra extends CustomPainter {
  const _PintorSombra();

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12));
    canvas
      ..save()
      ..clipPath(Path()
        ..fillType = PathFillType.evenOdd
        ..addRect((Offset.zero & size).inflate(12))
        ..addRRect(r))
      ..drawRRect(
          r.shift(const Offset(0, 1.5)),
          Paint()
            ..color = const Color(0x66000000)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3))
      ..restore();
  }

  @override
  bool shouldRepaint(_PintorSombra old) => false;
}
