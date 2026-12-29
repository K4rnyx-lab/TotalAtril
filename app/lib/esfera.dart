import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'afinacion.dart';

/// Cómo se ve lo que falta para afinar, como en los afinadores de verdad.
enum VistaAfinador {
  aguja('Aguja'),
  barras('Luces'),
  estrobo('Estrobo');

  const VistaAfinador(this.nombre);
  final String nombre;
}

enum Zona { nada, justa, cerca, lejos }

Zona zonaDe(double? cents, double margen) => cents == null
    ? Zona.nada
    : cents.abs() <= margen
        ? Zona.justa
        : cents.abs() <= 15
            ? Zona.cerca
            : Zona.lejos;

const _luces = {
  Zona.nada: Color(0xff5b6b7c),
  Zona.justa: Color(0xff2bff7a),
  Zona.cerca: Color(0xffffb300),
  Zona.lejos: Color(0xffff4338),
};
const _fondo = Color(0xff0b1016), _apagado = Color(0xff27313c), _raya = Color(0xffaab8c5);

/// La pantalla del afinador: siempre oscura, para que las luces se vean también en un escenario.
class PantallaAfinador extends StatefulWidget {
  const PantallaAfinador(
      {super.key, required this.nota, required this.cents, required this.margen, required this.vista, required this.indice, required this.pie, this.llena = false});
  final NotaMusical? nota;
  final double? cents;

  /// Hasta cuántos cents se da por afinada.
  final double margen;
  final VistaAfinador vista;
  final IndiceAcustico indice;
  final String pie;

  /// A pantalla completa: ocupa todo el sitio, con la letra a su medida.
  final bool llena;

  @override
  State<PantallaAfinador> createState() => _PantallaAfinadorState();
}

class _PantallaAfinadorState extends State<PantallaAfinador> with SingleTickerProviderStateMixin {
  late final Ticker _reloj = createTicker(_paso);
  Duration _antes = Duration.zero;

  /// Lo que se ve: persigue a lo medido, sin saltos entre una lectura y otra.
  double _cents = 0, _luz = 0, _giro = 0;

  /// Encendido suave al quedar justa.
  double _justa = 0;

  @override
  void initState() {
    super.initState();
    _cents = widget.cents ?? 0;
    _seguir();
  }

  @override
  void didUpdateWidget(PantallaAfinador o) {
    super.didUpdateWidget(o);
    // Otra nota: no se cruza toda la esfera.
    if (o.nota != widget.nota && widget.cents != null) _cents = widget.cents!;
    _seguir();
  }

  void _seguir() {
    if (!_reloj.isActive && widget.cents != null) {
      _antes = Duration.zero;
      _reloj.start();
    }
  }

  void _paso(Duration t) {
    final s = math.min(0.1, (t - _antes).inMicroseconds / 1e6);
    _antes = t;
    final c = widget.cents, va = 1 - math.exp(-s * 14);
    setState(() {
      if (c != null) {
        _cents += (c - _cents) * va;
        // Un cent de más o de menos ya se ve correr; justa, se queda quieta.
        _giro = (_giro + _cents * s * 0.12) % 1;
      }
      _luz += ((c == null ? 0 : 1) - _luz) * va;
      _justa += ((zonaDe(c, widget.margen) == Zona.justa ? 1 : 0) - _justa) * (1 - math.exp(-s * 8));
    });
    if (c == null && _luz < 0.01) {
      _luz = _justa = 0;
      _reloj.stop();
    }
  }

  @override
  void dispose() {
    _reloj.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.nota, c = widget.cents, z = zonaDe(c, widget.margen), luz = _luces[z]!;
    final quieto = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: n == null ? 'Sin nota' : '${n.castellano}, ${c == null ? widget.pie : centsTexto(c)}',
      excludeSemantics: true,
      child: Container(
        decoration: BoxDecoration(
          color: _fondo,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Color.lerp(_apagado, luz, _luz)!, width: 3),
          // Al quedar justa se enciende entero.
          boxShadow: [BoxShadow(color: luz.withValues(alpha: _luz * (0.35 + 0.4 * _justa)), blurRadius: 14 + 18 * _justa, spreadRadius: 1 + 3 * _justa)],
          gradient: RadialGradient(
              center: const Alignment(0, -0.35),
              radius: 1.1,
              colors: [Color.lerp(_fondo, luz, _luz * (0.16 + 0.24 * _justa))!, Color.lerp(_fondo, luz, _luz * 0.10 * _justa)!]),
        ),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.2,
          child: !widget.llena
              ? Column(mainAxisSize: MainAxisSize.min, children: [
                  _arriba(n, c, luz, 1),
                  const SizedBox(height: 6),
                  AspectRatio(aspectRatio: 2.3, child: _dial(quieto, luz)),
                  const SizedBox(height: 4),
                  ..._abajo(c, luz, 1),
                ])
              : LayoutBuilder(builder: (context, s) {
                  final e = math.min(s.maxWidth / 340, s.maxHeight / 330).clamp(0.6, 3.2);
                  return Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    _arriba(n, c, luz, e),
                    Flexible(child: Center(child: AspectRatio(aspectRatio: 2.3, child: _dial(quieto, luz)))),
                    Column(mainAxisSize: MainAxisSize.min, children: _abajo(c, luz, e)),
                  ]);
                }),
        ),
      ),
    );
  }

  Widget _arriba(NotaMusical? n, double? c, Color luz, double e) => Row(children: [
        Expanded(child: _lado('♭', 'baja', c != null && c < -widget.margen, luz, e)),
        Column(children: [
          Text.rich(
            TextSpan(children: [
              TextSpan(text: n?.castellano ?? '–'),
              if (n != null) TextSpan(text: ' ${n.indice(widget.indice)}', style: TextStyle(fontSize: 26 * e, fontWeight: FontWeight.w400)),
            ]),
            style: TextStyle(
                fontSize: 64 * e, height: 1.1, fontWeight: FontWeight.w700, color: Color.lerp(_raya, luz, _luz), shadows: _brillo(luz, _luz)),
          ),
          Text(n == null ? ' ' : '${n.cifrado}${n.octava}${n.alterada ? '   (${n.otroCastellano} · ${n.otroCifrado}${n.octava})' : ''}',
              style: TextStyle(color: Colors.white, fontSize: 17 * e)),
        ]),
        Expanded(child: _lado('♯', 'alta', c != null && c > widget.margen, luz, e)),
      ]);

  Widget _dial(bool quieto, Color luz) => CustomPaint(
        size: Size.infinite,
        painter: _Esfera(
            vista: widget.vista,
            cents: _luz > 0.02 ? _cents : null,
            fuerza: _luz,
            giro: quieto ? 0.5 + _cents / 100 : _giro,
            margen: widget.margen,
            luz: luz),
      );

  List<Widget> _abajo(double? c, Color luz, double e) => [
        Text(c == null ? ' ' : centsTexto(c),
            style: TextStyle(
                fontSize: 30 * e,
                fontWeight: FontWeight.w700,
                color: luz,
                shadows: _brillo(luz, _luz * 0.6),
                fontFeatures: const [FontFeature.tabularFigures()])),
        Text(widget.pie, textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 17 * e)),
      ];

  static List<Shadow> _brillo(Color c, double f) => [Shadow(color: c.withValues(alpha: 0.8 * f), blurRadius: 22)];

  /// Hacia dónde se ha ido, también para quien no distinga los colores.
  Widget _lado(String s, String que, bool si, Color luz, double e) => Column(children: [
        Text(s,
            style: TextStyle(
                fontSize: 40 * e,
                height: 1.1,
                fontFamily: 'TA simbolos',
                color: si ? luz : _apagado,
                shadows: si ? _brillo(luz, _luz) : null)),
        Text(si ? que : ' ', style: TextStyle(color: luz, fontSize: 15 * e, fontWeight: FontWeight.w600)),
      ]);
}

/// Con una décima: «+3,4 cents».
String centsTexto(double c) {
  final d = (c * 10).round();
  return '${d > 0 ? '+' : d < 0 ? '−' : ''}${d.abs() ~/ 10},${d.abs() % 10} cents';
}

class _Esfera extends CustomPainter {
  _Esfera({required this.vista, required this.cents, required this.fuerza, required this.giro, required this.margen, required this.luz});
  final VistaAfinador vista;
  final double? cents;
  final double fuerza, giro, margen;
  final Color luz;

  Color _deZona(double c) => _luces[zonaDe(c, margen)]!;

  @override
  void paint(Canvas canvas, Size s) {
    // Se dibuja siempre del mismo ancho y se amplía: así las rayas y los números crecen con la pantalla.
    final e = math.max(1.0, s.width / 480), z = s / e;
    canvas.scale(e);
    switch (vista) {
      case VistaAfinador.aguja:
        _aguja(canvas, z);
      case VistaAfinador.barras:
        _barras(canvas, z);
      case VistaAfinador.estrobo:
        _estrobo(canvas, z);
    }
  }

  void _texto(Canvas k, String x, Offset centro, double tam, [Color color = _raya]) {
    final t = TextPainter(
        text: TextSpan(text: x, style: TextStyle(color: color, fontSize: tam, fontFamily: 'TA normal')), textDirection: TextDirection.ltr)
      ..layout();
    t.paint(k, centro - Offset(t.width / 2, t.height / 2));
    t.dispose();
  }

  static String _signo(int c) => c > 0 ? '+$c' : '$c'.replaceAll('-', '−');

  void _aguja(Canvas k, Size s) {
    // El centro queda por debajo: así cabe más ancha, y cada cent se ve mejor.
    const abre = 0.95;
    final radio = math.min(s.width / 2 / math.sin(abre), s.height / (1 - math.cos(abre) * 0.45)) - 6;
    final centro = Offset(s.width / 2, radio + 6);
    double ang(double c) => -math.pi / 2 + c / 50 * abre;
    Offset en(double c, double r) => centro + Offset(math.cos(ang(c)), math.sin(ang(c))) * r;
    final caja = Rect.fromCircle(center: centro, radius: radio - 6);
    // Las zonas de color, más vivas en la que está la aguja.
    final ahora = zonaDe(cents, margen);
    for (final (de, a) in [(-50.0, -15.0), (-15.0, -margen), (-margen, margen), (margen, 15.0), (15.0, 50.0)]) {
      final z = zonaDe((de + a) / 2, margen), viva = z == ahora && (z == Zona.justa || (cents! > 0) == (de > 0));
      k.drawArc(
          caja,
          ang(de) + 0.006,
          ang(a) - ang(de) - 0.012,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 12
            ..color = _luces[z]!.withValues(alpha: viva ? 0.3 + 0.7 * fuerza : 0.3));
    }
    final fino = s.width > 300;
    for (var c = -50; c <= 50; c++) {
      if (!fino && c % 5 != 0) continue;
      final l = c % 10 == 0 ? 20.0 : c % 5 == 0 ? 14.0 : 7.0;
      k.drawLine(en(c * 1.0, radio - 16), en(c * 1.0, radio - 16 - l),
          Paint()
            ..strokeWidth = c % 10 == 0 ? 2.4 : c % 5 == 0 ? 1.6 : 1
            ..color = c % 5 == 0 ? _raya : _raya.withValues(alpha: 0.55));
      if (c % 10 == 0) _texto(k, _signo(c), en(c * 1.0, radio - 48), 13, c == 0 ? Colors.white : _raya);
    }
    final c = cents;
    if (c == null) return;
    final abajo = Rect.fromLTRB(0, -20, s.width, s.height);
    k.save();
    k.clipRect(abajo);
    final v = c.clamp(-50.0, 50.0), a = en(v, radio * 0.3), b = en(v, radio - 2);
    k.drawLine(a, b,
        Paint()
          ..strokeWidth = 14
          ..strokeCap = StrokeCap.round
          ..color = luz.withValues(alpha: 0.45 * fuerza)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
    k.drawLine(a, b,
        Paint()
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round
          ..color = Color.lerp(luz, Colors.white, 0.25)!.withValues(alpha: fuerza));
    k.restore();
  }

  /// Una fila de luces: las del centro van de cent en cent, y hacia fuera cada vez más separadas.
  static const luces = <double>[0.0, 1, 2, 3, 5, 8, 12, 16, 20, 25, 30, 40, 50];

  void _barras(Canvas k, Size s) {
    final n = luces.length - 1, w = s.width / (2 * n + 1), base = s.height * 0.80;
    // La que toca: la más cercana.
    final c = cents;
    int cual(double c) {
      final a = c.abs();
      var m = 0;
      for (var i = 1; i <= n; i++) {
        if ((luces[i] - a).abs() < (luces[m] - a).abs()) m = i;
      }
      return c < 0 ? -m : m;
    }

    final i0 = c == null ? null : cual(c), justa = c != null && c.abs() <= margen;
    for (var i = -n; i <= n; i++) {
      final v = luces[i.abs()] * i.sign, x = s.width / 2 + i * w;
      final alto = s.height * (i == 0 ? 0.74 : 0.42 + 0.26 * (1 - i.abs() / n));
      // Desde el centro hasta donde está; justa, todo lo verde.
      final si = i0 != null && (justa ? v.abs() <= margen : (i == 0 ? false : i0.sign == i.sign && i.abs() <= i0.abs()));
      final color = _deZona(v);
      final r = RRect.fromRectAndRadius(Rect.fromLTRB(x - w * 0.36, base - alto, x + w * 0.36, base), Radius.circular(w * 0.2));
      if (si) {
        k.drawRRect(
            r.inflate(3),
            Paint()
              ..color = color.withValues(alpha: 0.55 * fuerza)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9));
      }
      k.drawRRect(r, Paint()..color = Color.lerp(_apagado, color, si ? fuerza : 0.18)!);
      if (const [0, 3, 6, 8, 10, 12].contains(i.abs())) _texto(k, _signo(v.round()), Offset(x, base + 14), 12, i == 0 ? Colors.white : _raya);
    }
  }

  /// Bandas que corren hacia el lado al que se va la nota, más deprisa cuanto más lejos. Quietas: afinada.
  void _estrobo(Canvas k, Size s) {
    const filas = 3;
    final alto = s.height * 0.78 / filas;
    final marco = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, s.width, alto * filas), const Radius.circular(10));
    k.save();
    k.clipRRect(marco);
    k.drawRect(marco.outerRect, Paint()..color = const Color(0xff10171f));
    if (cents != null) {
      for (var f = 0; f < filas; f++) {
        // Cada fila, el doble de fina y el doble de sensible.
        final w = s.width / (4 << f), dx = (giro * (1 << f) % 1) * w * 2;
        for (var x = -2 * w + dx; x < s.width; x += 2 * w) {
          final r = Rect.fromLTWH(x, f * alto + 2, w, alto - 4);
          k.drawRect(
              r,
              Paint()
                ..shader = LinearGradient(colors: [
                  luz.withValues(alpha: 0.15 * fuerza),
                  luz.withValues(alpha: fuerza),
                  luz.withValues(alpha: 0.15 * fuerza),
                ]).createShader(r));
        }
      }
    }
    k.restore();
    k.drawRRect(
        marco,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = _apagado);
    _texto(k, '← baja          quietas = afinada          alta →', Offset(s.width / 2, s.height * 0.9), 13);
  }

  @override
  bool shouldRepaint(_Esfera o) =>
      o.cents != cents || o.fuerza != fuerza || o.giro != giro || o.vista != vista || o.luz != luz || o.margen != margen;
}
