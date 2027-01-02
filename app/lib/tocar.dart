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

import 'archivos.dart' show Elemento;
import 'efectos.dart';
import 'grabacion.dart' show Dejado, esMidi;
import 'midi.dart' show ParteMidi;

/// Cómo se escucha un audio. El archivo no se toca: se recuerda aparte.
@immutable
class ComoTocar {
  const ComoTocar({this.semitonos = 0, this.velocidad = 1, this.volumen = 1, this.a, this.b, this.partes = const {}});
  final int semitonos;
  final double velocidad, volumen;

  /// El trozo que se repite. Con [a] y sin [b], falta marcar dónde acaba.
  final Duration? a, b;

  /// En un MIDI, el volumen de cada parte (por su número) que no está como viene: 0, callada.
  final Map<int, double> partes;

  static const maxSemitonos = 12, minVelocidad = 0.25, maxVelocidad = 2.0, maxVolumen = 2.0;

  bool get repiteTrozo => a != null && b != null;
  bool get cambiado => semitonos != 0 || velocidad != 1;
  bool get deFabrica => !cambiado && volumen == 1 && a == null && partes.isEmpty;

  ComoTocar con({int? semitonos, double? velocidad, double? volumen}) => ComoTocar(
        semitonos: (semitonos ?? this.semitonos).clamp(-maxSemitonos, maxSemitonos),
        // En centésimas: así 0,25 + 0,05… no acaba en 0,9999.
        velocidad: ((velocidad ?? this.velocidad) * 100).round().clamp((minVelocidad * 100).round(), (maxVelocidad * 100).round()) / 100,
        volumen: ((volumen ?? this.volumen) * 100).round().clamp(0, (maxVolumen * 100).round()) / 100,
        a: a,
        b: b,
        partes: partes,
      );
  ComoTocar trozo(Duration? a, Duration? b) => ComoTocar(semitonos: semitonos, velocidad: velocidad, volumen: volumen, a: a, b: a == null ? null : b, partes: partes);
  ComoTocar mezcla(Map<int, double> p) => ComoTocar(semitonos: semitonos, velocidad: velocidad, volumen: volumen, a: a, b: b, partes: {
        for (final MapEntry(:key, :value) in p.entries)
          if (value != 1) key: (value * 100).round().clamp(0, 200) / 100,
      });

  String get textoTono => semitonos == 0
      ? 'Original'
      : '${semitonos > 0 ? '+' : '−'}${semitonos.abs()} semitono${semitonos.abs() == 1 ? '' : 's'}';

  Map<String, Object> get json => {
        if (semitonos != 0) 't': semitonos,
        if (velocidad != 1) 'v': velocidad,
        if (volumen != 1) 'vol': volumen,
        if (a case final x? when b != null) 'a': x.inMilliseconds,
        if (b case final x?) 'b': x.inMilliseconds,
        if (partes.isNotEmpty) 'p': {for (final MapEntry(:key, :value) in partes.entries) '$key': value},
      };
  static ComoTocar? leer(Object? j) {
    if (j is! Map) return null;
    double de(String k) => switch (j[k]) { final num n when n.isFinite => n.toDouble(), _ => 1 };
    final a = j['a'], b = j['b'], hay = a is int && b is int && a >= 0 && b > a;
    return ComoTocar(a: hay ? Duration(milliseconds: a) : null, b: hay ? Duration(milliseconds: b) : null)
        .con(semitonos: j['t'] is int ? j['t'] as int : 0, velocidad: de('v'), volumen: de('vol'))
        .mezcla({
      if (j['p'] case final Map<dynamic, dynamic> m)
        for (final MapEntry(:key, :value) in m.entries)
          if ((int.tryParse('$key'), value) case (final int k, final num v) when v.isFinite) k: v.toDouble(),
    });
  }

  @override
  bool operator ==(Object other) =>
      other is ComoTocar && other.semitonos == semitonos && other.velocidad == velocidad && other.volumen == volumen && other.a == a && other.b == b && mapEquals(other.partes, partes);
  @override
  int get hashCode => Object.hash(semitonos, velocidad, volumen, a, b, partes.length);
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

  /// El ecualizador y demás, para lo que esté abierto.
  void efectos(Efectos e) {}

  /// Herzios y canales de lo abierto.
  (int, int)? datos() => null;

  /// Con qué se tocan los MIDI que se abran desde ahora, y si llevan eco de sala.
  void banco(String ruta, bool sala) {}

  /// Las del MIDI abierto; en los demás, ninguna.
  List<ParteMidi> partes() => const [];

  /// Lo que suena, para que el sistema no lo corte al salir de la aplicación. null, ya nada.
  Future<void> suenaFuera(String? titulo) async {}

  /// El sistema pide una pausa: una llamada, otra aplicación con música o se han quitado los auriculares.
  VoidCallback? alPausar;

  /// El dibujo del sonido: [n] alturas, de 0 a 1.
  Future<List<double>> onda(String ruta, int n);

  /// Deja en [sale], un WAV, lo que se oye. Lanza [Dejado] si se cancela.
  Future<void> guardar(String ruta, String sale, ComoTocar c, {Efectos? efectos, void Function(double)? van, bool Function()? dejar});
}

class _Nativo extends MotorTocar {
  static final _lib = DynamicLibrary.open(Platform.environment['SONIDO_LIB'] ?? (Platform.isWindows ? 'atril_sonido.dll' : 'libatril_sonido.so'));
  late final _cerrar = _lib.lookupFunction<Void Function(), void Function()>('atril_tocar_cerrar');
  late final _sonar = _lib.lookupFunction<Void Function(Int32), void Function(int)>('atril_tocar_sonar');
  late final _ir = _lib.lookupFunction<Void Function(Double), void Function(double)>('atril_tocar_ir');
  late final _como = _lib.lookupFunction<Void Function(Double, Double, Double, Int32), void Function(double, double, double, int)>('atril_tocar_como');
  late final _trozo = _lib.lookupFunction<Void Function(Double, Double), void Function(double, double)>('atril_tocar_trozo');
  late final _estado = _lib.lookupFunction<Int32 Function(Pointer<Double>), int Function(Pointer<Double>)>('atril_tocar_estado');
  late final _volumen = _lib.lookupFunction<Void Function(Int32, Double), void Function(int, double)>('atril_midi_volumen');
  Map<int, double> _mezcla = const {};
  final _e = calloc<Double>(9);
  (Duration?, Duration?) _puesto = (null, null);

  static int _abrir(String ruta) => using((z) => _lib.lookupFunction<Int64 Function(Pointer<Utf8>, Int32), int Function(Pointer<Utf8>, int)>('atril_tocar_abrir')(
      ruta.toNativeUtf8(allocator: z), 1));

  @override
  Future<Duration> abrir(String ruta) async {
    // Un MP3 largo hay que recorrerlo entero para saber lo que dura.
    final r = await Isolate.run(() => _abrir(ruta));
    if (r < 0) throw FormatException(r == -1 ? 'El altavoz no responde.' : _error(r));
    _puesto = (null, null);
    _mezcla = const {};
    return Duration(milliseconds: r);
  }

  static String _error(int r) => switch (r) {
        -4 || -5 => 'No se pueden leer los sonidos de los MIDI. Elige otros en las opciones del reproductor.',
        -6 => 'No cabe en la memoria. Elige los sonidos normales en las opciones del reproductor.',
        _ => 'Este aparato no puede reproducir ese archivo.',
      };

  static const _canal = MethodChannel('totalatril/audio');

  @override
  Future<void> suenaFuera(String? titulo) async {
    if (!Platform.isAndroid) return;
    _canal.setMethodCallHandler((l) async => l.method == 'pausa' ? alPausar?.call() : null);
    await _canal.invokeMethod<void>('suena', {'titulo': titulo});
  }

  @override
  void banco(String ruta, bool sala) => using((z) {
        _lib.lookupFunction<Void Function(Pointer<Utf8>), void Function(Pointer<Utf8>)>('atril_midi_banco')(ruta.toNativeUtf8(allocator: z));
        _lib.lookupFunction<Void Function(Int32), void Function(int)>('atril_midi_sala')(sala ? 1 : 0);
      });

  @override
  void efectos(Efectos e) => using((z) => _lib.lookupFunction<Void Function(Pointer<Float>), void Function(Pointer<Float>)>('atril_tocar_efectos')(_numeros(z, e)));

  static Pointer<Float> _numeros(Allocator z, Efectos e) {
    final l = e.numeros, p = z<Float>(l.length);
    for (final (i, x) in l.indexed) {
      p[i] = x;
    }
    return p;
  }

  @override
  (int, int)? datos() => using((z) {
        final p = z<Int32>(2);
        return _lib.lookupFunction<Int32 Function(Pointer<Int32>), int Function(Pointer<Int32>)>('atril_tocar_datos')(p) == 0 ? null : (p[0], p[1]);
      });

  @override
  List<ParteMidi> partes() => using((z) {
        final f = _lib.lookupFunction<Int32 Function(Pointer<Uint8>, Int32), int Function(Pointer<Uint8>, int)>('atril_midi_partes');
        final n = f(nullptr, 0);
        if (n <= 0) return const [];
        final p = z<Uint8>(n);
        return f(p, n) == n ? ParteMidi.leer(Uint8List.fromList(p.asTypedList(n))) : const [];
      });

  @override
  void como(ComoTocar c) {
    for (final k in {..._mezcla.keys, ...c.partes.keys}) {
      if (_mezcla[k] != c.partes[k]) _volumen(k, c.partes[k] ?? 1);
    }
    _mezcla = c.partes;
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

  static int _guardar(String ruta, String sale, int t, double v, double a, double b, Map<int, double> mezcla, Efectos? con, int van) => using((z) {
        final n = mezcla.keys.fold(0, (x, k) => math.max(x, k + 1)), p = z<Float>(math.max(1, n));
        for (var i = 0; i < n; i++) {
          p[i] = mezcla[i] ?? 1;
        }
        return _lib.lookupFunction<Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Double, Double, Double, Double, Pointer<Float>, Int32, Pointer<Float>, Pointer<Int32>),
                int Function(Pointer<Utf8>, Pointer<Utf8>, double, double, double, double, Pointer<Float>, int, Pointer<Float>, Pointer<Int32>)>('atril_tocar_guardar')(
            ruta.toNativeUtf8(allocator: z), sale.toNativeUtf8(allocator: z), t.toDouble(), v, a, b, p, n, con == null ? nullptr : _numeros(z, con), Pointer.fromAddress(van));
      });

  @override
  Future<void> guardar(String ruta, String sale, ComoTocar c, {Efectos? efectos, void Function(double)? van, bool Function()? dejar}) async {
    final p = calloc<Int32>();
    final reloj = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (dejar?.call() ?? false) {
        p.value = -1;
      } else if (p.value >= 0) {
        van?.call(p.value / 1000);
      }
    });
    try {
      final dir = p.address, t = c.semitonos, v = c.velocidad, mezcla = c.partes;
      final a = c.repiteTrozo ? c.a!.inMilliseconds.toDouble() : 0.0, b = c.repiteTrozo ? c.b!.inMilliseconds.toDouble() : -1.0;
      final con = efectos != null && efectos.hay ? efectos : null;
      final r = await Isolate.run(() => _guardar(ruta, sale, t, v, a, b, mezcla, con, dir));
      if (r == -10) throw Dejado();
      if (r != 0) throw FormatException(r == -3 ? 'No se puede escribir: mira si queda sitio en el aparato.' : r == -2 ? 'No se puede leer ese audio.' : _error(r));
    } finally {
      reloj.cancel();
      calloc.free(p);
    }
  }
}

/// Apagarse solo, al cabo de un rato o al acabar lo que suena.
mixin ApagaSolo on ChangeNotifier {
  /// Lo que falta para apagarse, contando solo lo que suena. null: no se apaga.
  Duration? apagaEn;

  /// Se para al acabar lo que suena, aunque la lista siga.
  bool apagaAlFinal = false;
  void apagar({Duration? en, bool alFinal = false}) {
    apagaEn = en;
    apagaAlFinal = alFinal;
    bajarPor(1);
    notifyListeners();
  }

  /// Baja el volumen a esa parte del suyo.
  void bajarPor(double x);
  void pararSolo();

  /// Los últimos segundos se va apagando poco a poco.
  static const _seApaga = Duration(seconds: 8);
  void mirarApagar(Duration ha) {
    final q = apagaEn;
    if (q == null) return;
    final n = q - ha;
    if (n > Duration.zero) {
      apagaEn = n;
      if (n < _seApaga) bajarPor(n.inMilliseconds / _seApaga.inMilliseconds);
      return;
    }
    apagaEn = null;
    pararSolo();
    // El volumen vuelve cuando ya no se oye.
    bajarPor(1);
  }

  void noApagar() {
    apagaEn = null;
    apagaAlFinal = false;
  }
}

/// Lo que suena. Uno solo para toda la aplicación.
class Oidor extends ChangeNotifier with ApagaSolo {
  /// Lo que suena o está en pausa.
  String? id, ruta;

  /// El archivo, con su nombre. null si es una grabación aún sin guardar.
  Elemento? elemento;

  /// La lista de la que salió, para seguir con ella.
  List<Elemento> lista = const [];

  /// Se ve el reproductor. Si no, lo que suena se maneja desde su barrita.
  bool get seMira => _seMira;
  bool _seMira = false;
  set seMira(bool v) {
    if (v == _seMira) return;
    _seMira = v;
    notifyListeners();
  }
  bool suena = false;
  Duration va = Duration.zero, dura = Duration.zero;
  ComoTocar como = const ComoTocar();
  List<double> onda = const [];

  /// Los instrumentos, si es un MIDI.
  List<ParteMidi> partes = const [];

  /// Lo que hay que dejar listo antes de abrir un MIDI: su banco de sonidos.
  Future<void> Function()? antesDeMidi;

  /// El aparato no puede con el sonido bueno y usa el ligero.
  bool ligero = false;

  /// Los efectos, para los audios de las listas. Lo recién grabado se oye siempre tal cual.
  Efectos get efectos => _efectos;
  Efectos _efectos = const Efectos();
  set efectos(Efectos e) {
    if (e == _efectos) return;
    _efectos = e;
    if (elemento != null) _m.efectos(e);
    notifyListeners();
  }

  (int, int)? datosSonido() => id == null ? null : _m.datos();

  /// Los de la lista que han sonado, en orden: para ir al azar sin repetir, y volver atrás.
  final oidos = <String>[];

  /// Por dónde se ha quedado un audio, para la próxima vez.
  void Function(String id, Duration va, Duration dura)? alDejar;
  void _dejar() {
    if (id != null && elemento != null) alDejar?.call(id!, va, dura);
  }

  double _bajado = 1;
  @override
  void bajarPor(double x) {
    if (x == _bajado || id == null) return;
    _bajado = x;
    _m.como(como.con(volumen: como.volumen * x));
  }

  @override
  void pararSolo() => _sonar(false);

  /// Al llegar al final. Dice si viene otra cosa detrás.
  bool Function()? alAcabar;

  Timer? _reloj;
  int _vez = 0, _vueltas = 0;
  MotorTocar get _m => MotorTocar.actual;

  /// [ruta] es un archivo que se puede leer directamente.
  Future<void> tocar(String id, String ruta, {ComoTocar como = const ComoTocar(), Elemento? elemento, Duration? desde}) async {
    _dejar();
    final vez = ++_vez;
    _reloj?.cancel();
    if (esMidi(ruta)) await antesDeMidi?.call();
    if (vez != _vez) return;
    final d = await _m.abrir(ruta);
    if (vez != _vez) return;
    this
      ..id = id
      ..ruta = ruta
      ..elemento = elemento
      ..dura = d
      ..onda = const []
      ..partes = _m.partes()
      ..ligero = false;
    final b = como.b;
    // Si el archivo ha cambiado y es más corto, el trozo ya no vale.
    this.como = b != null && b > d ? como.trozo(null, null) : como;
    _m.como(this.como);
    if (elemento != null) _m.efectos(_efectos);
    _bajado = 1;
    va = this.como.a ?? (desde != null && desde < d ? desde : Duration.zero);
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

  /// Otra vez el mismo, por donde iba: han cambiado los sonidos.
  Future<void> reabrir() async {
    final i = id, r = ruta, donde = va, sonaba = suena;
    if (i == null || r == null) return;
    final t = tocar(i, r, como: como, elemento: elemento), vez = _vez;
    await t;
    if (vez != _vez) return;
    await ir(donde);
    if (!sonaba) _sonar(false);
  }

  void _fuera(bool si) => unawaited(_m.suenaFuera(si ? elemento?.nombre ?? 'Tu grabación' : null).catchError((Object e) => debugPrint('Sin segundo plano: $e')));

  void _sonar(bool si) {
    _m.sonar(si);
    _m.alPausar = () => suena ? _sonar(false) : null;
    suena = si;
    _fuera(si);
    _reloj?.cancel();
    if (si) _reloj = Timer.periodic(const Duration(milliseconds: 100), (_) => _mirar());
    notifyListeners();
  }

  void _mirar() {
    final e = _m.estado();
    if (e == null) return;
    va = e.va;
    ligero = e.motor == 2;
    if (++_vueltas % 200 == 0) _dejar();
    if (e.fin) {
      suena = false;
      va = como.a ?? Duration.zero;
      _reloj?.cancel();
      _dejar();
      final apaga = apagaAlFinal;
      apagaAlFinal = false;
      notifyListeners();
      if (apaga || !(alAcabar?.call() ?? false)) _fuera(false);
      return;
    }
    mirarApagar(const Duration(milliseconds: 100));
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
    _m.como(_bajado == 1 ? c : c.con(volumen: c.volumen * _bajado));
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
    _dejar();
    _reloj?.cancel();
    noApagar();
    oidos.clear();
    id = ruta = null;
    elemento = null;
    _fuera(false);
    suena = false;
    va = dura = Duration.zero;
    como = const ComoTocar();
    onda = const [];
    partes = const [];
    notifyListeners();
    _m.cerrar();
  }
}
