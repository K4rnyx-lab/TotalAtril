import 'dart:math' as math;
import 'dart:ui';

/// Un trazo, en puntos de la página: así no se descoloca al cambiar de vista, zoom o deformación.
class Trazo {
  Trazo({required this.pagina, required this.color, required this.grosor, this.marcador = false, String? id})
      : id = id ?? '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_azar.nextInt(1 << 20).toRadixString(36)}';

  static final _azar = math.Random();

  /// Lo identifica en el PDF guardado y en el archivo de recuperación.
  final String id;
  final int pagina;
  final Color color;

  /// En puntos de la página.
  final double grosor;
  final bool marcador;
  final List<Offset> puntos = [];

  /// Entre 0 y 1; siempre 0,5 si el lápiz no da presión.
  final List<double> presiones = [];

  void anadir(Offset p, double presion) {
    puntos.add(p);
    presiones.add(presion);
  }

  /// Cuánto engorda la línea con la presión.
  static double factor(double presion) => 0.4 + presion * 1.2;

  /// Sin cambios de presión se puede dibujar de una vez.
  bool get grosorFijo => presiones.every((v) => (v - presiones.first).abs() < 0.02);

  /// [escala]: para pasarlo a una página de otro tamaño.
  Map<String, Object> json([double escala = 1]) {
    num r(double v) => (v * 100).round() / 100;
    return {
      'i': id,
      'n': pagina,
      'c': color.toARGB32(),
      'g': (grosor * escala * 1000).round() / 1000,
      if (marcador) 'm': 1,
      'p': [
        for (var i = 0; i < puntos.length; i++) ...[r(puntos[i].dx * escala), r(puntos[i].dy * escala), r(presiones[i])],
      ],
    };
  }

  /// null si no se entiende. [pagina] manda sobre la guardada: otro programa puede haber movido las hojas.
  static Trazo? leer(Object? j, {int? pagina}) {
    if (j case {'i': final String i, 'n': final int n, 'c': final int c, 'g': final num g, 'p': final List<dynamic> p}
        when p.length >= 3 && p.length % 3 == 0 && p.every((x) => x is num)) {
      final t = Trazo(pagina: pagina ?? n, color: Color(c), grosor: g.toDouble(), marcador: j['m'] == 1, id: i);
      double v(int k) => (p[k] as num).toDouble();
      for (var k = 0; k < p.length; k += 3) {
        t.anadir(Offset(v(k), v(k + 1)), v(k + 2));
      }
      return t;
    }
    return null;
  }

  /// Si pasa a menos de [radio] de [p], midiendo en pantalla con las escalas [ex] y [ey].
  bool toca(Offset p, double radio, double ex, double ey) {
    Offset e(Offset o) => Offset(o.dx * ex, o.dy * ey);
    final q = e(p);
    for (var i = 0; i < puntos.length; i++) {
      final a = e(puntos[i]), b = e(puntos[i + 1 < puntos.length ? i + 1 : i]);
      final ab = b - a, l2 = ab.distanceSquared;
      final t = l2 == 0 ? 0.0 : (((q - a).dx * ab.dx + (q - a).dy * ab.dy) / l2).clamp(0.0, 1.0);
      if ((q - (a + ab * t)).distance <= radio) return true;
    }
    return false;
  }
}

class _Accion {
  _Accion(this.puestos, this.quitados);
  final List<Trazo> puestos, quitados;
}

/// Los trazos de la partitura, con deshacer y rehacer sin límite.
class Anotaciones {
  Anotaciones([Iterable<Trazo> guardados = const []]) {
    _trazos.addAll(guardados);
  }
  final List<Trazo> _trazos = [];
  final List<_Accion> _hechas = [], _deshechas = [];

  /// La última acción que ya está en el archivo.
  _Accion? _guardada;

  /// Se llama con cada cambio, también al deshacer (para el archivo de recuperación).
  void Function(List<Trazo> puestos, List<Trazo> quitados)? alCambiar;

  List<Trazo> get todos => List.of(_trazos);
  bool get sinGuardar => !identical(_hechas.lastOrNull, _guardada);
  void guardadas() => _guardada = _hechas.lastOrNull;

  Iterable<Trazo> dePagina(int p) => _trazos.where((t) => t.pagina == p);
  bool get puedeDeshacer => _hechas.isNotEmpty;
  bool get puedeRehacer => _deshechas.isNotEmpty;

  void poner(Trazo t) => _hacer(_Accion([t], []));
  void quitar(List<Trazo> l) {
    if (l.isNotEmpty) _hacer(_Accion([], l));
  }

  /// Repite un cambio leído del archivo de recuperación.
  void repetir(List<Trazo> puestos, Set<String> quitados) {
    final q = _trazos.where((t) => quitados.contains(t.id)).toList();
    if (puestos.isNotEmpty || q.isNotEmpty) _hacer(_Accion(puestos, q));
  }

  void _hacer(_Accion a) {
    _aplicar(a.puestos, a.quitados);
    _hechas.add(a);
    _deshechas.clear();
  }

  void _aplicar(List<Trazo> poner, List<Trazo> quitar) {
    _trazos.removeWhere(quitar.contains);
    _trazos.addAll(poner);
    alCambiar?.call(poner, quitar);
  }

  void deshacer() {
    if (_hechas.isEmpty) return;
    final a = _hechas.removeLast();
    _aplicar(a.quitados, a.puestos);
    _deshechas.add(a);
  }

  void rehacer() {
    if (_deshechas.isEmpty) return;
    final a = _deshechas.removeLast();
    _aplicar(a.puestos, a.quitados);
    _hechas.add(a);
  }
}
