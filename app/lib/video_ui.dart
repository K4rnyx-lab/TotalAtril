// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'abridor.dart';
import 'ajustes.dart';
import 'archivos.dart';
import 'barras.dart';
import 'efectos.dart';
import 'grabacion.dart';
import 'grabadora_ui.dart';
import 'mas_reproductor.dart';
import 'mesa.dart';
import 'movible.dart';
import 'renombrar.dart';
import 'tocar.dart';
import 'video.dart';

/// Abre un vídeo, o algo de la red. [lista]: de dónde salen el anterior y el siguiente.
/// Lo que devuelve es el que se quiere oír en el reproductor de audio, si se ha pedido.
Future<Elemento?> verVideo(NavigatorState nav, Abridor ab, Elemento e, {List<Elemento> lista = const []}) async {
  if (!MotorVideo.actual.hay || ab.grabadora.activa) {
    avisoCorto(nav, ab.grabadora.activa ? 'Se está grabando: para la grabación para ver un vídeo.' : 'Los vídeos, de momento, solo se ven en Android.');
    return null;
  }
  await callarOidor(ab);
  return nav.mounted ? await nav.push<Elemento>(MaterialPageRoute(builder: (_) => PantallaVideo(ab, e, lista: lista))) : null;
}

class PantallaVideo extends StatefulWidget {
  const PantallaVideo(this.ab, this.elemento, {super.key, this.lista = const []});
  final Abridor ab;
  final Elemento elemento;
  final List<Elemento> lista;

  @override
  State<PantallaVideo> createState() => _PantallaVideoState();
}

class _PantallaVideoState extends State<PantallaVideo> with WidgetsBindingObserver {
  Ajustes get a => widget.ab.ajustes;
  late Elemento _e = widget.elemento;
  late final v = Mirador(a.efectos, a.tamanoTexto)
    ..alAcabar = _alAcabar
    ..alDejar = (id, va, dura) {
      if (a.seguirAudio) a.ponerPorDonde(id, va, dura);
    };

  /// Los mandos, encima de la imagen: se esconden solos mientras se ve.
  bool _mandos = true, _ventanita = false;
  Timer? _esconder;

  /// Lo que se está cambiando con el dedo: «Volumen 120 %».
  String? _letrero;
  Timer? _quitaLetrero;
  double? _brillo;
  Offset? _toque;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    MotorVideo.actual.alVentanita = (si) => mounted ? setState(() => _ventanita = si) : null;
    pantallaLlena(true);
    unawaited(_abrir(_e));
    _ver();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    MotorVideo.actual.alVentanita = null;
    _esconder?.cancel();
    _quitaLetrero?.cancel();
    v.dispose();
    unawaited(SystemChrome.setPreferredOrientations(const []));
    pantallaLlena(false);
    super.dispose();
  }

  /// En otra aplicación se para, salvo que se haya dejado en su ventanita.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused && v.suena) unawaited(v.pausar(true));
  }

  Future<void> _abrir(Elemento e) => v.abrir(e.id, titulo: e.nombre, como: a.comoTocar(e.id), desde: a.seguirAudio ? a.porDonde(e.id) ?? Duration.zero : Duration.zero);

  Elemento? _vecino(int s) {
    final l = widget.lista, i = l.indexWhere((e) => e.id == _e.id), j = i + s;
    return i >= 0 && j >= 0 && j < l.length ? l[j] : null;
  }

  void _pasar(Elemento? e) {
    if (e == null) return;
    setState(() => _e = e);
    unawaited(_abrir(e));
    _ver();
  }

  void _alAcabar() {
    if (!mounted) return;
    switch (a.alFinal) {
      case AlFinal.uno:
        unawaited(v.ir(Duration.zero));
      case AlFinal.lista:
        _pasar(_vecino(1) ?? (widget.lista.length > 1 ? widget.lista.first : null));
      case AlFinal.parar:
        setState(() => _mandos = true);
    }
  }

  void _ver() {
    _esconder?.cancel();
    if (!_mandos) setState(() => _mandos = true);
    _esconder = Timer(const Duration(seconds: 5), () {
      if (mounted && v.suena && ModalRoute.of(context)?.isCurrent == true) setState(() => _mandos = false);
    });
  }

  void _di(String x) {
    setState(() => _letrero = x);
    _quitaLetrero?.cancel();
    _quitaLetrero = Timer(const Duration(milliseconds: 900), () => mounted ? setState(() => _letrero = null) : null);
  }

  void _poner(ComoTocar c, {bool guardar = true}) {
    unawaited(v.cambiar(c));
    if (guardar) a.ponerComoTocar(_e.id, c);
  }

  void _saltar(int s) {
    unawaited(v.ir(v.va + Duration(seconds: s)));
    _di('${s > 0 ? '+' : '−'}${s.abs()} s');
  }

  Future<void> _capturar() async {
    final nav = Navigator.of(context), va = v.va;
    try {
      final f = await MotorVideo.actual.capturar();
      if (a.grabaciones == null && (!mounted || !await elegirCarpetaGrabaciones(nav, widget.ab))) return;
      final n = await widget.ab.archivos.guardarEn(f, a.grabaciones!.id, '${partir(_e.nombre).$1} ${duracion(va).replaceAll(':', '.')}.png');
      avisoCorto(nav, 'Foto guardada: ${n.nombre}');
    } catch (x) {
      avisar(nav, 'No se ha podido hacer la foto', x);
    }
  }

  Future<void> _enPequeno() async {
    final nav = Navigator.of(context);
    try {
      if (!await MotorVideo.actual.ventanita()) avisoCorto(nav, 'Este aparato no tiene ventanitas: hace falta Android 8 o más nuevo.');
    } catch (x) {
      avisar(nav, 'No se ha podido hacer', x);
    }
  }

  // ---- «Más» ----

  int _grupo = 0;
  void _mas() => unawaited(ventana<void>(
        context,
        'Más opciones',
        (d) => StatefulBuilder(
          builder: (d, pinta) => ListenableBuilder(
            listenable: Listenable.merge([v, a]),
            builder: (d, _) => pestanasMas(_grupo, [
              ('Imagen', Icons.movie_outlined, _imagen(d)),
              ('Sonido', Icons.graphic_eq, _sonido(d)),
              ('Textos', Icons.subtitles_outlined, _textos(d)),
              ('Ver', Icons.playlist_play, _verlo(d)),
            ], (i) => pinta(() => _grupo = i)),
          ),
        ),
        ancho: anchoMas(context),
      ));

  VoidCallback _fuera(BuildContext d, VoidCallback f) => () {
        Navigator.pop(d);
        f();
      };

  Widget _imagen(BuildContext d) => enColumnas(d, [
        Elegir<Proporcion>('Forma de la imagen', v.proporcion, [for (final p in Proporcion.values) (p, p.nombre)], (p) => unawaited(v.ponerProporcion(p))),
        FilaMas(Icons.photo_camera_outlined, 'Guardar una foto de lo que se ve', _fuera(d, () => unawaited(_capturar()))),
        FilaMas(Icons.picture_in_picture_alt, 'En una ventanita, sobre lo demás', _fuera(d, () => unawaited(_enPequeno()))),
        FilaMas(Icons.cast, 'Enviar a la tele…', () => unawaited(enviarATele(context, v)), valor: v.teleVa < 0 ? 'No' : v.teles.elementAtOrNull(v.teleVa), si: v.teleVa >= 0),
        FilaMas(Icons.screen_rotation, 'Girar la pantalla', () {
          final tumbada = MediaQuery.orientationOf(context) == Orientation.landscape;
          Navigator.pop(d);
          unawaited(SystemChrome.setPreferredOrientations(
              tumbada ? const [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown] : const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]));
        }),
      ]);

  static String _ms(double x) => x == 0 ? 'A la vez' : '${(x.abs() / 1000).toStringAsFixed(2).replaceFirst('.', ',')} s ${x < 0 ? 'antes' : 'después'}';
  static String _cien(double x) => '${(x * 100).round()} %';

  Widget _pista(String nombre, List<Pista> l, int va, {required bool texto}) {
    final ops = [(-1, texto ? 'Ninguno' : 'Sin sonido'), for (final (i, p) in l.indexed) (p.id, p.nombre.isEmpty ? 'Pista ${i + 1}' : p.nombre)];
    return Elegir<int>(nombre, ops.any((o) => o.$1 == va) ? va : -1, ops, (x) => unawaited(v.ponerPista(x, texto: texto)));
  }

  /// Lo que libVLC sabe hacer sin abrir otra vez el sonido.
  static const _canales = [Canales.estereo, Canales.cambiados, Canales.izquierdo, Canales.derecho, Canales.mono];

  Widget _sonido(BuildContext d) {
    final c = v.como, e = a.efectos;
    void efectos(Efectos x) {
      ponerEfectos(widget.ab, x);
      unawaited(v.ponerEfectos(x));
    }

    return enColumnas(d, [
      _pista('Pista de sonido', v.pistas.audio, v.pistas.audioVa, texto: false),
      FilaMas(Icons.equalizer, 'Ecualizador…', () async {
        await ecualizador(context, widget.ab, alCambiar: (x) => unawaited(v.ponerEfectos(x)));
      }, valor: !e.ecualiza ? 'Apagado' : e.preparado ?? 'A mi gusto', si: e.ecualiza),
      Elegir<Canales>('Canales', _canales.contains(e.canales) ? e.canales : Canales.estereo, [for (final x in _canales) (x, x.nombre)], (x) => efectos(a.efectos.con(canales: x))),
      FilaMas(Icons.music_note, 'Solo el sonido, con tono y efectos…', !_oible(_e) ? null : _fuera(d, () => Navigator.pop(context, _e))),
      LineaMas('Volumen', _cien(c.volumen), c.volumen, 0, 2, 0.05, (x) => _poner(v.como.con(volumen: x)), _cien),
      LineaMas('Retraso del sonido', _ms(v.retrasoAudio.toDouble()), v.retrasoAudio.toDouble(), -3000, 3000, 50, (x) => unawaited(v.ponerRetraso(x.round(), texto: false)), _ms),
    ], corte: 4);
  }

  Widget _textos(BuildContext d) => enColumnas(d, [
        _pista('Subtítulos', v.pistas.texto, v.pistas.textoVa, texto: true),
        FilaMas(Icons.file_open_outlined, 'Añadir un archivo de subtítulos…', _fuera(d, () => unawaited(_subtitulos()))),
        Elegir<TamanoTexto>('Tamaño', a.tamanoTexto, [for (final t in TamanoTexto.values) (t, t.nombre)], (t) {
          a.tamanoTexto = t;
          unawaited(v.ponerTamano(t));
        }),
        LineaMas('Retraso de los subtítulos', _ms(v.retrasoTexto.toDouble()), v.retrasoTexto.toDouble(), -10000, 10000, 100, (x) => unawaited(v.ponerRetraso(x.round(), texto: true)), _ms),
      ]);

  Widget _verlo(BuildContext d) {
    final c = v.como, n = a.marcadores(_e.id).length, caps = v.pistas.capitulos, t = Theme.of(d).textTheme;
    return enColumnas(d, [
      Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Al llegar al final', style: t.labelLarge),
        const SizedBox(height: 4),
        fichas(a.alFinal, [for (final x in AlFinal.values) (x, x.nombre)], (x) => a.alFinal = x),
      ]),
      LineaMas('Velocidad', _cien(c.velocidad), c.velocidad, 0.25, 2, 0.05, (x) => _poner(v.como.con(velocidad: x)), _cien),
      SiMas('Seguir por donde lo dejé', a.seguirAudio, (x) => a.seguirAudio = x),
      FilaMas(Icons.toc, 'Capítulos…', caps.isEmpty ? null : () => unawaited(_capitulos()), valor: caps.isEmpty ? 'No tiene' : '${caps.length}'),
      FilaMas(Icons.bookmark_outline, 'Marcadores…', () => unawaited(marcadores(context, a, _e.id, v, () => v.va, v.ir)), valor: n == 0 ? 'Ninguno' : '$n', si: n > 0),
      FilaMas(Icons.bedtime_outlined, 'Apagar solo…', () => unawaited(apagarSolo(context, v)), valor: textoApagar(v), si: v.apagaEn != null || v.apagaAlFinal),
    ], corte: 3);
  }

  /// Un archivo de verdad: lo de la red no se puede pasar al reproductor de audio.
  static bool _oible(Elemento e) => e.id.startsWith('content:') || e.id.startsWith('/');

  Future<void> _subtitulos() async {
    final nav = Navigator.of(context);
    try {
      final e = (await widget.ab.archivos.elegirArchivos())?.firstOrNull;
      if (e == null) return;
      if (!const ['srt', 'ass', 'ssa', 'vtt', 'sub', 'smi', 'ttml'].contains(e.nombre.split('.').last.toLowerCase())) {
        return avisoCorto(nav, '«${e.nombre}» no es de subtítulos: suelen acabar en .srt, .ass o .vtt.');
      }
      await MotorVideo.actual.subtitulos(await widget.ab.archivos.preparar(e.id));
    } catch (x) {
      avisar(nav, 'No se han podido añadir', x);
    }
  }

  Future<void> _capitulos() => ventana<void>(
        context,
        'Capítulos',
        (d) => SizedBox(
          height: 280,
          child: ListenableBuilder(
            listenable: v,
            builder: (d, _) => Material(
              type: MaterialType.transparency,
              child: ListView(padding: EdgeInsets.zero, children: [
                for (final (i, c) in v.pistas.capitulos.indexed)
                  ListTile(
                    selected: i == v.capitulo,
                    dense: true,
                    leading: Text(duracion(c.en)),
                    title: Text(c.nombre.isEmpty ? 'Capítulo ${i + 1}' : c.nombre, maxLines: 2, overflow: TextOverflow.ellipsis),
                    onTap: () => unawaited(MotorVideo.actual.capitulo(i)),
                  ),
              ]),
            ),
          ),
        ),
      );

  // ---- La pantalla ----

  Widget _boton(IconData i, String x, VoidCallback? f, {double t = 26, bool si = false}) => IconButton(
        tooltip: x,
        iconSize: t,
        color: si ? const Color(0xffffb300) : Colors.white,
        disabledColor: Colors.white30,
        onPressed: f == null
            ? null
            : () {
                f();
                _ver();
              },
        icon: Icon(i),
      );

  Widget _encima(BuildContext context) {
    Widget fondo(bool arriba, Widget w) => DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
                begin: arriba ? Alignment.topCenter : Alignment.bottomCenter, end: arriba ? Alignment.bottomCenter : Alignment.topCenter, colors: const [Color(0xd9000000), Color(0x00000000)]),
          ),
          child: SafeArea(top: arriba, bottom: !arriba, child: w),
        );
    final largo = MediaQuery.sizeOf(context).width >= 560;
    return Column(children: [
      fondo(
        true,
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 16),
          child: Row(children: [
            _boton(Icons.arrow_back, 'Volver', () => Navigator.pop(context)),
            Expanded(child: Text(_e.nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600))),
            if (largo) ...[
              _boton(Icons.photo_camera_outlined, 'Guardar una foto', () => unawaited(_capturar())),
              _boton(Icons.picture_in_picture_alt, 'En una ventanita', () => unawaited(_enPequeno())),
            ],
            _boton(Icons.cast, 'Enviar a la tele', () => unawaited(enviarATele(context, v)), si: v.teleVa >= 0),
            _boton(Icons.more_vert, 'Más opciones', _mas),
          ]),
        ),
      ),
      const Spacer(),
      fondo(
        false,
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 20, 12, 6),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Text(duracion(v.va), style: const TextStyle(color: Colors.white)),
              const SizedBox(width: 10),
              Expanded(child: _Tiempo(v, [for (final m in a.marcadores(_e.id)) m.en], alTocar: _ver, alSoltar: () => a.ponerComoTocar(_e.id, v.como))),
              const SizedBox(width: 10),
              Text(v.dura == Duration.zero ? 'En directo' : duracion(v.dura), style: const TextStyle(color: Colors.white)),
            ]),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                _boton(Icons.repeat_one, v.como.a == null ? 'Marcar dónde empieza el trozo' : v.como.b == null ? 'Marcar dónde acaba el trozo' : 'Dejar de repetir el trozo', _marcar, si: v.como.a != null),
                _boton(Icons.skip_previous, 'Anterior', _vecino(-1) == null ? null : () => _pasar(_vecino(-1)), t: 32),
                _boton(Icons.replay_10, '10 segundos atrás', () => _saltar(-10), t: 32),
                _boton(v.suena ? Icons.pause_circle_filled : Icons.play_circle_fill, v.suena ? 'Pausa' : 'Seguir', () => unawaited(v.pausar(v.suena)), t: 54),
                _boton(Icons.forward_10, '10 segundos adelante', () => _saltar(10), t: 32),
                _boton(Icons.skip_next, 'Siguiente', _vecino(1) == null ? null : () => _pasar(_vecino(1)), t: 32),
                _boton(Icons.aspect_ratio, 'Forma de la imagen', () {
                  final l = [Proporcion.normal, Proporcion.llena, Proporcion.estira], p = l[(l.indexOf(v.proporcion) + 1) % l.length];
                  unawaited(v.ponerProporcion(p));
                  _di(p.nombre);
                }, si: v.proporcion != Proporcion.normal),
              ]),
            ),
          ]),
        ),
      ),
    ]);
  }

  void _marcar() {
    final c = v.como, va = v.va;
    if (c.a == null || c.b != null) return _poner(c.trozo(c.a == null ? va : null, null), guardar: c.a != null);
    final (x, y) = va < c.a! ? (va, c.a!) : (c.a!, va);
    if (y - x < Oidor.minTrozo) return avisoCorto(Navigator.of(context), 'Deja que avance un poco más antes de marcar el final.');
    _poner(c.trozo(x, y));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
          backgroundColor: Colors.black,
          body: ListenableBuilder(
            listenable: Listenable.merge([v, a]),
            builder: (context, _) => LayoutBuilder(
              builder: (context, z) => Stack(fit: StackFit.expand, children: [
                MotorVideo.actual.vista(),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _mandos && v.suena ? setState(() => _mandos = false) : _ver(),
                  onDoubleTapDown: (d) => _toque = d.localPosition,
                  onDoubleTap: () {
                    final x = (_toque?.dx ?? 0) / z.maxWidth;
                    x < 0.35 ? _saltar(-10) : x > 0.65 ? _saltar(10) : unawaited(v.pausar(v.suena));
                  },
                  onVerticalDragStart: (d) => _toque = d.localPosition,
                  // A la derecha, el volumen; a la izquierda, el brillo.
                  onVerticalDragUpdate: (d) {
                    final s = -d.delta.dy / z.maxHeight * 1.2;
                    if ((_toque?.dx ?? 0) > z.maxWidth / 2) {
                      _poner(v.como.con(volumen: v.como.volumen + s), guardar: false);
                      _di('Volumen ${_cien(v.como.volumen)}');
                    } else {
                      final b = _brillo = ((_brillo ?? 0.5) + s).clamp(0.02, 1.0);
                      unawaited(MotorVideo.actual.brillo(b));
                      _di('Brillo ${_cien(b)}');
                    }
                  },
                  onVerticalDragEnd: (_) => a.ponerComoTocar(_e.id, v.como),
                ),
                if (v.falla case final x? when !_ventanita)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text('No se puede ver. ${motivo(x)}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16)),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: () => unawaited(_abrir(_e)), child: const Text('Probar otra vez')),
                      ]),
                    ),
                  ),
                if (!_ventanita) ...[
                  if (_mandos) _encima(context),
                  if (_letrero case final x?)
                    IgnorePointer(
                      child: Center(
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: const Color(0xb3000000), borderRadius: BorderRadius.circular(12)),
                          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10), child: Text(x, style: const TextStyle(color: Colors.white, fontSize: 22))),
                        ),
                      ),
                    ),
                ],
              ]),
            ),
          ),
        );
}

/// Por dónde va: se toca o se arrastra.
class _Tiempo extends StatelessWidget {
  const _Tiempo(this.v, this.marcas, {required this.alTocar, required this.alSoltar});
  final Mirador v;
  final List<Duration> marcas;
  final VoidCallback alTocar, alSoltar;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, z) {
        final d = v.dura.inMilliseconds, hay = d > 0 && v.salta;
        double en(Duration? x) => x == null || d == 0 ? -1 : x.inMilliseconds / d;
        void ir(double x) {
          unawaited(v.ir(Duration(milliseconds: (x / z.maxWidth * d).round().clamp(0, d))));
          alTocar();
        }

        return Semantics(
          slider: true,
          label: 'Por dónde va',
          value: duracion(v.va),
          increasedValue: hay ? duracion(v.va + const Duration(seconds: 10)) : null,
          decreasedValue: hay ? duracion(v.va < const Duration(seconds: 10) ? Duration.zero : v.va - const Duration(seconds: 10)) : null,
          onIncrease: hay ? () => unawaited(v.ir(v.va + const Duration(seconds: 10))) : null,
          onDecrease: hay ? () => unawaited(v.ir(v.va - const Duration(seconds: 10))) : null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: hay ? (e) => ir(e.localPosition.dx) : null,
            onHorizontalDragUpdate: hay ? (e) => ir(e.localPosition.dx) : null,
            child: CustomPaint(
              size: Size(z.maxWidth, 36),
              painter: _PintaTiempo(en(v.va), en(v.como.a), en(v.como.b), [for (final m in marcas) en(m)], [for (final c in v.pistas.capitulos) en(c.en)], Theme.of(context).colorScheme.inversePrimary),
            ),
          ),
        );
      });
}

class _PintaTiempo extends CustomPainter {
  _PintaTiempo(this.va, this.a, this.b, this.marcas, this.capitulos, this.color);
  final double va, a, b;
  final List<double> marcas, capitulos;
  final Color color;

  @override
  void paint(Canvas k, Size z) {
    final y = z.height / 2, p = Paint()..strokeWidth = 5..strokeCap = StrokeCap.round;
    k.drawLine(Offset(0, y), Offset(z.width, y), p..color = Colors.white30);
    if (a >= 0 && b >= 0) k.drawRect(Rect.fromLTRB(a * z.width, y - 9, b * z.width, y + 9), Paint()..color = const Color(0x66ffb300));
    if (va >= 0) k.drawLine(Offset(0, y), Offset(va.clamp(0, 1) * z.width, y), p..color = color);
    for (final c in capitulos) {
      if (c > 0) k.drawRect(Rect.fromCenter(center: Offset(c * z.width, y), width: 2, height: 9), Paint()..color = Colors.black);
    }
    for (final m in [...marcas, if (a >= 0) a, if (b >= 0) b]) {
      k.drawRect(Rect.fromCenter(center: Offset(m * z.width, y), width: 3, height: 18), Paint()..color = const Color(0xffffb300));
    }
    if (va >= 0) k.drawCircle(Offset(va.clamp(0, 1) * z.width, y), 9, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_PintaTiempo o) => true;
}

// ---- La tele -----------------------------------------------------------------

Future<void> enviarATele(BuildContext context, Mirador v) async {
  final nav = Navigator.of(context), m = MotorVideo.actual;
  try {
    await m.buscarTeles(true);
  } catch (x) {
    return avisar(nav, 'No se pueden buscar teles', x);
  }
  if (!context.mounted) return;
  await ventana<void>(
    context,
    'Enviar a la tele',
    (d) => ListenableBuilder(
      listenable: v,
      builder: (d, _) {
        Widget fila(int i, IconData icono, String n) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: FilaMas(icono, n, () {
                Navigator.pop(d);
                if (i == v.teleVa) return;
                unawaited(m.tele(i < 0 ? null : i).catchError((Object x) => avisar(nav, 'No se ha podido enviar', x)));
              }, si: i == v.teleVa),
            );
        return Column(mainAxisSize: MainAxisSize.min, children: [
          fila(-1, Icons.phone_android, 'Verlo en este aparato'),
          for (final (i, n) in v.teles.indexed.take(8)) fila(i, Icons.tv, n),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 12),
            Flexible(child: Text(v.teles.isEmpty ? 'Buscando teles con Chromecast en tu wifi…' : 'Buscando más…')),
          ]),
          const SizedBox(height: 8),
          Text('La tele y este aparato han de estar en la misma wifi. Algunos vídeos se convierten sobre la marcha y piden más trabajo a este aparato.',
              textAlign: TextAlign.center, style: Theme.of(d).textTheme.bodySmall),
        ]);
      },
    ),
  );
  // Con uno elegido se sigue mirando: si no, se perdería.
  if (v.teleVa < 0) await m.buscarTeles(false).catchError((Object e) => debugPrint('$e'));
}

// ---- La red --------------------------------------------------------------------

/// Una dirección de internet, o los ordenadores y discos de casa.
Future<void> abrirDeRed(NavigatorState nav, Abridor ab) async {
  if (!MotorVideo.actual.hay) return avisoCorto(nav, 'Abrir de la red, de momento, solo se puede en Android.');
  final r = await nav.push<(Elemento, List<Elemento>)>(MaterialPageRoute(builder: (_) => PantallaRed(ab)));
  if (r != null && nav.mounted) await verVideo(nav, ab, r.$1, lista: r.$2);
}

class PantallaRed extends StatefulWidget {
  const PantallaRed(this.ab, {super.key});
  final Abridor ab;

  @override
  State<PantallaRed> createState() => _PantallaRedState();
}

class _PantallaRedState extends State<PantallaRed> {
  final _m = MotorVideo.actual;
  final _dir = TextEditingController();

  /// Por dónde se ha ido entrando. Vacío: los aparatos que hay en la red.
  final _camino = <EnRed>[];
  final _l = <EnRed>[];
  bool _busca = true;
  Object? _falla;
  String? get _donde => _camino.lastOrNull?.id;

  @override
  void initState() {
    super.initState();
    _m
      ..alHallar = ((de, x) {
        if (!mounted || de != _donde || _l.any((y) => y.id == x.id)) return;
        setState(() => _l
          ..add(x)
          ..sort((a, b) => a.carpeta != b.carpeta ? (a.carpeta ? -1 : 1) : sinAcentos(a.nombre).compareTo(sinAcentos(b.nombre))));
      })
      ..alAcabarRed = ((de) => mounted && de == _donde ? setState(() => _busca = false) : null)
      ..alPedirClave = ((texto, nombre) => mounted ? unawaited(_clave(nombre)) : null);
    unawaited(_mirar());
  }

  @override
  void dispose() {
    _m
      ..alHallar = null
      ..alAcabarRed = null
      ..alPedirClave = null;
    unawaited(_m.dejarRed().catchError((Object e) => debugPrint('$e')));
    _dir.dispose();
    super.dispose();
  }

  Future<void> _mirar() async {
    setState(() {
      _l.clear();
      _busca = true;
      _falla = null;
    });
    try {
      await _m.explorar(_donde);
    } catch (e) {
      if (mounted) setState(() => (_falla = e, _busca = false));
    }
  }

  void _atras() {
    _camino.removeLast();
    unawaited(_mirar());
  }

  Future<void> _clave(String antes) async {
    final n = TextEditingController(text: antes), c = TextEditingController();
    final si = await dialogo<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Pide usuario y contraseña'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Son los de ese ordenador o disco. TotalAtril no los guarda.'),
          TextField(controller: n, decoration: const InputDecoration(labelText: 'Usuario')),
          TextField(controller: c, obscureText: true, decoration: const InputDecoration(labelText: 'Contraseña'), onSubmitted: (_) => Navigator.pop(d, true)),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Entrar'))],
      ),
    );
    await _m.clave(si == true ? n.text : null, c.text);
  }

  static bool _vale(EnRed x) => esVideo(x.nombre) || esAudio(x.nombre) && !esMidi(x.nombre);

  void _elegir(EnRed x) {
    if (x.carpeta) {
      _camino.add(x);
      return unawaited(_mirar());
    }
    if (!_vale(x)) return avisoCorto(Navigator.of(context), 'Aquí solo se abren vídeos y audios.');
    Elemento e(EnRed y) => Elemento(y.id, y.nombre);
    Navigator.pop(context, (e(x), [for (final y in _l) if (!y.carpeta && _vale(y)) e(y)]));
  }

  void _abrirDireccion(String x) {
    final u = direccionVale(x), a = widget.ab.ajustes;
    if (u == null) return avisoCorto(Navigator.of(context), 'Esa dirección no vale. Por ejemplo: https://…/concierto.mp4');
    // Con usuario y contraseña dentro, no se apunta.
    if (u.userInfo.isEmpty) a.direcciones = [u.toString(), for (final y in a.direcciones) if (y != u.toString()) y].take(6).toList();
    final n = Uri.decodeComponent(u.pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? u.host);
    Navigator.pop(context, (Elemento(u.toString(), n), const <Elemento>[]));
  }

  Future<void> _olvidar(String x) async {
    final a = widget.ab.ajustes;
    final si = await dialogo<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Quitar esta dirección?'),
        content: Text(x),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Quitar'))],
      ),
    );
    if (si == true) a.direcciones = [for (final y in a.direcciones) if (y != x) y];
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), a = widget.ab.ajustes;
    return PopScope(
      canPop: _camino.isEmpty,
      onPopInvokedWithResult: (ya, _) => ya ? null : _atras(),
      child: Scaffold(
        appBar: AppBar(title: const FittedBox(fit: BoxFit.scaleDown, child: Text('Abrir de la red')), toolbarHeight: 48),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _dir,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'Dirección', hintText: 'https://…', isDense: true, border: OutlineInputBorder()),
                    onSubmitted: _abrirDireccion,
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: () => _abrirDireccion(_dir.text), child: const Text('Abrir')),
              ]),
              ListenableBuilder(
                listenable: a,
                builder: (context, _) => a.direcciones.isEmpty
                    ? const SizedBox(height: 8)
                    : SizedBox(
                        height: 48,
                        child: ListView(scrollDirection: Axis.horizontal, children: [
                          for (final x in a.direcciones)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InputChip(
                                label: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 220), child: Text(x.replaceFirst(RegExp('^https?://'), ''), maxLines: 1, overflow: TextOverflow.ellipsis)),
                                onPressed: () => _abrirDireccion(x),
                                onDeleted: () => unawaited(_olvidar(x)),
                                deleteButtonTooltipMessage: 'Quitar esta dirección',
                              ),
                            ),
                        ]),
                      ),
              ),
              Row(children: [
                if (_camino.isNotEmpty) IconButton(tooltip: 'Carpeta de antes', onPressed: _atras, icon: const Icon(Icons.arrow_upward)),
                Expanded(child: Text(_camino.isEmpty ? 'En tu red' : _camino.map((x) => x.nombre).join(' › '), maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.titleMedium)),
                if (_busca) const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5))),
                IconButton(tooltip: 'Volver a mirar', onPressed: _mirar, icon: const Icon(Icons.refresh)),
              ]),
              Expanded(
                child: _falla != null
                    ? Center(child: Text('No se puede mirar. ${motivo(_falla!)}', textAlign: TextAlign.center))
                    : _l.isEmpty
                        ? Center(
                            child: Text(
                              !_busca && _camino.isNotEmpty
                                  ? 'Aquí no hay nada.'
                                  : 'Buscando ordenadores, discos y teles que compartan archivos en tu wifi. En el ordenador, la carpeta ha de estar compartida.',
                              textAlign: TextAlign.center,
                            ),
                          )
                        : ListView(children: [
                            for (final x in _l)
                              ListTile(
                                leading: Icon(x.carpeta ? (_camino.isEmpty ? Icons.dns_outlined : Icons.folder) : esVideo(x.nombre) ? Icons.movie : esAudio(x.nombre) ? Icons.music_note : Icons.insert_drive_file_outlined),
                                title: Text(x.nombre, maxLines: 2, overflow: TextOverflow.ellipsis),
                                enabled: x.carpeta || _vale(x),
                                onTap: () => _elegir(x),
                              ),
                          ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
