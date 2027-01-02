// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'acompanar.dart';
import 'tocar.dart';

// ---- Cómo se guarda ---------------------------------------------------------

enum FormatoAudio {
  mp3('MP3', 'mp3', 'El que abre cualquier aparato.'),
  wav('WAV', 'wav', 'Sin comprimir: ocupa mucho.'),
  flac('FLAC', 'flac', 'Idéntico al original en la mitad de sitio.'),
  opus('Opus', 'opus', 'El que mejor suena ocupando poco.');

  const FormatoAudio(this.nombre, this.extension, this.para);
  final String nombre, extension, para;
  bool get sinPerdida => this == wav || this == flac;
}

enum CanalesAudio {
  automatico('Automático'),
  mono('Mono'),
  estereo('Estéreo');

  const CanalesAudio(this.nombre);
  final String nombre;
}

/// Lo elegido para grabar y guardar.
class ComoGrabar {
  const ComoGrabar({
    this.formato = FormatoAudio.mp3,
    this.variable = true,
    this.v = 2,
    this.kbps = 192,
    this.kbpsOpus = 128,
    this.bits = 24,
    this.hz = 48000,
    this.canales = CanalesAudio.automatico,
    this.ganancia = 0,
    this.guardarOriginal = false,
  });

  final FormatoAudio formato;

  /// Calidad variable: en los pasajes sencillos ocupa menos. En MP3, [v] de 0 (la mejor) a 6; en Opus, alrededor de [kbpsOpus].
  final bool variable;
  final int v, kbps, kbpsOpus;

  /// Solo para WAV y FLAC.
  final int bits;
  final int hz;
  final CanalesAudio canales;

  /// Lo que se sube el micrófono, en decibelios.
  final int ganancia;
  final bool guardarOriginal;

  static const vs = [0, 2, 4, 6], constantes = [320, 256, 192, 128], opus = [192, 160, 128, 96, 64], herzios = [48000, 44100], ganancias = [0, 6, 12, 18];

  static const compartir = ComoGrabar(v: 4), buena = ComoGrabar(), sinPerdida = ComoGrabar(formato: FormatoAudio.flac);
  static const preparados = [('Para compartir', compartir), ('Buena calidad', buena), ('Sin pérdida', sinPerdida)];

  /// El preparado que da lo mismo. null: es una mezcla propia.
  String? get preparado => preparados.where((p) => p.$2.texto == texto && p.$2.hz == hz && canales == CanalesAudio.automatico).firstOrNull?.$1;

  /// Pone la calidad de [p], sin tocar el micrófono ni lo que se guarda.
  ComoGrabar como(ComoGrabar p) => ComoGrabar(
      formato: p.formato, variable: p.variable, v: p.v, kbps: p.kbps, kbpsOpus: p.kbpsOpus, bits: p.bits, hz: p.hz, canales: p.canales, ganancia: ganancia, guardarOriginal: guardarOriginal);

  ComoGrabar con({FormatoAudio? formato, bool? variable, int? v, int? kbps, int? kbpsOpus, int? bits, int? hz, CanalesAudio? canales, int? ganancia, bool? guardarOriginal}) =>
      ComoGrabar(
        formato: formato ?? this.formato,
        variable: variable ?? this.variable,
        v: v ?? this.v,
        kbps: kbps ?? this.kbps,
        kbpsOpus: kbpsOpus ?? this.kbpsOpus,
        bits: bits ?? this.bits,
        hz: hz ?? this.hz,
        canales: canales ?? this.canales,
        ganancia: ganancia ?? this.ganancia,
        guardarOriginal: guardarOriginal ?? this.guardarOriginal,
      );

  /// «MP3 variable V2».
  String get texto => switch (formato) {
        FormatoAudio.mp3 => variable ? 'MP3 variable V$v' : 'MP3 $kbps kbps',
        FormatoAudio.opus => 'Opus ${variable ? 'variable ' : ''}$kbpsOpus kbps',
        _ => '${formato.nombre} $bits bits',
      };

  /// Los del original sin comprimir.
  int get bitsOriginal => formato.sinPerdida ? bits : 16;
  int get canalesOriginal => canales == CanalesAudio.mono ? 1 : 2;
  int get bytesPorSegundoOriginal => hz * canalesOriginal * bitsOriginal ~/ 8;

  /// Más o menos lo que ocupa al guardarlo.
  int get bytesPorSegundo {
    final kb = switch (formato) {
      FormatoAudio.wav => bytesPorSegundoOriginal * 8 ~/ 1000,
      FormatoAudio.flac => bytesPorSegundoOriginal * 8 * 6 ~/ 10000,
      FormatoAudio.opus => kbpsOpus,
      FormatoAudio.mp3 => variable ? const {0: 245, 2: 190, 4: 165, 6: 115}[v]! : kbps,
    };
    return kb * 125;
  }

  int get calidad => switch (formato) { FormatoAudio.mp3 => variable ? v : kbps, FormatoAudio.opus => kbpsOpus, _ => bits };

  static ComoGrabar leer(Object? j) {
    if (j is! Map) return const ComoGrabar();
    int de(String k, List<int> l, int x) => l.contains(j[k]) ? j[k] as int : x;
    const f = ComoGrabar();
    return ComoGrabar(
      formato: FormatoAudio.values.asNameMap()[j['formato']] ?? f.formato,
      variable: j['variable'] != false,
      v: de('v', vs, f.v),
      kbps: de('kbps', constantes, f.kbps),
      kbpsOpus: de('kbpsOpus', opus, f.kbpsOpus),
      bits: de('bits', const [16, 24], f.bits),
      hz: de('hz', herzios, f.hz),
      canales: CanalesAudio.values.asNameMap()[j['canales']] ?? f.canales,
      ganancia: de('ganancia', ganancias, 0),
      guardarOriginal: j['guardarOriginal'] == true,
    );
  }

  Map<String, Object?> get json => {
        'formato': formato.name,
        'variable': variable,
        'v': v,
        'kbps': kbps,
        'kbpsOpus': kbpsOpus,
        'bits': bits,
        'hz': hz,
        'canales': canales.name,
        'ganancia': ganancia,
        'guardarOriginal': guardarOriginal,
      };
}

/// 75 → 1:15; 3700 → 1:01:40.
String duracion(Duration d) {
  final s = d.inSeconds, m = s ~/ 60, h = m ~/ 60;
  String dos(int x) => '$x'.padLeft(2, '0');
  return h > 0 ? '$h:${dos(m % 60)}:${dos(s % 60)}' : '$m:${dos(s % 60)}';
}

/// «unas 6 horas», «unos 40 minutos».
String cabe(Duration d) => d.inMinutes >= 120
    ? 'unas ${d.inHours} horas'
    : d.inMinutes >= 2
        ? 'unos ${d.inMinutes} minutos'
        : d.inSeconds > 0
            ? 'menos de 2 minutos'
            : 'nada';

const extensionesAudio = ['mp3', 'wav', 'flac', 'opus', 'ogg', 'm4a', 'aac'];
const extensionesMidi = ['mid', 'midi', 'kar', 'rmi'];
bool esMidi(String nombre) => extensionesMidi.contains(nombre.split('.').last.toLowerCase());
bool esAudio(String nombre) => extensionesAudio.contains(nombre.split('.').last.toLowerCase()) || esMidi(nombre);

// ---- El motor ---------------------------------------------------------------

class Microfono {
  const Microfono(this.id, this.nombre);

  /// -1: el que elija el sistema.
  final int id;
  final String nombre;
}

/// Lo que se oye ahora y cómo va el archivo.
class EstadoGrabar {
  const EstadoGrabar({this.izquierda = 0, this.derecha = 0, this.satura = false, this.cortado = false, this.fallo = 0, this.marcos = 0});

  /// Picos, de 0 a 1.
  final double izquierda, derecha;
  final bool satura, cortado;

  /// 1: no se puede escribir. 2: no cabe más en un solo archivo.
  final int fallo;
  final int marcos;
}

/// El motor de nativo/grabar.cpp y lo que da el sistema; las pruebas usan uno de mentira.
abstract class MotorGrabar {
  MotorGrabar();
  factory MotorGrabar.nativo() = _MotorNativo;
  static MotorGrabar actual = MotorGrabar.nativo();

  Future<bool> permiso();
  Future<List<Microfono>> microfonos();

  /// Empieza a medir. Lanza una excepción si no hay micrófono.
  void abrir(int canales, int hz, int microfono);
  void ganancia(double g);
  void empezar(String ruta, int bits);
  void pausa(bool si);
  Future<void> parar();
  void cerrar();
  EstadoGrabar estado();

  /// Lo que dura un original. null: no se puede leer.
  Duration? dura(String ruta);

  /// [van], de 0 a 1. Lanza [Dejado] si se cancela.
  Future<void> convertir(String de, String a, ComoGrabar c, {void Function(double)? van, bool Function()? dejar});

  /// Los bytes libres donde está [carpeta], o null si no se sabe.
  Future<int?> libre(String carpeta);

  /// Lo más que puede ocupar un original.
  int get tope;

  /// Para que Android no calle el micrófono al cambiar de aplicación o apagarse la pantalla.
  Future<void> segundoPlano(bool si);
}

class Dejado implements Exception {}

class _MotorNativo extends MotorGrabar {
  static const _canal = MethodChannel('totalatril/audio');
  static final _lib = DynamicLibrary.open(Platform.environment['SONIDO_LIB'] ?? (Platform.isWindows ? 'atril_sonido.dll' : 'libatril_sonido.so'));

  late final _abrir = _lib.lookupFunction<Int32 Function(Int32, Int32, Int32), int Function(int, int, int)>('atril_grabar_abrir');
  late final _empezar = _lib.lookupFunction<Int32 Function(Pointer<Utf8>, Int32), int Function(Pointer<Utf8>, int)>('atril_grabar_empezar');
  late final _pausa = _lib.lookupFunction<Void Function(Int32), void Function(int)>('atril_grabar_pausa');
  late final _ganancia = _lib.lookupFunction<Void Function(Float), void Function(double)>('atril_grabar_ganancia');
  late final _parar = _lib.lookupFunction<Int64 Function(), int Function()>('atril_grabar_parar');
  late final _cerrar = _lib.lookupFunction<Void Function(), void Function()>('atril_grabar_cerrar');
  late final _estado = _lib.lookupFunction<Int64 Function(Pointer<Float>), int Function(Pointer<Float>)>('atril_grabar_estado');
  late final _aparatos = _lib.lookupFunction<Int32 Function(Pointer<Utf8>, Int32), int Function(Pointer<Utf8>, int)>('atril_grabar_aparatos');
  late final _dura = _lib.lookupFunction<Int64 Function(Pointer<Utf8>), int Function(Pointer<Utf8>)>('atril_wav_dura');
  @override
  late final int tope = _lib.lookupFunction<Int64 Function(), int Function()>('atril_grabar_tope')();
  final _b = calloc<Float>(6);

  @override
  Future<bool> permiso() async =>
      !Platform.isAndroid || await const MethodChannel('totalatril/archivos').invokeMethod<bool>('microfono') == true;

  @override
  Future<List<Microfono>> microfonos() async {
    if (Platform.isAndroid) {
      return [
        for (final m in await _canal.invokeListMethod<Map<Object?, Object?>>('microfonos') ?? const <Map<Object?, Object?>>[])
          Microfono(m['id']! as int, m['nombre']! as String),
      ];
    }
    return using((z) {
      final b = z<Uint8>(8192).cast<Utf8>();
      if (_aparatos(b, 8192) == 0) return const [];
      return [for (final (i, n) in b.toDartString().trimRight().split('\n').indexed) Microfono(i, n)];
    });
  }

  @override
  void abrir(int canales, int hz, int microfono) {
    final r = _abrir(canales, hz, microfono);
    if (r <= 0) throw FormatException('El micrófono no responde (error ${-r}).');
  }

  @override
  void ganancia(double g) => _ganancia(g);

  @override
  void empezar(String ruta, int bits) {
    final r = using((z) => _empezar(ruta.toNativeUtf8(allocator: z), bits));
    if (r != 0) throw FormatException(r == -2 ? 'No se puede escribir en la memoria del aparato.' : 'El micrófono no está preparado.');
  }

  @override
  void pausa(bool si) => _pausa(si ? 1 : 0);
  @override
  Future<void> parar() async => _parar();
  @override
  void cerrar() => _cerrar();

  @override
  EstadoGrabar estado() {
    final n = _estado(_b);
    return EstadoGrabar(izquierda: _b[0], derecha: _b[1], satura: _b[2] > 0, cortado: _b[3] > 0, fallo: _b[4].round(), marcos: n);
  }

  @override
  Duration? dura(String ruta) {
    final r = using((z) => _dura(ruta.toNativeUtf8(allocator: z)));
    return r < 0 ? null : Duration(milliseconds: r);
  }

  static int _convertir(String de, String a, int formato, bool variable, int calidad, int mono, int van) => using((z) => _lib
      .lookupFunction<Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Int32, Int32, Int32, Int32, Pointer<Int32>),
          int Function(Pointer<Utf8>, Pointer<Utf8>, int, int, int, int, Pointer<Int32>)>('atril_convertir')(
      de.toNativeUtf8(allocator: z), a.toNativeUtf8(allocator: z), formato, variable ? 1 : 0, calidad, mono, Pointer.fromAddress(van)));

  @override
  Future<void> convertir(String de, String a, ComoGrabar c, {void Function(double)? van, bool Function()? dejar}) async {
    final p = calloc<Int32>();
    final t = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (dejar?.call() ?? false) {
        p.value = -1;
      } else if (p.value >= 0) {
        van?.call(p.value / 1000);
      }
    });
    try {
      final dir = p.address, formato = const {FormatoAudio.wav: 0, FormatoAudio.mp3: 1, FormatoAudio.flac: 2, FormatoAudio.opus: 3}[c.formato]!;
      final variable = c.variable, calidad = c.calidad, mono = const {CanalesAudio.mono: 1, CanalesAudio.automatico: 2, CanalesAudio.estereo: 0}[c.canales]!;
      final r = await Isolate.run(() => _convertir(de, a, formato, variable, calidad, mono, dir));
      if (r == -10) throw Dejado();
      if (r != 0) {
        throw FormatException(switch (r) {
          -2 => 'No se puede leer la grabación.',
          -3 => 'No se puede escribir: mira si queda sitio en el aparato.',
          _ => 'No se ha podido convertir a ${c.texto}.',
        });
      }
    } finally {
      t.cancel();
      calloc.free(p);
    }
  }

  @override
  Future<int?> libre(String carpeta) async => Platform.isAndroid ? await _canal.invokeMethod<int>('libre', {'ruta': carpeta}) : null;

  @override
  Future<void> segundoPlano(bool si) async {
    if (Platform.isAndroid) await _canal.invokeMethod<void>('segundoPlano', {'si': si});
  }
}

// ---- La grabadora -----------------------------------------------------------

enum PasoGrabar { quieta, grabando, pausada, parando }

/// Una sola para toda la aplicación: sigue grabando mientras se lee una partitura o se usa otra herramienta.
/// Primero graba sin comprimir en la memoria de la aplicación; al guardar, se convierte. Si se corta a medias, lo grabado sigue ahí.
class Grabadora extends ChangeNotifier {
  Grabadora(Directory? datos) : _dir = datos == null ? null : Directory('${datos.path}${Platform.pathSeparator}grabaciones');

  final Directory? _dir;
  MotorGrabar get _m => MotorGrabar.actual;

  PasoGrabar paso = PasoGrabar.quieta;
  bool get activa => paso == PasoGrabar.grabando || paso == PasoGrabar.pausada;

  /// Lo grabado que aún no se ha guardado, y lo que dura.
  File? toma;
  Duration dura = Duration.zero;

  /// La partitura que estaba abierta al empezar: sus archivos y su nombre.
  (List<String>, String)? partitura;

  /// Cambia muchas veces por segundo: va aparte.
  final nivel = ValueNotifier(const EstadoGrabar());

  Duration van = Duration.zero;

  /// Si acabó sola, por qué.
  String? motivoFin;

  Object? fallo;
  bool sinPermiso = false;

  // ---- Con acompañamiento ----

  /// El elegido, para la próxima toma.
  PistaFondo? fondo;

  /// El de la toma sin guardar.
  TomaCon? con;

  /// Con qué se está grabando, y los clics que faltan para entrar.
  PistaFondo? suenaCon;
  int faltan = 0;
  Salida salida = const Salida(TipoSalida.nose);

  /// Suena el acompañamiento sin grabar, para mirar la aguja.
  bool probando = false;
  bool midiendo = false;
  int _golpes = 0, _cola = 0;
  double _oirme = 0;
  Duration _entrada = Duration.zero;
  MotorPar get _par => MotorPar.actual;

  /// El retraso cambia con la salida, y al oírse uno mismo, porque entonces va más deprisa.
  String get claveRetraso => '${salida.tipo.name}${salida.aparato.isEmpty ? '' : ' ${salida.aparato}'}${_oirme > 0 ? ' +' : ''}';

  void ponerFondo(PistaFondo? f) {
    dejarDeProbar();
    fondo = f;
    notifyListeners();
  }

  /// La de cuando se grabó la toma: después se pueden haber quitado los auriculares.
  String? claveDeLaToma;
  void tocadaMezcla() => notifyListeners();
  void guardarMezcla() {
    try {
      con?.guardar();
    } catch (e) {
      debugPrint('No se apunta la mezcla: $e');
    }
  }

  Future<void> mirarSalida() async {
    try {
      final s = await _par.salida();
      if (s.tipo == salida.tipo && s.aparato == salida.aparato) return;
      salida = s;
      notifyListeners();
    } catch (e) {
      debugPrint('No se sabe por dónde suena: $e');
    }
  }

  /// Oírse por los auriculares. Hay que abrir otra vez el micrófono para que vaya deprisa.
  Future<void> oirse(double v, ComoGrabar c) async {
    if (activa) return;
    final x = salida.puedeOirse ? v : 0.0;
    if (x == _oirme) return;
    final otro = (x > 0) != (_oirme > 0);
    _oirme = x;
    _par.oirme(x);
    if (!otro) return;
    dejarDeProbar();
    _otroMicro = true;
    if (_miran > 0) await _abrir(c);
  }

  Future<void> _ponerFondo(PistaFondo f, ComoTocar t, Duration? de) async {
    final m = MotorTocar.actual;
    await m.abrir(f.ruta);
    m.como(t);
    m.ir(de ?? Duration.zero);
    m.alPausar = () {
      dejarDeProbar();
      if (suenaCon != null) unawaited(parar('Se ha cortado el acompañamiento.'));
    };
  }

  void _fuera(String? x) => unawaited(MotorTocar.actual.suenaFuera(x).catchError((Object e) => debugPrint('Sin segundo plano: $e')));

  Future<void> probar(ComoTocar t, Duration? de) async {
    final f = fondo;
    if (f == null || activa || probando || midiendo) return;
    await _ponerFondo(f, t, de);
    if (activa || _miran == 0) return MotorTocar.actual.cerrar();
    probando = true;
    MotorTocar.actual.sonar(true);
    _fuera(f.elemento.nombre);
    notifyListeners();
  }

  void dejarDeProbar() {
    if (!probando) return;
    probando = false;
    MotorTocar.actual.cerrar();
    _fuera(null);
    scheduleMicrotask(notifyListeners);
  }

  static const _clics = 8, _cadaClic = 700.0;

  /// Toca unos clics y mide lo que tardan en volver por el micrófono. null si no los oye bien.
  Future<int?> medir(ComoGrabar c) async {
    if (activa || midiendo || _abriendo || !abierta) return null;
    dejarDeProbar();
    midiendo = true;
    notifyListeners();
    final d = _dir!..createSync(recursive: true);
    final f = '${d.path}${Platform.pathSeparator}medir.tmp';
    final m = MotorTocar.actual;
    Cuadre? r;
    try {
      await m.abrir('silencio:');
      m.como(const ComoTocar());
      _m.empezar(f, 16);
      try {
        await _par.empezar(TomaCon.rutaFondo(f), golpes: _clics, cada: _cadaClic, compas: 0);
        await Future<void>.delayed(Duration(milliseconds: (_clics * _cadaClic).round() + 900));
      } finally {
        await _m.parar();
        r = await _par.parar(_hz);
      }
      return r == null ? null : await _par.medir(f, r, _clics, _cadaClic);
    } finally {
      m.cerrar();
      midiendo = false;
      for (final x in [File(f), File(TomaCon.rutaFondo(f))]) {
        if (x.existsSync()) x.deleteSync();
      }
      notifyListeners();
    }
  }

  void _mirarFondo() {
    if (probando && (MotorTocar.actual.estado()?.fin ?? true)) dejarDeProbar();
    if (suenaCon == null || paso != PasoGrabar.grabando) return;
    final f = math.max(0, _golpes - _par.golpe());
    if (f != faltan) {
      faltan = f;
      notifyListeners();
    }
    // Un poco más, para que no se corte la última nota.
    if (MotorTocar.actual.estado()?.fin ?? false) {
      if (++_cola == 30) unawaited(parar());
    }
  }

  void _apuntarFondo(Cuadre? c, int retraso) {
    final t = toma, f = suenaCon;
    if (t == null || f == null || c == null) return;
    con = TomaCon(toma: t.path, nombre: f.elemento.nombre, hz: _hz, cuadre: c, retraso: retraso);
    try {
      con!.guardar();
    } catch (e) {
      debugPrint('No se apunta el acompañamiento: $e');
    }
  }

  int _retraso = 0;

  /// Lo que cabe todavía. null: no se sabe.
  Duration? cabeAun;

  List<Microfono> microfonos = const [];

  /// El elegido a mano; -1, el que diga el sistema.
  int microfono = -1;
  ComoGrabar _como = const ComoGrabar();
  int _hz = 0, _miran = 0, _vueltas = 0;
  bool _abriendo = false;
  Timer? _reloj;

  bool get abierta => _hz > 0;

  /// La pantalla de la grabadora está delante.
  bool get seMira => _miran > 0;

  /// Busca lo que se quedó sin guardar la última vez.
  void recuperar() {
    if (toma != null || activa || _dir == null || !_dir.existsSync()) return;
    final l = _dir.listSync().whereType<File>().where((f) => f.path.endsWith('.wav')).toList()..sort((a, b) => b.path.compareTo(a.path));
    for (final f in l) {
      final d = _m.dura(f.path);
      if (d == null || d.inMilliseconds < 300) continue;
      toma = f;
      con = TomaCon.leer(f.path);
      dura = _sinEntrada(d);
      notifyListeners();
      return;
    }
  }

  /// La pantalla de la grabadora se ve: el micrófono mide, aunque no se grabe.
  Future<void> mirar(ComoGrabar c) async {
    _miran++;
    if (activa) return scheduleMicrotask(notifyListeners);
    await _abrir(c);
  }

  /// Lo que dura lo que se ha tocado.
  Duration _sinEntrada(Duration d) => con == null || d < con!.sobra ? d : d - con!.sobra;

  void noMirar() {
    _miran = math.max(0, _miran - 1);
    if (_miran == 0) dejarDeProbar();
    if (_miran == 0 && !activa) _cerrar();
    // Se avisa después: puede llegar mientras se quita la pantalla.
    if (activa) scheduleMicrotask(notifyListeners);
  }

  Future<void> _abrir(ComoGrabar c) async {
    if (_abriendo || activa) return;
    _abriendo = true;
    try {
      sinPermiso = !await _m.permiso();
      if (sinPermiso) return;
      microfonos = await _m.microfonos();
      if (!microfonos.any((m) => m.id == microfono)) microfono = -1;
      _m.ganancia(math.pow(10, c.ganancia / 20).toDouble());
      if (!abierta || _como.hz != c.hz || _como.canalesOriginal != c.canalesOriginal || _otroMicro) {
        _m.abrir(c.canalesOriginal, c.hz, microfono);
        _hz = c.hz;
        _otroMicro = false;
      }
      _como = c;
      fallo = null;
      _marchar();
      await _medirSitio();
    } catch (e) {
      fallo = e;
      _hz = 0;
    } finally {
      _abriendo = false;
      // Mientras se preguntaba el permiso, la pantalla se ha podido cerrar.
      if (_miran == 0 && !activa) _cerrar();
      notifyListeners();
    }
  }

  bool _otroMicro = false;
  Future<void> elegirMicrofono(int id, ComoGrabar c) async {
    if (activa) return;
    microfono = id;
    _otroMicro = true;
    await _abrir(c);
  }

  Future<void> cambiar(ComoGrabar c) => _abrir(c);

  void _cerrar() {
    _reloj?.cancel();
    _reloj = null;
    if (abierta) _m.cerrar();
    _hz = 0;
    nivel.value = const EstadoGrabar();
  }

  void _marchar() {
    _reloj?.cancel();
    _reloj = Timer.periodic(const Duration(milliseconds: 50), (_) => _mirar());
  }

  void _mirar() {
    final e = _m.estado();
    nivel.value = e;
    _vueltas++;
    if (fondo != null && _vueltas % 40 == 0) unawaited(mirarSalida());
    _mirarFondo();
    if (!activa) return;
    final antes = van.inSeconds;
    van = Duration(milliseconds: math.max(0, e.marcos * 1000 ~/ _hz - _entrada.inMilliseconds));
    if (van.inSeconds != antes) notifyListeners();
    if (_vueltas % 200 == 0) unawaited(_medirSitio());
    if (suenaCon != null && _vueltas % 100 == 0 && faltan == 0) _apuntarFondo(_par.cuadre(_hz), _retraso);
    if (e.fallo != 0 || e.cortado) {
      unawaited(parar(e.cortado
          ? 'El micrófono se ha desconectado.'
          : e.fallo == 2
              ? 'Ha llegado a lo máximo que cabe en un archivo.'
              : 'No queda sitio en el aparato.'));
    }
  }

  Future<void> _medirSitio() async {
    final d = _dir;
    if (d == null) return;
    int? libre;
    try {
      libre = await _m.libre(d.parent.path);
    } catch (e) {
      debugPrint('No se sabe el sitio libre: $e');
    }
    final o = _como.bytesPorSegundoOriginal, hay = activa ? van.inSeconds : 0;
    final porTope = _m.tope ~/ o - hay;
    // Se deja algo libre para el sistema, y sitio para lo convertido.
    final porSitio = libre == null ? porTope : (libre - 150000000 - hay * _como.bytesPorSegundo) ~/ (o + _como.bytesPorSegundo);
    cabeAun = Duration(seconds: math.max(0, math.min(porTope, porSitio)));
    notifyListeners();
  }

  /// Con [como], se toca a la vez el [fondo], con la entrada que diga [entrada].
  Future<void> empezar(ComoGrabar c, {(List<String>, String)? partitura, ComoTocar? como, ComoAcompanar entrada = const ComoAcompanar(), int retraso = 0}) async {
    if (activa || toma != null || _abriendo || midiendo) return;
    dejarDeProbar();
    final fondo = como == null ? null : this.fondo;
    _miran++;
    try {
      await _abrir(c);
      if (sinPermiso || fallo != null || !abierta) return;
      if (cabeAun == Duration.zero) throw const FormatException('No queda sitio en el aparato para grabar.');
      final d = _dir!..createSync(recursive: true);
      String dos(int x) => '$x'.padLeft(2, '0');
      final t = DateTime.now();
      final f = File('${d.path}${Platform.pathSeparator}${t.year}-${dos(t.month)}-${dos(t.day)} ${dos(t.hour)}.${dos(t.minute)}.${dos(t.second)}.wav');
      if (fondo != null) await _ponerFondo(fondo, como!, entrada.de);
      _m.empezar(f.path, c.bitsOriginal);
      if (fondo != null) {
        try {
          final cada = entrada.cada(como!.velocidad);
          _golpes = faltan = entrada.golpes;
          _cola = 0;
          _retraso = retraso;
          claveDeLaToma = claveRetraso;
          _entrada = Duration(milliseconds: (_golpes * cada).round());
          await _par.empezar(TomaCon.rutaFondo(f.path), golpes: _golpes, cada: cada, compas: entrada.tiempos, hasta: entrada.a);
          suenaCon = fondo;
          _fuera('Grabando con «${fondo.elemento.nombre}»');
        } catch (e) {
          await _m.parar();
          MotorTocar.actual.cerrar();
          await TomaCon.quitar(f.path);
          if (f.existsSync()) await f.delete();
          rethrow;
        }
      } else {
        _entrada = Duration.zero;
        faltan = 0;
      }
      con = null;
      toma = f;
      van = dura = Duration.zero;
      motivoFin = null;
      this.partitura = partitura;
      paso = PasoGrabar.grabando;
      _vueltas = 0;
      unawaited(_m.segundoPlano(true).catchError((Object e) => debugPrint('Sin segundo plano: $e')));
    } catch (e) {
      fallo = e;
    } finally {
      _miran--;
      if (_miran == 0 && !activa) _cerrar();
      notifyListeners();
    }
  }

  void pausar(bool si) {
    // Con acompañamiento no: se descuadraría.
    if (!activa || suenaCon != null) return;
    _m.pausa(si);
    paso = si ? PasoGrabar.pausada : PasoGrabar.grabando;
    notifyListeners();
  }

  Future<void> parar([String? porque]) async {
    if (!activa) return;
    paso = PasoGrabar.parando;
    motivoFin = porque;
    if (suenaCon != null) {
      final c = await _par.parar(_hz);
      await _m.parar();
      MotorTocar.actual.cerrar();
      _fuera(null);
      _apuntarFondo(c ?? con?.cuadre, _retraso);
      suenaCon = null;
      faltan = 0;
    } else {
      await _m.parar();
    }
    dura = _sinEntrada(_m.dura(toma!.path) ?? van);
    paso = PasoGrabar.quieta;
    unawaited(_m.segundoPlano(false).catchError((Object e) => debugPrint('Sin segundo plano: $e')));
    // Un toque sin querer no deja nada que guardar.
    if (dura.inMilliseconds < 300) await quitarToma();
    if (porque != null || _miran == 0) _cerrar();
    if (porque != null && _miran > 0) await _abrir(_como);
    notifyListeners();
  }

  /// Ya está guardada, o no se quiere.
  Future<void> quitarToma() async {
    if (activa) return;
    final t = toma;
    toma = null;
    con = null;
    dura = van = Duration.zero;
    partitura = null;
    motivoFin = null;
    try {
      await t?.delete();
      if (t != null) await TomaCon.quitar(t.path);
    } catch (e) {
      debugPrint('No se borra $t: $e');
    }
    recuperar();
    notifyListeners();
  }
}
