// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:math' as math;

import 'afinacion.dart';

/// Una cuerda al aire, un bordón o una nota de un instrumento.
class Toca {
  const Toca(this.midi, [this.nombre = '', this.cents = 0]);
  final int midi;

  /// «Bordón», «Tónica»… Vacío: en las cuerdas, su número.
  final String nombre;

  /// Lo que se aparta a propósito de la nota temperada: muchas gaitas y flautas no van al La de 440.
  final double cents;

  NotaMusical get nota => NotaMusical(midi);
  double hz(double la) => nota.hz(la) * math.pow(2, cents / 1200);

  static Toca? leer(Object? j) => switch (j) {
        {'midi': final int m} when m >= 0 && m <= 127 => Toca(m, j['nombre'] is String ? j['nombre'] as String : '',
            j['cents'] is num ? (j['cents'] as num).toDouble().clamp(-50, 50) : 0),
        _ => null,
      };
  Map<String, Object?> get json => {'midi': midi, if (nombre.isNotEmpty) 'nombre': nombre, if (cents != 0) 'cents': cents};
}

enum Familia {
  cuerda('Cuerda'),
  viento('Viento');

  const Familia(this.nombre);
  final String nombre;
}

class Instrumento {
  const Instrumento(this.nombre, this.familia, this.notas, {this.tradicional = false, this.porComprobar = false, this.propio = false});
  final String nombre;
  final Familia familia;

  /// Las cuerdas, de la última a la primera. En los de viento, los bordones y luego la escala.
  final List<Toca> notas;
  final bool tradicional, propio;

  /// Las fuentes no coinciden o no lo dicen: hay que comprobarlo con el instrumento.
  final bool porComprobar;

  String etiqueta(int i) => notas[i].nombre.isNotEmpty
      ? notas[i].nombre
      : familia == Familia.cuerda
          ? '${notas.length - i}ª'
          : '';

  /// La más cercana a lo que suena, y a cuántos cents está. null si ninguna está a menos de medio semitono.
  (int, double)? cerca(double hz, double la) {
    (int, double)? r;
    for (final (i, n) in notas.indexed) {
      final c = 1200 * math.log(hz / n.hz(la)) / math.ln2;
      if (c.abs() <= 50 && (r == null || c.abs() < r.$2.abs())) r = (i, c);
    }
    return r;
  }

  static Instrumento? leer(Object? j) => switch (j) {
        {'nombre': final String n, 'notas': final List<dynamic> l} when n.trim().isNotEmpty =>
          Instrumento(n, Familia.values.asNameMap()[j['familia']] ?? Familia.cuerda, [for (final x in l) ?Toca.leer(x)], propio: true),
        _ => null,
      };
  Map<String, Object?> get json => {'nombre': nombre, 'familia': familia.name, 'notas': [for (final n in notas) n.json]};
}

/// Una escala mayor desde la tónica, con su sensible y sus bordones o notas pedales.
List<Toca> _viento(int tonica, {List<(String, int)> bordones = const [], bool sensible = true}) => [
      for (final (n, m) in bordones) Toca(m, n),
      if (sensible) Toca(tonica - 1, 'Sensible'),
      Toca(tonica, 'Tónica'),
      for (final x in const [2, 4, 5, 7, 9, 11, 12]) Toca(tonica + x),
    ];

const _c = Familia.cuerda, _v = Familia.viento;

/// Los que vienen puestos. Lo que sale mal se corrige en la app y se queda corregido.
final instrumentosDeFabrica = <Instrumento>[
  const Instrumento('Laúd español', _c, [Toca(44), Toca(49), Toca(54), Toca(59), Toca(64), Toca(69)], tradicional: true),
  const Instrumento('Bandurria', _c, [Toca(56), Toca(61), Toca(66), Toca(71), Toca(76), Toca(81)], tradicional: true),
  const Instrumento('Guitarra', _c, [Toca(40), Toca(45), Toca(50), Toca(55), Toca(59), Toca(64)], tradicional: true),
  const Instrumento('Guitarro aragonés (5 cuerdas)', _c, [Toca(45), Toca(50), Toca(55), Toca(59), Toca(64)],
      tradicional: true, porComprobar: true),
  const Instrumento('Guitarrico o requinto aragonés (4 cuerdas)', _c, [Toca(50), Toca(55), Toca(59), Toca(64)],
      tradicional: true, porComprobar: true),
  const Instrumento('Guitarrico aragonés en La (4 cuerdas)', _c, [Toca(50), Toca(57), Toca(61), Toca(64)],
      tradicional: true, porComprobar: true),
  const Instrumento('Timple canario', _c, [Toca(67), Toca(60), Toca(64), Toca(69), Toca(74)], tradicional: true),
  const Instrumento('Salterio o chicotén en Do y Sol', _c, [Toca(43, 'Sol grave'), Toca(48, 'Do')], tradicional: true, porComprobar: true),
  const Instrumento('Salterio o chicotén en Sol y Re', _c, [Toca(38, 'Re grave'), Toca(43, 'Sol'), Toca(50, 'Re agudo')],
      tradicional: true, porComprobar: true),
  const Instrumento('Mandolina', _c, [Toca(55), Toca(62), Toca(69), Toca(76)]),
  const Instrumento('Ukelele soprano, concierto o tenor', _c, [Toca(67), Toca(60), Toca(64), Toca(69)]),
  const Instrumento('Ukelele tenor con Sol grave', _c, [Toca(55), Toca(60), Toca(64), Toca(69)]),
  const Instrumento('Ukelele soprano en Re', _c, [Toca(69), Toca(62), Toca(66), Toca(71)]),
  const Instrumento('Ukelele barítono', _c, [Toca(50), Toca(55), Toca(59), Toca(64)]),
  const Instrumento('Violín', _c, [Toca(55), Toca(62), Toca(69), Toca(76)]),
  const Instrumento('Viola', _c, [Toca(48), Toca(55), Toca(62), Toca(69)]),
  const Instrumento('Violonchelo', _c, [Toca(36), Toca(43), Toca(50), Toca(57)]),
  const Instrumento('Contrabajo', _c, [Toca(28), Toca(33), Toca(38), Toca(43)]),
  Instrumento('Gaita de boto aragonesa en Do', _v, _viento(72, bordones: [('Bordón', 48), ('Bordoneta', 60)]), tradicional: true),
  Instrumento('Gaita de boto aragonesa en Sol', _v, _viento(67, bordones: [('Bordón', 43), ('Bordoneta', 55)]),
      tradicional: true, porComprobar: true),
  Instrumento('Dulzaina aragonesa en Sol', _v, _viento(67), tradicional: true, porComprobar: true),
  Instrumento('Dulzaina aragonesa en La', _v, _viento(69), tradicional: true, porComprobar: true),
  Instrumento('Trompa aragonesa en Fa (sensible Mi)', _v, _viento(65), tradicional: true, porComprobar: true),
  Instrumento('Trompa aragonesa en Sol (sensible Fa♯)', _v, _viento(67), tradicional: true, porComprobar: true),
  Instrumento('Tarota en Do', _v, _viento(60), tradicional: true, porComprobar: true),
  Instrumento('Chiflo aragonés', _v, _viento(84, sensible: false), tradicional: true, porComprobar: true),
  Instrumento('Txirula', _v, _viento(84, sensible: false), tradicional: true, porComprobar: true),
  Instrumento('Cornamusa del centro de Francia en Sol', _v, _viento(67, bordones: [('Bordón grave', 43), ('Bordón pequeño', 55)])),
  Instrumento('Gaita escocesa (3 bordones)', _v,
      _viento(70, bordones: [('Bordón grave', 46), ('Bordón tenor 1', 58), ('Bordón tenor 2', 58)], sensible: false),
      porComprobar: true),
  for (final (n, m) in const [('Re', 74), ('Do', 72), ('Si♭', 70), ('Mi♭', 75), ('Fa', 77), ('Sol', 79), ('Re grave', 62)])
    Instrumento('Whistle irlandés en $n', _v, _viento(m, sensible: false)),
];
