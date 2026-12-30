// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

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

/// La caja de un aparato: relieve, tornillos y su nombre grabado. Ocupa todo el hueco que tenga.
class Carcasa extends StatelessWidget {
  const Carcasa({super.key, required this.material, required this.titulo, required this.child, this.luces = const []});
  final Material3D material;
  final String titulo;
  final Widget child;

  /// Pilotos junto al nombre: color y si están encendidos.
  final List<(Color, bool)> luces;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: material.colores),
          border: Border.all(color: Color.lerp(material.colores.first, Colors.white, 0.28)!, width: 1.5),
          boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 14, offset: Offset(0, 7))],
        ),
        child: Column(children: [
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
          const SizedBox(height: 6),
          Expanded(child: child),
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

/// El metrónomo en marcha: de madera con péndulo, o electrónico con luces. Tocarlo lo pone en marcha o lo para.
class MetronomoVivo extends StatefulWidget {
  const MetronomoVivo(this.metronomo, {super.key, required this.vista, required this.alTocar, this.destello = false});
  final Metronomo metronomo;
  final VistaMetronomo vista;
  final VoidCallback alTocar;

  /// Todo el hueco se enciende en cada tiempo.
  final bool destello;

  @override
  State<MetronomoVivo> createState() => _MetronomoVivoState();
}

class _MetronomoVivoState extends State<MetronomoVivo> with SingleTickerProviderStateMixin {
  late final Ticker _reloj;
  Duration _ahora = Duration.zero, _golpe = Duration.zero;
  int _ultimo = -1, _tiempo = -1;
  double _lado = 1, _angulo = 0;

  /// Lo que queda de la luz del último golpe.
  double _luz = 0;

  @override
  void initState() {
    super.initState();
    _reloj = createTicker(_paso);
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
      setState(() {
        _angulo *= math.exp(-(t - antes).inMicroseconds / 1e6 * 4);
        _luz = 0;
        _tiempo = -1;
      });
      if (_angulo.abs() < 0.004) {
        _angulo = 0;
        _reloj.stop();
      }
      return;
    }
    // En cada tiempo está en un extremo: va con lo que se oye, no con un reloj aparte.
    if (Sonido.actual.golpe() case (final n, final tiempo, 0, final tramo) when n != _ultimo) {
      _ultimo = n;
      // En los compases callados no hay pistas.
      _tiempo = tramo == Tramo.callado.index ? -1 : tiempo;
      _golpe = t;
      _lado = -_lado;
    }
    final x = math.min(1.0, (t - _golpe).inMicroseconds / 6e7 * widget.metronomo.pulso.bpm);
    setState(() {
      _angulo = widget.metronomo.tramo == Tramo.callado ? 0 : 0.42 * _lado * math.cos(math.pi * x);
      _luz = _tiempo < 0 ? 0 : math.exp(-(t - _golpe).inMicroseconds / 1e6 * 7);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.metronomo.pulso, acento = _tiempo < 0 || _tiempo >= p.acentos.length ? 0 : p.acentos[_tiempo];
    final e = widget.metronomo.estudio;
    final color = colorTiempo(math.max(0, _tiempo), acento, e), luz = acento == 0 ? 0.0 : _luz;
    return Semantics(
      button: true,
      label: widget.vista == VistaMetronomo.pendulo ? 'Metrónomo de péndulo' : 'Metrónomo de luces',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.alTocar,
        child: DecoratedBox(
          decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26), color: widget.destello ? color.withValues(alpha: 0.85 * luz) : Colors.transparent),
          child: Stack(fit: StackFit.expand, children: [
            widget.vista == VistaMetronomo.pendulo
              ? Center(child: AspectRatio(aspectRatio: 0.9, child: CustomPaint(painter: _Madera(_angulo, p.bpm))))
              : Padding(
                  padding: EdgeInsets.all(widget.destello ? 8 : 0),
                  child: Carcasa(
                    material: Material3D.metal,
                    titulo: 'Metrónomo',
                    child: CustomPaint(
                        size: Size.infinite,
                        painter: _Luces(
                            bpm: p.bpm, acentos: p.acentos, estudio: e, tiempo: _tiempo, luz: _luz, pendulo: widget.metronomo.suena ? _angulo / 0.42 : null)),
                  ),
                ),
            if (widget.metronomo.suena && widget.metronomo.tramo != Tramo.normal)
              Align(
                alignment: const Alignment(0, -0.86),
                child: DecoratedBox(
                  decoration: BoxDecoration(color: const Color(0xee111a24), borderRadius: BorderRadius.circular(20)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: Text(widget.metronomo.tramo == Tramo.entrada ? 'Entrada' : 'Sigue tú',
                        style: const TextStyle(color: Color(0xffffd166), fontSize: 20, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// El color de un tiempo: el primero destaca y los demás van iguales, o cada acento lleva el suyo. [a]: de callado a fuerte.
Color colorTiempo(int i, int a, Estudio e) {
  const callado = Color(0xff4a5561), azul = Color(0xff36a3ff);
  if (a == 0) return callado;
  return switch (e.luces) {
    LucesTiempos.primero => i == 0 ? Color(Estudio.colores[e.color].$3) : azul,
    LucesTiempos.acentos => const [callado, azul, Color(0xffffb300), Color(0xffff4338)][a],
    LucesTiempos.una => azul,
  };
}

/// Un metrónomo electrónico: una luz va y viene como el péndulo, y cada tiempo tiene su lámpara.
class _Luces extends CustomPainter {
  const _Luces({required this.bpm, required this.acentos, required this.estudio, required this.tiempo, required this.luz, required this.pendulo});
  final int bpm, tiempo;
  final List<int> acentos;
  final Estudio estudio;
  final double luz;

  /// De -1 a 1. null: parado.
  final double? pendulo;

  void _lampara(Canvas k, Offset c, double r, Color color, double f, {double halo = 1.35}) {
    if (f > 0.02) {
      k.drawCircle(c, r * halo, Paint()..color = color.withValues(alpha: 0.6 * f)..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.7));
    }
    k.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(center: const Alignment(-0.3, -0.35), colors: [
            Color.lerp(Color.lerp(color, Colors.black, 0.45), Colors.white, f)!,
            Color.lerp(Color.lerp(color, Colors.black, 0.78), color, f)!,
          ]).createShader(Rect.fromCircle(center: c, radius: r)));
    k.drawCircle(c, r, Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = const Color(0xff39434d));
  }

  @override
  void paint(Canvas k, Size z) {
    final w = z.width, h = z.height;
    k.drawRRect(RRect.fromRectAndRadius(Offset.zero & z, const Radius.circular(14)), Paint()..color = const Color(0xff0b1016));
    // El arco: 13 luces, y la del centro marca el paso.
    const n = 13;
    final r = math.min(w / 34, h * 0.05), ancho = w / 2 - r * 2.6;
    for (var i = 0; i < n; i++) {
      final t = i / (n - 1) * 2 - 1;
      final f = pendulo == null ? 0.0 : math.max(0.0, 1 - (t - pendulo!).abs() * (n - 1) / 2 * 0.75);
      _lampara(k, Offset(w / 2 + t * ancho, r * 2.2 + h * 0.13 * t * t), r, i == n ~/ 2 ? const Color(0xff2bff7a) : const Color(0xffff6a3d), f);
    }
    // Los BPM
    // Con la pantalla de pie, las cifras a todo lo ancho y la sigla debajo.
    final alta = h > w * 1.25;
    final alto = alta ? math.min(h * 0.32, w * 0.44) : math.min(h * 0.38, w * 0.27), cifras = Size(alto * 1.8, alto);
    final sigla = TextPainter(
        text: TextSpan(text: 'BPM', style: TextStyle(fontFamily: 'TA normal', fontSize: alto * (alta ? 0.2 : 0.26), fontWeight: FontWeight.w700, color: const Color(0xffff6a3d))),
        textDirection: TextDirection.ltr)
      ..layout();
    final x = alta ? (w - cifras.width) / 2 : (w - cifras.width - alto * 0.12 - sigla.width) / 2, y = math.max(h * 0.27, (r * 3.2 + h * 0.13 + h - math.min(w / (acentos.length + 0.4), h * 0.34) * 0.9 - alto) / 2);
    k.save();
    k.translate(x, y);
    _Segmentos('$bpm'.padLeft(3), const Color(0xffff6a3d), const Color(0x18ff6a3d)).paint(k, cifras);
    k.restore();
    sigla.paint(k, alta ? Offset((w - sigla.width) / 2, y + alto + 6) : Offset(x + cifras.width + alto * 0.12, y + alto - sigla.height));
    // Los tiempos
    final m = acentos.length, paso = math.min(w / (m + 0.4), h * 0.34), g = math.min(paso * 0.36, h * 0.12);
    for (final (i, a) in acentos.indexed) {
      final c = Offset(w / 2 + (i - (m - 1) / 2) * paso, h - g * 1.35);
      final primero = estudio.luces == LucesTiempos.primero;
      final tam = a == 0 ? 0.55 : primero ? (i == 0 ? 1.0 : 0.78) : estudio.luces == LucesTiempos.una ? 0.85 : const [0.55, 0.75, 0.88, 1.0][a];
      _lampara(k, c, g * tam, colorTiempo(i, a, estudio), i == tiempo ? 0.25 + 0.75 * luz : 0, halo: primero && i == 0 ? 1.8 : 1.35);
    }
  }

  @override
  bool shouldRepaint(_Luces o) => o.estudio != estudio || o.pendulo != pendulo || o.luz != luz || o.bpm != bpm || o.tiempo != tiempo || o.acentos != acentos;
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
        padding: const EdgeInsets.all(8),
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
        child: CustomPaint(size: Size(alto * 0.6 * cifras, alto), painter: _Segmentos(texto.padLeft(cifras), Lcd.tinta, Lcd.apagada)),
      );
}

class _Segmentos extends CustomPainter {
  const _Segmentos(this.t, this.tinta, this.apagada);
  final String t;
  final Color tinta, apagada;

  // a arriba, b y c a la derecha, d abajo, e y f a la izquierda, g en medio.
  static const _si = {
    '0': 'abcdef', '1': 'bc', '2': 'abged', '3': 'abgcd', '4': 'fgbc', '5': 'afgcd', '6': 'afgedc', '7': 'abc', '8': 'abcdefg', '9': 'abcdfg', '-': 'g', //
  };

  @override
  void paint(Canvas canvas, Size z) {
    final h = z.height, g = h * 0.105, w = h * 0.46;
    for (final (i, c) in t.split('').indexed) {
      if (c == ':') {
        for (final y in [0.32, 0.68]) {
          canvas.drawCircle(Offset(i * h * 0.6 + h * 0.3, h * y), g * 0.6, Paint()..color = tinta);
        }
        continue;
      }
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
            Paint()..color = (_si[c] ?? '').contains(s) ? tinta : apagada);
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

/// Hasta 78 dB(A), tranquilo; desde 90, fuerte.
Color colorDb(double d) => d < 78 ? const Color(0xff22a559) : d < 90 ? const Color(0xfff0a000) : const Color(0xffdd3327);

/// Un reloj de aguja, de 20 a 120 dB(A), con la marca roja del máximo.
class RelojDb extends StatelessWidget {
  const RelojDb(this.valor, this.maximo, {super.key});
  final double valor;
  final double? maximo;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: valor),
        duration: const Duration(milliseconds: 140),
        builder: (context, v, _) => ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: CustomPaint(size: Size.infinite, painter: _RelojDb(v, maximo)),
        ),
      );
}

void _rotulo(Canvas k, String x, Offset centro, double tam, Color color, {bool fuerte = false}) {
  final t = TextPainter(
      text: TextSpan(text: x, style: TextStyle(color: color, fontSize: tam, fontFamily: 'TA normal', fontWeight: fuerte ? FontWeight.w700 : FontWeight.w500)),
      textDirection: TextDirection.ltr)
    ..layout();
  t.paint(k, centro - Offset(t.width / 2, t.height / 2));
  t.dispose();
}

class _RelojDb extends CustomPainter {
  const _RelojDb(this.valor, this.maximo);
  final double valor;
  final double? maximo;

  @override
  void paint(Canvas k, Size z) {
    const tinta = Color(0xff26211a);
    k.drawRect(Offset.zero & z, Paint()..shader = const RadialGradient(center: Alignment(0, -0.2), radius: 1.1, colors: [Color(0xfffffaea), Color(0xffe9d9ae)]).createShader(Offset.zero & z));
    const abre = 0.88;
    final e = math.max(1.0, math.min(z.width / 330, z.height / 170)), radio = math.min((z.width / 2 - 10) / math.sin(abre), z.height * 1.12);
    // Si sobra alto, la esfera va en el medio y el número, debajo del eje.
    final sobra = math.max(0.0, z.height - radio - 10), numero = sobra > 60 * e;
    final centro = Offset(z.width / 2, radio + 10 + (numero ? sobra * 0.2 : 0));
    double ang(double d) => -math.pi / 2 + (d.clamp(18, 122) - 70) / 50 * abre;
    Offset en(double d, double r) => centro + Offset(math.cos(ang(d)), math.sin(ang(d))) * r;
    for (final (de, a) in const [(20.0, 78.0), (78.0, 90.0), (90.0, 120.0)]) {
      k.drawArc(Rect.fromCircle(center: centro, radius: radio - 5 * e), ang(de), ang(a) - ang(de), false,
          Paint()..style = PaintingStyle.stroke..strokeWidth = 8 * e..color = colorDb((de + a) / 2));
    }
    for (var d = 20; d <= 120; d += 2) {
      final l = (d % 10 == 0 ? 14 : 7) * e;
      k.drawLine(en(d * 1.0, radio - 11 * e), en(d * 1.0, radio - 11 * e - l), Paint()..color = tinta..strokeWidth = (d % 10 == 0 ? 2 : 1) * e);
      if (d % 10 == 0) _rotulo(k, '$d', en(d * 1.0, radio - 35 * e), 12 * e, d >= 90 ? const Color(0xffb3261e) : tinta, fuerte: true);
    }
    _rotulo(k, 'dB(A)', Offset(z.width / 2, math.min(z.height - 26 * e, centro.dy - radio * 0.45)), 15 * e, tinta, fuerte: true);
    if (maximo case final m? when m.isFinite) {
      final a = en(m, radio + 4 * e), u = (centro - a) / (centro - a).distance, n = Offset(-u.dy, u.dx);
      k.drawPath(Path()..addPolygon([a + n * (6 * e), a - n * (6 * e), a + u * (13 * e)], true), Paint()..color = const Color(0xffb3261e));
    }
    final punta = en(valor, radio - 8 * e), cola = en(valor, math.max(0, centro.dy - z.height));
    k.drawLine(cola + Offset(3 * e, 3 * e), punta + Offset(3 * e, 3 * e), Paint()..color = const Color(0x33000000)..strokeWidth = 4 * e);
    k.drawLine(cola, punta, Paint()..color = const Color(0xff16130f)..strokeWidth = 3 * e..strokeCap = StrokeCap.round);
    // El eje: entero, o asomando por el borde de abajo.
    const metal = Color(0xff2a2723);
    if (centro.dy < z.height) {
      k.drawCircle(centro, 13 * e, Paint()..color = metal);
      k.drawCircle(centro, 5 * e, Paint()..color = const Color(0xff8d877d));
      if (numero) _rotulo(k, '${valor.round()}', Offset(z.width / 2, (centro.dy + 13 * e + z.height) / 2), math.min(120 * e, sobra * 0.6), colorDb(valor), fuerte: true);
    } else {
      k.drawOval(Rect.fromCenter(center: Offset(z.width / 2, z.height + 6 * e), width: 110 * e, height: 34 * e), Paint()..color = metal);
    }
    // Tumbada, el número va en el hueco de al lado.
    final hueco = z.width / 2 - radio * math.sin(abre);
    if (!numero && hueco > 80 * e) {
      _rotulo(k, '${valor.round()}', Offset(hueco / 2, z.height / 2), math.min(hueco * 0.5, z.height * 0.6), colorDb(valor), fuerte: true);
    }
  }

  @override
  bool shouldRepaint(_RelojDb o) => o.valor != valor || o.maximo != maximo;
}

/// Una columna de luces junto a ruidos conocidos.
class ColumnaDb extends StatelessWidget {
  const ColumnaDb(this.valor, this.maximo, {super.key});
  final double valor;
  final double? maximo;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: valor),
        duration: const Duration(milliseconds: 140),
        builder: (context, v, _) => CustomPaint(size: Size.infinite, painter: _ColumnaDb(v, maximo)),
      );
}

class _ColumnaDb extends CustomPainter {
  const _ColumnaDb(this.valor, this.maximo);
  final double valor;
  final double? maximo;

  static const ruidos = [
    (20, 'Hojas que se mueven'),
    (30, 'Susurro'),
    (40, 'Biblioteca'),
    (50, 'Casa tranquila'),
    (60, 'Conversación'),
    (70, 'Aspiradora'),
    (80, 'Calle con mucho tráfico'),
    (90, 'Instrumento fuerte'),
    (100, 'Taladro'),
    (110, 'Concierto de rock'),
    (120, 'Sirena de cerca'),
  ];

  @override
  void paint(Canvas k, Size z) {
    k.drawRRect(RRect.fromRectAndRadius(Offset.zero & z, const Radius.circular(12)), Paint()..color = const Color(0xff0b1016));
    const n = 26;
    final alto = (z.height - 16) / n, ancho = math.min(z.width * 0.24, 110.0), izq = 40.0;
    double y(double d) => z.height - 8 - (d - 18) / 4 * alto;
    for (var i = 0; i < n; i++) {
      final d = 18.0 + i * 4, si = valor >= d + 1, c = colorDb(d + 2);
      final r = RRect.fromRectAndRadius(Rect.fromLTRB(izq, y(d + 4) + alto * 0.14, izq + ancho, y(d) - alto * 0.14), Radius.circular(alto * 0.2));
      if (si) k.drawRRect(r.inflate(1.5), Paint()..color = c.withValues(alpha: 0.5)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
      final pico = maximo != null && maximo!.isFinite && maximo! >= d && maximo! < d + 4;
      k.drawRRect(r, Paint()..color = si ? Color.lerp(c, Colors.white, 0.15)! : pico ? c : Color.lerp(const Color(0xff1b232c), c, 0.16)!);
    }
    // El ruido conocido que más se parece, encendido.
    final cerca = ((valor / 10).round() * 10).clamp(20, 120), tam = math.min(15.0, alto * 2.5 * 0.72);
    for (final (d, x) in ruidos) {
      final si = d == cerca, color = si ? Colors.white : const Color(0xff8b98a5);
      _rotulo(k, '$d', Offset(izq / 2 + 2, y(d.toDouble())), tam, color, fuerte: si);
      final t = TextPainter(
          text: TextSpan(text: x, style: TextStyle(color: color, fontSize: tam, fontFamily: 'TA normal', fontWeight: si ? FontWeight.w700 : FontWeight.w400)),
          textDirection: TextDirection.ltr,
          maxLines: 1,
          ellipsis: '…')
        ..layout(maxWidth: math.max(10, z.width - izq - ancho - 24));
      t.paint(k, Offset(izq + ancho + 14, y(d.toDouble()) - t.height / 2));
      t.dispose();
    }
  }

  @override
  bool shouldRepaint(_ColumnaDb o) => o.valor != valor || o.maximo != maximo;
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
