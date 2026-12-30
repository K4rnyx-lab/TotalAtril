// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'acordes.dart';
import 'escrito.dart';
import 'letra.dart' as fuente;
import 'versos.dart';

/// Lo que manda desde fuera en la letra: pasar, bajar sola y saber por dónde va.
class MandoLetra extends ChangeNotifier {
  _ModoLetraState? _de;

  /// Lo que se ha bajado, de 0 a 1, y el tamaño con el que se ve.
  double avance = 0, tamano = 0;
  bool cabe = true;

  bool get baja => _de?._reloj.isActive ?? false;

  /// Una pantalla más abajo o más arriba. false si ya no hay más.
  bool pasar(int d) => _de?._pasar(d) ?? false;
  void ir(bool alFinal) => _de?._ir(alFinal);
  void alternar() => _de?._alternar();
  void _avisar() => notifyListeners();
}

/// La letra a lo ancho de la pantalla, con el tamaño que se quiera y los acordes encima de su sílaba.
class ModoLetra extends StatefulWidget {
  const ModoLetra(
      {super.key, required this.versos, required this.mando, this.tamano = 0, this.tono = 0, this.conAcordes = true, this.ritmo = 14,
      this.alTocar, this.alMantener, this.alCambiarTamano, this.animar = true});
  final List<Verso> versos;
  final MandoLetra mando;

  /// 0: el mayor con el que el verso más largo cabe a lo ancho.
  final double tamano;
  final int tono;
  final bool conAcordes, animar;

  /// Renglones por minuto cuando baja sola.
  final int ritmo;
  final void Function(Offset p)? alTocar, alMantener;
  final ValueChanged<double>? alCambiarTamano;

  static const minimo = 12.0, maximo = 80.0;

  @override
  State<ModoLetra> createState() => _ModoLetraState();
}

class _ModoLetraState extends State<ModoLetra> with SingleTickerProviderStateMixin {
  final _sitio = ScrollController(), _columna = GlobalKey();
  late final Ticker _reloj = createTicker(_tic);
  Duration _antes = Duration.zero;
  double _donde = 0; // al bajar sola, con decimales
  final _dedos = <int, Offset>{};
  double? _abierto;
  double _alEmpezar = 0;
  double? _anchoDe;
  Size _pantalla = Size.zero;

  @override
  void initState() {
    super.initState();
    widget.mando._de = this;
    _sitio.addListener(_movido);
  }

  @override
  void didUpdateWidget(ModoLetra viejo) {
    super.didUpdateWidget(viejo);
    if (viejo.versos != widget.versos || viejo.conAcordes != widget.conAcordes || viejo.tono != widget.tono) {
      _anchoDe = null;
      _huecos.clear();
    }
    // Al cambiar el tamaño se sigue por el mismo verso.
    if (viejo.tamano != widget.tamano || viejo.conAcordes != widget.conAcordes) _conservar();
  }

  @override
  void dispose() {
    if (widget.mando._de == this) widget.mando._de = null;
    _reloj.dispose();
    _sitio.dispose();
    super.dispose();
  }

  void _movido() {
    if (!_sitio.hasClients || !_sitio.position.hasContentDimensions) return;
    final p = _sitio.position;
    widget.mando
      ..cabe = p.maxScrollExtent < 2
      ..avance = p.maxScrollExtent < 2 ? 1 : (p.pixels / p.maxScrollExtent).clamp(0, 1).toDouble()
      .._avisar();
  }

  /// Arriba y abajo de cada renglón.
  List<(double, double)> _renglones() {
    final l = <(double, double)>[];
    _columna.currentContext?.findRenderObject()?.visitChildren((c) {
      final y = (c.parentData! as FlexParentData).offset.dy;
      l.add((y, y + (c as RenderBox).size.height));
    });
    return l;
  }

  void _conservar() {
    if (!_sitio.hasClients) return;
    final l = _renglones(), k = l.indexWhere((r) => r.$2 > _sitio.offset);
    if (k < 0) return;
    final parte = ((_sitio.offset - l[k].$1) / math.max(1, l[k].$2 - l[k].$1)).clamp(0, 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_sitio.hasClients) return;
      final n = _renglones();
      if (k >= n.length) return;
      _sitio.jumpTo((n[k].$1 + parte * (n[k].$2 - n[k].$1)).clamp(0, _sitio.position.maxScrollExtent).toDouble());
      _movido();
    });
  }

  double? _hacia;
  bool _pasar(int d) {
    if (!_sitio.hasClients) return false;
    final p = _sitio.position, alto = p.viewportDimension, a = _hacia ?? p.pixels;
    if (d > 0 ? a >= p.maxScrollExtent - 2 : a <= 2) return false;
    final l = _renglones();
    double hasta;
    if (d > 0) {
      // Arriba queda el primero que no se ha visto entero.
      hasta = l.where((r) => r.$2 > a + alto - 4).firstOrNull?.$1 ?? p.maxScrollExtent;
      if (hasta < a + alto * 0.3) hasta = a + alto * 0.85;
    } else {
      hasta = l.where((r) => r.$1 >= a - alto + 4).firstOrNull?.$1 ?? 0;
      if (hasta > a - alto * 0.3) hasta = a - alto * 0.85;
    }
    _a(hasta - 6);
    return true;
  }

  void _ir(bool alFinal) => _sitio.hasClients ? _a(alFinal ? _sitio.position.maxScrollExtent : 0) : null;

  void _a(double y) {
    final h = y.clamp(0, _sitio.position.maxScrollExtent).toDouble();
    if (!widget.animar || _reloj.isActive) {
      _donde = h;
      return _sitio.jumpTo(h);
    }
    _hacia = h;
    unawaited(_sitio.animateTo(h, duration: const Duration(milliseconds: 280), curve: Curves.easeInOut).whenComplete(() {
      if (_hacia == h) _hacia = null;
    }));
  }

  // ---- Bajar sola -----------------------------------------------------------

  void _alternar() {
    if (_reloj.isActive) {
      _reloj.stop();
    } else if (_sitio.hasClients && _sitio.position.maxScrollExtent > 2) {
      // Si ya estaba al final, otra vez desde el principio.
      if (_sitio.offset > _sitio.position.maxScrollExtent - 2) _sitio.jumpTo(0);
      _antes = Duration.zero;
      _donde = _sitio.offset;
      _reloj.start();
    }
    widget.mando._avisar();
  }

  void _tic(Duration t) {
    final dt = (t - _antes).inMicroseconds / 1e6;
    _antes = t;
    if (!_sitio.hasClients || dt <= 0) return;
    final p = _sitio.position;
    // Con el dedo puesto manda el dedo.
    if (_dedos.isNotEmpty || p.isScrollingNotifier.value && (p.pixels - _donde).abs() > 3) {
      _donde = p.pixels;
      return;
    }
    final n = widget.versos.where((v) => !v.vacio).length;
    final alto = (p.maxScrollExtent + p.viewportDimension) / math.max(1, n);
    _donde += widget.ritmo / 60 * alto * math.min(dt, 0.1);
    if (_donde >= p.maxScrollExtent) {
      p.jumpTo(p.maxScrollExtent);
      _reloj.stop();
      widget.mando._avisar();
    } else {
      p.jumpTo(_donde);
    }
  }

  // ---- Medir y dibujar ------------------------------------------------------

  static const _alto = 1.28, _hueco = 0.27, _colorAcorde = Color(0xff1259b8);

  static TextStyle _estilo(Estilo e, double t) => fuente
      .estilo(e.fuente == 'maquina' ? 'normal' : e.fuente, e.sube == 0 ? t : t * 0.65, Color(0xff000000 | e.color), negrita: e.negrita, cursiva: e.cursiva)
      .copyWith(
          height: _alto,
          backgroundColor: e.fondo == null ? null : Color(0xff000000 | e.fondo!),
          decoration: TextDecoration.combine([if (e.subrayado) TextDecoration.underline, if (e.tachado) TextDecoration.lineThrough]));

  static TextStyle _deAcorde(double t) => fuente.estilo('normal', t * 0.88, _colorAcorde, negrita: true).copyWith(height: 1.15);
  static TextStyle _deFijo(double t) => fuente.estilo('maquina', t * 0.8, const Color(0xff000000)).copyWith(height: 1.1);

  double _mide(InlineSpan s) {
    final p = TextPainter(text: s, textDirection: TextDirection.ltr, maxLines: 1)..layout();
    final w = p.width;
    p.dispose();
    return w;
  }

  final _huecos = <Verso, (double, List<double>)>{};
  static const _probando = 40.0;

  /// Por punto de tamaño: lo largo que es el verso y lo que hay que separar tras cada sílaba para que su acorde, si es más
  /// ancho, no pise al siguiente. Mientras no haya otro, el acorde sobresale por encima de lo que sigue.
  (double, List<double>) _reparto(Verso v) => _huecos[v] ??= () {
        const e = _probando;
        final todas = [for (final p in v.palabras) for (final (i, s) in p.indexed) (s, i == p.length - 1)];
        final sobra = List.filled(todas.length, 0.0);
        var x = 0.0, libre = 0.0; // hasta dónde llega el último acorde
        for (final (i, (s, fin)) in todas.indexed) {
          if (widget.conAcordes && s.acorde != null) {
            if (i > 0 && libre > x) {
              sobra[i - 1] = (libre - x) / e;
              x = libre;
            }
            libre = x + _mide(TextSpan(text: transportar(s.acorde!, widget.tono), style: _deAcorde(e))) + e * 0.2;
          }
          if (s.letra.isNotEmpty) x += _mide(TextSpan(children: [for (final (c, y) in s.letra) TextSpan(text: c, style: _estilo(y, e))]));
          if (fin) x += e * _hueco;
        }
        return (math.max(x, libre) / e, sobra);
      }();

  /// El verso más largo, por punto de tamaño.
  double _mayor() => _anchoDe ??= widget.versos.fold<double>(1, (m, v) => v.vacio || v.fijo != null ? m : math.max(m, _reparto(v).$1 * v.escala));

  Widget _verso(Verso v, double t) {
    if (v.vacio) return SizedBox(height: t * 0.7);
    if (v.fijo case final f?) {
      return FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(f, softWrap: false, style: _deFijo(t)));
    }
    final e = t * v.escala, con = widget.conAcordes && v.conAcordes;
    if (!con) {
      final p = [for (final p in v.palabras) if (p.any((s) => s.letra.isNotEmpty)) p];
      // Solo tenía acordes, y no se quieren ver.
      if (p.isEmpty) return const SizedBox();
      return SizedBox(
        width: double.infinity,
        child: Text.rich(
          TextSpan(children: [
            for (final (i, x) in p.indexed) ...[
              if (i > 0) TextSpan(text: ' ', style: _estilo(p[i - 1].last.letra.lastOrNull?.$2 ?? const Estilo(), e)),
              for (final s in x)
                for (final (c, y) in s.letra) TextSpan(text: c, style: _estilo(y, e)),
            ],
          ]),
          textAlign: v.centrado ? TextAlign.center : TextAlign.start,
        ),
      );
    }
    final conLetra = v.palabras.any((p) => p.any((s) => s.letra.isNotEmpty)), sobra = _reparto(v).$2;
    var k = 0;
    return Padding(
      padding: EdgeInsets.only(top: e * 0.12),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: v.centrado ? WrapAlignment.center : WrapAlignment.start,
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: e * _hueco,
          children: [
            for (final p in v.palabras)
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  for (final s in p)
                    Padding(
                      padding: EdgeInsets.only(right: sobra[k++] * e),
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if (s.acorde case final a?)
                          // Sin letra debajo ocupa lo suyo; con ella, no la separa.
                          s.letra.isEmpty
                              ? Text(transportar(a, widget.tono), softWrap: false, style: _deAcorde(e))
                              : SizedBox(
                                  width: 0,
                                  height: e * 0.88 * 1.15,
                                  child: OverflowBox(
                                      alignment: Alignment.topLeft,
                                      maxWidth: double.infinity,
                                      child: Text(transportar(a, widget.tono), softWrap: false, style: _deAcorde(e)))),
                        if (conLetra)
                          Text.rich(
                              TextSpan(children: [
                                for (final (c, y) in s.letra) TextSpan(text: c, style: _estilo(y, e)),
                                if (s.letra.isEmpty) TextSpan(text: ' ', style: _estilo(const Estilo(), e)),
                              ]),
                              softWrap: false),
                      ]),
                    ),
                ]),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final margen = math.max(12.0, c.maxWidth * 0.025), ancho = c.maxWidth - 2 * margen;
        final t = widget.tamano > 0 ? widget.tamano : (ancho / _mayor() * 0.985).clamp(18.0, 44.0).toDouble();
        if (c.biggest != _pantalla || t != widget.mando.tamano) {
          if (!_pantalla.isEmpty && c.maxWidth != _pantalla.width) _conservar();
          _pantalla = c.biggest;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            widget.mando.tamano = t;
            _movido();
          });
        }
        return Listener(
          onPointerDown: (e) {
            _dedos[e.pointer] = e.localPosition;
            if (_dedos.length == 2) {
              setState(() => _abierto = math.max(20, (_dedos.values.first - _dedos.values.last).distance));
              _alEmpezar = t;
            }
          },
          onPointerMove: (e) {
            if (!_dedos.containsKey(e.pointer)) return;
            _dedos[e.pointer] = e.localPosition;
            if (_abierto case final a? when _dedos.length == 2) {
              final n = (_alEmpezar * (_dedos.values.first - _dedos.values.last).distance / a).clamp(ModoLetra.minimo, ModoLetra.maximo).roundToDouble();
              if (n != t) widget.alCambiarTamano?.call(n);
            }
          },
          onPointerUp: _suelta,
          onPointerCancel: _suelta,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => widget.alTocar?.call(d.localPosition),
            onLongPressStart: (d) => widget.alMantener?.call(d.localPosition),
            child: ColoredBox(
              color: Colors.white,
              child: MediaQuery.withNoTextScaling(
                child: SingleChildScrollView(
                  controller: _sitio,
                  physics: _abierto != null ? const NeverScrollableScrollPhysics() : const ClampingScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(margen, 10, margen, 64),
                  child: Center(
                    // Una letra estrecha en una pantalla ancha, en el medio.
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: math.min(ancho, math.max(ancho * 0.5, _mayor() * t + 4))),
                      child: Column(key: _columna, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        for (final v in widget.versos) _verso(v, t),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      });

  void _suelta(PointerEvent e) {
    _dedos.remove(e.pointer);
    if (_dedos.isEmpty && _abierto != null) setState(() => _abierto = null);
  }
}

/// Que baje sola: siempre a mano y siempre del mismo tamaño.
class BajarSola extends StatelessWidget {
  const BajarSola({super.key, required this.mando, required this.ritmo, required this.alCambiar});
  final MandoLetra mando;
  final int ritmo;
  final ValueChanged<int> alCambiar;

  static const menor = 4, mayor = 60;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: mando,
        builder: (context, _) {
          if (mando.cabe) return const SizedBox();
          Widget b(IconData i, String t, VoidCallback? f) => IconButton(
              tooltip: t, onPressed: f, icon: Icon(i), visualDensity: VisualDensity.compact, color: Colors.white, disabledColor: Colors.white38);
          return Opacity(
            opacity: mando.baja ? 0.6 : 1,
            child: Material(
              color: const Color(0xb3202423),
              borderRadius: BorderRadius.circular(24),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                b(Icons.remove, 'Más despacio', ritmo <= menor ? null : () => alCambiar(math.max(menor, ritmo - 2))),
                SizedBox(
                    width: 26, child: Text('$ritmo', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 15))),
                b(Icons.add, 'Más deprisa', ritmo >= mayor ? null : () => alCambiar(math.min(mayor, ritmo + 2))),
                b(mando.baja ? Icons.pause : Icons.play_arrow, mando.baja ? 'Parar' : 'Que baje sola', mando.alternar),
              ]),
            ),
          );
        },
      );
}
