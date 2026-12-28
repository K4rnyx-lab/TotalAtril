import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'analisis.dart';
import 'documento.dart';
import 'dibujo.dart';
import 'guardar.dart';
import 'pintores.dart';
import 'sesion.dart';
import 'trazos.dart';
import 'vista.dart';

enum Herramienta { lapiz, marcador, goma }

/// Quién escribe: automático (el dedo escribe hasta que se detecta un lápiz de verdad), siempre o nunca.
enum Dedo { automatico, escribe, mueve }

class Visor extends StatefulWidget {
  const Visor({super.key, required this.inicial, this.sesion, this.pagina = 0, this.alCambiarPagina, this.abrirOtra});

  /// Documento ya abierto. El visor lo cierra al salir.
  final Documento inicial;

  /// Para guardar las anotaciones. Sin ella (el ejemplo) no se guardan.
  final Sesion? sesion;

  /// Página por la que se abre.
  final int pagina;

  /// Para que Inicio recuerde por dónde se dejó.
  final void Function(int pagina, int paginas)? alCambiarPagina;

  /// Elegir otra partitura sin volver a Inicio (cambia este visor por otro).
  final Future<void> Function()? abrirOtra;

  @override
  State<Visor> createState() => VisorState();
}

/// Un dedo o lápiz apoyado.
class _Contacto {
  _Contacto(this.inicio, this.tipo, this.cuando) : pos = inicio;
  final Offset inicio;
  final PointerDeviceKind tipo;
  final Duration cuando;
  Offset pos;
}

class VisorState extends State<Visor> {
  final lienzo = Lienzo();
  final _foco = FocusNode();
  final _capa = ValueNotifier(0); // trazos terminados
  final _vivo = ValueNotifier(0); // trazo que se está haciendo
  final _panel = ValueNotifier(0); // panel del lápiz

  Documento? _doc;
  Anotaciones anotaciones = Anotaciones();
  int pagina = 0;
  int mitad = 0; // 0 entera, 1 arriba, 2 abajo
  (int, int) _mostrada = (-1, 0); // la que está ya en pantalla
  Analisis _analisis = Analisis.entera;

  ModoVista modo = ModoVista.automatico;
  bool recortar = true;
  double llenar = 0;
  bool anotar = false;
  bool _barra = true;
  bool _verPanel = false;
  bool _verVista = false;
  Dedo dedo = Dedo.automatico;
  bool hayLapiz = false;

  Herramienta herramienta = Herramienta.lapiz;
  Color _color = const Color(0xffd32f2f);
  static const _colores = [Color(0xffd32f2f), Color(0xff1565c0), Color(0xff000000)];
  double _grosor = 1.6;

  Size _pantalla = Size.zero;
  double _dpr = 1;
  int _turno = 0;
  Timer? _reposo;

  // Páginas ya dibujadas: la que se ve y sus vecinas.
  final Map<String, Future<ui.Image>> _cache = {};

  // Gestos
  final Map<int, _Contacto> _contactos = {};
  Trazo? trazoVivo;
  int? _punteroVivo;
  final List<Trazo> _borrados = [];
  bool _borrando = false;
  bool _huboVarios = false;
  Duration _ultimoLapiz = Duration.zero;
  Timer? _toque;
  Offset? _toquePrevio;

  // Datos del panel
  PointerEvent? _ultimo;
  double _presMin = 1, _presMax = 0;
  bool _flota = false;
  final Set<int> _botones = {};
  int _eventos = 0, _porSegundo = 0;
  final _reloj = Stopwatch()..start();
  int _msHoja = 0;
  double _msPeor = 0;

  Documento? get documento => _doc;
  bool get enMitades => mitad != 0;

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_tiempos);
    _poner(widget.inicial, widget.pagina);
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_tiempos);
    _reposo?.cancel();
    _toque?.cancel();
    _vaciarCache();
    lienzo.quitarDetalle();
    lienzo.dispose();
    widget.sesion == null ? _doc?.cerrar() : widget.sesion!.cerrar();
    _foco.dispose();
    super.dispose();
  }

  void _tiempos(List<ui.FrameTiming> l) {
    for (final t in l) {
      _msPeor = math.max(_msPeor * 0.97, t.totalSpan.inMicroseconds / 1000);
    }
  }

  // ---- Abrir ----------------------------------------------------------------

  Future<void> _abrir() async {
    final otra = widget.abrirOtra;
    if (otra != null && await _puedeSalir('Abrir otra')) await otra();
  }

  Future<bool> _puedeSalir(String si) async {
    if (!anotaciones.sinGuardar) return true;
    if (widget.sesion case final s?) {
      final puede = await preguntarAlSalir(context, s);
      // Se queda aquí si se cancela el abrir otra: lo descartado ya no se ofrece recuperar, pero sigue a la vista.
      if (mounted) setState(() {});
      return puede;
    }
    return _confirmar('¿Salir del ejemplo?', 'Lo que anotas en el ejemplo no se guarda.', si);
  }

  Future<void> _guardar({bool como = false}) async {
    final s = widget.sesion;
    if (s == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('El ejemplo no se guarda.')));
      return;
    }
    if (_punteroVivo != null || !como && !anotaciones.sinGuardar) return;
    await guardar(context, s, como: como);
    if (mounted) setState(() {});
  }

  Future<void> _alternarAnotar() async {
    final s = widget.sesion;
    if (!anotar && s != null && s.necesitaCarpeta && !s.ajustes.carpetaOfrecida) {
      await proponerCarpeta(context, s);
      if (!mounted) return;
    }
    setState(() => anotar = !anotar);
  }

  Future<void> _salir() async {
    if (await _puedeSalir('Salir') && mounted) Navigator.of(context).pop();
  }

  void _poner(Documento d, int primera) {
    _vaciarCache();
    lienzo
      ..imagen = null
      ..encaje = null
      ..quitarDetalle();
    setState(() {
      _doc = d;
      anotaciones = widget.sesion?.anotaciones ?? Anotaciones();
      pagina = primera.clamp(0, math.max(0, d.paginas - 1));
      mitad = _quiereMitades ? 1 : 0;
      _msPeor = 0;
      _mostrada = (-1, 0);
    });
    _colocar(ajustar: true);
  }

  void _error(String que, Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$que: $e')));
  }

  Future<bool> _confirmar(String titulo, String texto, String si) => confirmar(context, titulo, texto, si);

  // ---- Vista ----------------------------------------------------------------

  bool get _quiereMitades => switch (modo) {
        ModoVista.automatico => _pantalla.width > _pantalla.height,
        ModoVista.hojaEntera => false,
        ModoVista.mediaHoja => true,
      };

  void _medidas(Size s, double dpr) {
    if (s == _pantalla && dpr == _dpr) return;
    // Si solo cambia el alto es que ha salido u ocultado una barra: el zoom se queda como estaba.
    final girada = s.width != _pantalla.width;
    _pantalla = s;
    _dpr = dpr;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _cambiarVista(() {}, ajustar: girada);
    });
  }

  /// Cambia algo de la vista y la vuelve a colocar, sin perder la página.
  void _cambiarVista(VoidCallback f, {bool ajustar = true}) {
    setState(() {
      f();
      if (_quiereMitades) {
        if (mitad == 0) mitad = 1;
      } else {
        mitad = 0;
      }
    });
    _colocar(ajustar: ajustar);
  }

  Future<void> _colocar({bool ajustar = false}) async {
    final doc = _doc;
    if (doc == null || _pantalla.isEmpty) return;
    final turno = ++_turno;
    final reloj = Stopwatch()..start();
    try {
      final a = await doc.analisis(pagina);
      if (!mounted || turno != _turno) return;
      final e = _encaje(doc, pagina, mitad, a);
      final img = await _imagen(doc, pagina, e);
      if (!mounted || turno != _turno) return;
      _analisis = a;
      if (_mostrada.$1 != pagina) widget.alCambiarPagina?.call(pagina, doc.paginas);
      _mostrada = (pagina, mitad);
      lienzo
        ..quitarDetalle()
        ..encaje = e
        ..imagen = img;
      if (ajustar) lienzo.zoom.ajustar();
      lienzo.zoom.limitar(e.destino, _pantalla);
      _msHoja = reloj.elapsedMilliseconds;
      lienzo.avisar();
      _capa.value++;
      _panel.value++;
      _pedirDetalle();
      unawaited(_vecinas(doc, turno));
    } catch (e) {
      if (turno == _turno) _error('No se ha podido mostrar la página ${pagina + 1}', e);
    }
  }

  Encaje _encaje(Documento doc, int p, int m, Analisis a) => encajar(
        pagina: doc.tamano(p),
        analisis: a,
        recortar: recortar,
        mitad: m,
        llenar: llenar,
        pantalla: _pantalla,
      );

  static String _clave(int p, Encaje e) =>
      '$p ${e.origen} ${e.destino.width.toStringAsFixed(1)} ${e.destino.height.toStringAsFixed(1)}';

  Future<ui.Image> _imagen(Documento doc, int p, Encaje e) => _cache[_clave(p, e)] ??= doc.dibujar(
      p, e.origen, math.max(1, (e.destino.width * _dpr).round()), math.max(1, (e.destino.height * _dpr).round()));

  /// Prepara la siguiente y la anterior para que pasen al instante, y suelta las demás.
  Future<void> _vecinas(Documento doc, int turno) async {
    final quedan = {_clave(pagina, lienzo.encaje!)};
    for (final s in [_paso(1), _paso(-1)]) {
      if (s == null) continue;
      final a = await doc.analisis(s.$1);
      if (turno != _turno) return;
      final e = _encaje(doc, s.$1, s.$2, a);
      quedan.add(_clave(s.$1, e));
      try {
        await _imagen(doc, s.$1, e);
      } catch (_) {
        // Ya dará el error al llegar a esa página.
      }
      if (turno != _turno) return;
    }
    for (final k in _cache.keys.toList()) {
      if (!quedan.contains(k)) _soltar(_cache.remove(k)!);
    }
  }

  static void _soltar(Future<ui.Image> f) => unawaited(f.then((i) => i.dispose(), onError: (_) {}));

  void _vaciarCache() {
    _cache.values.forEach(_soltar);
    _cache.clear();
  }

  (int, int)? _paso(int d) {
    var p = pagina, m = mitad;
    if (m == 0) {
      p += d;
    } else if (d > 0) {
      if (m == 1) {
        m = 2;
      } else {
        m = 1;
        p++;
      }
    } else {
      if (m == 2) {
        m = 1;
      } else {
        m = 2;
        p--;
      }
    }
    return p < 0 || p >= (_doc?.paginas ?? 0) ? null : (p, m);
  }

  void pasar(int d) {
    final s = _paso(d);
    if (s == null) return;
    setState(() {
      pagina = s.$1;
      mitad = s.$2;
    });
    _colocar(ajustar: true);
  }

  /// Con zoom, vuelve a dibujar a tamaño real lo que se ve, para que no salga borroso.
  void _pedirDetalle() {
    _reposo?.cancel();
    if (lienzo.zoom.z <= 1.05) return;
    _reposo = Timer(const Duration(milliseconds: 180), () async {
      final doc = _doc, e = lienzo.encaje;
      if (doc == null || e == null || _contactos.isNotEmpty) return;
      final turno = _turno, z = lienzo.zoom.z, d = lienzo.zoom.d;
      final visible = Rect.fromPoints(
              lienzo.zoom.aBase(Offset.zero), lienzo.zoom.aBase(_pantalla.bottomRight(Offset.zero)))
          .intersect(e.destino);
      if (visible.isEmpty) return;
      try {
        final img = await doc.dibujar(pagina, Rect.fromPoints(e.aPagina(visible.topLeft), e.aPagina(visible.bottomRight)),
            math.max(1, (visible.width * z * _dpr).round()), math.max(1, (visible.height * z * _dpr).round()));
        if (!mounted || turno != _turno || lienzo.zoom.z != z || lienzo.zoom.d != d) {
          img.dispose();
          return;
        }
        lienzo
          ..quitarDetalle()
          ..detalle = img
          ..zonaDetalle = visible
          ..avisar();
      } catch (_) {
        // Se queda la imagen normal.
      }
    });
  }

  void _zoom(double factor, Offset foco) {
    final e = lienzo.encaje;
    if (e == null) return;
    lienzo.zoom.ampliar(factor, foco, e.destino, _pantalla);
    lienzo.avisar();
    _pedirDetalle();
  }

  void _mover(Offset d) {
    final e = lienzo.encaje;
    if (e == null) return;
    lienzo.zoom.mover(d, e.destino, _pantalla);
    lienzo.avisar();
    _pedirDetalle();
  }

  void ajustarZoom() {
    lienzo.zoom.ajustar();
    lienzo.quitarDetalle();
    lienzo.avisar();
  }

  void _zoomCentro(double f) => _zoom(f, _pantalla.center(Offset.zero));

  // ---- Lápiz y dedos --------------------------------------------------------

  static bool _esLapiz(PointerDeviceKind k) => k == PointerDeviceKind.stylus || k == PointerDeviceKind.invertedStylus;

  bool get dedoEscribe => switch (dedo) {
        Dedo.escribe => true,
        Dedo.mueve => false,
        Dedo.automatico => !hayLapiz,
      };

  void _anotarDatos(PointerEvent e) {
    if (!_verPanel) return;
    _ultimo = e;
    _eventos++;
    if (_reloj.elapsedMilliseconds >= 1000) {
      _porSegundo = _eventos * 1000 ~/ _reloj.elapsedMilliseconds;
      _eventos = 0;
      _reloj.reset();
    }
    if (e.down) {
      _presMin = math.min(_presMin, e.pressure);
      _presMax = math.max(_presMax, e.pressure);
    }
    // El bit 1 es la punta (o el botón izquierdo).
    for (var b = 2; b <= 16; b *= 2) {
      if (e.buttons & b != 0) _botones.add(b);
    }
    _panel.value++;
  }

  /// Presión de 0 a 1. Los dedos y los ratones no dan: valor fijo.
  static double _presion(PointerEvent e) {
    if (!_esLapiz(e.kind) || e.pressureMax <= e.pressureMin) return 0.5;
    return ((e.pressure - e.pressureMin) / (e.pressureMax - e.pressureMin)).clamp(0.0, 1.0);
  }

  void _baja(PointerDownEvent e) {
    _foco.requestFocus();
    _anotarDatos(e);
    if (_esLapiz(e.kind)) {
      _ultimoLapiz = e.timeStamp;
      if (!hayLapiz) setState(() => hayLapiz = true);
    }
    // Palma: con el lápiz escribiendo (o recién levantado), los dedos no cuentan.
    if (e.kind == PointerDeviceKind.touch && anotar) {
      final vivoLapiz = _punteroVivo != null && _esLapiz(_contactos[_punteroVivo]!.tipo);
      final reciente = _ultimoLapiz > Duration.zero && e.timeStamp - _ultimoLapiz < const Duration(milliseconds: 400);
      if (vivoLapiz || reciente) return;
    }
    if (_contactos.isEmpty) _huboVarios = false;

    // Un lápiz manda sobre los dedos que ya estuvieran apoyados.
    if (anotar && _esLapiz(e.kind)) {
      _cancelarTrazo();
      _contactos.clear();
    }

    final otro = _contactos.isNotEmpty;
    if (otro && _punteroVivo != null) {
      // Segundo dedo escribiendo con el dedo: si acaba de empezar es para ampliar; si no, es la palma.
      final v = _contactos[_punteroVivo]!;
      if (e.timeStamp - v.cuando > const Duration(milliseconds: 220)) return;
      _cancelarTrazo();
    }
    _contactos[e.pointer] = _Contacto(e.localPosition, e.kind, e.timeStamp);
    if (_contactos.length > 1) {
      _huboVarios = true;
      return;
    }
    // Mientras llega la página nueva no se escribe: el trazo caería en la que se ve aún.
    if (!anotar || lienzo.encaje == null || _mostrada != (pagina, mitad)) return;

    final escribe = _esLapiz(e.kind) ||
        (e.kind == PointerDeviceKind.touch && dedoEscribe) ||
        (e.kind == PointerDeviceKind.mouse && e.buttons & kPrimaryMouseButton != 0);
    if (!escribe) return;
    _punteroVivo = e.pointer;
    // Goma: la herramienta, la punta de atrás o el botón del lápiz.
    _borrando = herramienta == Herramienta.goma ||
        e.kind == PointerDeviceKind.invertedStylus ||
        (_esLapiz(e.kind) && e.buttons & ~kPrimaryButton != 0);
    if (_borrando) {
      _borrar(e.localPosition);
    } else {
      final marca = herramienta == Herramienta.marcador;
      // Las imágenes tienen «puntos» más pequeños que un PDF: el grosor es relativo al ancho de la hoja.
      final u = _doc!.tamano(pagina).width / 595;
      trazoVivo = Trazo(
        pagina: pagina,
        color: marca ? const Color(0x99ffeb3b) : _color,
        grosor: (marca ? 12 : _grosor) * u,
        marcador: marca,
      )..anadir(lienzo.aPagina(e.localPosition), _presion(e));
      _vivo.value++;
    }
  }

  void _mueve(PointerMoveEvent e) {
    _anotarDatos(e);
    if (_esLapiz(e.kind)) _ultimoLapiz = e.timeStamp;
    final c = _contactos[e.pointer];
    if (c == null) return;
    if (e.pointer == _punteroVivo) {
      // Si se aprieta el botón con el lápiz ya apoyado, también borra.
      if (!_borrando && _esLapiz(e.kind) && e.buttons & ~kPrimaryButton != 0) {
        trazoVivo = null;
        _vivo.value++;
        _borrando = true;
      }
      c.pos = e.localPosition;
      if (_borrando) {
        _borrar(e.localPosition);
      } else if (trazoVivo case final t?) {
        t.anadir(lienzo.aPagina(e.localPosition), _presion(e));
        _vivo.value++;
      }
      return;
    }
    if (_contactos.length == 2) {
      final otro = _contactos.entries.firstWhere((x) => x.key != e.pointer).value.pos;
      final antes = (c.pos - otro).distance, ahora = (e.localPosition - otro).distance;
      final medio0 = (c.pos + otro) / 2, medio1 = (e.localPosition + otro) / 2;
      c.pos = e.localPosition;
      _mover(medio1 - medio0);
      if (antes > 10 && ahora > 10) _zoom(ahora / antes, medio1);
      return;
    }
    final d = e.localPosition - c.pos;
    c.pos = e.localPosition;
    if (_contactos.length == 1 && lienzo.zoom.z > 1.01) _mover(d);
  }

  void _sube(PointerEvent e) {
    _anotarDatos(e);
    if (_esLapiz(e.kind)) _ultimoLapiz = e.timeStamp;
    final c = _contactos.remove(e.pointer);
    if (c == null) return;
    if (e.pointer == _punteroVivo) {
      _punteroVivo = null;
      if (e is PointerCancelEvent) {
        _cancelarTrazo();
      } else if (_borrando) {
        anotaciones.quitar(List.of(_borrados));
        _borrados.clear();
      } else if (trazoVivo case final t?) {
        anotaciones.poner(t);
        trazoVivo = null;
      }
      _borrando = false;
      _capa.value++;
      _vivo.value++;
      setState(() {}); // deshacer y rehacer
      return;
    }
    _pedirDetalle();
    if (e is PointerCancelEvent || _huboVarios || anotar || _contactos.isNotEmpty) return;
    final d = e.localPosition - c.inicio;
    if (d.distance < 18 && e.timeStamp - c.cuando < const Duration(milliseconds: 350)) {
      _tocar(e.localPosition);
    } else if (lienzo.zoom.z <= 1.01 && d.dx.abs() > 60 && d.dx.abs() > d.dy.abs() * 1.5) {
      pasar(d.dx < 0 ? 1 : -1);
    }
  }

  void _cancelarTrazo() {
    trazoVivo = null;
    _punteroVivo = null;
    _borrando = false;
    _borrados.clear();
    _vivo.value++;
    _capa.value++;
  }

  /// Los lados pasan página. En el centro, un toque enseña u oculta la barra y dos amplían o vuelven al ajuste.
  void _tocar(Offset p) {
    final x = p.dx / _pantalla.width;
    if (x < 0.3) return pasar(-1);
    if (x > 0.7) return pasar(1);
    if (_toque?.isActive ?? false) {
      _toque!.cancel();
      if ((p - _toquePrevio!).distance < 60) {
        lienzo.zoom.ajustado ? _zoom(2, p) : ajustarZoom();
        return;
      }
    }
    _toquePrevio = p;
    _toque = Timer(const Duration(milliseconds: 280), () {
      if (mounted) setState(() => _barra = !_barra);
    });
  }

  void _borrar(Offset pantalla) {
    final e = lienzo.encaje!;
    final p = lienzo.aPagina(pantalla);
    for (final t in anotaciones.dePagina(pagina)) {
      if (_borrados.contains(t)) continue;
      final radio = 10 / lienzo.zoom.z + t.grosor * (e.ex + e.ey) / 4;
      if (t.toca(p, radio, e.ex, e.ey)) {
        _borrados.add(t);
        _capa.value++;
      }
    }
  }

  void _senal(PointerSignalEvent e) {
    if (e is PointerScrollEvent) {
      if (HardwareKeyboard.instance.isControlPressed) {
        _zoom(math.exp(-e.scrollDelta.dy / 300), e.localPosition);
      } else if (lienzo.zoom.z > 1.01) {
        _mover(-e.scrollDelta);
      } else if (e.scrollDelta.dy.abs() > 20) {
        pasar(e.scrollDelta.dy > 0 ? 1 : -1);
      }
    } else if (e is PointerScaleEvent) {
      _zoom(e.scale, e.localPosition);
    }
  }

  double _escalaPanel = 1;
  void _panelTactil(PointerPanZoomUpdateEvent e) {
    if (lienzo.zoom.z > 1.01) _mover(e.localPanDelta);
    if (e.scale != _escalaPanel) _zoom(e.scale / _escalaPanel, e.localPosition);
    _escalaPanel = e.scale;
  }

  /// Teclado y pedales Bluetooth, que funcionan como un teclado.
  KeyEventResult _tecla(FocusNode n, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (HardwareKeyboard.instance.isControlPressed) {
      if (k == LogicalKeyboardKey.keyZ) {
        _hacer(anotaciones.deshacer);
      } else if (k == LogicalKeyboardKey.keyY) {
        _hacer(anotaciones.rehacer);
      } else if (k == LogicalKeyboardKey.add || k == LogicalKeyboardKey.numpadAdd || k == LogicalKeyboardKey.equal) {
        _zoomCentro(1.25);
      } else if (k == LogicalKeyboardKey.minus || k == LogicalKeyboardKey.numpadSubtract) {
        _zoomCentro(0.8);
      } else if (k == LogicalKeyboardKey.digit0 || k == LogicalKeyboardKey.numpad0) {
        ajustarZoom();
      } else if (k == LogicalKeyboardKey.keyS) {
        _guardar(como: HardwareKeyboard.instance.isShiftPressed);
      } else if (k == LogicalKeyboardKey.keyO) {
        _abrir();
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    const adelante = [
      LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.pageDown,
      LogicalKeyboardKey.space, LogicalKeyboardKey.enter, //
    ];
    const atras = [
      LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.pageUp,
      LogicalKeyboardKey.backspace, //
    ];
    if (k == LogicalKeyboardKey.escape) {
      _salir();
    } else if (adelante.contains(k)) {
      pasar(1);
    } else if (atras.contains(k)) {
      pasar(-1);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _hacer(VoidCallback f) {
    setState(f);
    _capa.value++;
  }

  Future<void> _borrarPagina() async {
    final l = anotaciones.dePagina(pagina).toList();
    if (l.isEmpty) return;
    if (await _confirmar('¿Borrar las anotaciones de esta página?',
        'Se quitarán ${l.length} de la página ${pagina + 1}. Puedes recuperarlas con Deshacer.', 'Borrar')) {
      _hacer(() => anotaciones.quitar(l));
    }
  }

  // ---- Pantalla -------------------------------------------------------------

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !anotaciones.sinGuardar,
        onPopInvokedWithResult: (salio, _) {
          if (!salio) _salir();
        },
        child: _pantallaEntera(),
      );

  Widget _pantallaEntera() => Scaffold(
        backgroundColor: const Color(0xff2b2f2e),
        body: SafeArea(
          child: Focus(
            focusNode: _foco,
            autofocus: true,
            onKeyEvent: _tecla,
            child: Column(children: [
              if (_barra || anotar) _barraArriba(),
              if (anotar) _barraAnotar(),
              Expanded(
                child: Stack(children: [
                  Positioned.fill(child: _hoja()),
                  if (_verVista) Positioned(right: 8, top: 8, child: _panelVista()),
                  if (_verPanel)
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 8,
                      child: IgnorePointer(child: Align(alignment: Alignment.bottomLeft, child: _panelLapiz())),
                    ),
                ]),
              ),
            ]),
          ),
        ),
      );

  Widget _hoja() => LayoutBuilder(builder: (context, c) {
        _medidas(c.biggest, MediaQuery.devicePixelRatioOf(context));
        return MouseRegion(
          cursor: anotar ? SystemMouseCursors.precise : MouseCursor.defer,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _baja,
            onPointerMove: _mueve,
            onPointerUp: _sube,
            onPointerCancel: _sube,
            onPointerSignal: _senal,
            onPointerPanZoomStart: (_) => _escalaPanel = 1,
            onPointerPanZoomUpdate: _panelTactil,
            onPointerHover: (e) {
              if (_esLapiz(e.kind)) {
                _flota = true;
                _ultimoLapiz = e.timeStamp;
              }
              _anotarDatos(e);
            },
            child: Stack(fit: StackFit.expand, children: [
              RepaintBoundary(child: CustomPaint(painter: PintorHoja(lienzo))),
              RepaintBoundary(
                child: CustomPaint(
                  painter: PintorTrazos(
                      lienzo, () => anotaciones.dePagina(_mostrada.$1).where((t) => !_borrados.contains(t)),
                      repintar: Listenable.merge([lienzo, _capa])),
                ),
              ),
              RepaintBoundary(
                child: CustomPaint(
                  painter: PintorTrazos(lienzo, () => [if (trazoVivo case final t?) t],
                      repintar: Listenable.merge([lienzo, _vivo])),
                ),
              ),
            ]),
          ),
        );
      });

  Widget _boton(IconData i, String t, VoidCallback? f, {bool activo = false}) =>
      IconButton(icon: Icon(i), tooltip: t, onPressed: f, isSelected: activo, visualDensity: VisualDensity.compact,
          style: activo ? IconButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.primaryContainer) : null);

  Widget _barraArriba() {
    final d = _doc;
    final sitio = d == null
        ? ''
        : '${pagina + 1}/${d.paginas}${mitad == 0 ? '' : mitad == 1 ? ' arriba' : ' abajo'}';
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _boton(Icons.home, 'Inicio (Esc)', _salir),
            if (widget.abrirOtra != null) _boton(Icons.folder_open, 'Abrir (Ctrl+O)', _abrir),
            _boton(Icons.chevron_left, 'Anterior', () => pasar(-1)),
            Text(sitio),
            _boton(Icons.chevron_right, 'Siguiente', () => pasar(1)),
            _boton(Icons.zoom_out, 'Reducir (Ctrl y -)', () => _zoomCentro(0.8)),
            _boton(Icons.zoom_in, 'Ampliar (Ctrl y +)', () => _zoomCentro(1.25)),
            _boton(Icons.fit_screen, 'Ajustar (Ctrl y 0)', ajustarZoom),
            _boton(Icons.crop, 'Quitar márgenes', () => _cambiarVista(() => recortar = !recortar), activo: recortar),
            _boton(Icons.tune, 'Vista', () => setState(() => _verVista = !_verVista), activo: _verVista),
            _boton(Icons.edit, anotar ? 'Dejar de anotar' : 'Anotar', _alternarAnotar, activo: anotar),
            if (widget.sesion != null) ...[
              _boton(Icons.save, 'Guardar (Ctrl+S)', anotaciones.sinGuardar ? _guardar : null),
              _boton(Icons.save_as, 'Guardar como… (Ctrl+Mayús+S)', () => _guardar(como: true)),
            ],
            _boton(Icons.info_outline, 'Datos del lápiz', () {
              setState(() {
                _verPanel = !_verPanel;
                _ultimo = null;
                _presMin = 1;
                _presMax = 0;
                _botones.clear();
                _flota = false;
              });
            }, activo: _verPanel),
          ],
        ),
      ),
    );
  }

  Widget _barraAnotar() => Material(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final c in _colores)
                IconButton(
                  icon: Icon(
                      herramienta == Herramienta.lapiz && _color == c ? Icons.radio_button_checked : Icons.circle,
                      color: c),
                  tooltip: 'Lápiz',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() {
                    herramienta = Herramienta.lapiz;
                    _color = c;
                  }),
                ),
              _boton(Icons.line_weight, 'Grosor: ${_grosor < 2 ? 'fino' : 'grueso'}',
                  () => setState(() => _grosor = _grosor < 2 ? 3 : 1.6), activo: _grosor > 2),
              _boton(Icons.brush, 'Marcador', () => setState(() => herramienta = Herramienta.marcador),
                  activo: herramienta == Herramienta.marcador),
              _boton(Icons.cleaning_services, 'Goma', () => setState(() => herramienta = Herramienta.goma),
                  activo: herramienta == Herramienta.goma),
              _boton(Icons.undo, 'Deshacer', anotaciones.puedeDeshacer ? () => _hacer(anotaciones.deshacer) : null),
              _boton(Icons.redo, 'Rehacer', anotaciones.puedeRehacer ? () => _hacer(anotaciones.rehacer) : null),
              _boton(Icons.delete_outline, 'Borrar la página', _borrarPagina),
              TextButton.icon(
                icon: Icon(dedoEscribe ? Icons.touch_app : Icons.pan_tool_alt),
                label: Text(switch (dedo) {
                  Dedo.automatico => 'Dedo: automático (${hayLapiz ? 'mueve' : 'escribe'})',
                  Dedo.escribe => 'Dedo: escribe',
                  Dedo.mueve => 'Dedo: mueve',
                }),
                onPressed: () => setState(() => dedo = Dedo.values[(dedo.index + 1) % Dedo.values.length]),
              ),
            ],
          ),
        ),
      );

  Widget _panelVista() => Card(
        child: SizedBox(
          width: 300,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Qué se ve'),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final (m, t) in [
                  (ModoVista.automatico, 'Automático'),
                  (ModoVista.hojaEntera, 'Hoja entera'),
                  (ModoVista.mediaHoja, 'Media hoja'),
                ])
                  ChoiceChip(
                      label: Text(t), selected: modo == m, onSelected: (_) => _cambiarVista(() => modo = m)),
              ]),
              const SizedBox(height: 12),
              Text('Deformar para llenar: ${(llenar * 100).round()} %'),
              Slider(value: llenar, divisions: 20, onChanged: (v) => _cambiarVista(() => llenar = v)),
              if (lienzo.encaje case final e?)
                Text('Ahora, ${_deformacion(e)}.', style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ),
      );

  static String _deformacion(Encaje e) {
    final d = ((e.ex / e.ey - 1) * 100).round();
    return d == 0 ? 'sin deformar' : 'la música sale un ${d.abs()} % más ${d > 0 ? 'ancha' : 'estrecha'}';
  }

  Widget _panelLapiz() => ValueListenableBuilder(
        valueListenable: _panel,
        builder: (context, _, __) {
          final e = _ultimo;
          final tipo = switch (e?.kind) {
            null => 'toca o escribe en la hoja',
            PointerDeviceKind.stylus => 'LÁPIZ',
            PointerDeviceKind.invertedStylus => 'GOMA DEL LÁPIZ',
            PointerDeviceKind.touch => 'DEDO (o lápiz universal)',
            PointerDeviceKind.mouse => 'RATÓN',
            _ => '${e!.kind}',
          };
          final hayPresion = _presMax - _presMin > 0.05;
          return Card(
            color: Colors.black87,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: DefaultTextStyle(
                style: const TextStyle(color: Colors.white, fontSize: 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text('Detecta: $tipo', style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text('Presión: ${e?.pressure.toStringAsFixed(2) ?? '-'}  '
                      '(${_presMax == 0 ? '-' : '${_presMin.toStringAsFixed(2)} a ${_presMax.toStringAsFixed(2)}, '
                          '${hayPresion ? 'cambia' : 'fija'}'})'),
                  Text('Botones usados: ${_botones.isEmpty ? 'ninguno' : _botones.join(', ')}'),
                  Text('Lo nota sin tocar: ${_flota ? 'sí' : 'no'}'),
                  Text('Contacto: ${e?.radiusMajor.toStringAsFixed(1) ?? '-'}   Avisos por segundo: $_porSegundo'),
                  Text('Mostrar la hoja: $_msHoja ms   Peor cuadro: ${_msPeor.round()} ms'),
                  Text('Pantalla: ${_pantalla.width.round()}×${_pantalla.height.round()} ×${_dpr.toStringAsFixed(2)}'
                      '   Corte: ${(_analisis.corte * 100).round()} %'),
                  Text('Sistema: ${defaultTargetPlatform.name}'),
                ]),
              ),
            ),
          );
        },
      );
}
