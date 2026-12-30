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

import 'grabacion.dart' show Dejado;

/// Cómo se escucha un audio. El archivo no se toca: se recuerda aparte.
@immutable
class ComoTocar {
  const ComoTocar({this.semitonos = 0, this.velocidad = 1, this.volumen = 1, this.a, this.b});
  final int semitonos;
  final double velocidad, volumen;

  /// El trozo que se repite. Con [a] y sin [b], falta marcar dónde acaba.
  final Duration? a, b;

  static const maxSemitonos = 12, minVelocidad = 0.25, maxVelocidad = 2.0, maxVolumen = 2.0;

  bool get repiteTrozo => a != null && b != null;
  bool get cambiado => semitonos != 0 || velocidad != 1;
  bool get deFabrica => !cambiado && volumen == 1 && a == null;

  ComoTocar con({int? semitonos, double? velocidad, double? volumen}) => ComoTocar(
        semitonos: (semitonos ?? this.semitonos).clamp(-maxSemitonos, maxSemitonos),
        // En centésimas: así 0,25 + 0,05… no acaba en 0,9999.
        velocidad: ((velocidad ?? this.velocidad) * 100).round().clamp((minVelocidad * 100).round(), (maxVelocidad * 100).round()) / 100,
        volumen: ((volumen ?? this.volumen) * 100).round().clamp(0, (maxVolumen * 100).round()) / 100,
        a: a,
        b: b,
      );
  ComoTocar trozo(Duration? a, Duration? b) => ComoTocar(semitonos: semitonos, velocidad: velocidad, volumen: volumen, a: a, b: a == null ? null : b);

  String get textoTono => semitonos == 0
      ? 'Original'
      : '${semitonos > 0 ? '+' : '−'}${semitonos.abs()} semitono${semitonos.abs() == 1 ? '' : 's'}';

  Map<String, Object> get json => {
        if (semitonos != 0) 't': semitonos,
        if (velocidad != 1) 'v': velocidad,
        if (volumen != 1) 'vol': volumen,
        if (a case final x? when b != null) 'a': x.inMilliseconds,
        if (b case final x?) 'b': x.inMilliseconds,
      };
  static ComoTocar? leer(Object? j) {
    if (j is! Map) return null;
    double de(String k) => switch (j[k]) { final num n when n.isFinite => n.toDouble(), _ => 1 };
    final a = j['a'], b = j['b'], hay = a is int && b is int && a >= 0 && b > a;
    return ComoTocar(a: hay ? Duration(milliseconds: a) : null, b: hay ? Duration(milliseconds: b) : null)
        .con(semitonos: j['t'] is int ? j['t'] as int : 0, velocidad: de('v'), volumen: de('vol'));
  }

  @override
  bool operator ==(Object other) =>
      other is ComoTocar && other.semitonos == semitonos && other.velocidad == velocidad && other.volumen == volumen && other.a == a && other.b == b;
  @override
  int get hashCode => Object.hash(semitonos, velocidad, volumen, a, b);
}

/// Qué hace al llegar al final.
enum AlFinal {
  parar('Parar al acabar'),
  uno('Repetir este'),
  lista('Seguir con la lista');

  const AlFinal(this.nombre);
  final String nombre;
}

/// Por dónde va lo que suena.
class EstadoTocar {
  const EstadoTocar({this.va = Duration.zero, this.suena = false, this.fin = false, this.motor = 0, this.carga = 0});
  final Duration va;
  final bool suena, fin;

  /// 0, sin cambiar nada; 1, el bueno; 2, el ligero, porque este aparato no puede con el otro.
  final int motor;
  final double carga;
}

/// El sonido, en nativo/tocar.cpp. Se puede cambiar para las pruebas.
abstract class MotorTocar {
  MotorTocar();
  factory MotorTocar.nativo() = _Nativo;
  static MotorTocar actual = MotorTocar.nativo();

  /// Lo abre parado. Lo que dura.
  Future<Duration> abrir(String ruta);
  void como(ComoTocar c);
  void sonar(bool si);
  void ir(Duration a);
  void cerrar();
  EstadoTocar? estado();

  /// El dibujo del sonido: [n] alturas, de 0 a 1.
  Future<List<double>> onda(String ruta, int n);

  /// Deja en [sale], un WAV, lo que se oye. Lanza [Dejado] si se cancela.
  Future<void> guardar(String ruta, String sale, ComoTocar c, {void Function(double)? van, bool Function()? dejar});
}

class _Nativo extends MotorTocar {
  static final _lib = DynamicLibrary.open(Platform.environment['SONIDO_LIB'] ?? (Platform.isWindows ? 'atril_sonido.dll' : 'libatril_sonido.so'));
  late final _cerrar = _lib.lookupFunction<Void Function(), void Function()>('atril_tocar_cerrar');
  late final _sonar = _lib.lookupFunction<Void Function(Int32), void Function(int)>('atril_tocar_sonar');
  late final _ir = _lib.lookupFunction<Void Function(Double), void Function(double)>('atril_tocar_ir');
  late final _como = _lib.lookupFunction<Void Function(Double, Double, Double, Int32), void Function(double, double, double, int)>('atril_tocar_como');
  late final _trozo = _lib.lookupFunction<Void Function(Double, Double), void Function(double, double)>('atril_tocar_trozo');
  late final _estado = _lib.lookupFunction<Int32 Function(Pointer<Double>), int Function(Pointer<Double>)>('atril_tocar_estado');
  final _e = calloc<Double>(9);
  (Duration?, Duration?) _puesto = (null, null);

  static int _abrir(String ruta) => using((z) => _lib.lookupFunction<Int64 Function(Pointer<Utf8>, Int32), int Function(Pointer<Utf8>, int)>('atril_tocar_abrir')(
      ruta.toNativeUtf8(allocator: z), 1));

  @override
  Future<Duration> abrir(String ruta) async {
    // Un MP3 largo hay que recorrerlo entero para saber lo que dura.
    final r = await Isolate.run(() => _abrir(ruta));
    if (r < 0) throw FormatException(r == -1 ? 'El altavoz no responde.' : 'Este aparato no puede reproducir ese archivo.');
    _puesto = (null, null);
    return Duration(milliseconds: r);
  }

  @override
  void como(ComoTocar c) {
    _como(c.semitonos.toDouble(), c.velocidad, c.volumen, 0);
    final t = c.repiteTrozo ? (c.a, c.b) : (null, null);
    if (t == _puesto) return;
    _puesto = t;
    c.repiteTrozo ? _trozo(c.a!.inMicroseconds / 1000, c.b!.inMicroseconds / 1000) : _trozo(-1, -1);
  }

  @override
  void sonar(bool si) => _sonar(si ? 1 : 0);
  @override
  void ir(Duration a) => _ir(a.inMicroseconds / 1000);
  @override
  void cerrar() => _cerrar();

  @override
  EstadoTocar? estado() => _estado(_e) == 0
      ? null
      : EstadoTocar(va: Duration(milliseconds: _e[0].round()), suena: _e[1] > 0, fin: _e[2] > 0, motor: _e[5].round(), carga: _e[6]);

  static List<double> _onda(String ruta, int n) => using((z) {
        final p = z<Float>(n), van = z<Int32>();
        final r = _lib.lookupFunction<Int32 Function(Pointer<Utf8>, Pointer<Float>, Int32, Pointer<Int32>), int Function(Pointer<Utf8>, Pointer<Float>, int, Pointer<Int32>)>(
            'atril_onda')(ruta.toNativeUtf8(allocator: z), p, n, van);
        return r == 0 ? [...p.asTypedList(n)] : const [];
      });

  @override
  Future<List<double>> onda(String ruta, int n) => Isolate.run(() => _onda(ruta, n));

  static int _guardar(String ruta, String sale, int t, double v, double a, double b, int van) => using((z) => _lib.lookupFunction<
          Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Double, Double, Double, Double, Pointer<Int32>),
          int Function(Pointer<Utf8>, Pointer<Utf8>, double, double, double, double, Pointer<Int32>)>('atril_tocar_guardar')(
      ruta.toNativeUtf8(allocator: z), sale.toNativeUtf8(allocator: z), t.toDouble(), v, a, b, Pointer.fromAddress(van)));

  @override
  Future<void> guardar(String ruta, String sale, ComoTocar c, {void Function(double)? van, bool Function()? dejar}) async {
    final p = calloc<Int32>();
    final reloj = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (dejar?.call() ?? false) {
        p.value = -1;
      } else if (p.value >= 0) {
        van?.call(p.value / 1000);
      }
    });
    try {
      final dir = p.address, t = c.semitonos, v = c.velocidad;
      final a = c.repiteTrozo ? c.a!.inMilliseconds.toDouble() : 0.0, b = c.repiteTrozo ? c.b!.inMilliseconds.toDouble() : -1.0;
      final r = await Isolate.run(() => _guardar(ruta, sale, t, v, a, b, dir));
      if (r == -10) throw Dejado();
      if (r != 0) throw FormatException(r == -3 ? 'No se puede escribir: mira si queda sitio en el aparato.' : 'No se puede leer ese audio.');
    } finally {
      reloj.cancel();
      calloc.free(p);
    }
  }
}

/// Lo que suena. Uno solo para toda la aplicación.
class Oidor extends ChangeNotifier {
  /// Lo que suena o está en pausa.
  String? id, ruta;
  bool suena = false;
  Duration va = Duration.zero, dura = Duration.zero;
  ComoTocar como = const ComoTocar();
  List<double> onda = const [];

  /// El aparato no puede con el sonido bueno y usa el ligero.
  bool ligero = false;

  /// Al llegar al final. Quien enseña la lista decide qué viene después.
  VoidCallback? alAcabar;

  Timer? _reloj;
  int _vez = 0;
  MotorTocar get _m => MotorTocar.actual;

  /// [ruta] es un archivo que se puede leer directamente.
  Future<void> tocar(String id, String ruta, {ComoTocar como = const ComoTocar()}) async {
    final vez = ++_vez;
    _reloj?.cancel();
    final d = await _m.abrir(ruta);
    if (vez != _vez) return;
    this
      ..id = id
      ..ruta = ruta
      ..dura = d
      ..onda = const []
      ..ligero = false;
    final b = como.b;
    // Si el archivo ha cambiado y es más corto, el trozo ya no vale.
    this.como = b != null && b > d ? como.trozo(null, null) : como;
    _m.como(this.como);
    va = this.como.a ?? Duration.zero;
    if (va > Duration.zero) _m.ir(va);
    _sonar(true);
    try {
      final o = await _m.onda(ruta, 600);
      if (vez != _vez) return;
      onda = o;
      notifyListeners();
    } catch (e) {
      debugPrint('Sin dibujo del sonido: $e');
    }
  }

  void _sonar(bool si) {
    _m.sonar(si);
    suena = si;
    _reloj?.cancel();
    if (si) _reloj = Timer.periodic(const Duration(milliseconds: 100), (_) => _mirar());
    notifyListeners();
  }

  void _mirar() {
    final e = _m.estado();
    if (e == null) return;
    va = e.va;
    ligero = e.motor == 2;
    if (e.fin) {
      suena = false;
      va = como.a ?? Duration.zero;
      _reloj?.cancel();
      notifyListeners();
      alAcabar?.call();
      return;
    }
    notifyListeners();
  }

  Future<void> pausa(bool si) async {
    if (id != null) _sonar(!si);
  }

  Future<void> ir(Duration a) async {
    if (id == null) return;
    va = a < Duration.zero
        ? Duration.zero
        : a > dura
            ? dura
            : a;
    _m.ir(va);
    notifyListeners();
  }

  void cambiar(ComoTocar c) {
    if (id == null) return;
    como = c;
    _m.como(c);
    notifyListeners();
  }

  /// Marca A, luego B y luego lo quita, como en VLC.
  void marcar() {
    final a = como.a, b = como.b;
    if (a == null) return cambiar(como.trozo(va, null));
    if (b != null) return cambiar(como.trozo(null, null));
    final (x, y) = va < a ? (va, a) : (a, va);
    if (y - x < minTrozo) return;
    cambiar(como.trozo(x, y));
  }

  static const minTrozo = Duration(milliseconds: 500);

  /// Mueve una de las dos marcas, sin que se crucen.
  void moverMarca(bool laA, Duration d) {
    final a = como.a, b = como.b;
    if (a == null) return;
    Duration entre(Duration x, Duration y) => Duration(milliseconds: d.inMilliseconds.clamp(x.inMilliseconds, math.max(x.inMilliseconds, y.inMilliseconds)));
    cambiar(laA ? como.trozo(entre(Duration.zero, (b ?? dura) - minTrozo), b) : como.trozo(a, entre(a + minTrozo, dura)));
  }

  Future<void> callar() async {
    _vez++;
    if (id == null) return;
    _reloj?.cancel();
    id = ruta = null;
    suena = false;
    va = dura = Duration.zero;
    como = const ComoTocar();
    onda = const [];
    notifyListeners();
    _m.cerrar();
  }
}
