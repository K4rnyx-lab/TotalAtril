// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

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

/// Cómo se reparten los colores entre las luces de los tiempos.
enum LucesTiempos {
  primero('Destaca el primero'),
  acentos('Un color por acento'),
  una('Todas iguales');

  const LucesTiempos(this.nombre);
  final String nombre;
}

/// Lo que ayuda a estudiar. Se elige en las opciones del metrónomo.
class Estudio {
  const Estudio({this.entrada = 0, this.suenan = 0, this.callan = 0, this.vibrar = false, this.luces = LucesTiempos.primero, this.color = 0});

  /// Compases de entrada antes de empezar.
  final int entrada;

  /// Compases que suenan y que se callan por turno. 0 y 0: suenan todos.
  final int suenan, callan;

  /// El móvil vibra en cada tiempo.
  final bool vibrar;

  final LucesTiempos luces;

  /// El del primer tiempo, de [colores].
  final int color;
  static const colores = [(0, 'Rojo', 0xffff3b30), (1, 'Verde', 0xff2bff7a), (2, 'Ámbar', 0xffffb300), (3, 'Blanco', 0xffffffff)];

  static const entradas = [(0, 'Sin entrada'), (1, '1 compás'), (2, '2 compases')];
  static const turnos = [
    ((0, 0), 'Suenan todos'), ((3, 1), 'Suenan 3, calla 1'), ((2, 2), 'Suenan 2, callan 2'), //
    ((1, 1), 'Suena 1, calla 1'), ((4, 4), 'Suenan 4, callan 4'),
  ];

  bool get nada => entrada == 0 && callan == 0 && !vibrar;

  Estudio con({int? entrada, (int, int)? turno, bool? vibrar, LucesTiempos? luces, int? color}) => Estudio(
      luces: luces ?? this.luces, color: color ?? this.color,
      entrada: entrada ?? this.entrada, suenan: turno?.$1 ?? suenan, callan: turno?.$2 ?? callan, vibrar: vibrar ?? this.vibrar);

  static Estudio leer(Object? j) {
    if (j is! Map) return const Estudio();
    final t = (j['suenan'], j['callan']);
    final turno = turnos.map((x) => x.$1).firstWhere((x) => x == t, orElse: () => (0, 0));
    return Estudio(
        entrada: entradas.any((x) => x.$1 == j['entrada']) ? j['entrada'] as int : 0,
        suenan: turno.$1, callan: turno.$2, vibrar: j['vibrar'] == true,
        luces: LucesTiempos.values.asNameMap()[j['luces']] ?? LucesTiempos.primero,
        color: colores.any((x) => x.$1 == j['color']) ? j['color'] as int : 0);
  }

  Map<String, Object?> get json => {'entrada': entrada, 'suenan': suenan, 'callan': callan, 'vibrar': vibrar, 'luces': luces.name, 'color': color};
}

/// Lo que suena ahora: lo normal, los compases de entrada o los callados.
enum Tramo { normal, entrada, callado }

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
  Metronomo({Pulso pulso = const Pulso(), int timbre = 0, double volumen = 1, Estudio estudio = const Estudio()})
      : _pulso = pulso,
        _estudio = estudio,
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

  Estudio _estudio;
  Estudio get estudio => _estudio;
  set estudio(Estudio e) {
    _estudio = e;
    _aplicar();
    _vigilar();
    alCambiar?.call();
  }

  Tramo _tramo = Tramo.normal;
  Tramo get tramo => _tramo;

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
  void _vigilar({bool desdeCero = false}) {
    _vigia?.cancel();
    _vigia = null;
    if (!_suena || _subida == null && _estudio.nada) {
      _tramo = Tramo.normal;
      return;
    }
    // Al empezar aún no se oye nada: el primer golpe también cuenta.
    var visto = desdeCero ? -1 : Sonido.actual.golpe()?.$1 ?? -1, compases = 0;
    if (desdeCero) _tramo = _estudio.entrada > 0 ? Tramo.entrada : Tramo.normal;
    // Para vibrar a tiempo hay que mirar más a menudo.
    _vigia = Timer.periodic(Duration(milliseconds: _estudio.vibrar ? 8 : 40), (_) {
      final g = Sonido.actual.golpe();
      if (g == null || g.$1 == visto) return;
      visto = g.$1;
      final tramo = Tramo.values[g.$4], a = _pulso.acentos;
      if (tramo != _tramo) {
        _tramo = tramo;
        notifyListeners();
      }
      if (g.$3 != 0) return;
      final fuerza = g.$2 < a.length ? a[g.$2] : 0;
      if (_estudio.vibrar && tramo != Tramo.callado && fuerza > 0) unawaited(Sonido.actual.vibrar(fuerza).catchError((Object _) => false));
      // Cuenta los compases que se oyen. Los de entrada no.
      if (_subida case final s? when g.$2 == 0 && tramo != Tramo.entrada) {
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
      _vigilar(desdeCero: true);
    }
  }

  void parar() {
    if (_suena) alternar();
  }

  void _aplicar() {
    // Antes del sonido: si falla, la pantalla ya enseña lo elegido.
    notifyListeners();
    if (_suena) Sonido.actual.estudio(entrada: _estudio.entrada, suenan: _estudio.suenan, callan: _estudio.callan);
    Sonido.actual.metronomo(
        si: _suena, bpm: _pulso.bpm.toDouble(), acentos: _pulso.acentos, partes: _pulso.partes, timbre: _timbre, volumen: _volumen);
  }
}
