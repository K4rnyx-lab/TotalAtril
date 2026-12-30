// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'archivos.dart';
import 'columnas.dart' show Columna;

/// Lo que se sabe de una partitura y no está en su nombre. Lo escribe el usuario; el archivo no se toca.
class Ficha {
  Ficha(
      {this.otros = '', this.compositor = '', this.instrumento = '', this.genero = '', this.etiquetas = '', this.favorita = false,
      this.tonalidad, this.dificultad = 0, this.duracion = 0});

  /// Otros nombres de la misma obra: «Moonlight, Sonata n.º 14».
  String otros, compositor, instrumento, genero;

  /// Separadas por comas.
  String etiquetas;
  bool favorita;
  Tonalidad? tonalidad;

  /// De 1 a 5. 0: sin poner.
  int dificultad;

  /// En segundos. 0: sin poner.
  int duracion;

  static const dificultades = ['', 'Muy fácil', 'Fácil', 'Media', 'Difícil', 'Muy difícil'];

  bool get vacia => !favorita && dificultad == 0 && duracion == 0 && texto.trim().isEmpty;

  /// Donde se busca.
  String get texto => [otros, compositor, instrumento, genero, etiquetas, ?tonalidad?.buscable, dificultades[dificultad]].join('\n');

  /// En una línea, sin lo que ya se vea en [menos].
  String resumen([Set<Columna> menos = const {}]) => [
        for (final c in Columna.values)
          if (c.deFicha && !menos.contains(c)) dato(c),
        etiquetas,
      ].where((x) => x.isNotEmpty).join(' · ');

  String dato(Columna c) => switch (c) {
        Columna.compositor => compositor,
        Columna.instrumento => instrumento,
        Columna.genero => genero,
        Columna.tonalidad => tonalidad?.nombre ?? '',
        Columna.dificultad => dificultades[dificultad],
        Columna.duracion => duracionTexto(duracion),
        _ => '',
      };

  /// Por [c], de menor a mayor. Las que no lo tienen puesto, al final siempre, también [alReves].
  static int comparar(Ficha? a, Ficha? b, Columna c, {bool alReves = false}) {
    final x = a?.dato(c) ?? '', y = b?.dato(c) ?? '';
    if (x.isEmpty || y.isEmpty) return x.isEmpty == y.isEmpty ? 0 : x.isEmpty ? 1 : -1;
    final n = switch (c) {
      Columna.tonalidad => a!.tonalidad!.orden.compareTo(b!.tonalidad!.orden),
      Columna.dificultad => a!.dificultad.compareTo(b!.dificultad),
      Columna.duracion => a!.duracion.compareTo(b!.duracion),
      _ => sinAcentos(x).compareTo(sinAcentos(y)),
    };
    return alReves ? -n : n;
  }

  static Ficha leer(Object? j) {
    String t(String k) => j is Map && j[k] is String ? j[k] as String : '';
    int n(String k, int max) => j is Map && j[k] is int ? (j[k] as int).clamp(0, max) : 0;
    return Ficha(
        otros: t('otros'),
        compositor: t('compositor'),
        instrumento: t('instrumento'),
        genero: t('genero'),
        etiquetas: t('etiquetas'),
        favorita: j is Map && j['favorita'] == true,
        tonalidad: Tonalidad.leer(t('tonalidad')),
        dificultad: n('dificultad', 5),
        duracion: n('duracion', duracionMayor));
  }

  Map<String, Object?> get json => {
        for (final (k, v) in [
          ('otros', otros),
          ('compositor', compositor),
          ('instrumento', instrumento),
          ('genero', genero),
          ('etiquetas', etiquetas),
          ('tonalidad', tonalidad?.nombre ?? ''),
        ])
          if (v.isNotEmpty) k: v,
        if (favorita) 'favorita': true,
        if (dificultad > 0) 'dificultad': dificultad,
        if (duracion > 0) 'duracion': duracion,
      };
}

// ---- La tonalidad -----------------------------------------------------------

/// [quintas]: cuánto se aparta su armadura de la del modo mayor con la misma tónica.
enum Modo {
  mayor('mayor', 0),
  menor('menor', -3),
  dorico('dórico', -2),
  frigio('frigio', -4),
  lidio('lidio', 1),
  mixolidio('mixolidio', -1);

  const Modo(this.nombre, this.quintas);
  final String nombre;
  final int quintas;
}

class Tonalidad {
  const Tonalidad(this.tonica, this.modo);

  /// Una de [tonicas].
  final String tonica;
  final Modo modo;

  /// En el orden de la escala, con las quintas que se aparta de Do.
  static const tonicas = {
    'Do♭': -7, 'Do': 0, 'Do♯': 7, 'Re♭': -5, 'Re': 2, 'Re♯': 9, 'Mi♭': -3, 'Mi': 4, 'Fa': -1, 'Fa♯': 6, //
    'Sol♭': -6, 'Sol': 1, 'Sol♯': 8, 'La♭': -4, 'La': 3, 'La♯': 10, 'Si♭': -2, 'Si': 5,
  };
  static const _sostenidos = ['Fa', 'Do', 'Sol', 'Re', 'La', 'Mi', 'Si'];

  /// Sostenidos si es positivo; bemoles, si es negativo.
  int get armadura => tonicas[tonica]! + modo.quintas;

  /// Con más de siete alteraciones no se escribe.
  bool get existe => armadura.abs() <= 7;

  String get nombre => '$tonica ${modo.nombre}';
  int get orden => tonicas.keys.toList().indexOf(tonica) * Modo.values.length + modo.index;

  /// También como se escribe sin los signos: «si bemol mayor», «sib mayor».
  String get buscable => [
        nombre,
        if (tonica.contains(RegExp('[♭♯]'))) ...[
          nombre.replaceAll('♭', 'b').replaceAll('♯', '#'),
          nombre.replaceAll('♭', ' bemol').replaceAll('♯', ' sostenido'),
        ],
      ].join('\n');

  /// «2 sostenidos: Fa y Do».
  String get armaduraTexto {
    final n = armadura.abs();
    if (n == 0) return 'Sin alteraciones en la armadura';
    final l = (armadura > 0 ? _sostenidos : _sostenidos.reversed).take(n).toList();
    final que = armadura > 0 ? (n == 1 ? 'sostenido' : 'sostenidos') : (n == 1 ? 'bemol' : 'bemoles');
    return '$n $que: ${n == 1 ? l.first : '${l.take(n - 1).join(', ')} y ${l.last}'}';
  }

  static Tonalidad? leer(String s) {
    final i = s.indexOf(' ');
    if (i < 0 || !tonicas.containsKey(s.substring(0, i))) return null;
    final m = Modo.values.where((x) => x.nombre == s.substring(i + 1)).firstOrNull;
    final t = m == null ? null : Tonalidad(s.substring(0, i), m);
    return t != null && t.existe ? t : null;
  }

  @override
  bool operator ==(Object other) => other is Tonalidad && other.tonica == tonica && other.modo == modo;
  @override
  int get hashCode => Object.hash(tonica, modo);
}

// ---- La duración ------------------------------------------------------------

const duracionMayor = 24 * 3600;

/// «3:45», «1:02:10». Vacío si no se sabe.
String duracionTexto(int s) {
  if (s <= 0) return '';
  String d(int n) => '$n'.padLeft(2, '0');
  return s >= 3600 ? '${s ~/ 3600}:${d(s ~/ 60 % 60)}:${d(s % 60)}' : '${s ~/ 60}:${d(s % 60)}';
}

/// Para sumas, sin segundos: «42 min», «1 h 5 min».
String duracionLarga(int s) {
  if (s < 60) return '$s s';
  final m = (s / 60).round();
  return m < 60 ? '$m min' : m % 60 == 0 ? '${m ~/ 60} h' : '${m ~/ 60} h ${m % 60} min';
}

/// Los segundos de «3:45», «3.45», «3'45"», «4», «4 min», «45 s» o «1:02:10». 0 si está vacío; null si no se entiende.
int? leerDuracion(String t) {
  t = t.trim().toLowerCase();
  if (t.isEmpty) return 0;
  int? r;
  if (RegExp(r'^(\d{1,2}):(\d{1,2}):(\d{1,2})$').firstMatch(t) case final m?) {
    final h = int.parse(m[1]!), min = int.parse(m[2]!), s = int.parse(m[3]!);
    r = min < 60 && s < 60 ? h * 3600 + min * 60 + s : null;
  } else if (RegExp('^(\\d{1,3})\\s*[:.,\'′’]\\s*(\\d{2})\\s*["″”]?\$').firstMatch(t) case final m?) {
    final s = int.parse(m[2]!);
    r = s < 60 ? int.parse(m[1]!) * 60 + s : null;
  } else if (RegExp(r"^(\d{1,4})\s*(min|minutos?|m|'|′|’)?$").firstMatch(t) case final m?) {
    r = int.parse(m[1]!) * 60;
  } else if (RegExp(r'^(\d{1,5})\s*(s|seg|segundos?)$').firstMatch(t) case final m?) {
    r = int.parse(m[1]!);
  }
  return r == null || r > duracionMayor ? null : r;
}

/// Lo que dura una lista: los segundos y cuántas no lo tienen puesto.
(int, int) duracionDe(Iterable<Ficha?> l) => l.fold((0, 0), (n, f) => (n.$1 + (f?.duracion ?? 0), n.$2 + ((f?.duracion ?? 0) == 0 ? 1 : 0)));
