import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'metronomo.dart';
import 'sonido.dart';

// Las herramientas de música, dibujadas como los aparatos de verdad.

enum Material3D {
  metal([Color(0xff5a636d), Color(0xff2b3138), Color(0xff1b2025)], Color(0xffd5dbe1)),
  amarillo([Color(0xfff2b632), Color(0xffdc9414), Color(0xffa9690a)], Color(0xff2a1c04)),
  lacado([Color(0xff3a3d42), Color(0xff121316), Color(0xff050506)], Color(0xffd9b45c));

  const Material3D(this.colores, this.letra);
  final List<Color> colores;
  final Color letra;
}

/// La caja de un aparato: relieve, tornillos y su nombre grabado.
class Carcasa extends StatelessWidget {
  const Carcasa({super.key, required this.material, required this.titulo, required this.child, this.luces = const []});
  final Material3D material;
  final String titulo;
  final Widget child;

  /// Pilotos junto al nombre: color y si están encendidos.
  final List<(Color, bool)> luces;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: material.colores),
          border: Border.all(color: Color.lerp(material.colores.first, Colors.white, 0.28)!, width: 1.5),
          boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 14, offset: Offset(0, 7))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            const _Tornillo(0.6),
            Expanded(
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (final (c, si) in luces.take(luces.length ~/ 2)) _Piloto(c, si),
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(titulo.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                            fontSize: 12,
                            letterSpacing: 1.6,
                            fontWeight: FontWeight.w600,
                            color: material.letra,
                            shadows: const [Shadow(color: Color(0x80000000), offset: Offset(0, -0.8))])),
                  ),
                ),
                for (final (c, si) in luces.skip(luces.length ~/ 2)) _Piloto(c, si),
              ]),
            ),
            const _Tornillo(2.1),
          ]),
          const SizedBox(height: 8),
          child,
        ]),
      );
}

class _Piloto extends StatelessWidget {
  const _Piloto(this.color, this.si);
  final Color color;
  final bool si;

  @override
  Widget build(BuildContext context) => Container(
        width: 11,
        height: 11,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xff0c0e10)),
          gradient: RadialGradient(center: const Alignment(-0.35, -0.4), colors: [
            si ? Colors.white : Color.lerp(color, Colors.black, 0.45)!,
            si ? color : Color.lerp(color, Colors.black, 0.75)!,
          ]),
          boxShadow: si ? [BoxShadow(color: color, blurRadius: 9, spreadRadius: 1)] : null,
        ),
      );
}

class _Tornillo extends StatelessWidget {
  const _Tornillo(this.giro);
  final double giro;

  @override
  Widget build(BuildContext context) => Transform.rotate(
        angle: giro,
        child: Container(
          width: 13,
          height: 13,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0x99000000), width: 0.8),
              gradient: const RadialGradient(center: Alignment(-0.3, -0.4), colors: [Color(0xfff0f3f5), Color(0xff7c858d)])),
          child: Container(width: 9, height: 1.6, color: const Color(0xff33393f)),
        ),
      );
}

// ---- Metrónomo --------------------------------------------------------------

/// El de siempre, de madera y con péndulo. Tocarlo lo pone en marcha o lo para.
class MetronomoDeMadera extends StatefulWidget {
  const MetronomoDeMadera(this.metronomo, {super.key, required this.alTocar, this.alto = 270});
  final Metronomo metronomo;
  final VoidCallback alTocar;
  final double alto;

  @override
  State<MetronomoDeMadera> createState() => _MetronomoDeMaderaState();
}

class _MetronomoDeMaderaState extends State<MetronomoDeMadera> with SingleTickerProviderStateMixin {
  late final Ticker _reloj = createTicker(_paso);
  Duration _ahora = Duration.zero, _golpe = Duration.zero;
  int _ultimo = -1;
  double _lado = 1, _angulo = 0;

  @override
  void initState() {
    super.initState();
    widget.metronomo.addListener(_cambia);
    _cambia();
  }

  @override
  void dispose() {
    widget.metronomo.removeListener(_cambia);
    _reloj.dispose();
    super.dispose();
  }

  void _cambia() {
    if (widget.metronomo.suena && !_reloj.isActive) {
      _ahora = _golpe = Duration.zero;
      _ultimo = -1;
      _reloj.start();
    }
  }

  void _paso(Duration t) {
    final antes = _ahora;
    _ahora = t;
    if (!widget.metronomo.suena) {
      // Se va parando solo.
      setState(() => _angulo *= math.exp(-(t - antes).inMicroseconds / 1e6 * 4));
      if (_angulo.abs() < 0.004) {
        _angulo = 0;
        _reloj.stop();
      }
      return;
    }
    // En cada tiempo está en un extremo: va con lo que se oye, no con un reloj aparte.
    if (Sonido.actual.golpe() case (final n, _, 0) when n != _ultimo) {
      _ultimo = n;
      _golpe = t;
      _lado = -_lado;
    }
    final x = math.min(1.0, (t - _golpe).inMicroseconds / 6e7 * widget.metronomo.pulso.bpm);
    setState(() => _angulo = 0.42 * _lado * math.cos(math.pi * x));
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Metrónomo de péndulo',
        child: GestureDetector(
          onTap: widget.alTocar,
          child: SizedBox(
            height: widget.alto,
            width: widget.alto * 0.9,
            child: CustomPaint(painter: _Madera(_angulo, widget.metronomo.pulso.bpm)),
          ),
        ),
      );
}

class _Madera extends CustomPainter {
  const _Madera(this.angulo, this.bpm);
  final double angulo;
  final int bpm;

  @override
  void paint(Canvas canvas, Size z) {
    canvas.scale(z.height / 300);
    final w = z.width * 300 / z.height, cx = w / 2;
    Path trapecio(double arriba, double abajo, double y1, double y2) => Path()
      ..moveTo(cx - arriba, y1)
      ..lineTo(cx + arriba, y1)
      ..lineTo(cx + abajo, y2)
      ..lineTo(cx - abajo, y2)
      ..close();
    // Sombra, base y patas
    canvas.drawOval(Rect.fromCenter(center: Offset(cx, 291), width: 230, height: 14), Paint()..color = const Color(0x40000000)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    for (final s in const [-1, 1]) {
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx + s * 84, 287), width: 22, height: 9), const Radius.circular(4)), Paint()..color = const Color(0xff2a160b));
    }
    final cuerpo = trapecio(40, 104, 14, 268);
    final caja = cuerpo.getBounds();
    canvas.drawPath(cuerpo, Paint()..shader = const LinearGradient(colors: [Color(0xff5a2c12), Color(0xffa9632f), Color(0xffb9723a), Color(0xff6a3517)], stops: [0, 0.3, 0.62, 1]).createShader(caja));
    // Vetas
    canvas.save();
    canvas.clipPath(cuerpo);
    final veta = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0x2e2a1206);
    for (var i = 0; i < 26; i++) {
      final x = cx - 110 + i * 9.0;
      canvas.drawPath(
          Path()
            ..moveTo(cx + (x - cx) * 0.45, 10)
            ..cubicTo(x + 7 * math.sin(i * 1.7), 100, x - 8 * math.cos(i * 2.3), 180, x, 270),
          veta);
    }
    canvas.restore();
    canvas.drawPath(cuerpo, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.6..color = const Color(0xff3b1c0b));
    canvas.drawLine(Offset(cx - 38, 16), Offset(cx + 38, 16), Paint()..color = const Color(0x66ffffff)..strokeWidth = 1.5);
    // Remate y zócalo
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx, 11), width: 90, height: 9), const Radius.circular(4)),
        Paint()..shader = const LinearGradient(colors: [Color(0xff4a2410), Color(0xffc07d43), Color(0xff4a2410)]).createShader(Rect.fromLTWH(cx - 45, 0, 90, 10)));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx, 274), width: 226, height: 18), const Radius.circular(5)),
        Paint()..shader = const LinearGradient(colors: [Color(0xff43200d), Color(0xffb06a35), Color(0xff43200d)]).createShader(Rect.fromLTWH(cx - 113, 0, 226, 10)));
    // El hueco del péndulo y la escala
    final hueco = trapecio(25, 66, 30, 214);
    canvas.drawPath(hueco, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xff120904), Color(0xff2e180b)]).createShader(caja));
    canvas.drawPath(hueco, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = const Color(0xffd9ae5f));
    final escala = Rect.fromLTRB(cx - 15, 38, cx + 15, 206);
    canvas.drawRRect(RRect.fromRectAndRadius(escala, const Radius.circular(3)),
        Paint()..shader = const LinearGradient(colors: [Color(0xffb98d3e), Color(0xfff6dfa2), Color(0xffb98d3e)]).createShader(escala));
    const marcas = [40, 50, 60, 72, 84, 100, 120, 144, 176, 208];
    for (final (i, m) in marcas.indexed) {
      final y = _y(m), izq = i.isEven;
      canvas.drawLine(Offset(izq ? cx - 15 : cx + 7, y), Offset(izq ? cx - 7 : cx + 15, y), Paint()..color = const Color(0xff3a2608)..strokeWidth = 1);
      final t = TextPainter(
          text: TextSpan(text: '$m', style: const TextStyle(fontFamily: 'TA normal', fontSize: 7.5, color: Color(0xff3a2608), fontWeight: FontWeight.w700)),
          textDirection: TextDirection.ltr)
        ..layout();
      t.paint(canvas, Offset(izq ? cx - 5 : cx + 5 - t.width, y - t.height / 2));
    }
    // Péndulo: la pesa sube cuanto más lento, como en el de verdad.
    canvas.save();
    canvas.clipPath(Path()..addRect(Rect.fromLTRB(0, -20, w, 214)));
    canvas.translate(cx, 232);
    canvas.rotate(angulo);
    canvas.drawLine(const Offset(2, 0), const Offset(2, -214), Paint()..color = const Color(0x55000000)..strokeWidth = 4);
    canvas.drawLine(Offset.zero, const Offset(0, -216), Paint()..strokeWidth = 3.4..strokeCap = StrokeCap.round..shader = const LinearGradient(colors: [Color(0xff8f979e), Color(0xffffffff), Color(0xff8f979e)]).createShader(const Rect.fromLTWH(-2, -200, 4, 200)));
    final y = _y(bpm) - 232;
    final pesa = Path()
      ..moveTo(-15, y - 10)
      ..lineTo(15, y - 10)
      ..lineTo(11, y + 11)
      ..lineTo(-11, y + 11)
      ..close();
    canvas.drawShadow(pesa, Colors.black, 4, false);
    canvas.drawPath(pesa, Paint()..shader = const LinearGradient(colors: [Color(0xff9a7024), Color(0xffffe9ab), Color(0xffb68935), Color(0xff7c5817)]).createShader(Rect.fromLTWH(-15, y - 10, 30, 20)));
    canvas.drawCircle(Offset(0, y), 2.6, Paint()..color = const Color(0xff5c410f));
    canvas.restore();
    // Placa y llave de cuerda
    final placa = Rect.fromCenter(center: Offset(cx, 240), width: 78, height: 20);
    canvas.drawRRect(RRect.fromRectAndRadius(placa, const Radius.circular(4)), Paint()..shader = const LinearGradient(colors: [Color(0xffa87c30), Color(0xfff9e4a8), Color(0xffa87c30)]).createShader(placa));
    final n = TextPainter(
        text: const TextSpan(text: 'TotalAtril', style: TextStyle(fontFamily: 'TA clasica', fontSize: 13, color: Color(0xff4a320a), fontStyle: FontStyle.italic, fontWeight: FontWeight.w700)),
        textDirection: TextDirection.ltr)
      ..layout();
    n.paint(canvas, placa.center - Offset(n.width / 2, n.height / 2));
  }

  /// Altura de la pesa en la escala.
  static double _y(int bpm) => 44 + 154 * (math.log(bpm.clamp(36, 224) / 36) / math.log(224 / 36));

  @override
  bool shouldRepaint(_Madera o) => o.angulo != angulo || o.bpm != bpm;
}

// ---- Sonómetro --------------------------------------------------------------

/// Una pantalla de cristal líquido.
class Lcd extends StatelessWidget {
  const Lcd({super.key, required this.child, this.fondo = const Color(0xffb9c8a4)});
  final Widget child;
  final Color fondo;
  static const tinta = Color(0xff1c2617), apagada = Color(0x161c2617);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xff15181b), width: 4),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(fondo, Colors.white, 0.25)!, fondo, Color.lerp(fondo, Colors.black, 0.10)!]),
        ),
        child: DefaultTextStyle.merge(style: const TextStyle(color: tinta), child: child),
      );
}

/// Cifras de siete segmentos.
class Segmentos extends StatelessWidget {
  const Segmentos(this.texto, {super.key, required this.alto, this.cifras = 3});
  final String texto;
  final double alto;
  final int cifras;

  @override
  Widget build(BuildContext context) => Semantics(
        label: texto,
        child: CustomPaint(size: Size(alto * 0.6 * cifras, alto), painter: _Segmentos(texto.padLeft(cifras))),
      );
}

class _Segmentos extends CustomPainter {
  const _Segmentos(this.t);
  final String t;

  // a arriba, b y c a la derecha, d abajo, e y f a la izquierda, g en medio.
  static const _si = {
    '0': 'abcdef', '1': 'bc', '2': 'abged', '3': 'abgcd', '4': 'fgbc', '5': 'afgcd', '6': 'afgedc', '7': 'abc', '8': 'abcdefg', '9': 'abcdfg', '-': 'g', //
  };

  @override
  void paint(Canvas canvas, Size z) {
    final h = z.height, g = h * 0.105, w = h * 0.46;
    for (final (i, c) in t.split('').indexed) {
      canvas.save();
      canvas.translate(i * h * 0.6 + h * 0.09, 0);
      canvas.skew(-0.06, 0);
      for (final s in 'abcdefg'.split('')) {
        final (Offset p, Offset q) = switch (s) {
          'a' => (Offset(g / 2, g / 2), Offset(w - g / 2, g / 2)),
          'b' => (Offset(w - g / 2, g / 2), Offset(w - g / 2, h / 2)),
          'c' => (Offset(w - g / 2, h / 2), Offset(w - g / 2, h - g / 2)),
          'd' => (Offset(g / 2, h - g / 2), Offset(w - g / 2, h - g / 2)),
          'e' => (Offset(g / 2, h / 2), Offset(g / 2, h - g / 2)),
          'f' => (Offset(g / 2, g / 2), Offset(g / 2, h / 2)),
          _ => (Offset(g / 2, h / 2), Offset(w - g / 2, h / 2)),
        };
        final u = (q - p) / (q - p).distance, n = Offset(-u.dy, u.dx) * (g / 2), a = p + u * (g * 0.12), b = q - u * (g * 0.12);
        canvas.drawPath(
            Path()
              ..addPolygon([a, a + u * (g / 2) + n, b - u * (g / 2) + n, b, b - u * (g / 2) - n, a + u * (g / 2) - n], true),
            Paint()..color = (_si[c] ?? '').contains(s) ? Lcd.tinta : Lcd.apagada);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Segmentos o) => o.t != t;
}

/// Una fila de rayas que se llena, de 20 a 120 dB.
class BarraLcd extends StatelessWidget {
  const BarraLcd(this.valor, {super.key});

  /// De 0 a 1.
  final double valor;

  @override
  Widget build(BuildContext context) => Row(children: [
        for (var i = 0; i < 40; i++)
          Expanded(
            child: Container(
              height: i % 8 == 0 ? 16 : 12,
              margin: const EdgeInsets.symmetric(horizontal: 0.8),
              color: i / 40 < valor ? Lcd.tinta : Lcd.apagada,
            ),
          ),
      ]);
}

/// La bola de espuma del micrófono, sobre la caja del sonómetro.
class Espuma extends StatelessWidget {
  const Espuma({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox(width: 90, height: 62, child: CustomPaint(painter: _Espuma()));
}

class _Espuma extends CustomPainter {
  const _Espuma();

  @override
  void paint(Canvas canvas, Size z) {
    final cx = z.width / 2;
    canvas.drawRect(Rect.fromLTRB(cx - 13, 44, cx + 13, 70), Paint()..shader = const LinearGradient(colors: [Color(0xff3c434a), Color(0xffaab3bb), Color(0xff3c434a)]).createShader(Rect.fromLTWH(cx - 13, 0, 26, 10)));
    final bola = Rect.fromCenter(center: Offset(cx, 27), width: 54, height: 52);
    canvas.drawOval(bola, Paint()..shader = const RadialGradient(center: Alignment(-0.35, -0.45), colors: [Color(0xff5b6168), Color(0xff1d2023)]).createShader(bola));
    canvas.clipPath(Path()..addOval(bola));
    final r = math.Random(4), p = Paint()..color = const Color(0x55000000);
    for (var i = 0; i < 190; i++) {
      canvas.drawCircle(Offset(bola.left + r.nextDouble() * bola.width, bola.top + r.nextDouble() * bola.height), 0.7 + r.nextDouble(), p);
    }
  }

  @override
  bool shouldRepaint(_Espuma o) => false;
}
