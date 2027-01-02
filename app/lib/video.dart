// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/widgets.dart';

import 'efectos.dart';
import 'tocar.dart';

const extensionesVideo = ['mp4', 'm4v', 'mkv', 'webm', 'avi', 'mov', 'mpg', 'mpeg', 'ts', 'm2ts', 'mts', '3gp', 'wmv', 'flv', 'ogv', 'asf', 'divx'];
bool esVideo(String nombre) => extensionesVideo.contains(nombre.split('.').last.toLowerCase());

/// Lo que se puede abrir escribiendo su dirección. Nada de discos.
const direccionesVideo = ['http', 'https', 'rtsp', 'rtmp', 'rtp', 'udp', 'mms', 'mmsh', 'smb', 'ftp', 'sftp', 'nfs', 'upnp'];
Uri? direccionVale(String x) {
  x = x.trim();
  final u = Uri.tryParse(x.contains('://') ? x : 'https://$x');
  return u != null && direccionesVideo.contains(u.scheme) && u.host.contains(RegExp(r'\w')) && !x.contains(RegExp(r'\s')) ? u : null;
}

/// Cómo se ve la imagen. Lo que se manda es lo que entiende Video.kt.
enum Proporcion {
  normal('Entera', ''),
  llena('Llenar, recortando', 'llena'),
  estira('Estirar', 'estira'),
  p169('16:9', '16:9'),
  p43('4:3', '4:3'),
  p1610('16:10', '16:10'),
  p185('1,85:1', '37:20'),
  p239('2,39:1', '239:100'),
  p1('1:1', '1:1');

  const Proporcion(this.nombre, this.manda);
  final String nombre, manda;
}

enum TamanoTexto {
  poco('Pequeños', 75),
  normal('Normales', 100),
  grande('Grandes', 140),
  enorme('Muy grandes', 190);

  const TamanoTexto(this.nombre, this.parte);
  final String nombre;
  final int parte;
}

@immutable
class EstadoVideo {
  const EstadoVideo({this.va = Duration.zero, this.dura = Duration.zero, this.suena = false, this.fin = false, this.error = false, this.salta = true, this.capitulo = -1});
  final Duration va, dura;
  final bool suena, fin, error, salta;
  final int capitulo;
}

/// Una pista de sonido o de subtítulos.
typedef Pista = ({int id, String nombre});

@immutable
class PistasVideo {
  const PistasVideo({this.audio = const [], this.texto = const [], this.audioVa = -1, this.textoVa = -1, this.capitulos = const [], this.ancho = 0, this.alto = 0});
  final List<Pista> audio, texto;
  final int audioVa, textoVa, ancho, alto;
  final List<Marcador> capitulos;
}

/// Algo de la red de casa: un ordenador, una carpeta o un archivo.
typedef EnRed = ({String id, String nombre, bool carpeta});

/// Lo que se ve. En Android, libVLC (Video.kt); en las pruebas, uno de mentira.
abstract class MotorVideo {
  static MotorVideo actual = VideoNativo();

  /// En Windows aún no.
  bool get hay;
  Widget vista();

  /// Empieza a verse solo. [opciones]: lo que libVLC solo admite al arrancar.
  Future<void> abrir(String id, {required Duration desde, required double velocidad, required double volumen, required List<String> opciones, Efectos? efectos});
  Future<void> cerrar();
  Future<EstadoVideo?> estado();
  Future<PistasVideo?> pistas();
  Future<void> suena(bool si);
  Future<void> ir(Duration a);
  Future<void> velocidad(double v);
  Future<void> volumen(double v);
  Future<void> ecualizador(Efectos e);
  Future<void> pista(int id, {required bool texto});
  Future<void> retraso(int ms, {required bool texto});
  Future<void> proporcion(Proporcion p);
  Future<void> capitulo(int n);
  Future<void> subtitulos(String ruta);

  /// Una foto de lo que se ve: dónde ha quedado.
  Future<String> capturar();

  /// false: este aparato no puede.
  Future<bool> ventanita();

  /// null: el de Android.
  Future<void> brillo(double? v);
  Future<void> buscarTeles(bool si);

  /// null: otra vez en este aparato.
  Future<void> tele(int? cual);

  /// Lo que hay en la red, o dentro de [donde]. Va llegando por [alHallar] hasta [alAcabarRed].
  Future<void> explorar(String? donde);
  Future<void> dejarRed();

  /// Con [nombre] null, no se entra.
  Future<void> clave(String? nombre, String clave);

  VoidCallback? alFin, alCambiarPistas;
  void Function(bool)? alVentanita;
  void Function(List<String> hay, int va)? alTeles;
  void Function(String? de, EnRed)? alHallar;
  void Function(String? de)? alAcabarRed;
  void Function(String texto, String nombre)? alPedirClave;
}

class VideoNativo extends MotorVideo {
  static const _canal = MethodChannel('totalatril/video');
  bool _oye = false;

  Future<T?> _di<T>(String que, [Object? x]) {
    if (!_oye) {
      _oye = true;
      _canal.setMethodCallHandler((l) async => _llega(l.method, l.arguments));
    }
    return _canal.invokeMethod<T>(que, x);
  }

  void _llega(String que, Object? x) {
    final m = x is Map ? x : const <Object?, Object?>{};
    switch (que) {
      case 'fin':
        alFin?.call();
      case 'pistas':
        alCambiarPistas?.call();
      case 'ventanita':
        alVentanita?.call(x == true);
      case 'teles':
        alTeles?.call((m['hay'] as List).cast<String>(), m['va'] as int);
      case 'red':
        alHallar?.call(m['de'] as String?, (id: m['id'] as String, nombre: m['nombre'] as String, carpeta: m['carpeta'] == true));
      case 'redFin':
        alAcabarRed?.call(x as String?);
      case 'clave':
        alPedirClave?.call(m['texto'] as String, m['nombre'] as String);
    }
  }

  @override
  bool get hay => Platform.isAndroid;
  @override
  Widget vista() => const AndroidView(viewType: 'totalatril/video', hitTestBehavior: PlatformViewHitTestBehavior.transparent);

  static List<num>? _numeros(Efectos? e) => e == null || !e.ecualiza ? null : [e.previo, ...e.bandas];

  @override
  Future<void> abrir(String id, {required Duration desde, required double velocidad, required double volumen, required List<String> opciones, Efectos? efectos}) => _di('abrir', {
        'id': id,
        'desde': desde.inMilliseconds,
        'velocidad': velocidad,
        'volumen': (volumen * 100).round(),
        'opciones': opciones,
        'ecualizador': _numeros(efectos),
      });
  @override
  Future<void> cerrar() => _di('cerrar');
  @override
  Future<EstadoVideo?> estado() async {
    final m = await _di<Map<Object?, Object?>>('estado');
    if (m == null) return null;
    Duration d(String k) => Duration(milliseconds: math.max(0, m[k]! as int));
    return EstadoVideo(va: d('va'), dura: d('dura'), suena: m['suena'] == true, fin: m['fin'] == true, error: m['error'] == true, salta: m['salta'] == true, capitulo: m['capitulo']! as int);
  }

  @override
  Future<PistasVideo?> pistas() async {
    final m = await _di<Map<Object?, Object?>>('pistas');
    if (m == null) return null;
    List<Pista> l(String k) => [for (final x in (m[k]! as List).cast<Map<Object?, Object?>>()) (id: x['id']! as int, nombre: x['nombre']! as String)];
    return PistasVideo(
      audio: l('audio'),
      texto: l('texto'),
      audioVa: m['audioVa']! as int,
      textoVa: m['textoVa']! as int,
      capitulos: [for (final x in (m['capitulos']! as List).cast<Map<Object?, Object?>>()) Marcador(Duration(milliseconds: x['en']! as int), x['nombre']! as String)],
      ancho: m['ancho']! as int,
      alto: m['alto']! as int,
    );
  }

  @override
  Future<void> suena(bool si) => _di('suena', si);
  @override
  Future<void> ir(Duration a) => _di('ir', a.inMilliseconds);
  @override
  Future<void> velocidad(double v) => _di('velocidad', v);
  @override
  Future<void> volumen(double v) => _di('volumen', (v * 100).round());
  @override
  Future<void> ecualizador(Efectos e) => _di('ecualizador', _numeros(e));
  @override
  Future<void> pista(int id, {required bool texto}) => _di('pista', {'id': id, 'texto': texto});
  @override
  Future<void> retraso(int ms, {required bool texto}) => _di('retraso', {'ms': ms, 'texto': texto});
  @override
  Future<void> proporcion(Proporcion p) => _di('proporcion', p.manda);
  @override
  Future<void> capitulo(int n) => _di('capitulo', n);
  @override
  Future<void> subtitulos(String ruta) => _di('subtitulos', ruta);
  @override
  Future<String> capturar() async => (await _di<String>('capturar'))!;
  @override
  Future<bool> ventanita() async => await _di<bool>('ventanita') ?? false;
  @override
  Future<void> brillo(double? v) => _di('brillo', v);
  @override
  Future<void> buscarTeles(bool si) => _di('teles', si);
  @override
  Future<void> tele(int? cual) => _di('tele', cual);
  @override
  Future<void> explorar(String? donde) => _di('explorar', donde);
  @override
  Future<void> dejarRed() => _di('dejarRed');
  @override
  Future<void> clave(String? nombre, String clave) => _di('clave', {'nombre': nombre, 'clave': clave});
}

/// Lo que se está viendo. Uno por pantalla: al cerrarla se para.
class Mirador extends ChangeNotifier with ApagaSolo {
  Mirador(this.efectos, this.tamano) {
    _m
      ..alFin = _fin
      ..alCambiarPistas = _pistas
      ..alTeles = ((hay, va) {
        teles = hay;
        teleVa = va;
        _di();
      });
  }

  final _m = MotorVideo.actual;
  String? id, _titulo;
  ComoTocar como = const ComoTocar();
  Efectos efectos;
  TamanoTexto tamano;
  Duration va = Duration.zero, dura = Duration.zero;
  bool suena = false, acabado = false, salta = true;
  int capitulo = -1, retrasoAudio = 0, retrasoTexto = 0, teleVa = -1;
  Proporcion proporcion = Proporcion.normal;
  PistasVideo pistas = const PistasVideo();
  List<String> teles = const [];

  /// No se ha podido abrir o se ha cortado.
  Object? falla;
  VoidCallback? alAcabar;

  /// Por dónde se ha quedado, para la próxima vez.
  void Function(String id, Duration va, Duration dura)? alDejar;

  Timer? _reloj;
  bool _muerto = false, _mirando = false;
  double _bajado = 1;
  int _vueltas = 0;

  void _di() => _muerto ? null : notifyListeners();

  /// Lo que libVLC solo admite al arrancar. El tono y los demás efectos no los hace: para eso, el sonido va al reproductor de audio.
  List<String> get opciones {
    final c = switch (efectos.canales) { Canales.cambiados => 2, Canales.izquierdo => 3, Canales.derecho => 4, Canales.mono => 7, _ => 0 };
    return [if (c > 0) '--stereo-mode=$c', if (tamano != TamanoTexto.normal) '--sub-text-scale=${tamano.parte}'];
  }

  Future<void> abrir(String id, {String? titulo, ComoTocar como = const ComoTocar(), Duration desde = Duration.zero}) async {
    _dejar();
    this.id = id;
    _titulo = titulo;
    this.como = como;
    va = desde;
    dura = Duration.zero;
    acabado = false;
    falla = null;
    pistas = const PistasVideo();
    retrasoAudio = retrasoTexto = 0;
    await _arranca();
  }

  Future<void> _arranca() async {
    _bajado = 1;
    suena = true;
    _di();
    try {
      await _m.abrir(id!, desde: va, velocidad: como.velocidad, volumen: como.volumen, opciones: opciones, efectos: efectos);
      if (_muerto) return await _m.cerrar();
      if (proporcion != Proporcion.normal) await _m.proporcion(proporcion);
      _fuera(true);
      _reloj ??= Timer.periodic(const Duration(milliseconds: 200), (_) => unawaited(_mirar()));
    } catch (e) {
      falla = e;
      suena = false;
    }
    _di();
  }

  /// Con otras opciones de arranque, se abre otra vez en el mismo punto.
  Future<void> _deNuevo() async {
    final paso = (retrasoAudio, retrasoTexto);
    if (id == null) return;
    await _arranca();
    if (paso.$1 != 0) await _m.retraso(paso.$1, texto: false);
    if (paso.$2 != 0) await _m.retraso(paso.$2, texto: true);
  }

  Future<void> _mirar() async {
    if (_mirando || id == null) return;
    _mirando = true;
    try {
      final e = await _m.estado();
      if (e == null || _muerto) return;
      if (e.error && falla == null) {
        falla = const FormatException('No se puede abrir o se ha cortado la conexión.');
        suena = false;
        _fuera(false);
      }
      // Mientras carga dice cero: se deja lo que se sabía.
      if (e.va > Duration.zero || e.dura > Duration.zero) va = e.va;
      if (e.dura > Duration.zero) dura = e.dura;
      salta = e.salta;
      capitulo = e.capitulo;
      if (e.suena) {
        final (a, b) = (como.a, como.b);
        if (a != null && b != null && va >= b) unawaited(ir(a));
        mirarApagar(const Duration(milliseconds: 200));
        if (++_vueltas % 100 == 0) _dejar();
      }
      _di();
    } catch (e) {
      debugPrint('Sin saber cómo va el vídeo: $e');
    } finally {
      _mirando = false;
    }
  }

  void _fin() {
    suena = false;
    acabado = true;
    va = dura;
    _dejar();
    final apaga = apagaAlFinal;
    apagaAlFinal = false;
    _fuera(false);
    _di();
    if (!apaga) alAcabar?.call();
  }

  Future<void> _pistas() async {
    final p = await _m.pistas();
    if (p == null || _muerto) return;
    pistas = p;
    // «Llenar» depende de la forma del vídeo, y hasta ahora no se sabía.
    if (proporcion == Proporcion.llena) await _m.proporcion(proporcion);
    _di();
  }

  void _dejar() {
    if (id != null && dura > Duration.zero) alDejar?.call(id!, va, dura);
  }

  /// Avisa a Android de que suena: así se para con una llamada o al quitar los auriculares.
  void _fuera(bool si) {
    final t = MotorTocar.actual;
    t.alPausar = si ? () => unawaited(pausar(true)) : null;
    unawaited(t.suenaFuera(si ? _titulo ?? 'Vídeo' : null).catchError((Object e) => debugPrint('Sin avisar a Android: $e')));
  }

  Future<void> pausar(bool si) async {
    if (id == null || falla != null) return;
    suena = !si;
    if (!si) acabado = false;
    _fuera(!si);
    _di();
    await _m.suena(!si);
  }

  Future<void> ir(Duration a) async {
    if (id == null || !salta) return;
    a = a < Duration.zero ? Duration.zero : dura > Duration.zero && a > dura ? dura : a;
    va = a;
    if (acabado) {
      acabado = false;
      suena = true;
      _fuera(true);
    }
    _di();
    await _m.ir(a);
  }

  Future<void> cambiar(ComoTocar c) async {
    final antes = como;
    como = c;
    _di();
    if (c.velocidad != antes.velocidad) await _m.velocidad(c.velocidad);
    if (c.volumen != antes.volumen) await _m.volumen(c.volumen * _bajado);
  }

  Future<void> ponerEfectos(Efectos e) async {
    final antes = opciones;
    efectos = e;
    _di();
    listEquals(antes, opciones) ? await _m.ecualizador(e) : await _deNuevo();
  }

  Future<void> ponerTamano(TamanoTexto t) async {
    if (t == tamano) return;
    tamano = t;
    await _deNuevo();
  }

  Future<void> ponerPista(int cual, {required bool texto}) async {
    await _m.pista(cual, texto: texto);
    await _pistas();
  }

  Future<void> ponerRetraso(int ms, {required bool texto}) async {
    texto ? retrasoTexto = ms : retrasoAudio = ms;
    _di();
    await _m.retraso(ms, texto: texto);
  }

  Future<void> ponerProporcion(Proporcion p) async {
    proporcion = p;
    _di();
    await _m.proporcion(p);
  }

  @override
  void bajarPor(double x) {
    if (x == _bajado || id == null) return;
    _bajado = x;
    unawaited(_m.volumen(como.volumen * x));
  }

  @override
  void pararSolo() => unawaited(pausar(true));

  @override
  void dispose() {
    _dejar();
    _muerto = true;
    _reloj?.cancel();
    if (suena) _fuera(false);
    MotorTocar.actual.alPausar = null;
    _m
      ..alFin = null
      ..alCambiarPistas = null
      ..alTeles = null;
    for (final f in [_m.cerrar(), _m.brillo(null), _m.buscarTeles(false)]) {
      unawaited(f.catchError((Object e) => debugPrint('$e')));
    }
    super.dispose();
  }
}
