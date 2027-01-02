// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

import 'archivos.dart';

// Grabar con acompañamiento: lo elegido, lo que queda al acabar y el motor (nativo/acompanar.cpp).

/// Por dónde se oye.
enum TipoSalida {
  cable('Auriculares de cable', 160),
  usb('Auriculares USB', 160),
  bluetooth('Bluetooth', 320),
  altavoz('El altavoz del aparato', 160),
  nose('La salida del ordenador', 160);

  const TipoSalida(this.nombre, this.retraso);
  final String nombre;

  /// Lo que suele tardar, en milésimas, mientras no se mida.
  final int retraso;
}

class Salida {
  const Salida(this.tipo, [this.aparato = '']);
  final TipoSalida tipo;
  final String aparato;

  String get nombre => aparato.isEmpty ? tipo.nombre : '${tipo.nombre}: $aparato';

  /// Por el altavoz, el micrófono recoge también el acompañamiento.
  bool get conAuriculares => tipo != TipoSalida.altavoz;

  /// Con Bluetooth, uno se oiría tarde; con el altavoz, pitaría.
  bool get puedeOirse => tipo == TipoSalida.cable || tipo == TipoSalida.usb;

  static Salida leer(Object? j) =>
      j is Map ? Salida(TipoSalida.values.asNameMap()[j['tipo']] ?? TipoSalida.nose, j['nombre'] is String ? j['nombre'] as String : '') : const Salida(TipoSalida.nose);
}

/// La entrada y el trozo de cada acompañamiento. Se recuerda por archivo; su tono y su velocidad son los del reproductor.
class ComoAcompanar {
  const ComoAcompanar({this.compases = 1, this.bpm = 100, this.tiempos = 4, this.de, this.a});

  /// Los de la entrada, con clics.
  final int compases;

  /// El pulso del original, sin cambiar la velocidad.
  final int bpm;
  final int tiempos;

  /// null: desde el principio y hasta el final.
  final Duration? de, a;

  static const entradas = [0, 1, 2, 4], losTiempos = [2, 3, 4, 5, 6], minBpm = 30, maxBpm = 300;

  bool get trozo => de != null && a != null;
  int get golpes => compases * tiempos;

  /// Lo que hay entre dos clics, con la velocidad a la que va a sonar.
  double cada(double velocidad) => 60000 / (bpm * velocidad);

  ComoAcompanar con({int? compases, int? bpm, int? tiempos}) => ComoAcompanar(
      compases: compases ?? this.compases, bpm: (bpm ?? this.bpm).clamp(minBpm, maxBpm), tiempos: (tiempos ?? this.tiempos).clamp(1, 12), de: de, a: a);
  ComoAcompanar entre(Duration? de, Duration? a) => ComoAcompanar(compases: compases, bpm: bpm, tiempos: tiempos, de: de, a: a);

  Map<String, Object> get json => {
        'compases': compases,
        'bpm': bpm,
        'tiempos': tiempos,
        if (trozo) ...{'de': de!.inMilliseconds, 'a': a!.inMilliseconds},
      };
  static ComoAcompanar? leer(Object? j) {
    if (j is! Map) return null;
    int de(String k, int x) => j[k] is int ? j[k] as int : x;
    final a = de('de', -1), b = de('a', -1), hay = a >= 0 && b > a;
    return ComoAcompanar(compases: entradas.contains(j['compases']) ? j['compases'] as int : 1)
        .con(bpm: de('bpm', 100), tiempos: de('tiempos', 4))
        .entre(hay ? Duration(milliseconds: a) : null, hay ? Duration(milliseconds: b) : null);
  }

  @override
  bool operator ==(Object other) =>
      other is ComoAcompanar && other.compases == compases && other.bpm == bpm && other.tiempos == tiempos && other.de == de && other.a == a;
  @override
  int get hashCode => Object.hash(compases, bpm, tiempos, de, a);
}

/// El audio o el MIDI elegido para tocar con él.
class PistaFondo {
  const PistaFondo(this.elemento, this.ruta, this.dura);
  final Elemento elemento;

  /// La copia que se puede leer directamente.
  final String ruta;
  final Duration dura;
}

/// Qué punto del fondo corresponde a cada punto de la toma: p0 + p1 · marco.
typedef Cuadre = ({double p0, double p1, double musica, bool falta});

/// Una toma con su acompañamiento aparte, para poder cambiar los volúmenes y el cuadre después de tocar.
class TomaCon {
  TomaCon({required this.toma, required this.nombre, required this.hz, required this.cuadre, required this.retraso, this.mia = 1, this.fondo = 1});
  final String toma, nombre;
  final int hz;
  final Cuadre cuadre;

  /// Lo que tarda lo que suena en volver por el micrófono, en milésimas.
  int retraso;

  /// Los volúmenes, de 0 a 2.
  double mia, fondo;

  static const maxRetraso = 800;

  /// Al lado de la toma y con su nombre. Sin «.wav»: no son tomas que haya que recuperar.
  static String rutaFondo(String toma) => '$toma.fondo';
  static String _rutaDatos(String toma) => '$toma.json';

  String _mezcla(double a, double b) =>
      'mezcla:$toma\n${rutaFondo(toma)}\n${cuadre.p0} ${cuadre.p1} ${cuadre.musica} $retraso $a $b';
  String get mezcla => _mezcla(mia, fondo);

  /// Solo lo que se ha tocado, pero con el mismo principio que la mezcla.
  String get sola => _mezcla(1, 0);

  /// Lo que se quita del principio: la entrada, menos un poco. Igual que en nativo/acompanar.cpp.
  Duration get sobra => Duration(milliseconds: math.max(0, ((cuadre.musica - cuadre.p0) / cuadre.p1 * 1000 / hz + retraso - 150).round()));

  void guardar() => File(_rutaDatos(toma)).writeAsStringSync(jsonEncode({
        'nombre': nombre,
        'hz': hz,
        'p0': cuadre.p0,
        'p1': cuadre.p1,
        'musica': cuadre.musica,
        'falta': cuadre.falta,
        'retraso': retraso,
        'mia': mia,
        'fondo': fondo,
      }));

  static TomaCon? leer(String toma) {
    try {
      final f = File(_rutaDatos(toma));
      if (!f.existsSync() || !File(rutaFondo(toma)).existsSync()) return null;
      final j = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
      double n(String k) => (j[k]! as num).toDouble();
      return TomaCon(
          toma: toma,
          nombre: j['nombre']! as String,
          hz: j['hz']! as int,
          cuadre: (p0: n('p0'), p1: n('p1'), musica: n('musica'), falta: j['falta'] == true),
          retraso: (j['retraso']! as int).clamp(0, maxRetraso),
          mia: n('mia').clamp(0, 2),
          fondo: n('fondo').clamp(0, 2));
    } catch (_) {
      // Sin él, queda la toma sola.
      return null;
    }
  }

  static Future<void> quitar(String toma) async {
    for (final f in [File(rutaFondo(toma)), File(_rutaDatos(toma))]) {
      if (f.existsSync()) await f.delete();
    }
  }
}

/// Lo de nativo/acompanar.cpp y lo que dice el sistema de los auriculares; las pruebas usan uno de mentira.
abstract class MotorPar {
  MotorPar();
  factory MotorPar.nativo() = _Nativo;
  static MotorPar actual = MotorPar.nativo();

  Future<Salida> salida();

  /// Con el micrófono ya grabando y el acompañamiento abierto, suena la entrada y después la música. [hasta]: dónde se para.
  Future<void> empezar(String fondo, {required int golpes, required double cada, required int compas, Duration? hasta});

  /// Los clics de la entrada que han sonado ya.
  int golpe();

  /// Cómo va el cuadre, sin parar.
  Cuadre? cuadre(int hz);
  Future<Cuadre?> parar(int hz);

  /// Cambia la mezcla que está sonando.
  void mezcla(double mia, double fondo, int retraso);

  /// De 0, no oírse, a 1. Antes de abrir el micrófono.
  void oirme(double volumen);

  /// Lo que tarda en volver por el micrófono, de una toma con [n] clics cada [cada] ms. null si no se han oído bien.
  Future<int?> medir(String toma, Cuadre c, int n, double cada);

  /// El pulso que dice un MIDI en ese momento, y cuántos lleva cada compás.
  (int, int)? pulso(String midi, Duration en);
}

class _Nativo extends MotorPar {
  static final _lib = DynamicLibrary.open(Platform.environment['SONIDO_LIB'] ?? (Platform.isWindows ? 'atril_sonido.dll' : 'libatril_sonido.so'));
  late final _golpe = _lib.lookupFunction<Int32 Function(), int Function()>('atril_par_golpe');
  late final _mezcla = _lib.lookupFunction<Void Function(Double, Double, Double), void Function(double, double, double)>('atril_par_mezcla');
  late final _oirme = _lib.lookupFunction<Void Function(Float), void Function(double)>('atril_par_oirme');

  @override
  Future<Salida> salida() async =>
      Platform.isAndroid ? Salida.leer(await const MethodChannel('totalatril/audio').invokeMethod<Object>('salida')) : const Salida(TipoSalida.nose);

  static int _empezar(String fondo, int golpes, double cada, int compas, double hasta) => using((z) => _lib
      .lookupFunction<Int32 Function(Pointer<Utf8>, Int32, Double, Int32, Double), int Function(Pointer<Utf8>, int, double, int, double)>('atril_par_empezar')(
      fondo.toNativeUtf8(allocator: z), golpes, cada, compas, hasta));

  @override
  Future<void> empezar(String fondo, {required int golpes, required double cada, required int compas, Duration? hasta}) async {
    final h = hasta == null ? -1.0 : hasta.inMicroseconds / 1000;
    // Espera a tener música preparada, para que entre en su sitio.
    final r = await Isolate.run(() => _empezar(fondo, golpes, cada, compas, h));
    if (r != 0) throw FormatException(r == -2 ? 'No se puede escribir en la memoria del aparato.' : 'El acompañamiento no está preparado.');
  }

  @override
  int golpe() => _golpe();

  static Cuadre? _pedir(String f, int hz) => using((z) {
        final o = z<Double>(4);
        final r = _lib.lookupFunction<Int32 Function(Int32, Pointer<Double>), int Function(int, Pointer<Double>)>(f)(hz, o);
        return r == 0 ? (p0: o[0], p1: o[1], musica: o[2], falta: o[3] > 0) : null;
      });

  @override
  Cuadre? cuadre(int hz) => _pedir('atril_par_recta', hz);
  @override
  Future<Cuadre?> parar(int hz) => Isolate.run(() => _pedir('atril_par_parar', hz));

  @override
  void mezcla(double mia, double fondo, int retraso) => _mezcla(mia, fondo, retraso.toDouble());
  @override
  void oirme(double volumen) => _oirme(volumen);

  static double _medir(String toma, double p0, double p1, double musica, int n, double cada) => using((z) => _lib.lookupFunction<
          Double Function(Pointer<Utf8>, Double, Double, Double, Int32, Int32, Double),
          double Function(Pointer<Utf8>, double, double, double, int, int, double)>('atril_par_medir')(
      toma.toNativeUtf8(allocator: z), p0, p1, musica, _hzSilencio, n, cada));

  /// A lo que va «silencio:» en nativo/tocar.cpp.
  static const _hzSilencio = 48000;

  @override
  Future<int?> medir(String toma, Cuadre c, int n, double cada) async {
    final (p0, p1, m) = (c.p0, c.p1, c.musica);
    final r = await Isolate.run(() => _medir(toma, p0, p1, m, n, cada));
    return r < 0 ? null : r.round();
  }

  @override
  (int, int)? pulso(String midi, Duration en) => using((z) {
        final o = z<Double>(2);
        final r = _lib.lookupFunction<Int32 Function(Pointer<Utf8>, Double, Pointer<Double>), int Function(Pointer<Utf8>, double, Pointer<Double>)>('atril_midi_pulso')(
            midi.toNativeUtf8(allocator: z), en.inMilliseconds.toDouble(), o);
        return r == 0 ? (o[0].round(), o[1].round()) : null;
      });
}
