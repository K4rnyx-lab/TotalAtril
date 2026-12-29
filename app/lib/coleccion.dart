import 'ajustes.dart';

/// Una pieza dentro de una colección. La misma partitura puede estar varias veces.
class Pieza {
  Pieza(this.partitura, {this.nota = '', this.version = false});
  final Reciente partitura;

  /// Texto libre: «Bis», «En re», «Con Ana»…
  String nota;

  /// Otra versión de la pieza anterior, o su letra: comparte su número (2, 2B).
  bool version;

  Pieza copia() => Pieza(Reciente(partitura.ids, partitura.nombre, sub: partitura.sub), nota: nota, version: version);

  static Pieza? leer(Object? j) => switch (Reciente.leer(j)) {
        final Reciente r => Pieza(Reciente(r.ids, r.nombre, sub: r.sub), nota: '${(j! as Map)['nota'] ?? ''}', version: (j as Map)['version'] == true),
        _ => null,
      };
  Map<String, Object?> get json => {
        'ids': partitura.ids,
        'nombre': partitura.nombre,
        if (partitura.sub.isNotEmpty) 'sub': partitura.sub,
        if (nota.isNotEmpty) 'nota': nota,
        if (version) 'version': true,
      };
}

/// Partituras agrupadas y en orden: un concierto, unas clases… Solo es una lista: los archivos no se mueven ni copian.
class Coleccion {
  Coleccion(this.nombre, [List<Pieza>? piezas]) : piezas = piezas ?? [];
  String nombre;
  final List<Pieza> piezas;

  static Coleccion? leer(Object? j) => switch (j) {
        {'nombre': final String n, 'piezas': final List<dynamic> l} => Coleccion(n, l.map(Pieza.leer).nonNulls.toList()),
        _ => null,
      };
  Map<String, Object?> get json => {'nombre': nombre, 'piezas': [for (final p in piezas) p.json]};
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
