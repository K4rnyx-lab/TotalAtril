import 'dart:async';

import 'package:flutter/widgets.dart';

import 'sonido.dart';

/// Un compás: cuántos pulsos se marcan, qué figura vale cada uno y cuáles son fuertes (3), medios (2) o suaves (1).
class Compas {
  const Compas(this.nombre, this.figura, this.acentos, {this.compuesto = false});
  final String nombre, figura;
  final List<int> acentos;

  /// El pulso es una negra con puntillo y se divide en tres.
  final bool compuesto;
}

const compases = <Compas>[
  Compas('1/4', 'negra', [3]),
  Compas('2/4', 'negra', [3, 1]),
  Compas('3/4', 'negra', [3, 1, 1]),
  Compas('4/4', 'negra', [3, 1, 2, 1]),
  Compas('5/4', 'negra', [3, 1, 1, 2, 1]),
  Compas('6/4', 'negra', [3, 1, 1, 2, 1, 1]),
  Compas('7/4', 'negra', [3, 1, 1, 1, 2, 1, 1]),
  Compas('2/2', 'blanca', [3, 1]),
  Compas('3/2', 'blanca', [3, 1, 1]),
  Compas('3/8', 'corchea', [3, 1, 1]),
  Compas('5/8', 'corchea', [3, 1, 2, 1, 1]),
  Compas('6/8', 'negra con puntillo', [3, 1], compuesto: true),
  Compas('7/8', 'corchea', [3, 1, 2, 1, 2, 1, 1]),
  Compas('9/8', 'negra con puntillo', [3, 1, 1], compuesto: true),
  Compas('12/8', 'negra con puntillo', [3, 1, 2, 1], compuesto: true),
];

/// El nombre del tempo, desde dónde vale y el que se pone al elegirlo.
const tempos = <(String, int, int)>[
  ('Grave', 20, 40),
  ('Largo', 45, 50),
  ('Larghetto', 60, 62),
  ('Adagio', 66, 70),
  ('Andante', 76, 84),
  ('Andantino', 92, 98),
  ('Moderato', 108, 110),
  ('Allegretto', 112, 116),
  ('Allegro', 120, 132),
  ('Vivace', 156, 160),
  ('Presto', 168, 184),
  ('Prestissimo', 200, 208),
];
String nombreTempo(int bpm) => tempos.lastWhere((t) => bpm >= t.$2, orElse: () => tempos.first).$1;

/// Lo que se recuerda del metrónomo, en general y en cada partitura.
class Pulso {
  const Pulso({this.bpm = 100, this.compas = '4/4', this.acentos = const [3, 1, 2, 1], this.partes = 1});
  static const minimo = 20, maximo = 300;
  final int bpm;
  final String compas;
  final List<int> acentos;

  /// En cuántas partes se divide cada pulso.
  final int partes;

  Compas get datos => compases.firstWhere((c) => c.nombre == compas, orElse: () => compases[3]);

  Pulso con({int? bpm, List<int>? acentos, int? partes}) => Pulso(
      bpm: (bpm ?? this.bpm).clamp(minimo, maximo), compas: compas, acentos: acentos ?? this.acentos, partes: partes ?? this.partes);

  Pulso enCompas(Compas c) => Pulso(
      bpm: bpm, compas: c.nombre, acentos: c.acentos, partes: c.compuesto == datos.compuesto ? partes : c.compuesto ? 3 : 1);

  static Pulso? leer(Object? j) {
    if (j is! Map) return null;
    final c = compases.where((c) => c.nombre == j['compas']).firstOrNull;
    if (c == null || j['bpm'] is! int) return null;
    final a = j['acentos'];
    return Pulso(
      bpm: (j['bpm'] as int).clamp(minimo, maximo),
      compas: c.nombre,
      acentos: a is List && a.length == c.acentos.length && a.every((x) => x is int && x >= 0 && x <= 3) ? a.cast<int>().toList() : c.acentos,
      partes: j['partes'] is int ? (j['partes'] as int).clamp(1, 6) : 1,
    );
  }

  Map<String, Object?> get json => {'bpm': bpm, 'compas': compas, 'acentos': acentos, 'partes': partes};
}

enum VistaMetronomo {
  pendulo('Péndulo'),
  luces('Luces');

  const VistaMetronomo(this.nombre);
  final String nombre;
}

/// Subir solo: [mas] BPM cada [cada] compases, [hasta] llegar.
class Subida {
  const Subida(this.mas, this.cada, this.hasta);
  final int mas, cada, hasta;
}

/// Calcula el tempo tocando varias veces.
class Toques {
  final _veces = <int>[];

  /// [ms]: cuándo se ha tocado. null hasta el segundo toque.
  int? tocar(int ms) {
    // Tras una pausa larga se empieza de nuevo.
    if (_veces.isNotEmpty && ms - _veces.last > 3200) _veces.clear();
    _veces.add(ms);
    if (_veces.length > 6) _veces.removeAt(0);
    if (_veces.length < 2 || _veces.last == _veces.first) return null;
    return (60000 * (_veces.length - 1) / (_veces.last - _veces.first)).round().clamp(Pulso.minimo, Pulso.maximo);
  }
}

/// El metrónomo de la app: hay uno, y sigue sonando al pasar de la partitura a las herramientas.
class Metronomo extends ChangeNotifier {
  Metronomo({Pulso pulso = const Pulso(), int timbre = 0, double volumen = 1})
      : _pulso = pulso,
        _timbre = timbre,
        _volumen = volumen;

  /// A quién se le dice lo que se elige, para recordarlo.
  VoidCallback? alCambiar;

  Pulso _pulso;
  Pulso get pulso => _pulso;
  set pulso(Pulso p) {
    _pulso = p;
    _aplicar();
    alCambiar?.call();
  }

  /// La partitura que está abierta, con su propio tempo. null: el general.
  String? _de;
  String? get de => _de;

  /// Cambia de partitura: se calla y pone el tempo de la otra.
  void ponerDe(String? clave, Pulso p) {
    parar();
    _subida = null;
    _de = clave;
    _pulso = p;
    notifyListeners();
  }

  /// 0 madera, 1 electrónico, 2 campana.
  int _timbre;
  int get timbre => _timbre;
  set timbre(int t) {
    _timbre = t;
    _aplicar();
    alCambiar?.call();
  }

  double _volumen;
  double get volumen => _volumen;
  set volumen(double v) {
    _volumen = v;
    _aplicar();
    alCambiar?.call();
  }

  AppLifecycleListener? _escondida;
  bool _suena = false;
  bool get suena => _suena;

  /// Con esto, el tempo sube solo mientras suena. Se quita al llegar.
  Subida? _subida;
  Subida? get subida => _subida;
  set subida(Subida? s) {
    _subida = s;
    _vigilar();
    notifyListeners();
  }

  Timer? _vigia;
  void _vigilar() {
    _vigia?.cancel();
    _vigia = null;
    if (!_suena || _subida == null) return;
    var visto = Sonido.actual.golpe()?.$1 ?? -1, compases = 0;
    _vigia = Timer.periodic(const Duration(milliseconds: 40), (_) {
      // Cuenta los compases que se oyen.
      if (Sonido.actual.golpe() case (final n, 0, 0) when n != visto) {
        visto = n;
        final s = _subida!;
        if (++compases <= s.cada) return;
        compases = 1;
        final b = _pulso.bpm + s.mas;
        pulso = _pulso.con(bpm: b < s.hasta ? b : s.hasta);
        if (b >= s.hasta) subida = null;
      }
    });
  }

  /// Lanza una excepción si no hay altavoz.
  void alternar() {
    // Con la app escondida no sigue sonando.
    _escondida ??= AppLifecycleListener(onHide: parar);
    _suena = !_suena;
    try {
      _aplicar();
    } catch (_) {
      _suena = false;
      notifyListeners();
      rethrow;
    } finally {
      _vigilar();
    }
  }

  void parar() {
    if (_suena) alternar();
  }

  void _aplicar() {
    // Antes del sonido: si falla, la pantalla ya enseña lo elegido.
    notifyListeners();
    Sonido.actual.metronomo(
        si: _suena, bpm: _pulso.bpm.toDouble(), acentos: _pulso.acentos, partes: _pulso.partes, timbre: _timbre, volumen: _volumen);
  }
}
