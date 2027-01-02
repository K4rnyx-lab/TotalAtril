// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'barra.dart';
import 'analisis.dart';
import 'area.dart';
import 'documento.dart';
import 'dibujo.dart';
import 'ajustes.dart';
import 'barras.dart';
import 'apartados.dart';
import 'figuras.dart';
import 'guardar.dart';
import 'letra.dart';
import 'mesa.dart';
import 'mandos.dart';
import 'metronomo.dart';
import 'miniaturas.dart';
import 'panel_metronomo.dart';
import 'panel_utiles.dart';
import 'sellos.dart';
import 'numero.dart';
import 'pasar_hoja.dart';
import 'encima.dart';
import 'orden.dart';
import 'pintores.dart';
import 'sesion.dart';
import 'trazos.dart';
import 'tiempos.dart';
import 'utiles.dart';
import 'versos.dart';
import 'vista.dart';
import 'modo_letra.dart';
import 'movible.dart';

/// Quién escribe: automático (el dedo escribe hasta que se detecta un lápiz de verdad), siempre o nunca.
enum Dedo { automatico, escribe, mueve }

class Visor extends StatefulWidget {
  const Visor({super.key, required this.inicial, this.sesion, this.ajustes, this.pagina = 0, this.vista = const VistaPartitura(), this.alCambiarPagina, this.alCambiarVista, this.abrirOtra, this.porElFinal = false, this.titulo, this.otraPieza, this.orden = const [], this.ponerOrden, this.empezo, this.quedan, this.metronomo, this.afinar, this.grabar, this.oir, this.notas, this.cuantasNotas, this.concierto, this.ir, this.versos, this.editar, this.recargar, this.imprimir, this.ficha, this.vistaATodas, this.sinNumero = false, this.alVerNumero});

  /// Para poner la vista de ahora a todas las piezas de la colección.
  final Future<void> Function(VistaPartitura v)? vistaATodas;

  /// Ya se sabe que no lleva el número de página impreso: el nuestro sale sin esperar a mirarla. Y a quién se le dice.
  final bool sinNumero;
  final ValueChanged<bool>? alVerNumero;

  /// A otro apartado, sin cerrar la partitura.
  final ValueChanged<Apartado>? ir;

  /// La letra, si es de Word o de texto.
  final List<Verso>? versos;

  /// Abrirla en su programa; y, al volver, leerla otra vez si ha cambiado.
  final Future<void> Function()? editar, recargar;

  /// Documento ya abierto. El visor lo cierra al salir.
  final Documento inicial;

  /// Para guardar las anotaciones. Sin ella no se guardan.
  final Sesion? sesion;

  /// Donde se recuerdan los colores y grosores.
  final Ajustes? ajustes;

  /// Página por la que se abre.
  final int pagina;

  /// Con qué ajuste se abre, y a quién se le dice si cambia.
  final VistaPartitura vista;
  final void Function(VistaPartitura)? alCambiarVista;

  /// Para que Inicio recuerde por dónde se dejó.
  final void Function(int pagina, int paginas)? alCambiarPagina;

  /// Elegir otra partitura sin volver a Inicio (cambia este visor por otro).
  final Future<void> Function()? abrirOtra;

  /// La vista previa para imprimir, por la página que se está viendo.
  final Future<void> Function(int pagina)? imprimir;

  /// Autor, tonalidad, duración… de esta partitura.
  final Future<void> Function(BuildContext context)? ficha;

  /// Se llega desde la pieza siguiente: se empieza por la última página.
  final bool porElFinal;

  /// En una colección: el puesto y el nombre, y cómo ir a la pieza de al lado (null si no hay).
  final String? titulo;
  final Future<void> Function()? Function(int d, bool alPrincipio)? otraPieza;

  /// Para el reloj del concierto: cuándo empezó y los segundos que dura de aquí al final. null: no se sabe.
  final DateTime? Function()? empezo;

  /// Las páginas en el orden en que se tocan. Vacío: el de la partitura.
  final List<int> orden;
  final ValueChanged<List<int>>? ponerOrden;
  final int? quedan;

  final Metronomo? metronomo;
  final Future<void> Function()? afinar;

  /// Graba mientras se toca, y las grabaciones que ya tiene.
  final Future<void> Function()? grabar;

  /// Los audios unidos a esta partitura.
  final Future<void> Function()? oir;

  /// Las notas escritas de esta partitura, y cuántas tiene.
  final VoidCallback? notas;
  final int Function()? cuantasNotas;

  /// El bloqueo de concierto, que se conserva de una pieza a otra.
  final ValueNotifier<bool>? concierto;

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

/// Mover o estirar algo ya puesto.
class _Arrastre {
  _Arrastre(this.original, this.tirador, this.desde, this.estaba) : actual = original;
  final Trazo original;

  /// El tirador del que se estira; null si se mueve entero, y [mango] si se gira.
  final int? tirador;
  static const mango = -1;
  final Offset desde;

  /// Ya estaba seleccionado antes de tocarlo.
  final bool estaba;
  Trazo actual;
  bool movido = false;
}

/// Mover o estirar varias cosas a la vez.
class _ArrastreGrupo {
  _ArrastreGrupo(this.originales, this.tirador, this.desde) : actuales = originales;
  final List<Trazo> originales;
  final int? tirador;
  final Offset desde;
  List<Trazo> actuales;
  bool movido = false;
}

/// Un salto a medio hacer: primero se dice dónde va el botón y después a dónde lleva.
class _Salto {
  Trazo? boton;
}

/// La caja de texto que se está escribiendo.
class _Edicion {
  _Edicion(this.original, this.borrador) : control = TextEditingController(text: borrador.texto);
  final Trazo? original;
  Trazo borrador;
  final TextEditingController control;
  final foco = FocusNode();

  Trazo get trazo => medir(borrador.copia(texto: control.text, id: borrador.id));
}

typedef _Clave = (int, Rect, int, int);

enum _Menu { ir, vista, opciones, metronomo }

class VisorState extends State<Visor> with TickerProviderStateMixin {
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

  /// Si se ha visto en alguna página el número impreso, y si ya se ha dicho que no.
  bool _conImpreso = false, _dicho = false;

  late ModoVista modo = widget.vista.modo;
  late Margenes margenes = widget.vista.margenes;
  late double llenar = widget.vista.llenar;
  late double? llenarMitad = widget.vista.llenarMitad;
  late Map<int, Rect> areas = widget.vista.areas;
  late Margenes _margenesAntes = margenes == Margenes.hoja ? Margenes.musica : margenes; // al quitar «Sin quitar»
  late VistaLetra vistaLetra = widget.vista.letra;
  final mandoLetra = MandoLetra();

  /// Hay letra que enseñar a lo ancho.
  bool get tieneLetra => widget.versos?.isNotEmpty ?? false;
  bool get enLetra => tieneLetra && !vistaLetra.enHoja && !anotar;
  AppLifecycleListener? _alVolver;
  bool _zoomSuelto = false;
  DosToques _dosSueltos = DosToques.ancho;
  bool get zoomLibre => widget.ajustes?.zoomLibre ?? _zoomSuelto;
  DosToques get dosToques => widget.ajustes?.dosToques ?? _dosSueltos;
  Papel _papelSuelto = Papel.blanco;
  Papel get papel => widget.ajustes?.papel ?? _papelSuelto;
  bool anotar = false;
  late bool _barra = !enConcierto;
  bool _verPanel = false;
  bool _verZonas = false;

  /// El menú desplegado. Se cierra tocando fuera.
  _Menu? _menu;
  Dedo dedo = Dedo.automatico;
  bool hayLapiz = false;

  Herramienta herramienta = Herramienta.lapiz;
  final _sueltos = Utiles();
  Utiles get utiles => widget.ajustes?.utiles ?? _sueltos;

  _Salto? _salto;

  /// Donde se acaba de saltar: un aro que se apaga solo, para que la vista lo encuentre.
  Offset? _aro;

  late final _conciertoSuelto = ValueNotifier(false);
  ValueNotifier<bool> get _concierto => widget.concierto ?? _conciertoSuelto;
  bool get enConcierto => _concierto.value;
  Timer? _sostenido;
  /// Con el bloqueo de concierto, la hoja no se mueve con el dedo si así se ha elegido.
  bool get _quieta => enConcierto && !_opConcierto.mover;
  OpcionesConcierto get _opConcierto => widget.ajustes?.concierto ?? const OpcionesConcierto();

  /// Donde se mantiene el dedo para quitar el bloqueo: entre los dos lados.
  bool _enElCentro(double x) => (x / _pantalla.width - 0.5).abs() < 0.5 - _opConcierto.lado;

  /// Tocar pasa página, no escribe.
  bool get _leyendo => !anotar || _salto != null;

  Trazo? _seleccion;
  Trazo? get seleccion => _seleccion;
  set seleccion(Trazo? t) {
    _seleccion = t;
    grupo = const [];
  }

  /// Lo que se ha rodeado con el lazo, si es más de una cosa. Entonces [seleccion] es null.
  List<Trazo> grupo = const [];
  bool get _haySeleccion => _seleccion != null || grupo.isNotEmpty;
  _ArrastreGrupo? _arrastreGrupo;

  /// El lazo que se está dibujando, en puntos de la página.
  List<Offset>? _lazo;
  List<Trazo> _copiados = const [];

  /// Lo que va dejando la goma fina de cada trazo.
  final Map<Trazo, List<Trazo>> _cortes = {};
  Offset? _goma; // en la pantalla

  /// Las dos esquinas de la zona que se marca para borrar, en la página.
  (Offset, Offset)? _zona;
  _Arrastre? _arrastre;
  _Edicion? _edicion;
  final _textoVivo = ValueNotifier(0);

  // Pasar la hoja
  late final AnimationController _avance;
  Giro? _giro;
  bool _siguiendo = false; // la hoja va con el dedo
  (ui.Image, Rect, bool)? _sale; // la que se va, mientras se prepara la otra
  final Map<int, (Encaje, ui.Image)> _listas = {}; // la siguiente (1) y la anterior (-1)

  // Bajar por la página cuando se ve a lo ancho
  late final AnimationController _bajada;
  double _bajaDe = 0, _bajaA = 0;
  bool _alFinal = false; // la página anterior se empieza por abajo

  Size _pantalla = Size.zero;
  double _dpr = 1;
  int _turno = 0;
  Timer? _reposo;

  // Páginas ya dibujadas: la que se ve y sus vecinas.
  final Map<_Clave, Future<ui.Image>> _cache = {};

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
    _avance = AnimationController(vsync: this)..addStatusListener(_finPaso);
    _bajada = AnimationController(vsync: this, duration: const Duration(milliseconds: 260))
      ..addListener(() => _bajar(ui.lerpDouble(_bajaDe, _bajaA, Curves.easeInOut.transform(_bajada.value))!));
    SchedulerBinding.instance.addTimingsCallback(_tiempos);
    _alFinal = widget.porElFinal;
    if (widget.recargar case final f?) _alVolver = AppLifecycleListener(onResume: () => unawaited(f()));
    _poner(widget.inicial, widget.porElFinal ? 1 << 30 : widget.pagina);
    if (widget.titulo case final t? when !enConcierto) {
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _avisoCorto(t) : null);
    }
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_tiempos);
    _reposo?.cancel();
    _estirando?.cancel();
    _toque?.cancel();
    _escondePaginas?.cancel();
    _sostenido?.cancel();
    if (!_barra && !enConcierto) _barrasDelSistema(true);
    _conciertoSuelto.dispose();
    _alVolver?.dispose();
    mandoLetra.dispose();
    _avance.dispose();
    _bajada.dispose();
    _giro?.soltar();
    _sale?.$1.dispose();
    _edicion?.control.dispose();
    _edicion?.foco.dispose();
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

  /// Lo que se está escribiendo también cuenta.
  Future<void> _imprimir() async {
    _terminarTexto();
    await widget.imprimir?.call(pagina);
  }

  void _avisoCorto(String t) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
        content: Text(t, textAlign: TextAlign.center),
        duration: const Duration(milliseconds: 1800),
        behavior: SnackBarBehavior.floating,
        width: math.min(420, MediaQuery.sizeOf(context).width - 32)));

  Future<bool> _puedeSalir(String si) async {
    _terminarTexto();
    if (!anotaciones.sinGuardar) return true;
    if (widget.sesion case final s?) {
      final puede = await preguntarAlSalir(context, s);
      // Se queda aquí si se cancela el abrir otra: lo descartado ya no se ofrece recuperar, pero sigue a la vista.
      if (mounted) setState(() {});
      return puede;
    }
    return _confirmar('¿Salir sin guardar?', 'Lo que has anotado aquí no se guarda.', si);
  }

  Future<void> _guardar({bool como = false}) async {
    final s = widget.sesion;
    if (s == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Esta partitura no se puede guardar.')));
      return;
    }
    _terminarTexto();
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
    _terminarTexto();
    if (enLetra) _avisoCorto('Se escribe sobre la hoja.');
    setState(() {
      anotar = !anotar;
      seleccion = null;
    });
  }

  Future<bool> puedeSalir(String si) => _puedeSalir(si);
  Future<void> salir() => _salir();

  Future<void> _salir() async {
    if (enConcierto) return _comoSalir();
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
      orden = [for (final p in orden) if (p < d.paginas) p];
      if (orden.isNotEmpty && primera == 0) primera = orden.first;
      if (orden.isNotEmpty && primera >= d.paginas) primera = orden.last;
      pagina = primera.clamp(0, math.max(0, d.paginas - 1));
      puesto = widget.porElFinal ? orden.length - 1 : 0;
      _buscarPuesto();
      mitad = _quiereMitades ? 1 : 0;
      _msPeor = 0;
      _mostrada = (-1, 0);
    });
    _colocar(ajustar: true);
  }

  // ---- Saltos ---------------------------------------------------------------

  void _crearSalto() {
    _terminarTexto();
    setState(() {
      _menu = null;
      seleccion = null;
      _salto = _Salto();
    });
  }

  Future<void> _ponerSalto(Offset pantalla) async {
    final s = _salto!, p = lienzo.aPagina(pantalla);
    if (s.boton == null) {
      final r = Rect.fromCenter(center: p, width: 24 * _unidad, height: 24 * _unidad);
      setState(() => s.boton = Trazo(pagina: pagina, color: utiles.colorSello, grosor: 1.6 * _unidad, forma: Forma.saltoAtras, destino: (pagina, p))
        ..anadir(r.topLeft, 0.5)
        ..anadir(r.bottomRight, 0.5));
      _capa.value++;
      return;
    }
    final b = s.boton!, atras = pagina < b.pagina || pagina == b.pagina && p.dy <= b.limites.center.dy;
    final t = Trazo(pagina: b.pagina, color: b.color, grosor: b.grosor, forma: atras ? Forma.saltoAtras : Forma.saltoAdelante, destino: (pagina, p));
    for (final q in b.puntos) {
      t.anadir(q, 0.5);
    }
    _hacer(() {
      anotaciones.poner(t);
      _salto = null;
      _aro = p;
    });
    _avisoCorto(anotar ? 'Salto creado. Funciona al dejar de anotar.' : 'Salto creado: toca su botón para saltar.');
  }

  Trazo? _saltoEn(Offset pantalla) {
    Trazo? r;
    var cerca = 26.0;
    for (final t in anotaciones.dePagina(pagina)) {
      if (t.destino == null) continue;
      final a = lienzo.aPantalla(t.limites.topLeft), b = lienzo.aPantalla(t.limites.bottomRight);
      final d = math.max(0.0, (lienzo.aPantalla(t.limites.center) - pantalla).distance - (b - a).distance / 2.9);
      if (d < cerca) (r, cerca) = (t, d);
    }
    return r;
  }

  Future<void> _saltar((int, Offset) destino) async {
    final doc = _doc!;
    final (p, o) = destino;
    if (p < 0 || p >= doc.paginas) return _avisoCorto('Esa página ya no está.');
    final a = _quiereMitades ? await doc.analisis(p) : null;
    if (!mounted) return;
    if (_giro != null) _quitarGiro();
    final m = a == null ? 0 : o.dy < a.corte * doc.tamano(p).height ? 1 : 2;
    if ((p, m) != _mostrada) {
      setState(() {
        pagina = p;
        mitad = m;
        _buscarPuesto();
      });
      await _colocar(ajustar: true);
      if (!mounted || _mostrada != (p, m)) return;
    }
    if (_aLoLargo) _bajar(lienzo.encaje!.aBase(o).dy - _pantalla.height * 0.25 / lienzo.zoom.z);
    setState(() => _aro = o);
  }

  Widget _barraSalto() {
    final s = _salto!;
    return Card(
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.repeat),
          const SizedBox(width: 10),
          Flexible(
            child: Text(s.boton == null
                ? 'Toca donde quieres el botón: por ejemplo, al final de la repetición.'
                : 'Ahora toca a dónde tiene que llevar. Si está en otra página, pásala antes.'),
          ),
          TextButton(
              onPressed: () => setState(() {
                    _salto = null;
                    _capa.value++;
                  }),
              child: const Text('Cancelar')),
        ]),
      ),
    );
  }

  Future<void> _verPaginas() async {
    final doc = _doc;
    if (doc == null) return;
    _terminarTexto();
    final p = await elegirPagina(context, doc, anotaciones, pagina, papel.filtro);
    if (p != null && mounted && p != pagina) _irA((p, _quiereMitades ? 1 : 0));
  }

  // ---- Bloqueo de concierto -------------------------------------------------

  void _comoSalir() => _avisoCorto('Para quitar el bloqueo, mantén el dedo en el centro.');

  /// Quita también las barras de Android.
  static void _barrasDelSistema(bool si) => pantallaLlena(!si);

  bool get completa => !_barra && !anotar && !enConcierto;

  /// Solo la hoja: sin los menús ni las barras de Android.
  void _pantallaCompleta(bool si) {
    _barrasDelSistema(!si);
    setState(() {
      _barra = !si;
      _menu = null;
      _verPanel = false;
    });
    si ? _esconderPaginas() : _sacarPaginas();
  }

  /// La barra para recorrer las páginas sale con los menús y se esconde sola.
  bool _paginasAbajo = false;
  Timer? _escondePaginas;
  void _sacarPaginas() {
    if ((_doc?.paginas ?? 0) < 2) return;
    _escondePaginas?.cancel();
    _escondePaginas = Timer(const Duration(seconds: 4), _esconderPaginas);
    if (!_paginasAbajo && mounted) setState(() => _paginasAbajo = true);
  }

  void _esconderPaginas() {
    _escondePaginas?.cancel();
    if (_paginasAbajo && mounted) setState(() => _paginasAbajo = false);
  }

  void _bloquear(bool si) {
    _terminarTexto();
    _barrasDelSistema(!si);
    setState(() {
      _concierto.value = si;
      _barra = !si;
      _menu = null;
      _verPanel = false;
      if (si) {
        anotar = false;
        seleccion = null;
        _salto = null;
      }
    });
    if (si) {
      ajustarZoom();
      if (_opConcierto.ensenar) setState(() => _verZonas = true);
    }
  }

  void _error(String que, Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$que: $e')));
  }

  Future<bool> _confirmar(String titulo, String texto, String si) => confirmar(context, titulo, texto, si);

  // ---- Vista ----------------------------------------------------------------

  bool get _quiereMitades => switch (modo) {
        ModoVista.automatico => _pantalla.width > _pantalla.height,
        ModoVista.hojaEntera || ModoVista.ancho => false,
        ModoVista.mediaHoja => true,
      };

  void _medidas(Size s, double dpr) {
    if (s == _pantalla && dpr == _dpr) return;
    // Si solo cambia el alto es que ha salido u ocultado una barra: el zoom se queda como estaba.
    // Tampoco cambia al irse las barras de Android, que en horizontal quitan ancho.
    final girada = _pantalla.isEmpty || (s.width > s.height) != (_pantalla.width > _pantalla.height);
    if (girada) _aTodoAncho = false;
    _pantalla = s;
    _dpr = dpr;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _cambiarVista(() {}, ajustar: girada);
    });
  }

  /// Un cambio pedido por la persona: se recuerda.
  void _elegirVista(VoidCallback f) {
    _aTodoAncho = false;
    _cambiarVista(f);
    widget.alCambiarVista?.call(_vistaAhora);
  }

  VistaPartitura get _vistaAhora =>
      VistaPartitura(modo: modo, margenes: margenes, llenar: llenar, llenarMitad: llenarMitad, areas: areas, letra: vistaLetra);

  /// Mientras se mueve el mando se estira la imagen que ya hay, que es inmediato; al parar se dibuja nítida.
  Timer? _estirando;
  void _estirarA(double x) {
    setState(() => enMitades ? llenarMitad = x : llenar = x);
    _aTodoAncho = false;
    _quitarGiro();
    if (_doc case final doc? when lienzo.encaje != null && _mostrada == (pagina, mitad)) {
      lienzo
        ..quitarDetalle()
        ..encaje = _encaje(doc, pagina, mitad, _analisis);
      _colocarZoom(lienzo);
      lienzo.avisar();
      _capa.value++;
      _panel.value++;
    }
    _estirando?.cancel();
    _estirando = Timer(const Duration(milliseconds: 180), () => mounted ? _elegirVista(() {}) : null);
  }

  Future<void> _marcarArea() async {
    final doc = _doc;
    if (doc == null) return;
    setState(() => _menu = null);
    final p = pagina, propia = areas[p];
    final x = await elegirArea(context, doc, p,
        antes: propia ?? areas[VistaPartitura.todas], todas: propia == null, filtro: papel.filtro);
    if (x == null || !mounted) return;
    _elegirVista(() {
      if (x.todas && x.zona == const Rect.fromLTWH(0, 0, 1, 1)) {
        margenes = Margenes.hoja;
        areas = const {};
        return;
      }
      margenes = _margenesAntes = Margenes.area;
      areas = x.todas ? {VistaPartitura.todas: x.zona} : {...areas, p: x.zona};
    });
  }

  void ponerLetra(VistaLetra v) => _elegirVista(() => vistaLetra = v);

  /// Un paso más grande o más pequeña.
  void _tamanoLetra(int d) {
    final t = mandoLetra.tamano.roundToDouble();
    ponerLetra(vistaLetra.con(tamano: (t + d * (t >= 32 ? 3 : 2)).clamp(ModoLetra.minimo, ModoLetra.maximo)));
  }

  void _ponerTono(int n) => ponerLetra(vistaLetra.con(tono: n.abs() >= 12 ? 0 : n));

  /// Cambia algo de la vista y la vuelve a colocar, sin perder la página.
  void _cambiarVista(VoidCallback f, {bool ajustar = true}) {
    _quitarGiro();
    setState(() {
      f();
      if (_quiereMitades) {
        if (mitad == 0) mitad = _alFinal ? 2 : 1;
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
    _bajada.stop();
    _listas.clear();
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
      if (a.numero != null && !_conImpreso) {
        _conImpreso = true;
        widget.alVerNumero?.call(true);
      } else if (!_conImpreso && !_dicho) {
        _dicho = true;
        widget.alVerNumero?.call(false);
      }
      _llenaPuesta = _aTodoAncho;
      final arriba = lienzo.encaje?.aPagina(lienzo.zoom.aBase(Offset.zero));
      lienzo
        ..quitarDetalle()
        ..encaje = e
        ..imagen = img;
      if (ajustar) {
        _colocarZoom(lienzo, alFinal: _alFinal);
        _alFinal = false;
      } else if (_aTodoAncho) {
        // Sigue a todo el ancho y por donde iba.
        _colocarZoom(lienzo);
        if (arriba != null) lienzo.zoom.d = Offset(0, -e.aBase(arriba).dy * lienzo.zoom.z);
      }
      lienzo.zoom.limitar(e.destino, _pantalla);
      _msHoja = reloj.elapsedMilliseconds;
      _empezarPaso();
      lienzo.avisar();
      _capa.value++;
      _panel.value++;
      _pedirDetalle();
      unawaited(_vecinas(doc, turno));
    } catch (e) {
      if (turno == _turno) _quitarGiro();
      if (turno == _turno) _error('No se ha podido mostrar la página ${pagina + 1}', e);
    }
  }

  Encaje _encaje(Documento doc, int p, int m, Analisis a) => encajar(
        pagina: doc.tamano(p),
        analisis: a,
        margenes: margenes,
        ancho: modo == ModoVista.ancho,
        anotado: _anotado(p),
        conNumero: widget.ajustes?.numeroCuenta ?? false,
        cortas: widget.ajustes?.cortas ?? Cortas.igual,
        mitad: m,
        // Una mitad «a lo ancho» llena la pantalla: así cabe entera y lo siguiente es la otra mitad.
        llenar: m == 0 ? llenar : _aTodoAncho ? 1 : llenarMitad,
        area: areas[p] ?? areas[VistaPartitura.todas],
        pantalla: _pantalla,
      );

  Rect? _anotado(int p) {
    Rect? r;
    for (final t in anotaciones.dePagina(p)) {
      r = r?.expandToInclude(t.ocupa) ?? t.ocupa;
    }
    return r;
  }

  /// Con los números, no con un texto: en la versión para instalar, Flutter deja el texto de un Rect en «Instance of 'Rect'», y las
  /// dos mitades de una hoja compartían imagen.
  static _Clave _clave(int p, Encaje e) => (p, e.origen, (e.destino.width * 10).round(), (e.destino.height * 10).round());

  Future<ui.Image> _imagen(Documento doc, int p, Encaje e) => _cache[_clave(p, e)] ??= doc.dibujar(
      p, e.origen, math.max(1, (e.destino.width * _dpr).round()), math.max(1, (e.destino.height * _dpr).round()));

  /// Prepara la siguiente y la anterior para que pasen al instante, y suelta las demás.
  Future<void> _vecinas(Documento doc, int turno) async {
    final quedan = {_clave(pagina, lienzo.encaje!)};
    for (final d in const [1, -1]) {
      final s = _paso(d);
      if (s == null) continue;
      final a = await doc.analisis(s.$1);
      if (turno != _turno) return;
      final e = _encaje(doc, s.$1, s.$2, a);
      quedan.add(_clave(s.$1, e));
      try {
        final img = await _imagen(doc, s.$1, e);
        if (turno == _turno) _listas[d] = (e, img);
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
    _listas.clear();
    _cache.values.forEach(_soltar);
    _cache.clear();
  }

  /// Las páginas en el orden en que se tocan, si no es el de la partitura, y por qué puesto se va. -1: en una que no está.
  late List<int> orden = widget.orden;
  int puesto = -1;

  void _buscarPuesto() => puesto = orden.isEmpty ? -1 : puestoDe(orden, pagina, puesto);

  /// El puesto al que se pasa desde el de ahora. null: ninguno, o fuera del orden.
  int? _otroPuesto(int d) {
    if (puesto < 0) return null;
    var i = puesto + d;
    // Con la hoja entera a la vista, repetir la misma página no cambia nada.
    while (mitad == 0 && i >= 0 && i < orden.length && orden[i] == orden[puesto]) {
      i += d;
    }
    return i;
  }

  (int, int)? _paso(int d) {
    final n = _doc?.paginas ?? 0;
    if (mitad == (d > 0 ? 1 : 2)) return (pagina, 3 - mitad);
    var p = pagina + d;
    if (_otroPuesto(d) case final i?) {
      if (i < 0 || i >= orden.length) return null;
      p = orden[i];
    }
    return p < 0 || p >= n ? null : (p, mitad == 0 ? 0 : d > 0 ? 1 : 2);
  }

  Future<void> _cambiarOrden() async {
    final doc = _doc;
    if (doc == null) return;
    _terminarTexto();
    final l = await pedirOrden(context, doc.paginas, [for (final p in orden) if (p < doc.paginas) p]);
    if (l == null || !mounted) return;
    widget.ponerOrden?.call(l);
    setState(() {
      orden = l;
      puesto = 0;
      _buscarPuesto();
    });
    // Las de al lado pueden ser otras.
    await _colocar();
    _avisoCorto(l.isEmpty ? 'Las páginas pasan seguidas.' : 'Las páginas pasan en el orden que has puesto.');
  }

  /// Lo siguiente que hay que leer: más abajo si la página no cabe, o la página de al lado.
  void pasar(int d) {
    if (enLetra) {
      if (!mandoLetra.pasar(d)) unawaited(_otraPieza(d));
      return;
    }
    if (_aLoLargo && _seguirBajando(d)) return;
    _pasarPagina(d);
  }

  bool _yendo = false;

  /// En una colección, tras la última página viene la pieza siguiente.
  Future<void> _otraPieza(int d, {bool alPrincipio = false}) async {
    final otra = widget.otraPieza;
    if (otra == null || _yendo) return;
    final ir = otra(d, alPrincipio);
    if (ir == null) return _avisoCorto(d > 0 ? 'Fin de la colección' : 'Es la primera de la colección');
    _yendo = true;
    try {
      if (await _puedeSalir('Seguir')) await ir();
    } finally {
      _yendo = false;
    }
  }

  /// La página se ve a lo ancho y sigue por debajo de la pantalla.
  bool get _aLoLargo {
    final e = lienzo.encaje;
    if (e == null || enMitades) return false;
    return modo == ModoVista.ancho && e.destino.height > _pantalla.height + 1 ||
        _aTodoAncho && e.destino.height * lienzo.zoom.z > _pantalla.height + 1;
  }

  /// Ampliada justo hasta el ancho de la pantalla. Se conserva al pasar de página.
  bool _aTodoAncho = false;
  bool _llenaPuesta = false; // si la mitad que se ve se ha colocado así

  /// Tras ampliar o reducir una mitad, la coloca llenando la pantalla o como estaba.
  void _acomodarMitad() {
    if (!enMitades || _aTodoAncho == _llenaPuesta || !_aTodoAncho && !lienzo.zoom.ajustado) return;
    _cambiarVista(() {});
  }

  double _zoomAncho(Encaje e) => _pantalla.width / e.destino.width;

  /// La página recién puesta: ajustada o a todo el ancho, por arriba o por abajo.
  void _colocarZoom(Lienzo l, {bool alFinal = false}) {
    l.zoom.ajustar();
    if (_aTodoAncho) {
      final z = _zoomAncho(l.encaje!);
      if (z > 1.01) l.zoom.z = z;
    }
    l.zoom
      ..d = Offset(0, alFinal ? -1e6 : 1e6)
      ..limitar(l.encaje!.destino, _pantalla);
  }

  void _bajar(double arriba) {
    final e = lienzo.encaje;
    if (e == null) return;
    lienzo.zoom
      ..d = Offset(lienzo.zoom.d.dx, -arriba * lienzo.zoom.z)
      ..limitar(e.destino, _pantalla);
    lienzo.avisar();
  }

  /// Baja o sube hasta el hueco entre sistemas que deje arriba lo que aún no se ha visto entero.
  bool _seguirBajando(int d) {
    if (_mostrada != (pagina, mitad)) return true;
    final e = lienzo.encaje!, z = lienzo.zoom, alto = _pantalla.height / z.z, inicio = e.destino.top;
    final a = _bajada.isAnimating ? _bajaA : -z.d.dy / z.z;
    final fin = math.max(inicio, e.destino.bottom - alto);
    if (d > 0 ? a >= fin - 2 : a <= inicio + 2) {
      if (d < 0 && _paso(-1) != null) _alFinal = true;
      return false;
    }
    final huecos = [for (final h in _analisis.huecos) e.aBase(Offset(0, h * _doc!.tamano(pagina).height)).dy];
    final double hasta;
    if (d > 0) {
      final l = huecos.where((h) => h <= a + alto && h > a + alto * 0.35);
      hasta = l.isEmpty ? a + alto * 0.88 : l.last;
    } else {
      final l = huecos.where((h) => h >= a - alto && h < a - alto * 0.35);
      hasta = l.isEmpty ? a - alto * 0.88 : l.first;
    }
    _bajaDe = _bajada.isAnimating ? -z.d.dy / z.z : a;
    _bajaA = hasta.clamp(inicio, fin);
    lienzo.quitarDetalle();
    if (_conAnimacion) {
      _bajada.forward(from: 0);
    } else {
      _bajar(_bajaA);
    }
    _pedirDetalle();
    return true;
  }

  void _pasarPagina(int d) {
    final s = _paso(d);
    if (s == null) {
      unawaited(_otraPieza(d));
      return;
    }
    _terminarTexto();
    // Al pasar deprisa se salta lo que quede de la animación.
    if (_giro != null) _quitarGiro();
    if (_conAnimacion && _sale == null && lienzo.imagen != null && lienzo.encaje != null) {
      final (f, papel) = _retrato(lienzo, _mostrada.$1);
      _sale = (f, papel, d > 0);
    }
    _irA(s, d);
  }

  /// [d]: se pasa a la de al lado, 1 o -1; si no, se va a una elegida.
  void _irA((int, int) s, [int d = 0]) {
    final i = d != 0 && mitad != (d > 0 ? 1 : 2) ? _otroPuesto(d) : null;
    setState(() {
      seleccion = null;
      pagina = s.$1;
      mitad = s.$2;
      i == null ? _buscarPuesto() : puesto = i;
    });
    _colocar(ajustar: true);
  }

  // ---- Pasar la hoja --------------------------------------------------------

  bool get _haciaArriba => _pantalla.width > _pantalla.height ? utiles.haciaArribaHorizontal : utiles.haciaArribaVertical;

  /// Lo recorrido por el dedo hacia donde pasan las hojas, si va claramente hacia ahí; si no, 0.
  double _recorrido(Offset d) {
    final (a, b) = _haciaArriba ? (d.dy, d.dx) : (d.dx, d.dy);
    return a.abs() > b.abs() * 1.5 ? a : 0;
  }

  bool get _conAnimacion => utiles.paso != Paso.sin && !MediaQuery.disableAnimationsOf(context);

  /// Una foto de la página con sus anotaciones, y dónde queda el papel.
  (ui.Image, Rect) _retrato(Lienzo l, int p) {
    final g = ui.PictureRecorder();
    final k = MediaQuery.devicePixelRatioOf(context);
    final c = Canvas(g)
      ..scale(k)
      ..drawRect(Offset.zero & _pantalla, Paint()..color = _fondo);
    if (papel.filtro case final f?) c.saveLayer(Offset.zero & _pantalla, Paint()..colorFilter = f);
    PintorHoja(l).paint(c, _pantalla);
    PintorTrazos(l, () => anotaciones.dePagina(p)).paint(c, _pantalla);
    if (papel.filtro != null) c.restore();
    final d = l.encaje!.destino, z = l.zoom;
    final hoja = Rect.fromPoints(z.d + d.topLeft * z.z, z.d + d.bottomRight * z.z);
    final dibujo = g.endRecording();
    final foto = dibujo.toImageSync((_pantalla.width * k).ceil(), (_pantalla.height * k).ceil());
    dibujo.dispose();
    return (foto, hoja.intersect(Offset.zero & _pantalla));
  }

  /// La página nueva ya está debajo: empieza la animación.
  void _empezarPaso() {
    if (_sale case final s?) {
      _sale = null;
      final (f, papel) = _retrato(lienzo, pagina);
      final g = Giro(sale: s.$1, entra: f, papelSale: s.$2, papelEntra: papel, adelante: s.$3, haciaArriba: _haciaArriba);
      _avance.value = 0;
      setState(() => _giro = g);
      _soltarHoja(1, utiles.paso == Paso.hoja ? utiles.rapidez.ms : utiles.rapidez.ms * 3 ~/ 4);
    } else if (_giro != null && !_siguiendo && _avance.value == 1) {
      _quitarGiro();
    }
  }

  /// [ms]: lo que tardaría la hoja entera; si el dedo ya ha hecho parte, menos. Sale deprisa, para que responda al momento.
  void _soltarHoja(double hasta, int ms) {
    final queda = (hasta - _avance.value).abs();
    _avance.animateTo(hasta, duration: Duration(milliseconds: math.max(90, (ms * queda).round())), curve: Curves.easeOutSine);
  }

  void _finPaso(AnimationStatus s) {
    if (_siguiendo || _giro == null || _avance.isAnimating) return;
    // Si la página de debajo aún no está puesta, la quita _empezarPaso.
    if (_avance.value == 0 || _mostrada == (pagina, mitad)) _quitarGiro();
  }

  void _quitarGiro() {
    _siguiendo = false;
    _sale?.$1.dispose();
    _sale = null;
    final g = _giro;
    if (g == null) return;
    _giro = null;
    _avance.stop();
    if (mounted) setState(() {});
    // El último cuadro aún puede estar usándolas.
    WidgetsBinding.instance.addPostFrameCallback((_) => g.soltar());
  }

  /// El dedo arrastra la hoja. [dx]: lo recorrido desde donde se apoyó, de lado o hacia arriba.
  void _seguirDedo(double dx) {
    if (!_siguiendo) {
      if (_giro != null || _sale != null || _mostrada != (pagina, mitad)) return;
      final d = dx < 0 ? 1 : -1;
      final lista = _listas[d], s = _paso(d);
      if (lista == null || s == null) return;
      final (f, papel) = _retrato(lienzo, pagina);
      final l = Lienzo()
        ..encaje = lista.$1
        ..imagen = lista.$2;
      _colocarZoom(l, alFinal: d < 0 && _aLoLargo && _haciaArriba);
      final (g, papel2) = _retrato(l, s.$1);
      l.dispose();
      _siguiendo = true;
      _avance.value = 0;
      setState(() => _giro = Giro(sale: f, entra: g, papelSale: papel, papelEntra: papel2, adelante: d > 0, haciaArriba: _haciaArriba));
    }
    _avance.value = ((_giro!.adelante ? -dx : dx) / ((_giro!.haciaArriba ? _pantalla.height : _pantalla.width) * 0.9)).clamp(0.0, 1.0);
  }

  void _soltarDedo({required bool pasa}) {
    _siguiendo = false;
    final d = _giro!.adelante ? 1 : -1;
    if (pasa) {
      if (d < 0 && _aLoLargo && _haciaArriba) _alFinal = true;
      _irA(_paso(d)!, d);
      if (_avance.value == 1) return;
      _soltarHoja(1, utiles.rapidez.ms);
    } else {
      _avance.value == 0 ? _quitarGiro() : _soltarHoja(0, 220);
    }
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
    // Leyendo, hasta el ancho de la pantalla; anotando, lo que haga falta.
    // En concierto solo se amplía si se ha elegido, y entonces todo lo que se quiera.
    final libre = zoomLibre || anotar || enConcierto, ancho = math.max(1.0, _zoomAncho(e)), antes = lienzo.zoom.z;
    lienzo.zoom.ampliar(factor, foco, e.destino, _pantalla, de: libre ? Zoom.minimo : 1, a: libre ? Zoom.maximo : ancho);
    _aTodoAncho = ancho > 1.01 && (lienzo.zoom.z / ancho - 1).abs() < 0.004 || enMitades && _aTodoAncho && factor >= 1 && lienzo.zoom.ajustado;
    if (!libre && factor > 1 && antes == lienzo.zoom.z && ancho <= 1.01) _yaAncha();
    lienzo.avisar();
    _pedirDetalle();
    if (_contactos.isEmpty) _acomodarMitad();
  }

  bool _avisado = false;
  void _yaAncha() {
    if (_avisado) return;
    _avisado = true;
    _avisoCorto('Ya está a todo el ancho. Para ampliar más, elige «Libre» en Vista.');
  }

  void _mover(Offset d) {
    final e = lienzo.encaje;
    if (e == null) return;
    lienzo.zoom.mover(d, e.destino, _pantalla);
    lienzo.avisar();
    _pedirDetalle();
  }

  void ajustarZoom() {
    final e = lienzo.encaje;
    if (e == null) return;
    final arriba = -lienzo.zoom.d.dy / lienzo.zoom.z;
    _aTodoAncho = false;
    lienzo.zoom.ajustar();
    // A lo ancho, sin irse de donde se estaba.
    if (_aLoLargo) lienzo.zoom.d = Offset(0, -arriba);
    lienzo.zoom.limitar(e.destino, _pantalla);
    lienzo.quitarDetalle();
    lienzo.avisar();
    _acomodarMitad();
  }

  void _zoomCentro(double f) => enLetra ? _tamanoLetra(f > 1 ? 1 : -1) : _zoom(f, _pantalla.center(Offset.zero));
  void _ajustar() => enLetra ? ponerLetra(vistaLetra.con(tamano: 0)) : ajustarZoom();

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
    // Tocar fuera de la caja de texto la da por terminada.
    if (_edicion != null) return _terminarTexto();
    _bajada.stop();
    if (_giro != null && !_siguiendo && _mostrada == (pagina, mitad)) _quitarGiro();
    _foco.requestFocus();
    _anotarDatos(e);
    if (_esLapiz(e.kind)) {
      _ultimoLapiz = e.timeStamp;
      if (!hayLapiz) setState(() => hayLapiz = true);
    }
    // Palma: con el lápiz escribiendo (o recién levantado), los dedos no cuentan.
    if (e.kind == PointerDeviceKind.touch && !_leyendo) {
      final vivoLapiz = _punteroVivo != null && _esLapiz(_contactos[_punteroVivo]!.tipo);
      final reciente = _ultimoLapiz > Duration.zero && e.timeStamp - _ultimoLapiz < const Duration(milliseconds: 400);
      if (vivoLapiz || reciente) return;
    }
    if (_contactos.isEmpty) _huboVarios = false;
    _sostenido?.cancel();
    if (enConcierto && _contactos.isEmpty && _enElCentro(e.localPosition.dx)) {
      _sostenido = Timer(Duration(milliseconds: _opConcierto.salir), () {
        if (!mounted || _contactos.isEmpty) return;
        _huboVarios = true; // al levantar el dedo no cuenta como toque
        _bloquear(false);
      });
    }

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
    if (_contactos.length == 1) _alApoyar = lienzo.zoom.d;
    if (_contactos.length > 1) {
      _huboVarios = true;
      if (_siguiendo) _soltarDedo(pasa: false);
      return;
    }
    // Mientras llega la página nueva no se escribe: el trazo caería en la que se ve aún.
    if (_leyendo || lienzo.encaje == null || _mostrada != (pagina, mitad)) return;

    if (herramienta == Herramienta.seleccionar || herramienta == Herramienta.texto) return _bajaSeleccion(e);
    if (!_escribeCon(e)) return;
    _punteroVivo = e.pointer;
    // Goma: la herramienta, la punta de atrás o el botón del lápiz.
    _borrando = herramienta == Herramienta.goma ||
        e.kind == PointerDeviceKind.invertedStylus ||
        (_esLapiz(e.kind) && e.buttons & ~kPrimaryButton != 0);
    _goma = null;
    if (!_borrando && (herramienta == Herramienta.sellos || herramienta == Herramienta.figuras)) {
      // Tocar uno ya puesto lo coge, en lugar de poner otro encima.
      final habia = _haySeleccion;
      _punteroVivo = null;
      _bajaSeleccion(e);
      // Con algo cogido, tocar un signo fuera solo lo suelta.
      if (_punteroVivo != null || habia && herramienta == Herramienta.sellos) return;
      _punteroVivo = e.pointer;
    }
    if (_borrando && utiles.gomaZona && herramienta == Herramienta.goma) {
      final p = _enHoja(e.localPosition);
      _zona = (p, p);
      _vivo.value++;
    } else if (_borrando) {
      _borrar(e.localPosition);
    } else if (herramienta == Herramienta.sellos) {
      final u = utiles, r = sellos[u.sello]!.en(_enHoja(e.localPosition), u.tamanoSello * _unidad);
      trazoVivo = Trazo(pagina: pagina, color: u.colorSello, grosor: u.tamanoSello * _unidad, forma: Forma.sello, sello: u.sello, marco: _marcoNuevo, marcoOval: u.marcoOval)
        ..anadir(r.topLeft, 0.5)
        ..anadir(r.bottomRight, 0.5);
      _vivo.value++;
    } else {
      final marca = herramienta == Herramienta.marcador;
      final figura = herramienta == Herramienta.figuras;
      final u = utiles, p = _enHoja(e.localPosition);
      final t = Trazo(
        pagina: pagina,
        color: marca ? fosforito(u.marcador) : figura ? u.figura : u.lapiz,
        grosor: (marca ? u.grosorMarcador : figura ? u.grosorFigura : u.grosorLapiz) * _unidad,
        marcador: marca,
        forma: figura ? u.forma : null,
        relleno: figura && u.forma.cerrada ? Utiles.conRelleno(u.figura, u.relleno) : null,
        marco: figura ? _marcoNuevo : null,
        marcoOval: figura && u.marcoOval,
      )..anadir(p, _presion(e));
      _aDosPuntos = figura || marca && u.recto;
      if (_aDosPuntos) t.anadir(p, 0.5);
      trazoVivo = t;
      _vivo.value++;
    }
  }

  (Color, double)? get _marcoNuevo => utiles.marco ? (utiles.colorMarco, utiles.grosorMarco * _unidad) : null;

  /// El punto de la hoja, o el más cercano si se toca fuera del papel.
  Offset _enHoja(Offset pantalla) {
    final p = lienzo.aPagina(pantalla), z = _doc!.tamano(pagina);
    return Offset(p.dx.clamp(0, z.width), p.dy.clamp(0, z.height));
  }

  /// El trazo vivo va de un punto a otro (figuras y fosforito recto).
  bool _aDosPuntos = false;

  /// Las imágenes tienen «puntos» más pequeños que un PDF: los grosores son relativos al ancho de la hoja.
  double get _unidad => _doc!.tamano(pagina).width / 595;

  /// El segundo punto de una figura, con lo que se haya pedido de recta o proporcionada.
  Offset _segundo(Trazo t, Offset p) {
    final a = t.puntos.first;
    if (t.forma == null) return enderezar(a, p, 12);
    if (t.forma!.esLinea) return enderezar(a, p, 4);
    if (!utiles.proporcion) return p;
    final d = p - a, l = math.max(d.dx.abs(), d.dy.abs());
    return a + Offset(d.dx < 0 ? -l : l, d.dy < 0 ? -l : l);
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
        _arrastre = null;
        _arrastreGrupo = null;
        _lazo = null;
        _goma = null;
        _vivo.value++;
        _capa.value++;
        _borrando = true;
      }
      c.pos = e.localPosition;
      if (_zona case (final a, _)) {
        _zona = (a, _enHoja(e.localPosition));
        _vivo.value++;
      } else if (_borrando) {
        _borrar(e.localPosition);
      } else if (_lazo case final l?) {
        l.add(lienzo.aPagina(e.localPosition));
        _vivo.value++;
      } else if (_arrastreGrupo case final a?) {
        if (!a.movido && (e.localPosition - c.inicio).distance < 6) return;
        if (!a.movido) {
          a.movido = true;
          _capa.value++;
        }
        a.actuales = _grupoArrastrado(a, lienzo.aPagina(e.localPosition));
        _vivo.value++;
      } else if (_arrastre case final a?) {
        if (!a.movido && (e.localPosition - c.inicio).distance < 6) return;
        if (!a.movido) {
          a.movido = true;
          _capa.value++;
        }
        a.actual = _arrastrado(a, lienzo.aPagina(e.localPosition));
        _vivo.value++;
      } else if (trazoVivo case final t?) {
        final p = _enHoja(e.localPosition);
        if (t.sello != null) {
          final r = sellos[t.sello]!.en(p, t.grosor);
          t.puntos
            ..[0] = r.topLeft
            ..[1] = r.bottomRight;
        } else {
          _aDosPuntos ? t.puntos[1] = _segundo(t, p) : t.anadir(p, _presion(e));
        }
        _vivo.value++;
      }
      return;
    }
    if ((e.localPosition - c.inicio).distance > 18) _sostenido?.cancel();
    if (_contactos.length == 2) {
      if (enConcierto && !_opConcierto.ampliar) return;
      final otro = _contactos.entries.firstWhere((x) => x.key != e.pointer).value.pos;
      final antes = (c.pos - otro).distance, ahora = (e.localPosition - otro).distance;
      final medio0 = (c.pos + otro) / 2, medio1 = (e.localPosition + otro) / 2;
      c.pos = e.localPosition;
      if (!_quieta) _mover(medio1 - medio0);
      if (antes > 10 && ahora > 10) _zoom(ahora / antes, medio1);
      return;
    }
    final d = e.localPosition - c.pos;
    c.pos = e.localPosition;
    if (_contactos.length != 1) return;
    if (lienzo.zoom.z > 1.01 && !_aTodoAncho) return _quieta ? null : _mover(d);
    final v = e.localPosition - c.inicio;
    final va = _recorrido(v);
    if (_aLoLargo && !_siguiendo && (_haciaArriba || va == 0)) {
      if (_quieta) return;
      _mover(Offset(0, d.dy));
      if (!_haciaArriba || lienzo.zoom.d != _alApoyar) return;
    }
    if (_siguiendo) {
      _seguirDedo(_giro!.haciaArriba ? v.dy : v.dx);
    } else if (_leyendo && !_huboVarios && _conAnimacion && va.abs() > 18 && (!enConcierto || _opConcierto.arrastrar)) {
      _seguirDedo(va);
    }
  }

  void _sube(PointerEvent e) {
    _anotarDatos(e);
    if (_esLapiz(e.kind)) _ultimoLapiz = e.timeStamp;
    final c = _contactos.remove(e.pointer);
    _sostenido?.cancel();
    if (c == null) return;
    if (e.pointer == _punteroVivo) {
      _punteroVivo = null;
      if (e is PointerCancelEvent) {
        _cancelarTrazo();
      } else if (_zona != null) {
        unawaited(_borrarZona());
      } else if (_borrando) {
        anotaciones.quitar(List.of(_borrados));
        _borrados.clear();
        if (_cortes.isNotEmpty) anotaciones.cambiarVarios([..._cortes.keys], [for (final l in _cortes.values) ...l]);
        _cortes.clear();
        _goma = null;
      } else if (_lazo != null) {
        _finLazo();
      } else if (_arrastreGrupo case final a?) {
        _arrastreGrupo = null;
        if (a.movido) {
          anotaciones.cambiarVarios(a.originales, a.actuales);
          grupo = a.actuales;
        }
      } else if (_arrastre case final a?) {
        _arrastre = null;
        if (a.movido) {
          anotaciones.cambiar(a.original, a.actual);
          seleccion = a.actual;
        } else if (a.original.texto != null && a.tirador == null && (a.estaba || herramienta == Herramienta.texto)) {
          _escribir(a.original);
        }
      } else if (trazoVivo case final t?) {
        // Una figura sin arrastrar es un toque sin querer.
        if (t.forma == null || t.sello != null || (lienzo.aPantalla(t.puntos[1]) - lienzo.aPantalla(t.puntos[0])).distance > 8) {
          anotaciones.poner(t);
          if (t.sello case final s?) {
            utiles.selloUsado(s);
            widget.ajustes?.utilesCambiados();
          }
        }
        trazoVivo = null;
      }
      _borrando = false;
      _capa.value++;
      _vivo.value++;
      setState(() {}); // deshacer y rehacer
      return;
    }
    _pedirDetalle();
    final d = e.localPosition - c.inicio;
    final rapido = e.timeStamp - c.cuando < const Duration(milliseconds: 350);
    if (_siguiendo) {
      _soltarDedo(pasa: e is! PointerCancelEvent && (_avance.value > 0.18 || rapido && (_giro!.haciaArriba ? d.dy : d.dx).abs() > 40));
      return;
    }
    if (_huboVarios && _contactos.isEmpty) _acomodarMitad();
    if (e is PointerCancelEvent || _huboVarios || _contactos.isNotEmpty) return;
    if (_salto != null && d.distance < 18) {
      if (_mostrada == (pagina, mitad)) unawaited(_ponerSalto(e.localPosition));
      return;
    }
    if (!_leyendo) {
      if (herramienta == Herramienta.texto && d.distance < 18) _nuevoTexto(e.localPosition);
      return;
    }
    if (d.distance < 18 && rapido) {
      _tocar(e.localPosition);
    } else if ((!enConcierto || _opConcierto.arrastrar) && !(_quieta && _aLoLargo && _haciaArriba) && (lienzo.zoom.z <= 1.01 || _aTodoAncho) && _recorrido(d).abs() > 60 && (!_aLoLargo || !_haciaArriba || lienzo.zoom.d == _alApoyar)) {
      final s = _recorrido(d) < 0 ? 1 : -1;
      if (s < 0 && _aLoLargo && _haciaArriba && _paso(-1) != null) _alFinal = true;
      _pasarPagina(s);
    }
  }

  void _cancelarTrazo() {
    trazoVivo = null;
    _arrastre = null;
    _arrastreGrupo = null;
    _lazo = null;
    _goma = null;
    _zona = null;
    _cortes.clear();
    _punteroVivo = null;
    _borrando = false;
    _borrados.clear();
    _vivo.value++;
    _capa.value++;
  }

  /// Lo elegido para un pedal o para una parte de la pantalla.
  void _hace(Accion a) {
    final n = _doc?.paginas ?? 0, m = _quiereMitades ? 1 : 0;
    if (enLetra) {
      if (a == Accion.primera || a == Accion.ultima) return mandoLetra.ir(a == Accion.ultima);
      if (a == Accion.elegir) return;
    }
    switch (a) {
      case Accion.nada:
        break;
      case Accion.anterior:
        pasar(-1);
      case Accion.siguiente:
        pasar(1);
      case Accion.primera:
        puesto = 0;
        if (n > 0) _irA((orden.firstOrNull ?? 0, m));
      case Accion.ultima:
        if (n > 0) _irA((orden.lastOrNull ?? n - 1, m));
        if (orden.isNotEmpty) puesto = orden.length - 1;
      case Accion.elegir:
        unawaited(_verPaginas());
      case Accion.metronomo:
        _alternarMetronomo();
      case Accion.salto:
        final l = anotaciones.dePagina(pagina).where((t) => t.destino != null).toList()
          ..sort((a, b) => a.limites.top.compareTo(b.limites.top));
        // Mejor uno de los que se ven: en media hoja, los otros están en la otra mitad.
        final o = lienzo.encaje?.origen, t = l.where((t) => o?.contains(t.limites.center) ?? false).firstOrNull ?? l.firstOrNull;
        t == null ? _avisoCorto('En esta página no hay ningún salto.') : unawaited(_saltar(t.destino!));
      case Accion.piezaAnterior || Accion.piezaSiguiente:
        if (widget.otraPieza == null) return _avisoCorto('Esta partitura no se ha abierto desde una colección.');
        unawaited(_otraPieza(a == Accion.piezaSiguiente ? 1 : -1, alPrincipio: true));
    }
  }

  /// Los lados pasan página. En el centro, un toque enseña u oculta los menús y dos hacen lo elegido en Vista.
  void _tocar(Offset p) {
    if (!enLetra && _mostrada == (pagina, mitad) && lienzo.encaje != null) {
      if (_saltoEn(p) case final t?) {
        unawaited(_saltar(t.destino!));
        return;
      }
    }
    final x = p.dx / _pantalla.width;
    if (enConcierto) {
      final a = (widget.ajustes?.zonas ?? const Zonas())[Zonas.en(x, p.dy / _pantalla.height, _opConcierto.lado)];
      if (a != Accion.nada && _opConcierto.vibrar) unawaited(HapticFeedback.mediumImpact());
      return _hace(a);
    }
    if (x < 0.3) return pasar(-1);
    if (x > 0.7) return pasar(1);
    if (_toque?.isActive ?? false) {
      _toque!.cancel();
      if ((p - _toquePrevio!).distance < 60) {
        if (dosToques == DosToques.completa || enLetra) {
          _pantallaCompleta(!completa);
        } else {
          _anchoYVuelta(p);
        }
        return;
      }
    }
    if (dosToques == DosToques.nada) return _pantallaCompleta(!completa);
    _toquePrevio = p;
    _toque = Timer(const Duration(milliseconds: 280), () {
      if (mounted) _pantallaCompleta(!completa);
    });
  }

  void _anchoYVuelta(Offset p) {
    final e = lienzo.encaje;
    if (e == null) return;
    if (!lienzo.zoom.ajustado) return ajustarZoom();
    final ancho = _zoomAncho(e);
    if (enMitades && _aTodoAncho) {
      ajustarZoom();
    } else if (ancho > 1.01) {
      _zoom(ancho, p);
    } else if (zoomLibre) {
      _zoom(2, p);
    } else {
      _avisoCorto('Ya está a todo el ancho.');
    }
  }

  /// También por donde ha pasado entre un aviso y otro, que con prisa quedan lejos.
  void _borrar(Offset pantalla) {
    final a = _goma ?? pantalla, d = pantalla - a;
    final pasos = (d.distance / 5).ceil().clamp(1, 200);
    for (var i = 1; i <= pasos; i++) {
      _borrarEn(a + d * (i / pasos));
    }
    _goma = pantalla;
    _vivo.value++;
  }

  double get _radioGoma => utiles.gomaFina ? utiles.tamanoGoma / 2 : 10;

  void _borrarEn(Offset pantalla) {
    final e = lienzo.encaje!;
    final p = lienzo.aPagina(pantalla);
    if (utiles.gomaFina) {
      for (final t in anotaciones.dePagina(pagina)) {
        final queda = <Trazo>[];
        var cambia = false;
        for (final v in _cortes[t] ?? [t]) {
          final r = v.recortar(p, _radioGoma / lienzo.zoom.z + v.grosor * (e.ex + e.ey) / 4, e.ex, e.ey);
          cambia |= r != null;
          queda.addAll(r ?? [v]);
        }
        if (cambia) {
          _cortes[t] = queda;
          _capa.value++;
        }
      }
      return;
    }
    for (final t in anotaciones.dePagina(pagina)) {
      if (_borrados.contains(t)) continue;
      final radio = _radioGoma / lienzo.zoom.z + t.grosor * (e.ex + e.ey) / 4;
      if (t.toca(p, radio, e.ex, e.ey)) {
        _borrados.add(t);
        _capa.value++;
      }
    }
  }

  Future<void> _borrarZona() async {
    final (a, b) = _zona!;
    final p = Path()..addRect(Rect.fromPoints(a, b));
    final l = [for (final t in anotaciones.dePagina(pagina)) if (t.enLazo(p)) t];
    if ((lienzo.aPantalla(a) - lienzo.aPantalla(b)).distance > 12) {
      if (l.isEmpty) {
        _avisoCorto('Ahí no hay nada anotado.');
      } else {
        // El recuadro sigue a la vista mientras se pregunta.
        final si = await _confirmar(l.length == 1 ? '¿Borrar lo que hay en esa zona?' : '¿Borrar las ${l.length} anotaciones de esa zona?',
            'La partitura no se toca. Puedes recuperarlo con Deshacer.', 'Borrar');
        if (si) _hacer(() => anotaciones.quitar(l));
      }
    }
    if (!mounted) return;
    _zona = null;
    _vivo.value++;
  }

  // ---- Seleccionar, mover y estirar -----------------------------------------

  /// Con una herramienta de poner cosas, solo se coge lo que es como lo suyo.
  bool _deLaHerramienta(Trazo t) => switch (herramienta) {
        Herramienta.texto => t.texto != null,
        Herramienta.sellos => t.sello != null,
        Herramienta.figuras => t.forma != null && t.sello == null && t.destino == null,
        _ => true,
      };

  Trazo? _tocado(Offset pantalla) {
    final e = lienzo.encaje!, p = lienzo.aPagina(pantalla);
    for (final t in anotaciones.dePagina(pagina).toList().reversed) {
      if (!_deLaHerramienta(t)) continue;
      final radio = 14 / lienzo.zoom.z + (t.texto == null ? t.grosor * (e.ex + e.ey) / 4 : 0);
      if (t.toca(p, radio, e.ex, e.ey)) return t;
    }
    return null;
  }

  static Rect limitesDe(Iterable<Trazo> l) => l.map((t) => t.ocupa).reduce((a, b) => a.expandToInclude(b));
  static List<Offset> _esquinas(Rect r) => [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight];

  bool _escribeCon(PointerEvent e) =>
      _esLapiz(e.kind) ||
      (e.kind == PointerDeviceKind.touch && dedoEscribe) ||
      (e.kind == PointerDeviceKind.mouse && e.buttons & kPrimaryMouseButton != 0);

  void _bajaSeleccion(PointerDownEvent e) {
    if (e.kind == PointerDeviceKind.mouse && e.buttons & kPrimaryMouseButton == 0) return;
    if (grupo.isNotEmpty) {
      final r = limitesDe(grupo), p = lienzo.aPagina(e.localPosition);
      int? cual;
      var cerca = 26.0;
      for (final (i, q) in _esquinas(r).indexed) {
        final d = (lienzo.aPantalla(q) - e.localPosition).distance;
        if (d < cerca) (cual, cerca) = (i, d);
      }
      if ((mangoGiro(lienzo, _esquinas(r), _pantalla.height).$2 - e.localPosition).distance < cerca) cual = _Arrastre.mango;
      if (cual != null || r.contains(p)) {
        _punteroVivo = e.pointer;
        _arrastreGrupo = _ArrastreGrupo(grupo, cual, p);
        return;
      }
    }
    final s = seleccion;
    int? tirador;
    if (s != null) {
      var cerca = 26.0;
      for (final (i, p) in tiradores(s).indexed) {
        final d = (lienzo.aPantalla(p) - e.localPosition).distance;
        if (d < cerca) (tirador, cerca) = (i, d);
      }
      if (s.sePuedeGirar && (mangoGiro(lienzo, s.esquinas, _pantalla.height).$2 - e.localPosition).distance < cerca) tirador = _Arrastre.mango;
    }
    final t = tirador != null ? s : _tocado(e.localPosition);
    if (t == null) {
      if (_haySeleccion) setState(() => seleccion = null);
      // Rodear varias cosas. Si el dedo no escribe, arrastrar mueve la hoja.
      if (herramienta == Herramienta.seleccionar && _escribeCon(e)) {
        _punteroVivo = e.pointer;
        _lazo = [lienzo.aPagina(e.localPosition)];
      }
      return;
    }
    _punteroVivo = e.pointer;
    _arrastre = _Arrastre(t, tirador, lienzo.aPagina(e.localPosition), s == t);
    setState(() => seleccion = t);
  }

  /// Cuánto se gira al llevar el mango de [desde] a [p]. Cerca de los 45°, los 90°… se queda justo ahí.
  static double _angulo(Offset desde, Offset p, Offset centro, double tenia) {
    final a = tenia + (p - centro).direction - (desde - centro).direction, paso = math.pi / 4, r = (a / paso).roundToDouble() * paso;
    return ((a - r).abs() < 0.07 ? r : a) - tenia;
  }

  /// [n], con el punto [fijo] de [antes] (sin girar) donde estaba: al cambiar de tamaño cambia el centro del giro.
  static Trazo _fijar(Trazo n, Trazo antes, Offset fijo) {
    if (antes.giro == 0) return n;
    final d = girar(fijo, antes.limites.center, antes.giro) - girar(fijo, n.limites.center, n.giro);
    return n.copia(mover: (o) => o + d, id: n.id);
  }

  Trazo _arrastrado(_Arrastre a, Offset p) {
    final t = a.original, i = a.tirador;
    if (i == null) return t.copia(mover: (o) => o + (p - a.desde));
    if (i == _Arrastre.mango) return t.girado(_angulo(a.desde, p, t.limites.center, t.giro), t.limites.center);
    if (t.giro != 0) {
      // Como si estuviera derecho, y sin que se mueva la esquina de enfrente.
      final m = t.limites.center, recto = _Arrastre(t.copia(giro: 0), i, girar(a.desde, m, -t.giro), true);
      final fijo = t.texto != null ? t.limites.topLeft : tiradores(recto.original)[3 - i];
      return _fijar(_arrastrado(recto, girar(p, m, -t.giro)).copia(giro: t.giro), t, fijo);
    }
    if (t.texto != null) {
      if (i == 0) return medir(t.copia(ancho: math.max(t.grosor * 2, p.dx - t.puntos.first.dx)));
      // Por la esquina crece también la letra.
      final f = t.puntos.first, d = Offset(t.ancho, t.alto), q = p - f;
      final k = ((q.dx * d.dx + q.dy * d.dy) / d.distanceSquared).clamp(6 * _unidad / t.grosor, 72 * _unidad / t.grosor);
      return medir(t.copia(ancho: t.ancho * k, grosor: t.grosor * k));
    }
    if (t.esRecta) {
      final otro = t.puntos[1 - i], q = enderezar(otro, p, 4);
      return t.copia(mover: (o) => o == t.puntos[i] ? q : o);
    }
    final l = tiradores(t), fijo = l[3 - i], c = l[i];
    double e(double x, double de, double a) => (a - de).abs() < 0.01 ? 1 : (x - de) / (a - de);
    if (t.sello != null || t.destino != null) {
      // Un signo no se deforma: crece entero.
      final k = math.max(e(p.dx, fijo.dx, c.dx), e(p.dy, fijo.dy, c.dy)).clamp(1.5 * _unidad / t.grosor, 60 * _unidad / t.grosor);
      return t.copia(grosor: t.grosor * k, mover: (o) => fijo + (o - fijo) * k);
    }
    final sx = e(p.dx, fijo.dx, c.dx), sy = e(p.dy, fijo.dy, c.dy);
    return t.copia(mover: (o) => fijo + Offset((o.dx - fijo.dx) * sx, (o.dy - fijo.dy) * sy));
  }

  List<Trazo> _grupoArrastrado(_ArrastreGrupo a, Offset p) {
    final i = a.tirador;
    if (i == null) return [for (final t in a.originales) t.copia(mover: (o) => o + (p - a.desde))];
    if (i == _Arrastre.mango) {
      final m = limitesDe(a.originales).center, g = _angulo(a.desde, p, m, 0);
      return [for (final t in a.originales) t.girado(g, m)];
    }
    // Crece todo por igual, también los grosores.
    final l = _esquinas(limitesDe(a.originales)), fijo = l[3 - i], c = l[i];
    final antes = (c - fijo).distance;
    final k = antes < 0.5 ? 1.0 : ((p - fijo).distance / antes).clamp(0.2, 6.0);
    return [
      for (final t in a.originales)
        // El alto, también: del centro depende el sitio de lo girado.
        t.copia(grosor: t.grosor * k, ancho: t.ancho * k, alto: t.alto * k, mover: (o) => fijo + (o - fijo) * k),
    ];
  }

  void _finLazo() {
    final l = _lazo!;
    _lazo = null;
    if (l.length < 3) return;
    final c = Path()..addPolygon(l, true);
    final dentro = [for (final t in anotaciones.dePagina(pagina)) if (t.enLazo(c)) t];
    seleccion = dentro.length == 1 ? dentro.single : null;
    if (dentro.length > 1) grupo = dentro;
  }

  /// Cambia algo de lo seleccionado (o del texto que se escribe).
  void _retocar(Trazo Function(Trazo) f) {
    if (_edicion case final x?) {
      setState(() => x.borrador = f(x.borrador));
      _textoVivo.value++;
    } else if (grupo.isNotEmpty) {
      _cambiarGrupo([for (final t in grupo) _medido(t, f(t))]);
    } else if (seleccion case final s?) {
      final n = _medido(s, f(s));
      _hacer(() {
        anotaciones.cambiar(s, n);
        seleccion = n;
      });
    }
  }

  static Trazo _medido(Trazo antes, Trazo n) => n.texto == null ? n : _fijar(medir(n), antes, antes.limites.topLeft);

  void _cambiarGrupo(List<Trazo> n) {
    final antes = grupo;
    _hacer(() {
      anotaciones.cambiarVarios(antes, n);
      grupo = n;
    });
  }

  List<Trazo> get _elegidas => _seleccion != null ? [_seleccion!] : grupo;

  void _duplicar() => _ponerCopias(_elegidas, const Offset(14, 14) * _unidad);

  void _ponerCopias(List<Trazo> l, Offset d) {
    // Que no caigan fuera de la hoja.
    final r = limitesDe(l).shift(d), z = _doc!.tamano(pagina);
    double dentro(double desde, double hasta, double max) => desde < 0 ? -desde : hasta > max ? math.max(-desde, max - hasta) : 0;
    final o = d + Offset(dentro(r.left, r.right, z.width), dentro(r.top, r.bottom, z.height));
    final n = [for (final t in l) t.copia(pagina: pagina, mover: (p) => p + o)];
    _hacer(() {
      anotaciones.cambiarVarios(const [], n);
      seleccion = n.length == 1 ? n.single : null;
      if (n.length > 1) grupo = n;
    });
  }

  void _copiar() {
    final l = _elegidas;
    setState(() {
      _copiados = l;
      seleccion = null;
      herramienta = Herramienta.seleccionar;
    });
  }

  /// En la misma página, un poco corridas; en otra, donde estaban.
  void _pegar() => _ponerCopias(_copiados, _copiados.first.pagina == pagina ? const Offset(14, 14) * _unidad : Offset.zero);

  Future<void> _eliminarSeleccion() async {
    final l = _elegidas;
    if (l.isEmpty) return;
    if (await _confirmar(l.length == 1 ? '¿Eliminar lo seleccionado?' : '¿Eliminar las ${l.length} anotaciones seleccionadas?',
            'Puedes recuperarlo con Deshacer.', 'Eliminar') &&
        listEquals(_elegidas, l)) {
      _hacer(() {
        anotaciones.quitar(l);
        seleccion = null;
      });
    }
  }

  // ---- Cajas de texto -------------------------------------------------------

  void _nuevoTexto(Offset pantalla) {
    final u = utiles, o = lienzo.encaje!.origen, m = _unidad;
    // Dentro del papel: fuera se perdería al guardar.
    final alto = u.tamano * m * interlineado;
    final q = lienzo.aPagina(pantalla), p = Offset(q.dx, q.dy.clamp(o.top + alto / 2, math.max(o.top + alto / 2, o.bottom - alto / 2)));
    // Cerca del borde se corre a la izquierda para que quepa algo.
    final x = math.max(o.left, math.min(p.dx, o.right - 90 * m));
    final t = Trazo(
      pagina: pagina,
      color: u.letra,
      grosor: u.tamano * m,
      texto: '',
      fuente: u.fuente,
      negrita: u.negrita,
      cursiva: u.cursiva,
      ancho: math.min(240 * m, o.right - x),
      marco: _marcoNuevo,
      marcoOval: utiles.marcoOval,
    )..anadir(Offset(x, p.dy - u.tamano * m * interlineado / 2), 0.5);
    _abrirTexto(_Edicion(null, t));
  }

  void _escribir(Trazo t) =>
      _abrirTexto(_Edicion(t, t.giro != 0 ? t : ensanchar(t, math.min(240 * _unidad, lienzo.encaje!.origen.right - t.puntos.first.dx))));

  void _abrirTexto(_Edicion x) {
    _terminarTexto();
    x.control.addListener(() => _textoVivo.value++);
    setState(() {
      _edicion = x;
      seleccion = null;
      _menu = null;
    });
    _capa.value++;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_edicion == x) x.foco.requestFocus();
    });
  }

  void _terminarTexto() {
    final x = _edicion;
    if (x == null) return;
    // Si solo cambia la caja, no se ha cambiado nada.
    String deTexto(Trazo t) => '${t.json()..remove('i')..remove('w')..remove('h')}';
    final o = x.original, m = medir(cenir(x.borrador.copia(texto: x.control.text.trimRight())));
    final n = o == null ? m : _fijar(m, o, o.limites.topLeft), vacio = n.texto!.trim().isEmpty;
    _hacer(() {
      _edicion = null;
      seleccion = vacio ? null : n;
      if (o == null) {
        if (!vacio) anotaciones.poner(n);
      } else if (vacio) {
        anotaciones.quitar([o]);
      } else if (deTexto(o) != deTexto(n)) {
        anotaciones.cambiar(o, n);
      } else {
        seleccion = o;
      }
    });
    _foco.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      x.control.dispose();
      x.foco.dispose();
    });
  }

  void _senal(PointerSignalEvent e) {
    if (e is PointerScrollEvent) {
      if (HardwareKeyboard.instance.isControlPressed) {
        _zoom(math.exp(-e.scrollDelta.dy / 300), e.localPosition);
      } else if (lienzo.zoom.z > 1.01 && !_aTodoAncho) {
        _mover(-e.scrollDelta);
      } else if (_aLoLargo) {
        final antes = lienzo.zoom.d;
        _mover(Offset(0, -e.scrollDelta.dy));
        if (lienzo.zoom.d == antes && e.scrollDelta.dy.abs() > 20) pasar(e.scrollDelta.dy > 0 ? 1 : -1);
      } else if (e.scrollDelta.dy.abs() > 20) {
        pasar(e.scrollDelta.dy > 0 ? 1 : -1);
      }
    } else if (e is PointerScaleEvent) {
      _zoom(e.scale, e.localPosition);
    }
  }

  /// Dónde estaba la página al apoyar el dedo: si al bajar no se mueve, es que ya está al final.
  Offset _alApoyar = Offset.zero;

  double _escalaPanel = 1;
  void _panelTactil(PointerPanZoomUpdateEvent e) {
    if (lienzo.zoom.z > 1.01 || _aLoLargo) _mover(e.localPanDelta);
    if (e.scale != _escalaPanel) _zoom(e.scale / _escalaPanel, e.localPosition);
    _escalaPanel = e.scale;
  }

  /// Teclado y pedales Bluetooth, que funcionan como un teclado.
  KeyEventResult _tecla(FocusNode n, KeyEvent e) {
    final k = e.logicalKey, pedales = widget.ajustes?.pedales ?? const Pedales();
    if (e is! KeyDownEvent) return pedales.aprendida(k) && _edicion == null ? KeyEventResult.handled : KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.escape && (_menu != null || _edicion != null || _haySeleccion)) {
      _atras();
      return KeyEventResult.handled;
    }
    // Las teclas son para el texto.
    if (_edicion != null) return KeyEventResult.ignored;
    if (_haySeleccion && k == LogicalKeyboardKey.delete) {
      _eliminarSeleccion();
      return KeyEventResult.handled;
    }
    if (pedales.accion(k) case final a? when !HardwareKeyboard.instance.isControlPressed) {
      _hace(a);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyM && !HardwareKeyboard.instance.isControlPressed) {
      _alternarMetronomo();
      return KeyEventResult.handled;
    }
    if (enConcierto && HardwareKeyboard.instance.isControlPressed) return KeyEventResult.handled;
    if (HardwareKeyboard.instance.isControlPressed) {
      if (k == LogicalKeyboardKey.keyC && _haySeleccion) {
        _copiar();
      } else if (k == LogicalKeyboardKey.keyV && anotar && _copiados.isNotEmpty) {
        _pegar();
      } else if (k == LogicalKeyboardKey.keyZ) {
        _deshacer();
      } else if (k == LogicalKeyboardKey.keyY) {
        _rehacer();
      } else if (k == LogicalKeyboardKey.add || k == LogicalKeyboardKey.numpadAdd || k == LogicalKeyboardKey.equal) {
        _zoomCentro(1.25);
      } else if (k == LogicalKeyboardKey.minus || k == LogicalKeyboardKey.numpadSubtract) {
        _zoomCentro(0.8);
      } else if (k == LogicalKeyboardKey.digit0 || k == LogicalKeyboardKey.numpad0) {
        _ajustar();
      } else if (k == LogicalKeyboardKey.keyS) {
        _guardar(como: HardwareKeyboard.instance.isShiftPressed);
      } else if (k == LogicalKeyboardKey.keyO) {
        _abrir();
      } else if (k == LogicalKeyboardKey.keyP) {
        _imprimir();
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape) {
      _salir();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Cierra lo último que se ha abierto. false si no hay nada.
  bool _atras() {
    if (_menu != null) {
      setState(() => _menu = null);
    } else if (_edicion != null) {
      _terminarTexto();
    } else if (_haySeleccion) {
      setState(() => seleccion = null);
    } else if (_salto != null) {
      setState(() => _salto = null);
      _capa.value++;
    } else if (completa) {
      _pantallaCompleta(false);
    } else {
      return false;
    }
    return true;
  }

  void _deshacer() {
    _terminarTexto();
    seleccion = null;
    _hacer(anotaciones.deshacer);
  }

  void _rehacer() {
    _terminarTexto();
    seleccion = null;
    _hacer(anotaciones.rehacer);
  }

  void _hacer(VoidCallback f) {
    setState(f);
    _capa.value++;
  }

  Future<void> _borrarPagina() async {
    _terminarTexto();
    final todas = anotaciones.todos, l = anotaciones.dePagina(pagina).toList();
    if (todas.isEmpty) return;
    // Si solo las hay en esta página, no hay nada que elegir.
    final hay = todas.length > l.length;
    final cuales = await dialogo<List<Trazo>>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(hay ? '¿Qué anotaciones borro?' : '¿Borrar las anotaciones de esta página?'),
        content: Text('${l.isEmpty ? 'En la página ${pagina + 1} no hay ninguna' : 'En la página ${pagina + 1} hay ${l.length}'}'
            '${hay ? ', y en toda la partitura, ${todas.length}' : ''}. Puedes recuperarlas con Deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          if (hay && l.isNotEmpty) OutlinedButton(onPressed: () => Navigator.pop(c, l), child: const Text('Las de esta página')),
          FilledButton(onPressed: () => Navigator.pop(c, todas), child: Text(hay ? 'Las de toda la partitura' : 'Borrar')),
        ],
      ),
    );
    if (cuales != null && mounted) {
      _hacer(() {
        anotaciones.quitar(cuales);
        seleccion = null;
      });
    }
  }

  // ---- Pantalla -------------------------------------------------------------

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !anotaciones.sinGuardar && _menu == null && _edicion == null && !_haySeleccion && _salto == null && !enConcierto && !completa,
        onPopInvokedWithResult: (salio, _) {
          if (!salio && !_atras()) _salir();
        },
        child: _pantallaEntera(),
      );

  static const _fondo = Color(0xff2b2f2e);

  Widget _pantallaEntera() => Scaffold(
        backgroundColor: _fondo,
        // El teclado no encoge la hoja: ya se sube la caja que se escribe.
        resizeToAvoidBottomInset: false,
        body: Stack(fit: StackFit.expand, children: [_cuerpo(), if (completa) ?_botonEnFranja()]),
      );

  /// El trozo de pantalla junto a la cámara. null: no lo hay, o están los menús.
  Franja? get _franja {
    if (!completa && !enConcierto || _pantalla.isEmpty) return null;
    final m = MediaQuery.of(context);
    return Franja.de(_pantalla, m.padding, [
      for (final f in m.displayFeatures)
        if (f.type == ui.DisplayFeatureType.cutout) f.bounds
    ]);
  }

  static const _anchoBoton = 48.0;

  Widget? _botonEnFranja() {
    final f = _franja;
    if (f == null) return null;
    final b = MediaQuery.paddingOf(context), t = f.acostada ? f.tramos.last : f.tramos.first;
    final r = f.acostada ? Rect.fromLTRB(t.right - _anchoBoton, t.top, t.right, t.bottom) : Rect.fromLTRB(t.left, t.top, t.right, t.top + _anchoBoton);
    return Positioned.fromRect(
      rect: r.translate(b.left, b.top),
      child: Tooltip(
        message: 'Enseñar los menús',
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () => _pantallaCompleta(false),
            child: const Center(child: FittedBox(child: Icon(Icons.fullscreen_exit, color: Colors.white, size: 24))),
          ),
        ),
      ),
    );
  }

  /// Si en ese trozo de la pantalla hay algo impreso o anotado.
  bool _tapa(Rect r) {
    final e = lienzo.encaje, doc = _doc, p = _mostrada.$1;
    if (e == null || doc == null || p < 0) return false;
    final z = Rect.fromPoints(lienzo.aPagina(r.topLeft), lienzo.aPagina(r.bottomRight)).intersect(e.origen);
    if (z.width <= 0 || z.height <= 0) return false;
    final t = doc.tamano(p);
    return _analisis.hayTinta(Rect.fromLTRB(z.left / t.width, z.top / t.height, z.right / t.width, z.bottom / t.height)) ||
        anotaciones.dePagina(p).any((x) => x.ocupa.overlaps(z));
  }

  final _desde = DateTime.now();

  /// El número de la página y el reloj del concierto, donde no tapen la música: junto a la cámara o en el hueco más cercano. Si no lo
  /// hay, casi transparentes. No se guardan ni se imprimen.
  List<Widget> _encima() {
    final s = _pantalla, est = _estiloNumero, f = est.apartar ? _franja : null;
    if (s.isEmpty) return const [];
    final l = <Widget>[], ocupado = <Rect>[];
    if (completa && f == null) ocupado.add(Rect.fromLTRB(s.width - 54, 0, s.width, 54));
    if (widget.metronomo?.suena ?? false) ocupado.add(Rect.fromLTRB(s.width - (completa ? 220 : 170), 0, s.width, 50));
    bool libre(Rect r) => !ocupado.any(r.overlaps) && !_tapa(r.inflate(1));
    // Moviendo la hoja ampliada no va saltando de un sitio a otro.
    final quieta = lienzo.zoom.ajustado && modo != ModoVista.ancho;
    void pon(Rect sitio, Widget w) {
      final cabe = libre(sitio), otro = cabe || !est.apartar || !quieta ? null : huecoCerca(s, sitio, libre), r = otro ?? sitio;
      ocupado.add(r);
      l.add(Positioned.fromRect(rect: r, child: Opacity(opacity: cabe || otro != null || !est.apartar ? 1 : 0.4, child: FittedBox(fit: BoxFit.scaleDown, child: w))));
    }

    void enTramo(Rect t, Alignment a, Widget w) => l.add(Positioned.fromRect(
        rect: t.deflate(2), child: Align(alignment: a, child: RotatedBox(quarterTurns: f!.acostada || w is NumeroPagina ? 0 : 3, child: FittedBox(fit: BoxFit.scaleDown, child: w)))));

    final texto = _paginasAbajo && _barra ? null : _textoNumero();
    final conReloj = enConcierto && _opConcierto.reloj != RelojConcierto.no;
    RelojDeConcierto reloj(int? trozo) => RelojDeConcierto(
        key: ValueKey('reloj$trozo'), todo: _opConcierto.reloj == RelojConcierto.todo, aqui: _desde, desde: widget.empezo?.call(), quedan: widget.quedan, trozo: trozo);
    if (f != null) {
      var [a, b] = f.tramos;
      if (completa) f.acostada ? b = Rect.fromLTRB(b.left, b.top, b.right - _anchoBoton, b.bottom) : a = Rect.fromLTRB(a.left, a.top + _anchoBoton, a.right, a.bottom);
      if (texto != null) {
        final n = NumeroPagina(texto, est, apilado: !f.acostada), mn = n.medida(context);
        final enA = !conReloj && (f.acostada ? est.sitio % 3 == 0 : est.sitio < 3);
        enTramo(enA ? a : b, f.acostada ? (enA ? Alignment.centerLeft : Alignment.centerRight) : (enA ? Alignment.topCenter : Alignment.bottomCenter), n);
        // Lo que ocupa, para el reloj.
        final k = f.acostada ? mn.width * math.min(1, f.zona.height / mn.height) + 8 : mn.height * 2;
        b = f.acostada ? Rect.fromLTRB(b.left, b.top, b.right - k, b.bottom) : Rect.fromLTRB(b.left, b.top, b.right, b.bottom - k);
      }
      if (conReloj) {
        enTramo(a, f.acostada ? Alignment.centerLeft : Alignment.bottomCenter, reloj(0));
        enTramo(b, f.acostada ? Alignment.centerLeft : Alignment.topCenter, reloj(1));
      }
      return l;
    }
    if (conReloj) {
      (Rect, Widget) medido(int? trozo) {
        final w = reloj(trozo), m = medirTexto(context, w.texto, RelojDeConcierto.estilo), x = math.min(m.width + 22, s.width - 16);
        return (Rect.fromLTWH((s.width - x) / 2, 6, x, m.height + 8), w);
      }

      var (r, w) = medido(null);
      // Si entero no cabe sin tapar, solo lo que queda o solo la hora.
      if (est.apartar && quieta && !libre(r) && huecoCerca(s, r, libre) == null) {
        for (final k in [if (_opConcierto.reloj == RelojConcierto.todo && widget.quedan != null) 1, 0]) {
          final (r2, w2) = medido(k);
          if (libre(r2) || huecoCerca(s, r2, libre) != null) {
            (r, w) = (r2, w2);
            break;
          }
        }
      }
      pon(r, w);
    }
    if (texto != null) {
      final n = NumeroPagina(texto, est), m = n.medida(context), zona = Rect.fromLTRB(8, 6, s.width - 8, s.height - 6);
      var r = est.lugar.inscribe(m, zona);
      // Arriba a la derecha pueden estar el botón de los menús y el metrónomo.
      if (est.sitio == 2 && ocupado.any(r.overlaps)) r = r.translate(0, 50);
      pon(r, n);
    }
    return l;
  }

  Widget _cuerpo() => SafeArea(
          maintainBottomViewPadding: true,
          child: Focus(
            focusNode: _foco,
            autofocus: true,
            onKeyEvent: _tecla,
            child: Column(children: [
              if ((_barra || anotar) && !enConcierto) _barraArriba(),
              if (anotar) _barraAnotar(),
              Expanded(
                child: Stack(children: [
                  Positioned.fill(child: _hoja()),
                  if (enLetra)
                    Positioned.fill(
                      child: _conPapel(ModoLetra(
                        versos: widget.versos!,
                        mando: mandoLetra,
                        tamano: vistaLetra.tamano,
                        tono: vistaLetra.tono,
                        conAcordes: vistaLetra.conAcordes,
                        ritmo: vistaLetra.ritmo,
                        animar: _conAnimacion,
                        alTocar: _tocar,
                        alMantener: (p) {
                          if (enConcierto && _enElCentro(p.dx)) _bloquear(false);
                        },
                        alCambiarTamano: (t) => ponerLetra(vistaLetra.con(tamano: t)),
                      )),
                    ),
                  if (enLetra)
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: BajarSola(mando: mandoLetra, ritmo: vistaLetra.ritmo, alCambiar: (n) => ponerLetra(vistaLetra.con(ritmo: n))),
                    ),
                  if (_haySeleccion && _edicion == null && _menu == null)
                    Positioned(top: 6, left: 0, right: 0, child: Center(child: Movible(child: _barraSeleccion())))
                  else if (anotar && _copiados.isNotEmpty && herramienta == Herramienta.seleccionar && _menu == null)
                    Positioned(top: 6, left: 0, right: 0, child: Center(child: Movible(child: _barraPegar()))),
                  if (anotar && !utiles.avisado && _edicion == null)
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 16,
                      child: IgnorePointer(
                        child: Center(
                          child: Card(
                            color: Theme.of(context).colorScheme.inverseSurface,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              child: Text('Mantén pulsada una herramienta para elegir antes su color, grosor, figura o signo.',
                                  textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.onInverseSurface)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (widget.metronomo case final m? when _menu != _Menu.metronomo)
                    Positioned(top: 6, right: completa && _franja == null ? 54 : 6, child: _pastilla(m)),
                  if (completa && _franja == null)
                    Positioned(
                      top: 4,
                      right: 4,
                      child: ListenableBuilder(
                        listenable: lienzo,
                        builder: (context, _) => BotonMenus(
                            tapa: enLetra || _tapa(Rect.fromLTWH(_pantalla.width - 48, 8, 40, 40)), alTocar: () => _pantallaCompleta(false)),
                      ),
                    ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ListenableBuilder(
                          listenable: Listenable.merge([lienzo, _capa, widget.metronomo]),
                          builder: (context, _) => Stack(clipBehavior: Clip.none, children: _encima())),
                    ),
                  ),
                  if (_doc case final d? when _paginasAbajo && _barra && !anotar && !enConcierto && !enLetra && _menu == null && d.paginas > 1)
                    Positioned.fill(
                      child: BarraPaginas(
                        doc: d,
                        pagina: pagina,
                        filtro: papel.filtro,
                        alTocar: _sacarPaginas,
                        alIr: (p) {
                          _sacarPaginas();
                          if (p != pagina) _irA((p, _quiereMitades ? 1 : 0));
                        },
                      ),
                    ),
                  if (_verZonas && enConcierto)
                    Positioned.fill(
                        child: AvisoZonas(widget.ajustes?.zonas ?? const Zonas(), lado: _opConcierto.lado, alAcabar: () => setState(() => _verZonas = false))),
                  if (_salto != null)
                    Positioned(top: 6, left: 8, right: 8, child: Center(child: _barraSalto())),
                  if (_verPanel)
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 8,
                      child: IgnorePointer(child: Align(alignment: Alignment.bottomLeft, child: _panelLapiz())),
                    ),
                  if (_menu != null) ...[
                    // Tocar fuera cierra el menú y no hace nada más.
                    Positioned.fill(
                      child: Listener(
                        key: const ValueKey('fuera'),
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: (_) => setState(() => _menu = null),
                      ),
                    ),
                    Positioned(
                      left: 8,
                      right: 8,
                      top: 4,
                      bottom: 8 + MediaQuery.viewInsetsOf(context).bottom,
                      child: Align(
                        // Vista deja la hoja a la vista para ver lo que cambia: debajo con el aparato derecho y a un lado si está tumbado.
                        alignment: _menu != _Menu.vista
                            ? Alignment.topCenter
                            : MediaQuery.orientationOf(context) == Orientation.portrait
                                ? Alignment.bottomCenter
                                : Alignment.topRight,
                        child: KeyedSubtree(
                          key: ValueKey(_menu),
                          child: switch (_menu!) {
                            _Menu.ir => _panelIr(),
                            _Menu.vista => _panelVista(),
                            _Menu.opciones => _panelOpciones(),
                            _Menu.metronomo => _panelMetronomo(),
                          },
                        ),
                      ),
                    ),
                  ],
                ]),
              ),
            ]),
          ),
      );

  VerNumero get _verNumero => widget.ajustes?.verNumero ?? VerNumero.siFalta;

  EstiloNumero get _estiloNumero => widget.ajustes?.estiloNumero ?? const EstiloNumero();

  /// Lo que pone el número de la página. null: no se enseña.
  String? _textoNumero() {
    final e = lienzo.encaje, doc = _doc;
    if (doc == null || _verNumero == VerNumero.nunca || _verPanel || enLetra) return null;
    var (p, m) = _mostrada;
    if (e == null || p < 0) {
      // Recién abierta: sale ya, sin esperar a que se dibuje la hoja.
      if (_verNumero != VerNumero.siempre && !widget.sinNumero) return null;
      (p, m) = (pagina, mitad);
    } else if (_verNumero == VerNumero.siFalta) {
      // El impreso se ve: no hace falta otro.
      if (_analisis.numero case final n?) {
        final t = doc.tamano(p);
        if (e.origen.contains(Offset(n.center.dx * t.width, n.center.dy * t.height))) return null;
      }
    }
    return p >= doc.paginas ? null : _estiloNumero.texto(p, doc.paginas, m);
  }

  Widget _hoja() => LayoutBuilder(builder: (context, c) {
        _medidas(c.biggest, MediaQuery.devicePixelRatioOf(context));
        return ListenableBuilder(
          listenable: _textoVivo,
          builder: (context, hoja) => ClipRect(
              child: Transform.translate(offset: Offset(0, -_subida(context, c.maxHeight)), child: hoja)),
          child: _hojaTocable(),
        );
      });

  /// Lo que hay que subir la hoja para que el teclado no tape lo que se escribe.
  double _subida(BuildContext context, double alto) {
    final x = _edicion;
    if (x == null || lienzo.encaje == null) return 0;
    final m = MediaQuery.of(context);
    final teclado = math.max(0.0, m.viewInsets.bottom - m.viewPadding.bottom);
    if (teclado == 0) return 0;
    return math.max(0, lienzo.aPantalla(x.trazo.limites.bottomLeft).dy + 20 - (alto - teclado));
  }

  /// De día, sepia o de noche. Solo cambia lo que se ve.
  Widget _conPapel(Widget w) => switch (papel.filtro) { final f? => ColorFiltered(colorFilter: f, child: w), _ => w };

  Widget _hojaTocable() => Stack(fit: StackFit.expand, children: [
        MouseRegion(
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
              RepaintBoundary(child: _conPapel(CustomPaint(size: Size.infinite, painter: PintorHoja(lienzo)))),
              RepaintBoundary(
                child: _conPapel(CustomPaint(
                  size: Size.infinite,
                  painter: PintorTrazos(
                      lienzo, () => [...anotaciones.dePagina(_mostrada.$1), for (final l in _cortes.values) ...l, if (_salto?.boton case final b? when b.pagina == _mostrada.$1) b].where((t) =>
                          !_borrados.contains(t) &&
                          !_cortes.containsKey(t) &&
                          !(_arrastreGrupo != null && _arrastreGrupo!.movido && _arrastreGrupo!.originales.contains(t)) &&
                          t != _edicion?.original &&
                          !(_arrastre != null && _arrastre!.movido && t == _arrastre!.original)),
                      repintar: Listenable.merge([lienzo, _capa])),
                )),
              ),
              RepaintBoundary(
                child: _conPapel(CustomPaint(
                  size: Size.infinite,
                  painter: PintorTrazos(
                      lienzo,
                      () => [
                            if (trazoVivo case final t?) t,
                            if (_arrastre case final a? when a.movido) a.actual,
                            if (_arrastreGrupo case final a? when a.movido) ...a.actuales,
                          ],
                      repintar: Listenable.merge([lienzo, _vivo])),
                )),
              ),
              if (seleccion case final s? when _edicion == null)
                IgnorePointer(
                  child: CustomPaint(
                    painter: PintorSeleccion(lienzo, () => _arrastre?.actual ?? s,
                        color: Theme.of(context).colorScheme.primary, repintar: Listenable.merge([lienzo, _vivo])),
                  ),
                ),
              if (anotar)
                IgnorePointer(
                  child: CustomPaint(
                    painter: PintorGestos(lienzo,
                        lazo: () => _lazo,
                        girando: () => _arrastreGrupo?.tirador == _Arrastre.mango,
                        zona: () => _zona == null ? null : Rect.fromPoints(_zona!.$1, _zona!.$2),
                        goma: () => _goma == null ? null : (_goma!, _radioGoma),
                        grupo: () => grupo.isEmpty ? null : limitesDe(_arrastreGrupo?.actuales ?? grupo),
                        color: Theme.of(context).colorScheme.primary,
                        repintar: Listenable.merge([lienzo, _vivo])),
                  ),
                ),
              if (_aro case final o?)
                IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey(o),
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 1600),
                    onEnd: () => setState(() => _aro = null),
                    builder: (context, v, _) => CustomPaint(
                        painter: PintorAro(lienzo, o, v, Theme.of(context).colorScheme.primary)),
                  ),
                ),
              if (_giro case final g?)
                IgnorePointer(
                  child: RepaintBoundary(child: CustomPaint(painter: PintorGiro(g, _avance, utiles.paso, reverso: papel.reverso))),
                ),
            ]),
          ),
        ),
        if (_edicion case final x?)
          ListenableBuilder(
            listenable: Listenable.merge([lienzo, _textoVivo]),
            builder: (context, _) => _cajaTexto(context, x),
          ),
      ]);

  /// Se escribe en la propia hoja, con el tamaño y los renglones que tendrá.
  Widget _cajaTexto(BuildContext context, _Edicion x) {
    final e = lienzo.encaje;
    if (e == null) return const SizedBox();
    final z = lienzo.zoom.z, sx = e.ex * z, sy = e.ey * z;
    final t = x.trazo, l = t.limites;
    final a = lienzo.aPantalla(l.topLeft), b = lienzo.aPantalla(l.bottomRight);
    final tinta = Theme.of(context).colorScheme.primary;
    final cursor = 1.6 / sx;
    Widget asa(Offset p, IconData i, String que, void Function(Offset) f) => Positioned(
          left: p.dx - 18,
          top: p.dy - 18,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (d) {
              x.borrador = medir(x.borrador);
              f(Offset(d.delta.dx / sx, d.delta.dy / sy));
              _textoVivo.value++;
            },
            child: Semantics(
              label: que,
              child: Container(
                key: ValueKey(que),
                width: 36,
                height: 36,
                alignment: Alignment.center,
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(color: tinta, shape: BoxShape.circle),
                  child: Icon(i, size: 18, color: Theme.of(context).colorScheme.onPrimary),
                ),
              ),
            ),
          ),
        );
    return Stack(children: [
      Positioned.fromRect(
        rect: Rect.fromPoints(a, b).inflate(3),
        child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: tinta, width: 1.4)))),
      ),
      Positioned(
        left: a.dx,
        top: a.dy,
        child: Transform(
          transform: Matrix4.diagonal3Values(sx, sy, 1),
          child: SizedBox(
            // El campo se guarda sitio para el cursor.
            width: t.ancho + cursor + 1,
            child: TextField(
              controller: x.control,
              focusNode: x.foco,
              maxLines: null,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
              style: estiloDe(t),
              strutStyle: StrutStyle.fromTextStyle(estiloDe(t), forceStrutHeight: true),
              cursorWidth: cursor,
              cursorColor: tinta,
              decoration: const InputDecoration.collapsed(hintText: null),
              inputFormatters: [SoloEscribibles()],
              // Solo lo de escribir: lo que añaden otras aplicaciones tapa media partitura.
              contextMenuBuilder: (_, e) => AdaptiveTextSelectionToolbar.buttonItems(anchors: e.contextMenuAnchors, buttonItems: [
                for (final b in e.contextMenuButtonItems)
                  if (const {ContextMenuButtonType.cut, ContextMenuButtonType.copy, ContextMenuButtonType.paste, ContextMenuButtonType.selectAll}
                      .contains(b.type))
                    b,
              ]),
              onTapOutside: (_) {}, // elegir color o letra no quita el teclado
            ),
          ),
        ),
      ),
      asa(a + const Offset(-4, -18), Icons.open_with, 'Mover el texto',
          (d) => x.borrador = x.borrador.copia(mover: (o) => o + d, id: x.borrador.id)),
      asa(Offset(b.dx + 6, (a.dy + b.dy) / 2), Icons.swap_horiz, 'Ancho del texto',
          (d) => x.borrador = x.borrador.copia(ancho: math.max(t.grosor * 2, x.borrador.ancho + d.dx), id: x.borrador.id)),
    ]);
  }

  /// Los botones de las barras cierran el menú que haya; los que lo abren, con [menu], lo alternan.
  Widget _boton(IconData i, String t, VoidCallback? f, {bool activo = false, _Menu? menu, double ancho = 39}) => IconButton(
        icon: Icon(i),
        tooltip: t,
        onPressed: f == null
            ? null
            : () {
                if (_menu != null && menu == null) setState(() => _menu = null);
                f();
              },
        isSelected: activo,
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: BoxConstraints.tightFor(width: ancho, height: 40),
        style: IconButton.styleFrom(
            // Si no, ocupa 40 aunque se le pidan menos.
            tapTargetSize: ancho < 39 ? MaterialTapTargetSize.shrinkWrap : null,
            backgroundColor: activo ? Theme.of(context).colorScheme.secondaryContainer : null),
      );

  void _alternarMenu(_Menu m) {
    setState(() => _menu = _menu == m ? null : m);
    // Ya sabe dónde están: no hace falta decírselo más.
    if (_menu == _Menu.opciones && !utiles.avisado) {
      utiles.avisado = true;
      widget.ajustes?.utilesCambiados();
    }
  }

  void _alternarMargenes() => _elegirVista(() => margenes = margenes == Margenes.hoja ? _margenesAntes : Margenes.hoja);

  Future<void> _alternarLetra() async {
    if (anotar) {
      await _alternarAnotar();
      if (mounted && !anotar && vistaLetra.enHoja) ponerLetra(vistaLetra.con(enHoja: false));
      return;
    }
    ponerLetra(vistaLetra.con(enHoja: !vistaLetra.enHoja));
  }

  void _alternarDatos() => setState(() {
        _verPanel = !_verPanel;
        _ultimo = null;
        _presMin = 1;
        _presMax = 0;
        _botones.clear();
        _flota = false;
      });

  bool get _estrecha => MediaQuery.sizeOf(context).width < 700;

  /// También caben la grabadora y las notas; si no, van al menú.
  bool get _sobra => MediaQuery.sizeOf(context).width >= 800;

  /// Una tableta en vertical o un móvil tumbado: casi todo cabe en una fila, y lo menos usado va al menú.
  bool get _justa => !_estrecha && MediaQuery.sizeOf(context).width < 980;

  Widget _barraArriba() {
    final d = _doc;
    final sitio = d == null
        ? ''
        : _estiloNumero.texto(pagina, d.paginas, mitad, junto: true, conTotal: true);
    final estrecha = _estrecha, conMenu = estrecha || _justa;
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _boton(Icons.apps, 'Ir a…', () => _alternarMenu(_Menu.ir), activo: _menu == _Menu.ir, menu: _Menu.ir),
            if (widget.abrirOtra != null && !estrecha) _boton(Icons.folder_open, 'Abrir (Ctrl+O)', _abrir),
            _boton(Icons.chevron_left, 'Anterior', () => pasar(-1)),
            Tooltip(
              message: enLetra ? 'Por dónde vas' : 'Ver todas las páginas',
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: enLetra ? null : _verPaginas,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                  child: !enLetra
                      ? Text(sitio)
                      : SizedBox(
                          width: 44,
                          child: ListenableBuilder(
                            listenable: mandoLetra,
                            builder: (_, __) => Text('${(mandoLetra.avance * 100).round()} %', textAlign: TextAlign.center),
                          ),
                        ),
                ),
              ),
            ),
            _boton(Icons.chevron_right, 'Siguiente', () => pasar(1)),
            if (!estrecha) ...[
              _boton(Icons.zoom_out, 'Reducir (Ctrl y -)', () => _zoomCentro(0.8)),
              _boton(Icons.zoom_in, 'Ampliar (Ctrl y +)', () => _zoomCentro(1.25)),
              _boton(Icons.fit_screen, 'Ajustar (Ctrl y 0)', _ajustar),
              if (tieneLetra)
                _boton(Icons.article_outlined, enLetra ? 'Ver la hoja' : 'Ver la letra', _alternarLetra, activo: enLetra)
              else
                _boton(Icons.crop, 'Quitar márgenes', _alternarMargenes, activo: margenes != Margenes.hoja),
            ],
            _boton(Icons.tune, 'Vista', () => _alternarMenu(_Menu.vista), activo: _menu == _Menu.vista, menu: _Menu.vista),
            if (!estrecha) ...[
              if (widget.metronomo != null)
                _boton(Icons.av_timer, 'Metrónomo', () => _alternarMenu(_Menu.metronomo),
                    activo: _menu == _Menu.metronomo, menu: _Menu.metronomo),
              if (widget.afinar != null) _boton(Icons.speed, 'Afinador', widget.afinar),
              if (_sobra && widget.grabar != null) _boton(Icons.mic_none, 'Grabar mientras tocas', widget.grabar),
              if (_sobra && widget.notas != null) _boton(Icons.sticky_note_2_outlined, _deNotas, widget.notas),
            ],
            if (!estrecha) _boton(Icons.lock_outline, 'Bloqueo de concierto', () => _bloquear(true)),
            if (!anotar && MediaQuery.sizeOf(context).width >= 380)
              _boton(Icons.fullscreen, 'Pantalla completa', () => _pantallaCompleta(true)),
            _boton(Icons.edit, anotar ? 'Dejar de anotar' : 'Anotar', _alternarAnotar, activo: anotar),
            if (widget.sesion != null) ...[
              _boton(Icons.save, 'Guardar (Ctrl+S)', anotaciones.sinGuardar || _edicion != null ? _guardar : null),
              if (!conMenu) _boton(Icons.save_as, 'Guardar como… (Ctrl+Mayús+S)', () => _guardar(como: true)),
              if (!conMenu && widget.imprimir != null) _boton(Icons.print_outlined, 'Imprimir o guardar en PDF (Ctrl+P)', _imprimir),
            ],
            if (!conMenu && widget.ficha != null) _boton(Icons.assignment_outlined, 'Ficha', () => unawaited(widget.ficha!(context))),
            if (!conMenu && !enLetra && widget.ponerOrden != null)
              _boton(Icons.repeat, 'Repeticiones: orden de las páginas', () => unawaited(_cambiarOrden()), activo: orden.isNotEmpty),
            if (conMenu) _masOpciones() else _boton(Icons.info_outline, 'Datos del lápiz', _alternarDatos, activo: _verPanel),
          ],
        ),
      ),
    );
  }

  /// Lo que no cabe en una fila.
  Widget _masOpciones() => BotonMenu<VoidCallback>(
        tooltip: 'Más',
        padding: EdgeInsets.zero,
        compacto: true,
        onOpened: () => setState(() => _menu = null),
        onSelected: (f) => f(),
        itemBuilder: (_) => [
          for (final (i, t, f, si) in <(IconData, String, VoidCallback, bool)>[
            if (_estrecha && widget.abrirOtra != null) (Icons.folder_open, 'Abrir otra', _abrir, false),
            if (widget.sesion != null) (Icons.save_as, 'Guardar como…', () => _guardar(como: true), false),
            if (widget.imprimir != null) (Icons.print_outlined, 'Imprimir o guardar en PDF…', _imprimir, false),
            if (widget.ficha != null) (Icons.assignment_outlined, 'Ficha…', () => unawaited(widget.ficha!(context)), false),
            if (!_sobra && widget.grabar != null) (Icons.mic_none, 'Grabar mientras tocas', widget.grabar!, false),
            if (widget.oir != null) (Icons.headphones, 'Sus audios', () => unawaited(widget.oir!()), false),
            if (!_sobra && widget.notas != null) (Icons.sticky_note_2_outlined, _deNotas, widget.notas!, false),
            if (_estrecha) ...[
              if (widget.metronomo != null) (Icons.av_timer, 'Metrónomo', () => _alternarMenu(_Menu.metronomo), false),
              if (widget.afinar != null) (Icons.speed, 'Afinador', widget.afinar!, false),
              if (!anotar) (Icons.fullscreen, 'Pantalla completa', () => _pantallaCompleta(true), false),
              (Icons.lock_outline, 'Bloqueo de concierto', () => _bloquear(true), false),
              if (!enLetra) (Icons.grid_view, 'Ver todas las páginas', _verPaginas, false),
              if (anotar) (Icons.repeat, 'Crear un salto', _crearSalto, false),
              (Icons.fit_screen, 'Ajustar a la pantalla', _ajustar, false),
              (Icons.zoom_in, 'Ampliar', () => _zoomCentro(1.25), false),
              (Icons.zoom_out, 'Reducir', () => _zoomCentro(0.8), false),
              if (tieneLetra) (Icons.article_outlined, 'Modo letra', _alternarLetra, enLetra),
              if (!enLetra) (Icons.crop, 'Quitar márgenes', _alternarMargenes, margenes != Margenes.hoja),
              if (anotar) (Icons.touch_app, _textoDedo, _cambiarDedo, false),
            ],
            if (!enLetra && widget.ponerOrden != null) (Icons.repeat, 'Repeticiones: orden de las páginas…', () => unawaited(_cambiarOrden()), orden.isNotEmpty),
            // También sin estar anotando: para dejar la partitura limpia de una vez.
            if (!anotaciones.vacia) (Icons.delete_sweep_outlined, 'Limpiar anotaciones…', _borrarPagina, false),
            if (!enLetra) (Icons.info_outline, 'Datos del lápiz', _alternarDatos, _verPanel),
          ])
            PopupMenuItem(
              value: f,
              height: 44,
              child: Row(children: [
                Icon(i),
                const SizedBox(width: 12),
                Expanded(child: Text(t)),
                if (si) const Icon(Icons.check, size: 20),
              ]),
            ),
        ],
      );

  String get _textoDedo => switch (dedo) {
        Dedo.automatico => 'Dedo: automático (${hayLapiz ? 'mueve' : 'escribe'})',
        Dedo.escribe => 'Dedo: escribe',
        Dedo.mueve => 'Dedo: mueve',
      };

  void _cambiarDedo() => setState(() => dedo = Dedo.values[(dedo.index + 1) % Dedo.values.length]);

  /// Tocar la herramienta que ya está puesta abre sus colores y grosores.
  void _usar(Herramienta h) {
    if (herramienta == h && h != Herramienta.seleccionar) return _alternarMenu(_Menu.opciones);
    _terminarTexto();
    setState(() {
      herramienta = h;
      seleccion = null;
      _menu = null;
    });
  }

  /// Mantenerla pulsada (o el botón derecho del ratón) la pone y enseña lo que se puede elegir antes de usarla.
  void _elegirDe(Herramienta h) {
    if (herramienta != h) _usar(h);
    if (_tipoPanel != null && _menu != _Menu.opciones) _alternarMenu(_Menu.opciones);
  }

  Widget _util(Widget icono, String t, Herramienta h, double ancho) {
    final si = herramienta == h, c = Theme.of(context).colorScheme;
    final opciones = h != Herramienta.seleccionar;
    return Tooltip(
      message: t,
      // Pulsar un rato ya hace otra cosa; con el ratón, el nombre sale al pasar por encima.
      triggerMode: TooltipTriggerMode.manual,
      child: GestureDetector(
        onLongPress: opciones ? () => _elegirDe(h) : null,
        onSecondaryTap: opciones ? () => _elegirDe(h) : null,
        child: Stack(children: [
          IconButton(
            icon: SizedBox(width: 24, height: 24, child: icono),
            onPressed: () => _usar(h),
            isSelected: si,
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: BoxConstraints.tightFor(width: ancho, height: 40),
            style: IconButton.styleFrom(
                tapTargetSize: ancho < 39 ? MaterialTapTargetSize.shrinkWrap : null,
                backgroundColor: si ? c.secondaryContainer : null),
          ),
          // La esquinita que dice que hay más dentro.
          if (opciones)
            Positioned(right: 3, bottom: 5, child: IgnorePointer(child: Icon(Icons.signal_cellular_4_bar, size: 8, color: c.onSurfaceVariant))),
        ]),
      ),
    );
  }

  /// El color que le toca a un icono dentro de su botón.
  static Widget _dibujado(CustomPainter Function(Color) f) =>
      Builder(builder: (c) => Padding(padding: const EdgeInsets.all(2), child: CustomPaint(painter: f(IconTheme.of(c).color ?? Colors.black))));

  Widget _barraAnotar() {
    // En un móvil, que quepan los diez en una fila.
    final ancho = _estrecha ? math.min(39.0, MediaQuery.sizeOf(context).width / 10) : 39.0;
    Widget util(IconData i, String t, Herramienta h) => _util(Icon(i), t, h, ancho);
    final tipo = _tipoPanel;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            util(Icons.edit, 'Lápiz', Herramienta.lapiz),
            util(Icons.border_color, 'Fosforito', Herramienta.marcador),
            // Se ve cuál es la figura y el signo que van a salir.
            _util(_dibujado((c) => IconoForma(utiles.forma, c)), 'Figuras', Herramienta.figuras, ancho),
            _util(_dibujado((c) => IconoSello(sellos[utiles.sello]!, c)), 'Signos musicales', Herramienta.sellos, ancho),
            util(Icons.title, 'Texto', Herramienta.texto),
            util(Icons.cleaning_services, 'Goma', Herramienta.goma),
            util(Icons.highlight_alt, 'Seleccionar y mover', Herramienta.seleccionar),
            IconButton(
              tooltip: 'Color y grosor',
              onPressed: tipo == null ? null : () => _alternarMenu(_Menu.opciones),
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              constraints: BoxConstraints.tightFor(width: _estrecha ? ancho : 44, height: 40),
              style: _estrecha ? IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap) : null,
              icon: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: tipo == null || tipo == TipoPanel.goma ? Colors.transparent : _valorColor(tipo).withAlpha(255),
                    shape: BoxShape.circle,
                    border: Border.all(color: Theme.of(context).colorScheme.outline),
                  ),
                ),
                if (!_estrecha) const Icon(Icons.arrow_drop_down, size: 18),
              ]),
            ),
            _boton(Icons.undo, 'Deshacer', anotaciones.puedeDeshacer ? _deshacer : null, ancho: ancho),
            _boton(Icons.redo, 'Rehacer', anotaciones.puedeRehacer ? _rehacer : null, ancho: ancho),
            if (!_estrecha) ...[
              _boton(Icons.delete_sweep_outlined, 'Limpiar anotaciones…', anotaciones.vacia ? null : _borrarPagina),
              TextButton.icon(
                icon: Icon(dedoEscribe ? Icons.touch_app : Icons.pan_tool_alt),
                label: Text(_textoDedo),
                onPressed: _cambiarDedo,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _barraSeleccion() => Card(
        elevation: 4,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (seleccion?.texto != null) _boton(Icons.edit_note, 'Editar el texto', () => _escribir(seleccion!)),
          _boton(Icons.palette_outlined, 'Cambiar color y grosor', () => _alternarMenu(_Menu.opciones),
              menu: _Menu.opciones),
          _boton(Icons.control_point_duplicate, 'Duplicar', _duplicar),
          _boton(Icons.copy, 'Copiar, para pegar en otra página', _copiar),
          _boton(Icons.delete_outline, 'Eliminar', _eliminarSeleccion),
          _boton(Icons.close, 'Quitar la selección', () => setState(() => seleccion = null)),
        ]),
      );

  Widget _barraPegar() => Card(
        elevation: 4,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          TextButton.icon(
              onPressed: _pegar, icon: const Icon(Icons.paste), label: Text('Pegar en la página ${pagina + 1}')),
          _boton(Icons.close, 'Olvidar lo copiado', () => setState(() => _copiados = const [])),
        ]),
      );

  /// Lo que cambia el panel de opciones: lo seleccionado, el texto que se escribe o la herramienta.
  Trazo? get _enPanel => _edicion?.borrador ?? seleccion;

  TipoPanel? get _tipoPanel {
    if (grupo.isNotEmpty) return TipoPanel.varios;
    if (_enPanel case final t?) {
      return t.texto != null
          ? TipoPanel.texto
          : t.sello != null
              ? TipoPanel.sello
          : t.forma != null
              ? TipoPanel.figura
              : t.marcador
                  ? TipoPanel.marcador
                  : TipoPanel.lapiz;
    }
    return switch (herramienta) {
      Herramienta.lapiz => TipoPanel.lapiz,
      Herramienta.marcador => TipoPanel.marcador,
      Herramienta.figuras => TipoPanel.figura,
      Herramienta.sellos => TipoPanel.sello,
      Herramienta.texto => TipoPanel.texto,
      Herramienta.goma => TipoPanel.goma,
      Herramienta.seleccionar => null,
    };
  }

  Color _valorColor(TipoPanel t) =>
      _enPanel?.color ??
      switch (t) {
        TipoPanel.lapiz => utiles.lapiz,
        TipoPanel.marcador => utiles.marcador,
        TipoPanel.figura => utiles.figura,
        TipoPanel.sello => utiles.colorSello,
        TipoPanel.texto => utiles.letra,
        TipoPanel.varios => grupo.first.color,
        TipoPanel.goma => Colors.grey,
      };

  Widget _panelOpciones() {
    final tipo = _tipoPanel;
    if (tipo == null) return const SizedBox();
    final u = utiles, x = _enPanel;

    /// En la herramienta queda también para lo siguiente que se haga.
    void poner(VoidCallback enUtil, Trazo Function(Trazo) enTrazo) {
      setState(enUtil);
      widget.ajustes?.utilesCambiados();
      if (x != null || grupo.isNotEmpty) _retocar(enTrazo);
    }

    void color(Color c) => poner(() {
          switch (tipo) {
            case TipoPanel.lapiz:
              u.lapiz = c;
            case TipoPanel.marcador:
              u.marcador = c;
            case TipoPanel.figura:
              u.figura = c;
            case TipoPanel.sello:
              u.colorSello = c;
            case TipoPanel.texto:
              u.letra = c;
            case TipoPanel.goma || TipoPanel.varios:
          }
        },
            (t) => t.copia(
                color: t.marcador ? fosforito(c) : c,
                relleno: t.relleno == null ? null : c.withAlpha((t.relleno!.a * 255).round())));

    final cuanto = _doc == null ? 1.0 : _unidad;
    return PanelUtiles(
      titulo: switch (tipo) {
        TipoPanel.lapiz => 'Lápiz',
        TipoPanel.marcador => 'Fosforito',
        TipoPanel.figura => (x?.forma ?? u.forma).nombre,
        TipoPanel.sello => sellos[x?.sello ?? u.sello]!.nombre,
        TipoPanel.texto => 'Texto',
        TipoPanel.goma => 'Goma',
        TipoPanel.varios => '${grupo.length} seleccionadas',
      },
      tipo: tipo,
      color: _valorColor(tipo),
      propios: u.propios,
      alColor: color,
      alPropio: (c) {
        u.anadirPropio(c);
        color(c);
      },
      grosor: x != null
          ? x.grosor / cuanto
          : switch (tipo) {
              TipoPanel.lapiz => u.grosorLapiz,
              TipoPanel.marcador => u.grosorMarcador,
              TipoPanel.figura => u.grosorFigura,
              TipoPanel.sello => u.tamanoSello,
              TipoPanel.texto => u.tamano,
              TipoPanel.goma => u.tamanoGoma,
              TipoPanel.varios => 1,
            },
      alGrosor: (v) => poner(() {
        switch (tipo) {
          case TipoPanel.lapiz:
            u.grosorLapiz = v;
          case TipoPanel.marcador:
            u.grosorMarcador = v;
          case TipoPanel.figura:
            u.grosorFigura = v;
          case TipoPanel.sello:
            u.tamanoSello = v;
          case TipoPanel.texto:
            u.tamano = v;
          case TipoPanel.goma:
            u.tamanoGoma = v;
          case TipoPanel.varios:
        }
      }, (t) => t.sello != null ? t.conSello(grosor: v * cuanto) : t.copia(grosor: v * cuanto)),
      sello: tipo == TipoPanel.sello ? x?.sello ?? u.sello : null,
      sellosUsados: u.sellosUsados,
      alSello: (s) => poner(() => u.sello = s, (t) => t.conSello(sello: s)),
      gomaFina: tipo == TipoPanel.goma ? u.gomaFina : null,
      gomaZona: tipo == TipoPanel.goma && u.gomaZona,
      alGoma: (fina, zona) => poner(() => u
        ..gomaFina = fina
        ..gomaZona = zona, (t) => t),
      limpiar: anotaciones.vacia ? null : _borrarPagina,
      preparados: x != null ? null : switch (tipo) { TipoPanel.lapiz => u.lapices, TipoPanel.marcador => u.marcadores, _ => null },
      alPreparado: (p) => poner(() {
        if (tipo == TipoPanel.lapiz) {
          u
            ..lapiz = p.color
            ..grosorLapiz = p.grosor;
        } else {
          u
            ..marcador = p.color
            ..grosorMarcador = p.grosor;
        }
      }, (t) => t),
      alGuardarPreparado: (i) => poner(() {
        if (tipo == TipoPanel.lapiz) {
          u.lapices = [...u.lapices]..[i] = Preparado(u.lapiz, u.grosorLapiz);
        } else {
          u.marcadores = [...u.marcadores]..[i] = Preparado(u.marcador, u.grosorMarcador);
        }
      }, (t) => t),
      recto: tipo == TipoPanel.marcador && x == null ? u.recto : null,
      alRecto: (v) => poner(() => u.recto = v, (t) => t),
      conMarco: switch (tipo) {
        TipoPanel.texto || TipoPanel.figura || TipoPanel.sello => x == null ? u.marco : x.admiteMarco ? x.marco != null : null,
        TipoPanel.varios => grupo.any((t) => t.admiteMarco) ? grupo.any((t) => t.marco != null) : null,
        _ => null,
      },
      colorMarco: (x ?? grupo.where((t) => t.marco != null).firstOrNull)?.marco?.$1 ?? u.colorMarco,
      grosorMarco: switch ((x ?? grupo.where((t) => t.marco != null).firstOrNull)?.marco) { final m? => m.$2 / cuanto, _ => u.grosorMarco },
      marcoOval: (x ?? grupo.where((t) => t.marco != null).firstOrNull)?.marcoOval ?? u.marcoOval,
      alMarco: (si, c, g, oval) => poner(
          () => u
            ..marco = si
            ..marcoOval = oval
            ..colorMarco = c
            ..grosorMarco = g,
          (t) => !t.admiteMarco ? t : t.copia(marco: (c, g * cuanto), marcoOval: oval, sinMarco: !si)),
      alSalto: tipo == TipoPanel.sello && x == null ? _crearSalto : null,
      forma: tipo == TipoPanel.figura && x?.destino == null ? x?.forma ?? u.forma : null,
      alForma: (f) => poner(
          () => u.forma = f,
          (t) => t.copia(
              forma: f, relleno: Utiles.conRelleno(t.color, u.relleno), sinRelleno: !f.cerrada || u.relleno == 0)),
      relleno: tipo != TipoPanel.figura || x?.destino != null
          ? null
          : x == null
              ? u.relleno
              : x.relleno == null
                  ? 0
                  : x.relleno!.a < 0.9
                      ? 1
                      : 2,
      alRelleno: (r) => poner(() => u.relleno = r,
          (t) => t.copia(relleno: Utiles.conRelleno(t.color, r), sinRelleno: r == 0)),
      proporcion: tipo == TipoPanel.figura && x == null ? u.proporcion : null,
      alProporcion: (v) => poner(() => u.proporcion = v, (t) => t),
      fuente: x?.fuente ?? u.fuente,
      negrita: x?.negrita ?? u.negrita,
      cursiva: x?.cursiva ?? u.cursiva,
      alFuente: (f) => poner(() => u.fuente = f, (t) => t.copia(fuente: f)),
      alNegrita: (v) => poner(() => u.negrita = v, (t) => t.copia(negrita: v)),
      alCursiva: (v) => poner(() => u.cursiva = v, (t) => t.copia(cursiva: v)),
    );
  }

  Widget _panelMetronomo() {
    final dos = MediaQuery.sizeOf(context).width >= 680 && MediaQuery.sizeOf(context).height < 900;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
        child: Mesa.encajar(PanelMetronomo(widget.metronomo!, columnas: dos ? 2 : 1), dos ? 660 : 340),
      ),
    );
  }

  /// Con el metrónomo en marcha: los tiempos, sin tapar la música. Tocándola se para.
  Widget _pastilla(Metronomo m) => ListenableBuilder(
        listenable: m,
        builder: (context, _) => !m.suena
            ? const SizedBox()
            : Card(
                elevation: 3,
                clipBehavior: Clip.antiAlias,
                child: Tooltip(
                  message: 'Parar el metrónomo',
                  child: InkWell(
                    onTap: m.parar,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Tiempos(m, tocable: false, tamano: 16),
                        const SizedBox(width: 8),
                        Text(switch (m.tramo) { Tramo.normal => '${m.pulso.bpm}', Tramo.entrada => 'Entrada', Tramo.callado => 'Sigue tú' }),
                        const SizedBox(width: 4),
                        const Icon(Icons.stop, size: 18),
                      ]),
                    ),
                  ),
                ),
              ),
      );

  void _alternarMetronomo() {
    try {
      widget.metronomo?.alternar();
    } catch (e) {
      _error('No se oye el metrónomo', e);
    }
  }

  String get _deNotas => switch (widget.cuantasNotas?.call() ?? 0) {
        0 => 'Notas de esta partitura',
        final n => 'Notas de esta partitura ($n)',
      };

  /// Los apartados, con botones grandes.
  Widget _panelIr() {
    void Function() y(VoidCallback f) => () {
          setState(() => _menu = null);
          f();
        };
    Widget de(Apartado a, [VoidCallback? f, String? tooltip]) =>
        BotonGrande(a.dibujo, a.nombre, y(f ?? () => widget.ir!(a)), tooltip: tooltip);
    final l = [
      de(Apartado.inicio, () => widget.ir == null ? _salir() : widget.ir!(Apartado.inicio), 'Inicio (Esc)'),
      if (widget.ir != null) de(Apartado.buscar),
      if (widget.abrirOtra != null) BotonGrande('open_book', 'Abrir otra', y(_abrir)),
      if (widget.metronomo != null) de(Apartado.metronomo, () => _alternarMenu(_Menu.metronomo), 'Metrónomo, sin salir de la partitura'),
      if (widget.ir != null)
        for (final a in const [Apartado.apuntes, Apartado.afinador, Apartado.notas, Apartado.audio, Apartado.decibelios, Apartado.ajustes]) de(a),
    ];
    return LayoutBuilder(
      builder: (context, c) => Card(
        elevation: 6,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 18, 12, 12),
            child: SizedBox(
              width: math.min(l.length, 4) * 92 - 8,
              child: Wrap(spacing: 8, runSpacing: 8, children: l),
            ),
          ),
        ),
      ),
    );
  }

  int _apVista = 0;

  Widget _panelVista() {
    final como = _comoLetra(), tono = enLetra ? _panelTono() : null;
    final color = _apartado('Color de la página', [
      for (final x in Papel.values)
        (
          x.nombre,
          papel == x,
          () {
            _quitarGiro();
            setState(() => widget.ajustes == null ? _papelSuelto = x : widget.ajustes!.papel = x);
          },
        ),
    ]);
    if (enLetra) {
      return _tarjetaVista([
        ('Letra', [?como, _panelTamano()]),
        if (tono != null) ('Acordes', [tono]),
        ('Página', [color]),
      ]);
    }
    final cuenta = widget.ajustes?.numeroCuenta ?? false;
    return _tarjetaVista([
      if (como != null) ('Letra', [como]),
      (
        'Hoja',
        [
          _apartado('Qué se ve', [
            for (final x in ModoVista.values) (x.nombre, modo == x, () => _elegirVista(() => modo = x)),
          ]),
          if (widget.ajustes case final a?)
            _apartado('Las páginas a medias', [
              for (final x in Cortas.values) (x.nombre, a.cortas == x, () => _cambiarVista(() => a.cortas = x)),
            ]),
          _estirar(),
          if (widget.vistaATodas case final f?)
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 12)),
              onPressed: () {
                setState(() => _menu = null);
                unawaited(f(_vistaAhora));
              },
              icon: const Icon(Icons.library_books_outlined, size: 20),
              label: const Text('Poner esta vista a toda la colección'),
            ),
        ]
      ),
      (
        'Márgenes',
        [
          _apartado('Quitar los márgenes, hasta…', [
            for (final x in Margenes.values)
              (
                x.nombre,
                margenes == x,
                x == Margenes.area
                    ? () => unawaited(_marcarArea())
                    : () => _elegirVista(() {
                          margenes = x;
                          if (x != Margenes.hoja) _margenesAntes = x;
                        })
              ),
          ]),
          _apartado('El número impreso, al quitar márgenes', [
            for (final (si, n) in const [(false, 'No cuenta'), (true, 'Cuenta')])
              (n, cuenta == si, () => _cambiarVista(() => widget.ajustes?.numeroCuenta = si)),
          ]),
        ]
      ),
      (
        'Página',
        [
          color,
          _apartado('Número de página', [
            for (final x in VerNumero.values) (x.nombre, _verNumero == x, () => setState(() => widget.ajustes?.verNumero = x)),
            if (widget.ajustes case final a?)
              (
                'Cómo se ve…',
                false,
                () {
                  setState(() {
                    _menu = null;
                    // Para ver lo que se cambia.
                    if (a.verNumero == VerNumero.nunca) a.verNumero = VerNumero.siempre;
                  });
                  unawaited(configurarNumero(context, a, () => mounted ? setState(() {}) : null));
                }
              ),
          ]),
        ]
      ),
      (
        'Pasar',
        [
          _apartado('Al pasar la página', [
            for (final x in Paso.values)
              (
                x.nombre,
                utiles.paso == x,
                () {
                  setState(() => utiles.paso = x);
                  widget.ajustes?.utilesCambiados();
                },
              ),
          ]),
          _apartado('A qué velocidad', [
            for (final x in Rapidez.values)
              (
                x.nombre,
                utiles.rapidez == x,
                () {
                  setState(() => utiles.rapidez = x);
                  widget.ajustes?.utilesCambiados();
                },
              ),
          ]),
          _filas('Hacia dónde pasan', [
            for (final (tumbado, titulo) in const [(false, 'En vertical'), (true, 'En horizontal')])
              (
                titulo,
                [
                  for (final (arriba, n) in const [(false, 'De lado'), (true, 'De arriba abajo')])
                    (
                      n,
                      (tumbado ? utiles.haciaArribaHorizontal : utiles.haciaArribaVertical) == arriba,
                      () {
                        _quitarGiro();
                        setState(() => tumbado ? utiles.haciaArribaHorizontal = arriba : utiles.haciaArribaVertical = arriba);
                        widget.ajustes?.utilesCambiados();
                      },
                    ),
                ]
              ),
          ]),
        ]
      ),
      (
        'Toques',
        [
          _apartado('Ampliar al leer', [
            for (final (libre, n) in const [(false, 'Hasta el ancho'), (true, 'Libre')])
              (
                n,
                zoomLibre == libre,
                () {
                  setState(() => widget.ajustes == null ? _zoomSuelto = libre : widget.ajustes!.zoomLibre = libre);
                  if (!libre) ajustarZoom();
                },
              ),
          ]),
          _apartado('Dos toques en el centro', [
            for (final x in DosToques.values)
              (x.nombre, dosToques == x, () => setState(() => widget.ajustes == null ? _dosSueltos = x : widget.ajustes!.dosToques = x)),
          ]),
        ]
      ),
    ]);
  }

  /// En pestañas, para que tape poco. Mide siempre lo que la más alta: al cambiar de pestaña nada se mueve.
  Widget _tarjetaVista(List<(String, List<Widget>)> l) {
    final k = _apVista.clamp(0, l.length - 1), c = Theme.of(context).colorScheme, derecho = MediaQuery.orientationOf(context) == Orientation.portrait;
    final ancho = derecho ? math.min(_pantalla.width - 24, 460.0) : 340.0;
    return Card(
      elevation: 6,
      clipBehavior: Clip.antiAlias,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: ancho,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              height: 40,
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final (i, x) in l.indexed)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: i == k,
                      child: InkWell(
                        onTap: () => setState(() => _apVista = i),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                              color: i == k ? c.secondaryContainer : null,
                              border: Border(bottom: BorderSide(width: 3, color: i == k ? c.primary : c.outlineVariant))),
                          child: Center(
                              child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  child: FittedBox(
                                      fit: BoxFit.scaleDown, child: Text(x.$1, softWrap: false, style: Theme.of(context).textTheme.labelLarge)))),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: IndexedStack(index: k, alignment: Alignment.topLeft, children: [
                for (final x in l)
                  Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final (j, w) in x.$2.indexed) ...[if (j > 0) const SizedBox(height: 8), w],
                  ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  /// Letra a lo ancho o las hojas de Word. null si no es una letra.
  Widget? _comoLetra() => !tieneLetra
      ? null
      : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          _apartado('Cómo se ve la letra', [
            ('A lo ancho', enLetra, () => enLetra ? null : unawaited(_alternarLetra())),
            ('En su hoja', !enLetra, () => enLetra ? unawaited(_alternarLetra()) : null),
          ]),
          if (widget.editar case final f?)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 12)),
                onPressed: () {
                  setState(() => _menu = null);
                  unawaited(f());
                },
                icon: const Icon(Icons.edit_document, size: 20),
                label: const Text('Cambiarla en Word u otro programa'),
              ),
            ),
        ]);

  /// Menos, lo que hay, más y volver a lo normal: siempre en el mismo sitio.
  Widget _masMenos(String titulo, String valor, VoidCallback menos, VoidCallback mas, VoidCallback? normal, {String abajo = '', (String, String) ayudas = ('Menos', 'Más')}) => SizedBox(
        width: 300,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titulo),
          const SizedBox(height: 4),
          Row(children: [
            IconButton.filledTonal(tooltip: ayudas.$1, onPressed: menos, icon: const Icon(Icons.remove)),
            SizedBox(width: 64, child: Text(valor, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
            IconButton.filledTonal(tooltip: ayudas.$2, onPressed: mas, icon: const Icon(Icons.add)),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.tonal(
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
                  onPressed: normal,
                  child: Text(normal == null ? 'Es lo normal' : 'Lo normal')),
            ),
          ]),
          if (abajo.isNotEmpty) Text(abajo, style: Theme.of(context).textTheme.bodySmall),
        ]),
      );

  Widget _panelTamano() => ListenableBuilder(
        listenable: mandoLetra,
        builder: (_, __) => _masMenos('Tamaño de la letra', '${mandoLetra.tamano.round()}', () => _tamanoLetra(-1), () => _tamanoLetra(1),
            vistaLetra.tamano == 0 ? null : () => ponerLetra(vistaLetra.con(tamano: 0)),
            ayudas: ('Letra más pequeña', 'Letra más grande'),
            abajo: 'También separando dos dedos. Lo normal: que quepa el verso más largo.'),
      );

  Widget? _panelTono() {
    if (!widget.versos!.any((v) => v.conAcordes)) return null;
    final n = vistaLetra.tono;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      _apartado('Acordes', [
        for (final (si, t) in const [(true, 'Con acordes'), (false, 'Solo la letra')])
          (t, vistaLetra.conAcordes == si, () => ponerLetra(vistaLetra.con(conAcordes: si))),
      ]),
      const SizedBox(height: 10),
      _masMenos('Tono, en semitonos', n > 0 ? '+$n' : '$n'.replaceFirst('-', '−'), () => _ponerTono(n - 1), () => _ponerTono(n + 1),
          n == 0 ? null : () => _ponerTono(0), ayudas: ('Bajar el tono', 'Subir el tono'), abajo: 'Solo cambia lo que ves: tu archivo sigue igual.'),
    ]);
  }

  /// Estirar la hoja o las mitades, cada una con lo suyo, y volver a lo normal.
  Widget _estirar() => ValueListenableBuilder(
        valueListenable: _panel, // cambia al colocar la hoja: lo que se lee es lo que se ve
        builder: (context, _, __) {
          final e = lienzo.encaje, si = modo != ModoVista.ancho, chica = Theme.of(context).textTheme.bodySmall;
          final v = enMitades ? llenarMitad ?? e?.llenar ?? 0 : llenar;
          final normal = enMitades ? llenarMitad == null : llenar == 0;
          return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Estirar ${enMitades ? 'las mitades' : 'la hoja'} para llenar: ${si ? '${(v * 100).round()} %' : 'no'}'),
            SizedBox(
              height: 36,
              child: Barra(nombre: 'Estirar', texto: (v) => '${(v * 100).round()} %', valor: v, paso: 0.01, alCambiar: si ? _estirarA : null),
            ),
            Row(children: [
              Expanded(
                  child: Text(!si ? 'A lo ancho no hace falta estirar.' : e == null ? '' : 'Ahora, ${_deformacion(e)}.',
                      maxLines: 2, style: chica)),
              const SizedBox(width: 6),
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 10)),
                onPressed: normal || !si ? null : () => _elegirVista(() => enMitades ? llenarMitad = null : llenar = 0),
                icon: const Icon(Icons.restart_alt, size: 20),
                label: Text(normal ? 'Es lo normal' : 'Lo normal'),
              ),
            ]),
          ]);
        },
      );

  Widget _apartado(String titulo, List<(String, bool, VoidCallback)> l) => SizedBox(
        width: double.infinity,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titulo),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final (t, si, f) in l)
              ChoiceChip(
                label: Text(t),
                selected: si,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => f(),
              ),
          ]),
        ]),
      );

  /// Como [_apartado], con varias filas que llevan delante su nombre.
  Widget _filas(String titulo, List<(String, List<(String, bool, VoidCallback)>)> l) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(titulo),
        const SizedBox(height: 4),
        for (final (i, (n, m)) in l.indexed) ...[
          if (i > 0) const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(children: [
              SizedBox(width: 96, child: Text(n, style: Theme.of(context).textTheme.bodySmall)),
              for (final (t, si, f) in m)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(label: Text(t), selected: si, showCheckmark: false, visualDensity: VisualDensity.compact, onSelected: (_) => f()),
                ),
            ]),
          ),
        ],
      ]);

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
