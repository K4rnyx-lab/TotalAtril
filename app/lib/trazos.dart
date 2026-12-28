import 'dart:ui';

/// Un trazo, en puntos de la página: así no se descoloca al cambiar de vista, zoom o deformación.
class Trazo {
  Trazo({required this.pagina, required this.color, required this.grosor, this.marcador = false});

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
  final List<Trazo> _trazos = [];
  final List<_Accion> _hechas = [], _deshechas = [];

  Iterable<Trazo> dePagina(int p) => _trazos.where((t) => t.pagina == p);
  bool get puedeDeshacer => _hechas.isNotEmpty;
  bool get puedeRehacer => _deshechas.isNotEmpty;

  void poner(Trazo t) => _hacer(_Accion([t], []));
  void quitar(List<Trazo> l) {
    if (l.isNotEmpty) _hacer(_Accion([], l));
  }

  void _hacer(_Accion a) {
    _aplicar(a.puestos, a.quitados);
    _hechas.add(a);
    _deshechas.clear();
  }

  void _aplicar(List<Trazo> poner, List<Trazo> quitar) {
    _trazos.removeWhere(quitar.contains);
    _trazos.addAll(poner);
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
