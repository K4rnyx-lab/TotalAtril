// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:math' as math;

import 'ajustes.dart';

/// Una pieza dentro de una colección. La misma partitura puede estar varias veces.
int _entero(Object? j, int tope) => j is int ? j.clamp(0, tope) : 0;

class Pieza {
  Pieza(this.partitura, {this.nota = '', this.version = false, this.descanso = 0, this.letra});
  final Reciente partitura;

  /// Texto libre: «Bis», «En re», «Con Ana»…
  String nota;

  /// Otra versión de la pieza anterior, o su letra: comparte su número (2, 2B).
  bool version;

  /// La letra detrás del número. null: la que le toque; vacía: ninguna.
  String? letra;

  /// Minutos de descanso al acabarla. 0: se sigue.
  int descanso;

  Pieza copia() => Pieza(Reciente(partitura.ids, partitura.nombre, sub: partitura.sub), nota: nota, version: version);

  static Pieza? leer(Object? j) => switch (Reciente.leer(j)) {
        final Reciente r => Pieza(Reciente(r.ids, r.nombre, sub: r.sub), nota: '${(j! as Map)['nota'] ?? ''}', version: (j as Map)['version'] == true, descanso: _entero(j['descanso'], 180),
            letra: j['letra'] is String && RegExp(r'^[A-Z]?$').hasMatch(j['letra'] as String) ? j['letra'] as String : null),
        _ => null,
      };
  Map<String, Object?> get json => {
        'ids': partitura.ids,
        'nombre': partitura.nombre,
        if (partitura.sub.isNotEmpty) 'sub': partitura.sub,
        if (nota.isNotEmpty) 'nota': nota,
        if (version) 'version': true,
        'letra': ?letra,
        if (descanso > 0) 'descanso': descanso,
      };
}

/// Partituras agrupadas y en orden: un concierto, unas clases… Solo es una lista: los archivos no se mueven ni copian.
class Coleccion {
  Coleccion(this.nombre, [List<Pieza>? piezas, this.entre = 0, this.empieza]) : piezas = piezas ?? [];
  String nombre;
  final List<Pieza> piezas;

  /// Segundos entre una pieza y otra: aplausos, afinar, cambiar de instrumento…
  int entre;

  /// La hora a la que empieza, en minutos desde medianoche.
  int? empieza;

  /// Lo que falta desde la pieza [desde], en segundos, y cuántas no tienen puesta la duración. [dura] da la de cada una.
  /// Las versiones de una misma pieza (2, 2B) se tocan a la vez: cuenta la más larga y son una sola.
  (int, int) dura(int Function(Pieza) dura, {int desde = 0}) {
    var total = 0, sin = 0, i = desde;
    while (i < piezas.length) {
      var larga = 0, descanso = 0;
      do {
        larga = math.max(larga, dura(piezas[i]));
        descanso = math.max(descanso, piezas[i].descanso);
        i++;
      } while (i < piezas.length && piezas[i].version);
      total += larga;
      if (larga == 0) sin++;
      if (i < piezas.length) total += descanso > 0 ? descanso * 60 : entre;
    }
    return (total, sin);
  }

  static Coleccion? leer(Object? j) => switch (j) {
        {'nombre': final String n, 'piezas': final List<dynamic> l} => 
          Coleccion(n, l.map(Pieza.leer).nonNulls.toList(), _entero(j['entre'], 600), j['empieza'] is int ? _entero(j['empieza'], 1439) : null),
        _ => null,
      };
  Map<String, Object?> get json => {
        'nombre': nombre,
        'piezas': [for (final p in piezas) p.json],
        if (entre > 0) 'entre': entre,
        if (empieza != null) 'empieza': empieza,
      };
}

/// Por dónde se va al tocar una colección seguida.
class EnColeccion {
  const EnColeccion(this.coleccion, this.puesto);
  final Coleccion coleccion;
  final int puesto;

  Pieza get pieza => coleccion.piezas[puesto];
  String get titulo =>
      '${puesto + 1} de ${coleccion.piezas.length}. ${pieza.partitura.nombre}${pieza.nota.isEmpty ? '' : ' · ${pieza.nota}'}';

  EnColeccion? mover(int d) {
    final i = puesto + d;
    return i < 0 || i >= coleccion.piezas.length ? null : EnColeccion(coleccion, i);
  }
}
