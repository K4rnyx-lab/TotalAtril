// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:math' as math;
import 'dart:ui';

import 'figuras.dart';
import 'sellos.dart';

/// [p] girado alrededor de [c]. Los ángulos, en radianes y como las agujas del reloj.
Offset girar(Offset p, Offset c, double a) {
  if (a == 0) return p;
  final d = p - c, s = math.sin(a), k = math.cos(a);
  return c + Offset(d.dx * k - d.dy * s, d.dx * s + d.dy * k);
}

/// Una anotación (a mano, figura o texto), en puntos de la página: así no se descoloca al cambiar de vista, zoom o deformación.
class Trazo {
  Trazo({
    required this.pagina,
    required this.color,
    required this.grosor,
    this.marcador = false,
    this.forma,
    this.relleno,
    this.sello,
    this.destino,
    this.texto,
    this.fuente = 'normal',
    this.negrita = false,
    this.cursiva = false,
    this.ancho = 0,
    this.alto = 0,
    this.giro = 0,
    this.marco,
    this.marcoOval = false,
    String? id,
  })
      : id = id ?? '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_azar.nextInt(1 << 20).toRadixString(36)}';

  static final _azar = math.Random();

  /// Lo identifica en el PDF guardado y en el archivo de recuperación.
  final String id;
  final int pagina;
  final Color color;

  /// En puntos de la página. En un texto, el tamaño de la letra.
  final double grosor;
  final bool marcador;

  /// Si es una figura. Entonces los puntos son las dos esquinas, o los dos extremos.
  final Forma? forma;
  final Color? relleno;

  /// Si es un signo musical ([forma] es sello). El grosor es entonces el espacio del pentagrama.
  final String? sello;

  /// Si es un salto: la página a la que lleva y el punto de ella.
  final (int, Offset)? destino;

  /// El relleno con el que se dibuja. Los saltos van sobre blanco, para que se vean encima de la música.
  Color? get dentro => destino != null ? const Color(0xe6ffffff) : (forma?.cerrada ?? false) ? relleno : null;

  /// Si es una caja de texto. Entonces hay un solo punto: su esquina de arriba a la izquierda.
  final String? texto;
  final String fuente;
  final bool negrita, cursiva;
  final double ancho, alto;

  /// Lo girado alrededor de su centro una figura, un signo o un texto. Lo escrito a mano se gira punto a punto.
  final double giro;
  /// Un recuadro alrededor de una figura, un signo o un texto: su color y su grosor. null: sin él.
  final (Color, double)? marco;

  /// El marco, en óvalo en lugar de recuadro.
  final bool marcoOval;
  bool get admiteMarco => (texto != null || forma != null) && destino == null;
  final List<Offset> puntos = [];

  /// Entre 0 y 1; siempre 0,5 si el lápiz no da presión.
  final List<double> presiones = [];

  /// Otra con algo cambiado; sin [id], cuenta como nueva.
  Trazo copia({
    Color? color,
    double? grosor,
    Forma? forma,
    Color? relleno,
    bool sinRelleno = false,
    String? sello,
    String? texto,
    String? fuente,
    bool? negrita,
    bool? cursiva,
    double? ancho,
    double? alto,
    double? giro,
    (Color, double)? marco,
    bool? marcoOval,
    bool sinMarco = false,
    Offset Function(Offset)? mover,
    int? pagina,
    String? id,
  }) {
    final t = Trazo(
      pagina: pagina ?? this.pagina,
      color: color ?? this.color,
      grosor: grosor ?? this.grosor,
      marcador: marcador,
      forma: forma ?? this.forma,
      relleno: sinRelleno ? null : relleno ?? this.relleno,
      sello: sello ?? this.sello,
      destino: destino,
      texto: texto ?? this.texto,
      fuente: fuente ?? this.fuente,
      negrita: negrita ?? this.negrita,
      cursiva: cursiva ?? this.cursiva,
      ancho: ancho ?? this.ancho,
      alto: alto ?? this.alto,
      giro: giro ?? this.giro,
      marco: sinMarco ? null : marco ?? this.marco,
      marcoOval: marcoOval ?? this.marcoOval,
      id: id,
    );
    for (var i = 0; i < puntos.length; i++) {
      t.anadir(mover == null ? puntos[i] : mover(puntos[i]), presiones[i]);
    }
    return t;
  }

  /// Una recta: se cambia por sus dos extremos.
  bool get esRecta => forma?.esLinea ?? (texto == null && puntos.length == 2);

  /// Se puede girar con su mango. Una recta se gira por los extremos, y un salto no se gira.
  bool get sePuedeGirar => !esRecta && destino == null && puntos.length + (texto == null ? 0 : 1) > 1;

  /// Girado [a] alrededor de [c].
  Trazo girado(double a, Offset c, {String? id}) {
    if (forma == null && texto == null || esRecta) return copia(mover: (o) => girar(o, c, a), id: id);
    final m = limites.center, d = girar(m, c, a) - m;
    // Un salto se mueve con lo demás, pero sigue derecho.
    return copia(mover: (o) => o + d, giro: destino != null ? 0 : _vuelta(giro + a), id: id);
  }

  /// Entre menos media vuelta y media vuelta.
  static double _vuelta(double a) => a - 2 * math.pi * (a / (2 * math.pi)).roundToDouble();

  /// Las cuatro esquinas de [limites], giradas: arriba a la izquierda, arriba a la derecha y las dos de abajo.
  List<Offset> get esquinas {
    final l = limites;
    return [for (final p in [l.topLeft, l.topRight, l.bottomLeft, l.bottomRight]) girar(p, l.center, giro)];
  }

  /// Las esquinas del marco, seguidas. Vacío si no lo lleva.
  List<Offset> get enmarcado {
    final m = marco;
    if (m == null || !admiteMarco) return const [];
    final l = limites;
    var r = l.inflate(grosor * (texto != null ? 0.25 : sello != null ? 0.4 : 1.5) + m.$2);
    if (marcoOval) {
      // El óvalo que pasa por las esquinas. A lo largo crece poco: un texto largo no acaba con medio renglón vacío a cada lado.
      final largo = r.longestSide, corto = math.max(r.shortestSide, 0.1), a = largo / 2 + math.min((math.sqrt2 - 1) / 2 * largo, corto * 0.7);
      final k = largo / 2 / a, b = corto / 2 / math.sqrt(1 - k * k), tumbado = r.width >= r.height;
      r = Rect.fromCenter(center: r.center, width: 2 * (tumbado ? a : b), height: 2 * (tumbado ? b : a));
    }
    return [for (final p in [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft]) girar(p, l.center, giro)];
  }

  /// El marco como se dibuja. null si no lo lleva.
  Camino? get lineaMarco {
    final e = enmarcado;
    if (e.isEmpty) return null;
    if (!marcoOval) return Camino(e.first, cerrado: true)..recta(e[1])..recta(e[2])..recta(e[3]);
    final u = e[1] - e[0], v = e[3] - e[0];
    return contorno(Forma.elipse, Offset.zero, const Offset(1, 1), 1).first.pasar((p) => e[0] + u * p.dx + v * p.dy);
  }

  /// El recuadro derecho en el que cabe, girado y todo.
  Rect get ocupa {
    if (enmarcado case [final a, final b, final c, final d]) return Rect.fromPoints(a, c).expandToInclude(Rect.fromPoints(b, d)).inflate(marco!.$2 / 2);
    if (giro == 0) return limites;
    final e = esquinas;
    return Rect.fromPoints(e[0], e[3]).expandToInclude(Rect.fromPoints(e[1], e[2]));
  }

  /// Lo que ocupa sin girar y sin contar el grosor.
  Rect get limites {
    if (texto != null) return puntos.first & Size(ancho, alto);
    var r = Rect.fromPoints(puntos.first, puntos.last);
    for (final p in puntos) {
      r = Rect.fromLTRB(math.min(r.left, p.dx), math.min(r.top, p.dy), math.max(r.right, p.dx), math.max(r.bottom, p.dy));
    }
    return r;
  }

  List<Camino> get contornos {
    final l = sello != null
        ? sellos[sello]!.contornos(puntos.first, puntos.last)
        : contorno(forma!, puntos.first, puntos.last, grosor);
    if (giro == 0) return l;
    final c = limites.center;
    return [for (final x in l) x.pasar((p) => girar(p, c, giro))];
  }

  /// Otro igual, con otro signo o tamaño en el mismo centro.
  Trazo conSello({String? sello, double? grosor, String? id}) {
    final s = sello ?? this.sello!, g = grosor ?? this.grosor, r = sellos[s]!.en(limites.center, g);
    final t = copia(sello: s, grosor: g, id: id);
    t.puntos
      ..clear()
      ..addAll([r.topLeft, r.bottomRight]);
    return t;
  }

  /// El mismo en otra página de otro PDF, donde su documento ocupa [paginas] páginas a partir de [desde].
  Trazo enPagina(int n, int desde, int paginas) {
    final j = json();
    if (destino case final d?) j['d'] = [d.$1.clamp(0, paginas - 1) + desde, d.$2.dx, d.$2.dy];
    // Con identidad propia: la misma pieza puede estar dos veces.
    j['i'] = Trazo(pagina: 0, color: color, grosor: 1).id;
    return Trazo.leer(j, pagina: n)!;
  }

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
      if (forma case final f?) 'f': sello == null ? f.name : 'sello.$sello',
      if (destino case final d?) 'd': [d.$1, r(d.$2.dx * escala), r(d.$2.dy * escala)],
      if (relleno case final r?) 'r': r.toARGB32(),
      if (texto case final t?) ...{
        't': t,
        'l': fuente,
        if (negrita) 'b': 1,
        if (cursiva) 'k': 1,
        'w': r(ancho * escala),
        'h': r(alto * escala),
      },
      if (marco case final m?) 'q': [m.$1.toARGB32(), (m.$2 * escala * 1000).round() / 1000, if (marcoOval) 1],
      if (giro != 0) 'a': (giro * 10000).round() / 10000,
      'p': [
        for (var i = 0; i < puntos.length; i++) ...[r(puntos[i].dx * escala), r(puntos[i].dy * escala), r(presiones[i])],
      ],
    };
  }

  /// null si no se entiende. [pagina] manda sobre la guardada: otro programa puede haber movido las hojas.
  static Trazo? leer(Object? j, {int? pagina}) {
    if (j case {'i': final String i, 'n': final int n, 'c': final int c, 'g': final num g, 'p': final List<dynamic> p}
        when p.length >= 3 && p.length % 3 == 0 && p.every((x) => x is num)) {
      // Una figura de una versión más nueva: no se toca.
      final sello = switch (j['f']) { final String f when f.startsWith('sello.') => f.substring(6), _ => null };
      if (sello != null && !sellos.containsKey(sello)) return null;
      final forma = j['f'] == null ? null : sello != null ? Forma.sello : Forma.values.asNameMap()[j['f']];
      if (forma == Forma.sello && sello == null) return null;
      if (j['f'] != null && (forma == null || p.length != 6)) return null;
      final destino = switch (j['d']) {
        [final int n, final num x, final num y] => (n, Offset(x.toDouble(), y.toDouble())),
        _ => null,
      };
      if ((forma?.esSalto ?? false) != (destino != null)) return null;
      double num0(Object? x) => x is num ? x.toDouble() : 0;
      final t = Trazo(
        pagina: pagina ?? n,
        color: Color(c),
        grosor: g.toDouble(),
        marcador: j['m'] == 1,
        forma: forma,
        relleno: j['r'] is int ? Color(j['r'] as int) : null,
        sello: sello,
        destino: destino,
        texto: j['t'] is String ? j['t'] as String : null,
        fuente: j['l'] is String ? j['l'] as String : 'normal',
        negrita: j['b'] == 1,
        cursiva: j['k'] == 1,
        ancho: num0(j['w']),
        alto: num0(j['h']),
        giro: num0(j['a']),
        marco: switch (j['q']) { [final int c, final num g, ...] => (Color(c), g.toDouble()), _ => null },
        marcoOval: switch (j['q']) { [_, _, 1, ...] => true, _ => false },
        id: i,
      );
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
    if (texto != null) return Rect.fromPoints(e(limites.topLeft), e(limites.bottomRight)).inflate(radio / 2).contains(e(girar(p, limites.center, -giro)));
    if (forma != null) {
      for (final c in contornos) {
        final l = c.puntos;
        if ((dentro != null || sello != null) && c.cerrado && (Path()..addPolygon(l, true)).contains(p)) return true;
        if (_cerca(l, e, q, radio)) return true;
      }
      return false;
    }
    return _cerca(puntos, e, q, radio);
  }

  /// Lo que queda al pasar la goma fina por [p]; null si no lo toca. Las figuras sin relleno se parten como si fueran
  /// a mano. Un texto, un signo o algo relleno no se puede partir: se quita entero.
  List<Trazo>? recortar(Offset p, double radio, double ex, double ey) {
    if (!toca(p, radio, ex, ey)) return null;
    if (texto != null || sello != null || dentro != null) return const [];
    final lineas = forma == null
        ? [(puntos, presiones, false)]
        : [for (final c in contornos) (c.puntos, List.filled(c.puntos.length, 0.5), c.cerrado)];
    final r = <Trazo>[];
    for (final (l, pr, cerrada) in lineas) {
      final n = cerrada ? l.length + 1 : l.length;
      Trazo? vivo;
      // Dos puntos bastan para un trozo que era recto.
      final recta = forma == null && l.length == 2;
      void cerrar() {
        if (vivo case final v? when v.puntos.length > 1) {
          if (recta) {
            final b = v.puntos.last;
            v.puntos.removeRange(1, v.puntos.length);
            v.presiones.removeRange(1, v.presiones.length);
            v.anadir(b, v.presiones.first);
          }
          r.add(v);
        }
        vivo = null;
      }

      void punto(Offset o, double q) {
        if (Offset((o.dx - p.dx) * ex, (o.dy - p.dy) * ey).distance <= radio) return cerrar();
        (vivo ??= Trazo(pagina: pagina, color: color, grosor: grosor, marcador: marcador)).anadir(o, q);
      }

      if (n > 0) punto(l.first, pr.first);
      for (var i = 1; i < n; i++) {
        final a = l[i - 1], b = l[i % l.length], pa = pr[i - 1], pb = pr[i % l.length];
        // Puntos intermedios, para que el corte caiga donde ha pasado la goma.
        final pasos = math.max(1, (Offset((b.dx - a.dx) * ex, (b.dy - a.dy) * ey).distance / math.max(1.5, radio / 4)).ceil());
        for (var k = 1; k <= pasos; k++) {
          punto(Offset.lerp(a, b, k / pasos)!, pa + (pb - pa) * k / pasos);
        }
      }
      cerrar();
    }
    return r;
  }

  /// Si la mayor parte queda dentro del lazo.
  bool enLazo(Path lazo) {
    if (texto != null || sello != null || destino != null) return lazo.contains(limites.center);
    final l = forma == null ? puntos : [for (final c in contornos) ...c.puntos];
    return l.where(lazo.contains).length * 2 > l.length;
  }

  static bool _cerca(List<Offset> puntos, Offset Function(Offset) e, Offset q, double radio) {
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
  bool get vacia => _trazos.isEmpty;
  bool get sinGuardar => !identical(_hechas.lastOrNull, _guardada);
  void guardadas() => _guardada = _hechas.lastOrNull;

  Iterable<Trazo> dePagina(int p) => _trazos.where((t) => t.pagina == p);
  bool get puedeDeshacer => _hechas.isNotEmpty;
  bool get puedeRehacer => _deshechas.isNotEmpty;

  void poner(Trazo t) => _hacer(_Accion([t], []));
  void quitar(List<Trazo> l) {
    if (l.isNotEmpty) _hacer(_Accion([], l));
  }

  void cambiar(Trazo viejo, Trazo nuevo) => cambiarVarios([viejo], [nuevo]);
  void cambiarVarios(List<Trazo> viejos, List<Trazo> nuevos) => _hacer(_Accion(nuevos, viejos));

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
