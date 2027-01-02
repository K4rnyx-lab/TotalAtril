// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'barra.dart';
import 'abridor.dart';
import 'archivos.dart' show Elemento;
import 'afinacion.dart';
import 'aparatos.dart';
import 'ajustes.dart';
import 'barras.dart';
import 'grabacion.dart' show Microfono;
import 'apartados.dart';
import 'archivos.dart' show coincide;
import 'dibujo.dart';
import 'esfera.dart';
import 'grabadora_ui.dart';
import 'reproductor_ui.dart';
import 'instrumentos.dart';
import 'main.dart' show temaDe;
import 'mesa.dart';
import 'metronomo.dart' show VistaMetronomo;
import 'panel_metronomo.dart';
import 'sonido.dart';
import 'movible.dart';

part 'instrumentos_ui.dart';
part 'sonometro_ui.dart';

enum Util {
  metronomo('Metrónomo'),
  afinador('Afinador'),
  notas('De oído'),
  decibelios('Decibelios'),
  audio('Audio');

  const Util(this.nombre);
  final String nombre;
}

/// Metrónomo, afinador, notas de referencia y medidor de decibelios.
class PantallaMusica extends StatefulWidget {
  const PantallaMusica({super.key, required this.abridor, this.inicial = Util.metronomo, this.vistaAudio = VistaAudio.grabadora, this.solo, this.oir, this.lista = const []});
  final Abridor abridor;
  final VistaAudio vistaAudio;

  /// En el reproductor, solo las grabaciones de esta partitura.
  final Reciente? solo;

  /// La grabación con la que se abre el reproductor.
  final Elemento? oir;

  /// Lo que va antes y después de [oir], si no viene de la carpeta de las grabaciones.
  final List<Elemento> lista;
  final Util inicial;

  @override
  State<PantallaMusica> createState() => _PantallaMusicaState();
}

class _PantallaMusicaState extends State<PantallaMusica> {
  late Util _util = widget.inicial;

  late VistaAudio _audio = widget.vistaAudio;
  late Reciente? _solo = widget.solo;

  /// Solo suena sola la primera vez: no al cambiar de pestaña y volver.
  late Elemento? _oir = widget.oir;

  /// El aparato ocupa toda la pantalla. La clave conserva el micrófono y lo que suena al cambiar.
  bool _entera = false;
  final _claves = {for (final u in Util.values) u: GlobalKey()};

  void _ponerEntera(bool si) {
    pantallaLlena(si);
    if (!si) unawaited(SystemChrome.setPreferredOrientations(const []));
    setState(() => _entera = si);
  }

  @override
  void initState() {
    super.initState();
    widget.abridor.mirando(true);
  }

  @override
  void dispose() {
    if (_entera) {
      pantallaLlena(false);
      unawaited(SystemChrome.setPreferredOrientations(const []));
    }
    widget.abridor.mirando(false);
    super.dispose();
  }

  bool get _enReproductor => _util == Util.audio && _audio == VistaAudio.reproductor;

  Ajustes get a => widget.abridor.ajustes;

  void _otraVista() {
    final m = a.musica;
    T otra<T extends Enum>(List<T> l, T v) => l[(v.index + 1) % l.length];
    switch (_util) {
      case Util.metronomo:
        m.vistaMetronomo = otra(VistaMetronomo.values, m.vistaMetronomo);
      case Util.afinador:
        m.vista = otra(VistaAfinador.values, m.vista);
      case Util.decibelios:
        m.vistaDb = otra(VistaDb.values, m.vistaDb);
      case Util.notas:
        m.pianoDeLado = !m.pianoDeLado;
      case Util.audio:
        a.vistaGrabar = otra(VistaGrabar.values, a.vistaGrabar);
        return;
    }
    a.musicaCambiada();
  }

  /// Lo que se elige una vez y casi no se toca.
  void _opciones() {
    if (_util == Util.metronomo) return unawaited(opcionesEstudio(context, widget.abridor.metronomo));
    if (_enReproductor) return unawaited(opcionesReproductor(context, widget.abridor));
    if (_util == Util.audio) return unawaited(ventana<void>(context, 'Opciones', (_) => OpcionesGrabar(widget.abridor)));
    void cambio(VoidCallback f) {
      f();
      a.musicaCambiada();
    }

    Widget titulo(String x) => Padding(padding: const EdgeInsets.only(top: 10, bottom: 4), child: Text(x));
    unawaited(ventana<void>(
      context,
      'Opciones',
      (context) => ListenableBuilder(
        listenable: a,
        builder: (context, _) {
          final m = a.musica;
          return Column(mainAxisSize: MainAxisSize.min, children: [
            if (_util == Util.afinador) ...[
              const Text('Se pone verde hasta'),
              const SizedBox(height: 4),
              fichas(m.margen, const [(1.0, '±1 cent, muy exacto'), (3.0, '±3 cents, normal'), (5.0, '±5 cents, fácil')],
                  (v) => cambio(() => m.margen = v)),
              titulo('Tu instrumento está en'),
              fichas(m.transpositor, [for (final x in Transpositor.values) (x, x.nombre)], (v) => cambio(() => m.transpositor = v)),
            ],
            if (_util != Util.decibelios) ...[
              titulo('Índice acústico'),
              fichas(m.indice, [for (final x in IndiceAcustico.values) (x, x.nombre)], (v) => cambio(() => m.indice = v)),
            ] else ...[
              ValueListenableBuilder(
                valueListenable: EntradaViva.usando,
                builder: (context, n, _) {
                  final c = m.correcciones[n] ?? 0;
                  return Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('Cada micrófono oye distinto y guarda su corrección. Si tienes un sonómetro, iguálalo aquí.', textAlign: TextAlign.center),
                    const SizedBox(height: 8),
                    Text('Corrección: ${c > 0 ? '+' : c < 0 ? '−' : ''}${c.abs().round()} dB', style: Theme.of(context).textTheme.titleMedium),
                    Barra(nombre: 'Corrección', texto: (v) => '${v.round()} dB', valor: c, min: -30, max: 30, paso: 1, alCambiar: (v) => cambio(() => m.correcciones[n] = v)),
                  ]);
                },
              ),
            ],
          ]);
        },
      ),
    ));
  }

  /// Por dónde entra el sonido. Cada herramienta recuerda el suyo.
  void _micro() => unawaited(ventana<void>(
        context,
        'Micrófono, pinza o pastilla',
        (context) => ListenableBuilder(
          listenable: a,
          builder: (context, _) {
            final m = a.musica;
            void cambio(VoidCallback f) {
              f();
              a.musicaCambiada();
            }

            return _util == Util.decibelios
                ? ElegirEntrada(m.entradaDb, (v) => cambio(() => m.entradaDb = v))
                : ElegirEntrada(m.entradaAfinador, (v) => cambio(() => m.entradaAfinador = v),
                    subida: (n) => m.subidas[n] ?? 0, alSubir: (n, v) => cambio(() => m.subidas[n] = v));
          },
        ),
      ));

  @override
  Widget build(BuildContext context) {
    final clave = _claves[_util];
    final util = switch (_util) {
      Util.metronomo => MesaMetronomo(widget.abridor.metronomo, a, key: clave, entera: _entera),
      Util.afinador => _Afinador(a, key: clave, entera: _entera),
      Util.notas => _Notas(a, key: clave, entera: _entera),
      Util.decibelios => _Decibelios(a, key: clave, entera: _entera),
      Util.audio => _audio == VistaAudio.grabadora
          ? PanelGrabadora(widget.abridor, key: clave, entera: _entera, alGuardar: () => setState(() => _audio = VistaAudio.reproductor))
          : PanelReproductor(widget.abridor, oir: _oir, lista: widget.lista, solo: _solo, quitarSolo: () => setState(() => _solo = null), alGrabar: () => setState(() => _audio = VistaAudio.grabadora)),
    };
    if (_entera) {
      final tumbada = MediaQuery.orientationOf(context) == Orientation.landscape;
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (salio, _) {
          if (!salio) _ponerEntera(false);
        },
        child: Theme(
          data: temaDe(a.semilla, Brightness.dark),
          child: Scaffold(
            backgroundColor: Colors.black,
            resizeToAvoidBottomInset: false,
            body: SafeArea(
              child: Column(children: [
                SizedBox(
                  height: 44,
                  child: Row(children: [
                    IconButton(tooltip: 'Salir de pantalla completa', onPressed: () => _ponerEntera(false), icon: const Icon(Icons.fullscreen_exit)),
                    Expanded(child: Text(_util.nombre, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70))),
                    // El piano solo tiene otra forma con la pantalla de pie.
                    if (_util != Util.notas || !tumbada && MediaQuery.sizeOf(context).width <= 620)
                      IconButton(tooltip: 'Cambiar de vista', onPressed: _otraVista, icon: const Icon(Icons.view_carousel_outlined)),
                    if (!Platform.isWindows)
                      IconButton(
                        tooltip: tumbada ? 'Poner en vertical' : 'Poner en horizontal',
                        onPressed: () => unawaited(SystemChrome.setPreferredOrientations(tumbada
                            ? const [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]
                            : const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight])),
                        icon: const Icon(Icons.screen_rotation),
                      ),
                  ]),
                ),
                Expanded(child: util),
              ]),
            ),
          ),
        ),
      );
    }
    return ConApartados(
      actual: Apartado.values.byName(_util.name),
      ir: (x) {
        if (!x.esMusica) return unawaited(widget.abridor.ir(Navigator.of(context), x));
        setState(() => _util = widget.abridor.ultima = Util.values.byName(x.name));
      },
      child: LayoutBuilder(
        builder: (context, c) => Scaffold(
          resizeToAvoidBottomInset: false,
          appBar: AppBar(
              title: _util == Util.audio
                  ? SegmentedButton<VistaAudio>(
                      showSelectedIcon: false,
                      style: const ButtonStyle(visualDensity: VisualDensity(horizontal: -2, vertical: -3), padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8))),
                      segments: [
                        ButtonSegment(value: VistaAudio.grabadora, label: rotulo('Grabadora')),
                        ButtonSegment(value: VistaAudio.reproductor, label: rotulo('Reproductor')),
                      ],
                      selected: {_audio},
                      onSelectionChanged: (v) => setState(() => (_audio = v.single, _oir = null)),
                    )
                  : FittedBox(fit: BoxFit.scaleDown, child: Text(_util.nombre)),
              titleSpacing: _util == Util.audio ? 0 : null,
              toolbarHeight: c.maxHeight < 560 ? 40 : 48,
              actions: [
                if (_util == Util.afinador || _util == Util.decibelios)
                  IconButton(tooltip: 'Micrófono, pinza o pastilla', icon: const Icon(Icons.mic_none), onPressed: _micro),
                IconButton(tooltip: 'Opciones', icon: const Icon(Icons.tune), onPressed: _opciones),
                // En el reproductor no hace nada, pero no se quita: así no se mueve lo demás.
                IconButton(tooltip: 'Pantalla completa', icon: const Icon(Icons.fullscreen), onPressed: _enReproductor ? null : () => _ponerEntera(true)),
              ]),
          body: SafeArea(child: util),
        ),
      ),
    );
  }
}

String numero(double x, [int decimales = 1]) => x.toStringAsFixed(decimales).replaceAll('.', ',');

// ---- Micrófono --------------------------------------------------------------

/// Lo que entra ahora por el micrófono, para enseñarlo en las opciones.
class EntradaViva {
  static final nivel = ValueNotifier<double>(0);
  static final lista = ValueNotifier<List<Microfono>>(const []);

  /// El que se está usando. '': el que haya elegido el sistema.
  static final usando = ValueNotifier<String>('');
}

/// Escucha mientras se ve la pantalla, y deja el micrófono al esconderla.
mixin _Escucha<T extends StatefulWidget> on State<T> {
  Timer? _reloj;
  int hz = 0, _van = 0;
  Object? fallo;
  bool sinPermiso = false, _pidiendo = false, _fuera = false;
  AppLifecycleListener? _vida;

  /// Cada cuánto se mira y con cuántas muestras. [nuevas]: las que han llegado desde la última vez.
  Duration get cada;
  void empieza(int hz);

  /// El micrófono que se quiere, y cuánto se sube.
  Ajustes get susAjustes;
  String? get entrada => susAjustes.musica.entradaAfinador;
  double get _subida => math.pow(10, (susAjustes.musica.subidas[EntradaViva.usando.value] ?? 0) / 20).toDouble();
  Float32List subido(Float32List l) {
    final g = _subida;
    if (g != 1) {
      for (var i = 0; i < l.length; i++) {
        l[i] *= g;
      }
    }
    return l;
  }
  void mirar(int nuevas);

  @override
  void initState() {
    super.initState();
    _vida = AppLifecycleListener(onHide: () {
      _callar();
      _dejar();
      alEsconder();
    }, onShow: () => sinPermiso ? null : unawaited(escuchar()));
    susAjustes.addListener(_mirarEntrada);
    unawaited(escuchar());
  }

  /// Los micrófonos que había al abrir, y el que se abrió.
  String _habia = '';
  int _abierto = -1, _quieto = 0, _desde = 0;
  bool _mirando = false;

  static int _cual(List<Microfono> l, String? n) => l.where((m) => m.nombre == n).firstOrNull?.id ?? -1;

  /// Si se elige otro, o se enchufa o desenchufa algo, se vuelve a abrir.
  Future<void> _mirarEntrada() async {
    if (_mirando || _pidiendo || hz == 0) return;
    _mirando = true;
    try {
      final l = await Sonido.actual.microfonos();
      if (_fuera || hz == 0) return;
      EntradaViva.lista.value = l;
      if (_cual(l, entrada) == _abierto && '${l.map((m) => m.id)}' == _habia) return;
      _dejar();
      await escuchar();
    } finally {
      _mirando = false;
    }
  }

  /// Al esconder la app, la nota de referencia se ha callado.
  void alEsconder() {}
  bool _referenciando = false;

  /// Hace sonar una nota para afinar de oído, sin escuchar mientras. null la calla y vuelve a escuchar.
  void _referencia(Toca? n, AjustesMusica m, {bool seguir = true}) {
    if (n == null) {
      _callar();
      if (seguir) unawaited(escuchar());
      return;
    }
    _dejar();
    try {
      Sonido.actual.nota(si: true, hz: n.hz(m.la), timbre: m.timbreNota, volumen: m.volumenNota);
      _referenciando = true;
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No suena la nota: ${motivo(e)}')));
    }
  }

  void _callar() {
    if (_referenciando) Sonido.actual.nota(si: false, hz: 440, timbre: 0, volumen: 0);
    _referenciando = false;
  }

  void _dejar() {
    _reloj?.cancel();
    _reloj = null;
    if (hz > 0) Sonido.actual.noEscuchar();
    hz = 0;
    EntradaViva.nivel.value = 0;
  }

  Future<void> escuchar() async {
    if (_pidiendo || hz > 0) return;
    _pidiendo = true;
    try {
      final l = await Sonido.actual.microfonos();
      _habia = '${l.map((m) => m.id)}';
      _abierto = _cual(l, entrada);
      final r = await Sonido.actual.escuchar(_abierto);
      if (_fuera) {
        if (r != null) Sonido.actual.noEscuchar();
        return;
      }
      fallo = null;
      sinPermiso = r == null;
      if (r != null) {
        hz = r;
        _quieto = _desde = 0;
        EntradaViva.lista.value = l;
        EntradaViva.usando.value = _abierto < 0 ? '' : entrada!;
        empieza(r);
        _van = Sonido.actual.oido(1).$1;
        _reloj = Timer.periodic(cada, (_) {
          final van = Sonido.actual.oido(1).$1;
          final ms = cada.inMilliseconds;
          if ((_desde += ms) >= 1500) {
            _desde = 0;
            unawaited(_mirarEntrada());
          }
          if (van == _van) {
            // Un micrófono desenchufado deja de mandar: se abre el que haya.
            if ((_quieto += ms) >= 2000) {
              _dejar();
              unawaited(escuchar());
            }
            return;
          }
          _quieto = 0;
          final n = van - _van;
          _van = van;
          if (!mounted) return;
          EntradaViva.nivel.value = Sonido.actual.oido(math.min(n, 4096)).$2.fold(0.0, (a, x) => math.max(a, x.abs()));
          mirar(n);
        });
      }
    } catch (e) {
      fallo = e;
    } finally {
      _pidiendo = false;
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    _fuera = true;
    susAjustes.removeListener(_mirarEntrada);
    _vida?.dispose();
    _callar();
    _dejar();
    super.dispose();
  }

  /// Lo que se enseña si no se puede escuchar. null si todo va bien.
  Widget? aviso() => !sinPermiso && fallo == null
      ? null
      : Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
                sinPermiso
                    ? 'Para oír tu instrumento hace falta permiso para usar el micrófono. No se graba nada.\n'
                        'Si no aparece la pregunta, dale el permiso en los ajustes de Android, en Aplicaciones › TotalAtril.'
                    : 'No se puede usar el micrófono: ${motivo(fallo!)}',
                textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: escuchar, child: const Text('Permitir el micrófono')),
          ]),
        );
}

/// Elegir por dónde entra el sonido, con lo que llega y, en el afinador, cuánto se sube.
class ElegirEntrada extends StatelessWidget {
  const ElegirEntrada(this.valor, this.alElegir, {super.key, this.subida, this.alSubir});
  final String? valor;
  final ValueChanged<String?> alElegir;
  final double Function(String)? subida;
  final void Function(String, double)? alSubir;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([EntradaViva.lista, EntradaViva.usando]),
        builder: (context, _) {
          final l = EntradaViva.lista.value, n = EntradaViva.usando.value, t = Theme.of(context), db = subida?.call(n) ?? 0;
          final falta = valor != null && !l.any((m) => m.nombre == valor);
          return Column(mainAxisSize: MainAxisSize.min, children: [
            fichas<String?>(valor, [(null, 'Automático'), for (final m in l) (m.nombre, m.nombre), if (falta) (valor, '$valor (sin enchufar)')], alElegir),
            const SizedBox(height: 4),
            Text(
                l.isEmpty
                    ? 'Este Android no deja elegir: usa lo que enchufes.'
                    : falta
                        ? 'Mientras no lo enchufes, se usa el automático.'
                        : 'Automático: el que elija Android, normalmente el último enchufado.',
                textAlign: TextAlign.center,
                style: t.textTheme.bodySmall),
            const SizedBox(height: 8),
            Row(children: [
              const Text('Llega'),
              const SizedBox(width: 10),
              Expanded(
                child: ValueListenableBuilder(
                  valueListenable: EntradaViva.nivel,
                  builder: (context, x, _) {
                    // De −60 dB a 0.
                    final v = x <= 0 ? 0.0 : ((20 * math.log(x) / math.ln10 + db + 60) / 60).clamp(0.0, 1.0);
                    return LinearProgressIndicator(
                        value: v, minHeight: 10, borderRadius: BorderRadius.circular(5), color: v > 0.97 ? const Color(0xffd84315) : null, semanticsLabel: 'Nivel que llega');
                  },
                ),
              ),
            ]),
            if (subida != null)
              Row(children: [
                SizedBox(width: 92, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('Subir ${db.round()} dB'))),
                Expanded(child: Barra(nombre: 'Subir', texto: (v) => '${v.round()} dB', valor: db, max: 40, paso: 1, alCambiar: (v) => alSubir!(n, v))),
              ]),
          ]);
        },
      );
}

// ---- La de referencia y nombres ---------------------------------------------

/// La nota en grande: en castellano con su índice, y en cifrado americano debajo.
class _NombreNota extends StatelessWidget {
  const _NombreNota(this.nota, this.indice, {this.color});
  final NotaMusical? nota;
  final IndiceAcustico indice;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme, n = nota;
    final sub = TextStyle(fontSize: 26, color: color, fontWeight: FontWeight.w400);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      FittedBox(
        child: Text.rich(
          TextSpan(children: [
            TextSpan(text: n?.castellano ?? '–'),
            if (n != null) TextSpan(text: ' ${n.indice(indice)}', style: sub),
          ]),
          style: t.displayLarge?.copyWith(color: color, fontWeight: FontWeight.w600, height: 1.1),
        ),
      ),
      Text(
          n == null
              ? ' '
              : '${n.cifrado}${n.octava}${n.alterada ? '   (${n.otroCastellano} · ${n.otroCifrado}${n.octava})' : ''}',
          style: t.titleMedium?.copyWith(color: color)),
    ]);
  }
}

class _Referencia extends StatelessWidget {
  const _Referencia(this.ajustes);
  final Ajustes ajustes;

  void _poner(double la) {
    ajustes.musica.la = (la * 10).round() / 10;
    ajustes.musica.la = ajustes.musica.la.clamp(AjustesMusica.laMinimo, AjustesMusica.laMaximo);
    ajustes.musicaCambiada();
  }

  @override
  Widget build(BuildContext context) {
    final la = ajustes.musica.la;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton.filledTonal(
          tooltip: 'La más bajo', onPressed: () => _poner(la.ceilToDouble() - 1), icon: const Icon(Icons.remove)),
      BotonMenu<double>(
        tooltip: 'Elegir el La de referencia',
        onSelected: _poner,
        itemBuilder: (_) => [
          for (final (v, t) in const [
            (415.0, 'barroco'),
            (430.0, 'clásico'),
            (432.0, ''),
            (435.0, 'diapasón antiguo'),
            (440.0, 'normal'),
            (441.0, ''),
            (442.0, 'orquesta'),
            (443.0, ''),
            (444.0, ''),
            (466.0, 'coro antiguo'),
          ])
            PopupMenuItem(value: v, height: 40, child: Text('${v.round()} Hz${t.isEmpty ? '' : ' · $t'}')),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text('La = ${numero(la, la == la.roundToDouble() ? 0 : 1)} Hz', style: Theme.of(context).textTheme.titleMedium),
        ),
      ),
      IconButton.filledTonal(
          tooltip: 'La más alto', onPressed: () => _poner(la.floorToDouble() + 1), icon: const Icon(Icons.add)),
    ]);
  }
}

/// El instrumento elegido, con sus cuerdas o sus notas.
class _Cuerdas extends StatelessWidget {
  const _Cuerdas(this.ajustes, {required this.encendida, required this.alTocar, this.alElegir, this.junto});
  final Ajustes ajustes;
  final int? encendida;
  final void Function(Toca) alTocar;

  /// Al lado del botón del instrumento.
  final Widget? junto;

  /// Rodea al elegir: el afinador deja el micrófono mientras tanto.
  final Future<void> Function(Future<void> Function())? alElegir;

  @override
  Widget build(BuildContext context) {
    final m = ajustes.musica, l = m.actual;
    Future<void> elegir() => dialogo<void>(context: context, builder: (_) => _Elegir(ajustes));
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Expanded(
          child: Tooltip(
            message: 'Elegir instrumento',
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.fromLTRB(12, 0, 6, 0), minimumSize: const Size(0, 40)),
              onPressed: () => unawaited(alElegir == null ? elegir() : alElegir!(elegir)),
              child: Row(children: [
                Expanded(child: Text(l?.nombre ?? 'Elegir instrumento', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(height: 1.1))),
                const Icon(Icons.expand_more, size: 20),
              ]),
            ),
          ),
        ),
        if (junto case final j?) ...[const SizedBox(width: 8), j],
      ]),
      if (l != null) ...[
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 4, alignment: WrapAlignment.center, children: [
          for (final (i, c) in l.notas.indexed)
            ChoiceChip(
              label: Text([l.etiqueta(i), c.nota.castellano, '${c.nota.indice(m.indice)}'].where((x) => x.isNotEmpty).join(' ')),
              selected: encendida == i,
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => alTocar(c),
            ),
        ]),
        const SizedBox(height: 4),
        FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('Toca una para oírla y afinar de oído; otra vez, para callarla.', style: Theme.of(context).textTheme.bodySmall)),
      ],
    ]);
  }
}

// ---- Afinador ---------------------------------------------------------------

class _Afinador extends StatefulWidget {
  const _Afinador(this.ajustes, {super.key, required this.entera});
  final Ajustes ajustes;
  final bool entera;

  @override
  State<_Afinador> createState() => _AfinadorState();
}

class _AfinadorState extends State<_Afinador> with _Escucha {
  Oido? _oido;
  var _aguja = Aguja();
  double? _hz;
  @override
  Ajustes get susAjustes => widget.ajustes;

  @override
  Duration get cada => const Duration(milliseconds: 60);

  @override
  void empieza(int hz) {
    if (_oido?.hz != hz) _oido = Oido(hz);
    _aguja = Aguja();
    _hz = null;
  }

  @override
  void mirar(int nuevas) {
    final o = _oido!;
    final x = _aguja.poner(o.escuchar(subido(Sonido.actual.oido(o.muestras).$2))?.hz);
    if (x != _hz) setState(() => _hz = x);
  }

  /// La nota del instrumento que suena de referencia.
  Toca? _suena, _ultima;
  void _oir(Toca? n) {
    setState(() {
      _suena = n == _suena ? null : n;
      _ultima = _suena ?? _ultima;
      _hz = null;
    });
    _referencia(_suena, widget.ajustes.musica);
  }

  @override
  void alEsconder() => _suena = null;

  /// La última que se ha oído, o la que toca ahora el usuario; si no, la 1ª cuerda o la tónica.
  Toca _porOir() {
    final a = widget.ajustes.musica, i = a.actual;
    if (_ultima case final u? when i?.notas.contains(u) ?? false) return u;
    if (i == null || i.notas.isEmpty) return const Toca(69);
    if (_hz case final f?) {
      if (i.cerca(f, a.la) case (final n, _)?) return i.notas[n];
    }
    return i.notas.where((n) => n.nombre == 'Tónica').firstOrNull ?? i.notas.last;
  }

  /// Las dos formas de afinar, siempre a la vista: una calla a la otra.
  Widget _modo() => SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: false, icon: Icon(Icons.mic), label: Text('Escuchar')),
          ButtonSegment(value: true, icon: Icon(Icons.volume_up), label: Text('Sonar')),
        ],
        selected: {_suena != null},
        onSelectionChanged: (x) => _oir(x.single ? _porOir() : null),
      );

  @override
  Widget build(BuildContext context) {
    if (aviso() case final w? when _suena == null) return Center(child: Mesa.encajar(w, 400));
    final m = widget.ajustes.musica;
    return ListenableBuilder(
      listenable: widget.ajustes,
      builder: (context, _) {
        final f = _hz, suena = _suena;
        final cerca = f == null ? null : m.actual?.cerca(f, m.la);
        final suya = cerca == null ? null : m.actual!.notas[cerca.$1];
        // Una nota guardada con su altura exacta manda sobre la temperada.
        final r = f == null
            ? null
            : suya != null && suya.cents != 0
                ? (nota: suya.nota, cents: cerca!.$2)
                : notaDe(f, m.la);
        final cents = r?.cents ?? 0;
        // El La que habría que poner para que esta nota estuviera justa.
        final suLa = f == null ? null : f / r!.nota.hz(1);
        final escrita = r == null || m.transpositor == Transpositor.enDo ? null : NotaMusical(r.nota.midi + m.transpositor.semitonos);
        final pantalla = PantallaAfinador(
              nota: suena?.nota ?? r?.nota,
              cents: r?.cents,
              margen: m.margen,
              vista: m.vista,
              indice: m.indice,
              pie: suena != null ? 'Suena a ${numero(suena.hz(m.la), 2)} Hz: iguálala de oído' : switch (zonaDe(r?.cents, m.margen)) {
                Zona.nada => 'Toca una nota',
                Zona.justa => suya != null && suya.cents != 0 ? 'Afinada, como la guardaste' : 'Afinada',
                _ => cents > 0 ? 'Está alta: bájala' : 'Está baja: súbela',
              },
            );
        final zona = zonaDe(r?.cents, m.margen), alta = cents > 0;
        final aparato = Carcasa(
                material: Material3D.metal,
                titulo: m.actual?.nombre ?? 'Afinador',
                luces: [
                  (const Color(0xffff4338), zona != Zona.nada && zona != Zona.justa && !alta),
                  (const Color(0xff2bff7a), zona == Zona.justa),
                  (const Color(0xff2bff7a), zona == Zona.justa),
                  (const Color(0xffff4338), zona != Zona.nada && zona != Zona.justa && alta),
                ],
                child: pantalla);
        final encendida = suena == null ? cerca?.$1 : m.actual?.notas.indexOf(suena);
        if (widget.entera) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            child: Column(children: [
              Wrap(alignment: WrapAlignment.center, spacing: 10, children: [
                // Las cuerdas o notas de tu instrumento: se enciende la que suena.
                for (final (i, c) in (m.actual?.notas ?? const <Toca>[]).indexed)
                  InkWell(
                    onTap: () => _oir(c),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text([m.actual!.etiqueta(i), c.nota.castellano, '${c.nota.indice(m.indice)}'].where((x) => x.isNotEmpty).join(' '),
                          style: TextStyle(
                              color: i == encendida ? Colors.white : Colors.white54, fontSize: 15, fontWeight: FontWeight.w500)),
                    ),
                  ),
              ]),
              const SizedBox(height: 4),
              Expanded(child: aparato),
              const SizedBox(height: 8),
              _modo(),
            ]),
          );
        }
        return Mesa(
          aparato: aparato,
          bajo: Center(child: _modo()),
          mandos: Column(mainAxisSize: MainAxisSize.min, children: [
            _Cuerdas(widget.ajustes,
                encendida: encendida,
                alTocar: _oir,
                junto: SegmentedButton<VistaAfinador>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: [for (final v in VistaAfinador.values) ButtonSegment(value: v, label: rotulo(v.nombre))],
                  selected: {m.vista},
                  onSelectionChanged: (v) {
                    m.vista = v.single;
                    widget.ajustes.musicaCambiada();
                  },
                ),
                alElegir: (f) async {
                  if (_suena != null) _oir(null);
                  _dejar();
                  await f();
                  if (mounted) await escuchar();
                }),
            const Divider(height: 10),
            // Siempre ocupa lo mismo, suene o no suene algo.
            SizedBox(
              height: 22,
              child: FittedBox(
                  fit: BoxFit.scaleDown, child: Text(r == null ? ' ' : '${numero(f!, 2)} Hz. Con el La a ${numero(suLa!)} estaría justa.')),
            ),
            if (m.transpositor != Transpositor.enDo)
              SizedBox(
                height: 22,
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(escrita == null ? ' ' : 'En tu partitura se lee ${escrita.castellano} (${escrita.cifrado}).')),
              ),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              _Referencia(widget.ajustes),
              Flexible(
                child: TextButton(
                  style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
                  onPressed: r == null || suLa! < AjustesMusica.laMinimo || suLa > AjustesMusica.laMaximo
                      ? null
                      : () {
                          m.la = (suLa * 10).round() / 10;
                          widget.ajustes.musicaCambiada();
                        },
                  child: const FittedBox(child: Text('Usar lo que suena')),
                ),
              ),
            ]),
          ]),
        );
      },
    );
  }
}

// ---- Notas de referencia ----------------------------------------------------

class _Notas extends StatefulWidget {
  const _Notas(this.ajustes, {super.key, required this.entera});
  final Ajustes ajustes;
  final bool entera;

  @override
  State<_Notas> createState() => _NotasState();
}

class _NotasState extends State<_Notas> {
  int? _suena;

  /// Lo que se aparta de la temperada, si es una nota guardada así.
  double _cents = 0;
  AppLifecycleListener? _vida;
  Ajustes get a => widget.ajustes;
  AjustesMusica get m => a.musica;

  /// Del Do 0 al Si 8 del índice internacional.
  static const _grave = 12, _aguda = 119;

  @override
  void initState() {
    super.initState();
    _vida = AppLifecycleListener(onHide: () => _tocar(null));
    a.addListener(_aplicar);
  }

  @override
  void dispose() {
    a.removeListener(_aplicar);
    _vida?.dispose();
    _suena = null;
    _aplicar();
    super.dispose();
  }

  void _aplicar() =>
      Sonido.actual.nota(si: _suena != null, hz: Toca(_suena ?? 69, '', _cents).hz(m.la), timbre: m.timbreNota, volumen: m.volumenNota);

  /// La misma nota la calla.
  void _tocar(int? n, [double cents = 0]) {
    if (n != null && (n < _grave || n > _aguda)) return;
    setState(() {
      _suena = n == _suena && cents == _cents ? null : n;
      _cents = cents;
    });
    try {
      _aplicar();
    } catch (e) {
      _suena = null;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No suena la nota: ${motivo(e)}')));
    }
  }

  void _cambio(VoidCallback f) {
    f();
    a.musicaCambiada();
  }

  void _octava(int o) {
    if (o < 0 || o > 8) return;
    // La nota que suena sube o baja con ella.
    if (_suena case final n?) _suena = n + (o - m.octava) * 12;
    _cambio(() => m.octava = o);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: a,
        builder: (context, _) {
          final n = _suena;
          Widget flecha(int d, IconData i, String x) => IconButton.filledTonal(
              tooltip: x, onPressed: m.octava + d < 0 || m.octava + d > 8 ? null : () => _octava(m.octava + d), icon: Icon(i));
          final piano = LayoutBuilder(builder: (context, c) {
            // Con sitio, dos octavas.
            final dePie = widget.entera && c.maxWidth <= 620 && c.maxHeight > c.maxWidth * 1.2, lado = dePie && m.pianoDeLado;
            final dos = c.maxWidth > 620 || dePie && !lado, base = 12 * ((dos ? math.min(m.octava, 7) : m.octava) + 1);
            final teclas = [for (final b in [base, if (dos) base + 12]) Expanded(child: _Teclado(b, encendida: n, alTocar: _tocar, deLado: lado))];
            return Carcasa(
              material: Material3D.lacado,
              titulo: 'TotalAtril',
              child: Column(children: [
                SizedBox(
                  height: (c.maxHeight * (dePie ? 0.2 : 0.3)).clamp(44, 130),
                  child: Row(children: [
                    flecha(-1, Icons.chevron_left, 'Octava más grave'),
                    const SizedBox(width: 6),
                    Expanded(
                      child: SizedBox.expand(
                        child: Lcd(
                          fondo: const Color(0xff9fc3e6),
                          child: FittedBox(
                            child: SizedBox(
                              width: 190,
                              child: Column(children: [
                                SizedBox(
                                  height: 74,
                                  child: n == null
                                      ? Center(
                                          child: Text(
                                              'Toca una tecla\nÍndice ${NotaMusical(base).indice(m.indice)}${m.octava == 4 ? ' (central)' : ''}',
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(fontSize: 19)))
                                      : FittedBox(child: _NombreNota(NotaMusical(n), m.indice, color: Lcd.tinta)),
                                ),
                                Text(n == null ? ' ' : '${numero(Toca(n, '', _cents).hz(m.la), 2)} Hz'),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    flecha(1, Icons.chevron_right, 'Octava más aguda'),
                  ]),
                ),
                const SizedBox(height: 6),
                // El fieltro rojo de los pianos.
                Container(height: 4, color: const Color(0xff8c1d26)),
                Expanded(
                  child: lado
                      // El grave abajo: como si se girara el piano.
                      ? RotatedBox(quarterTurns: 3, child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: teclas))
                      : dePie
                          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [teclas.last, const SizedBox(height: 8), teclas.first])
                          : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: teclas),
                ),
              ]),
            );
          });
          final callar =
              FilledButton.tonalIcon(onPressed: n == null ? null : () => _tocar(null), icon: const Icon(Icons.stop), label: const Text('Callar'));
          if (widget.entera) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
              child: Column(children: [Expanded(child: piano), const SizedBox(height: 6), callar]),
            );
          }
          return Mesa(
            aparato: piano,
            bajo: Row(children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(children: [
                    for (final (i, x) in const ['Puro', 'Lleno', 'Órgano'].indexed)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: ChoiceChip(
                            label: Text(x),
                            selected: m.timbreNota == i,
                            showCheckmark: false,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => _cambio(() => m.timbreNota = i)),
                      ),
                  ]),
                ),
              ),
              callar,
            ]),
            mandos: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 156), child: FittedBox(fit: BoxFit.scaleDown, child: _Referencia(a))),
                const SizedBox(width: 6),
                const Icon(Icons.volume_up, size: 20),
                Expanded(child: Barra(nombre: 'Volumen', texto: (v) => '${(v * 100).round()} %', valor: m.volumenNota, paso: 0.05, alCambiar: (v) => _cambio(() => m.volumenNota = v))),
              ]),
              const SizedBox(height: 4),
              _Cuerdas(a,
                  encendida: switch (m.actual?.notas.indexWhere((x) => x.midi == n && x.cents == _cents)) { final int i when i >= 0 => i, _ => null },
                  alTocar: (x) => _tocar(x.midi, x.cents)),
            ]),
          );
        },
      );
}

/// Una octava de piano.
class _Teclado extends StatelessWidget {
  const _Teclado(this.base, {required this.encendida, required this.alTocar, this.deLado = false});
  final int base;

  /// Girado: los nombres se escriben derechos.
  final bool deLado;
  final int? encendida;
  final void Function(int) alTocar;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth / 7, p = Theme.of(context).colorScheme.primary;
        Widget tecla(int tono, double x, double ancho, double alto, Color fondo, Color letra) {
          final n = NotaMusical(base + tono), si = encendida == base + tono;
          return Positioned(
            left: x,
            top: 0,
            width: ancho,
            height: alto,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: Semantics(
                button: true,
                label: n.castellano,
                excludeSemantics: true,
                child: Material(
                  key: ValueKey('tecla $tono'),
                  color: si ? p : fondo,
                  shape: RoundedRectangleBorder(
                      side: const BorderSide(color: Color(0xff50565c)),
                      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(6))),
                  child: InkWell(
                    onTap: () => alTocar(base + tono),
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: FittedBox(
                          child: RotatedBox(
                            quarterTurns: deLado ? 1 : 0,
                            child: Text(deLado ? '${n.castellano} · ${n.cifrado}' : '${n.castellano}\n${n.cifrado}',
                                textAlign: TextAlign.center,
                                textScaler: TextScaler.noScaling,
                                style: TextStyle(fontSize: deLado ? 17 : 13, height: 1.25, color: si ? Colors.white : letra)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return Stack(children: [
          for (final (i, t) in const [0, 2, 4, 5, 7, 9, 11].indexed)
            tecla(t, w * i, w, c.maxHeight, const Color(0xfffbfbf8), const Color(0xff23282d)),
          for (final (i, t) in const [(1, 1), (2, 3), (4, 6), (5, 8), (6, 10)])
            tecla(t, w * i - w * 0.32, w * 0.64, c.maxHeight * 0.6, const Color(0xff23282d), Colors.white),
        ]);
      });
}
