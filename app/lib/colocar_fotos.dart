// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'abridor.dart';
import 'apuntes.dart';
import 'documento.dart';
import 'fotos_nota.dart';
import 'nota_pdf.dart';
import 'notas_pdf.dart' show colaPdf;

/// Las hojas DIN A4 de una nota, tal como se imprimen, para poner las fotos donde se quiera: delante o detrás de lo escrito.
class PantallaColocar extends StatefulWidget {
  const PantallaColocar({super.key, required this.abridor, required this.apunte, this.fotos = const [], this.aMano});
  final Abridor abridor;
  final Apunte apunte;

  /// Las que se acaban de añadir: se ponen ya en la hoja.
  final List<String> fotos;

  /// La hoja a mano desde la que se viene.
  final int? aMano;

  @override
  State<PantallaColocar> createState() => PantallaColocarState();
}

enum _Gesto { nada, mover, esquina }

class PantallaColocarState extends State<PantallaColocar> {
  Apunte get _a => widget.apunte;
  Apuntes get _n => widget.abridor.ajustes.apuntes;
  late final _vistas = FotosVistas(_n.rutaFoto)..addListener(_pinta);

  HojasNota? _base;
  Documento? _doc;
  final _hojas = <int, ui.Image>{};
  Directory? _tmp;
  int _vez = 0;
  Object? _fallo;
  int hoja = 0;
  String? elegida;
  final _antes = <Map<String, FotoPuesta>>[];

  _Gesto _gesto = _Gesto.nada;
  int _esquina = 0;
  Rect _desde = Rect.zero;
  Offset _inicio = Offset.zero;
  Rect _sitio = Rect.zero;

  void _pinta() => mounted ? setState(() {}) : null;

  @override
  void initState() {
    super.initState();
    unawaited(_preparar(primera: true));
  }

  @override
  void dispose() {
    _vistas.dispose();
    _soltar(_doc, _hojas.values.toList());
    unawaited(colaPdf.hacer(() async => _tmp?.delete(recursive: true)).then((_) {}, onError: (_) {}));
    super.dispose();
  }

  void _soltar(Documento? d, List<ui.Image> l) {
    d?.cerrar();
    for (final i in l) {
      i.dispose();
    }
  }

  /// Las hojas sin las fotos ya colocadas. Se rehacen si cambia cuáles van entre el texto: lo demás se mueve.
  Future<void> _preparar({bool primera = false}) async {
    final v = ++_vez;
    try {
      final d = await Directory('${(_tmp ??= await Directory.systemTemp.createTemp('hoja')).path}${Platform.pathSeparator}$v').create();
      if (primera && widget.fotos.isNotEmpty) {
        // De primeras, en medio de la hoja y una un poco más abajo que otra.
        for (final (i, f) in widget.fotos.indexed) {
          await _vistas.leer(f);
          _a.puestas[f] = FotoPuesta(widget.aMano != null || _a.sinTexto && _a.tinta.isNotEmpty, widget.aMano ?? 0, _medio(f, i * 0.04), true);
        }
        _n.cambiar(_a, null, true);
      }
      final b = await hojasDeNota(_a, _n, d), doc = await Documento.abrir([b.ruta]);
      if (!mounted || v != _vez) return doc.cerrar();
      final viejo = _doc, fotos = _hojas.values.toList();
      setState(() {
        _base = b;
        _doc = doc;
        _hojas.clear();
        _fallo = null;
        if (primera && widget.fotos.isNotEmpty) {
          elegida = widget.fotos.last;
          hoja = b.hojaDe(_a.puestas[elegida]!);
        } else if (primera && widget.aMano != null) {
          hoja = b.texto + math.min(widget.aMano!, b.mano - 1);
        }
        hoja = hoja.clamp(0, doc.paginas - 1);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _soltar(viejo, fotos));
      await _dibujar();
    } catch (e) {
      if (mounted && v == _vez) setState(() => _fallo = e);
    }
  }

  Future<void> _dibujar() async {
    final d = _doc, h = hoja;
    if (d == null || _hojas.containsKey(h)) return;
    final z = d.tamano(h), i = await d.dibujar(h, Offset.zero & z, 1400, (1400 * z.height / z.width).round());
    if (!mounted || d != _doc || _hojas.containsKey(h)) return i.dispose();
    setState(() => _hojas[h] = i);
  }

  /// Ancho entre alto de la hoja, de la que se ve o de la que se verá.
  double get _forma {
    final z = _doc?.tamano(hoja);
    if (z != null) return z.width / z.height;
    return widget.aMano != null && _a.papel.tumbada ? 297 / 210 : 210 / 297;
  }

  /// En el medio de la hoja, sin deformar.
  Rect _medio(String f, double baja) {
    final i = _vistas[f], r = i == null ? 1.0 : i.width / i.height;
    var w = 0.5, h = w * _forma / r;
    if (h > 0.5) (w, h) = (w * 0.5 / h, 0.5);
    return Rect.fromCenter(center: Offset(0.5, 0.45 + baja), width: w, height: h);
  }

  void _cambia(VoidCallback f) {
    _antes.add({..._a.puestas});
    _n.cambiar(_a, f, true);
    setState(() {});
  }

  void _deshacer() {
    final x = _antes.removeLast(), libres = _libres;
    _n.cambiar(_a, () => _a.puestas
      ..clear()
      ..addAll({for (final e in x.entries) if (_a.fotos.contains(e.key)) e.key: e.value}), true);
    setState(() {});
    if (libres != _libres) unawaited(_preparar());
  }

  String get _libres => [for (final f in _a.fotos) if (!_a.puestas.containsKey(f)) f].join('|');

  FotoPuesta _aqui(Rect en, bool delante) {
    final b = _base!, mano = hoja >= b.texto;
    return FotoPuesta(mano, mano ? hoja - b.texto : hoja, en, delante);
  }

  Future<void> _tocar(String f) async {
    final p = _a.puestas[f], b = _base;
    if (b == null) return;
    setState(() {
      elegida = f;
      if (p != null) hoja = b.hojaDe(p);
    });
    unawaited(_dibujar());
  }

  /// [delante] null: otra vez entre el texto.
  Future<void> _poner(bool? delante) async {
    final f = elegida;
    if (f == null || _base == null) return;
    final p = _a.puestas[f];
    if (delante == null) {
      if (p == null) return;
      _cambia(() => _a.puestas.remove(f));
      return _preparar();
    }
    if (p != null) return _cambia(() => _a.puestas[f] = FotoPuesta(p.mano, p.hoja, p.en, delante));
    await _vistas.leer(f);
    if (!mounted) return;
    _cambia(() => _a.puestas[f] = _aqui(_medio(f, 0), delante));
    await _preparar();
  }

  void _ir(int d) {
    setState(() => hoja = (hoja + d).clamp(0, _doc!.paginas - 1));
    unawaited(_dibujar());
  }

  /// Las de esta hoja, en el orden en que se pintan.
  List<(String, FotoPuesta)> get _deAqui {
    final b = _base;
    if (b == null) return const [];
    final l = [for (final f in _a.fotos) if (_a.puestas[f] case final p? when b.hojaDe(p) == hoja) (f, p)];
    return [...l.where((x) => !x.$2.delante), ...l.where((x) => x.$2.delante)];
  }

  Rect _enPantalla(Rect r) => Rect.fromLTRB(_sitio.left + r.left * _sitio.width, _sitio.top + r.top * _sitio.height, _sitio.left + r.right * _sitio.width, _sitio.top + r.bottom * _sitio.height);

  void _empieza(ScaleStartDetails d) {
    _gesto = _Gesto.nada;
    _inicio = d.localFocalPoint;
    final l = _deAqui, suya = l.where((x) => x.$1 == elegida).firstOrNull;
    if (suya != null) {
      final r = _enPantalla(suya.$2.en);
      final e = [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight];
      for (var i = 0; i < 4; i++) {
        if ((e[i] - _inicio).distance >= 26) continue;
        _gesto = _Gesto.esquina;
        _esquina = i;
      }
      if (_gesto == _Gesto.nada && (r.contains(_inicio) || d.pointerCount > 1)) _gesto = _Gesto.mover;
    }
    if (_gesto == _Gesto.nada) {
      final x = l.reversed.where((x) => _enPantalla(x.$2.en).contains(_inicio)).firstOrNull;
      if (x == null) return;
      setState(() => elegida = x.$1);
      _gesto = _Gesto.mover;
    }
    _desde = _a.puestas[elegida]!.en;
    _antes.add({..._a.puestas});
  }

  void _mueve(ScaleUpdateDetails d) {
    if (_gesto == _Gesto.nada) return;
    final p = _a.puestas[elegida]!, m = Offset((d.localFocalPoint.dx - _inicio.dx) / _sitio.width, (d.localFocalPoint.dy - _inicio.dy) / _sitio.height);
    Rect r;
    if (_gesto == _Gesto.esquina) {
      // La esquina contraria no se mueve, y la foto no se deforma.
      final derecha = _esquina.isOdd, abajo = _esquina > 1;
      final x = (_desde.width + (derecha ? m.dx : -m.dx)) / _desde.width, y = (_desde.height + (abajo ? m.dy : -m.dy)) / _desde.height;
      final k = _justo((x + y) / 2), w = _desde.width * k, h = _desde.height * k;
      r = Rect.fromLTWH(derecha ? _desde.left : _desde.right - w, abajo ? _desde.top : _desde.bottom - h, w, h);
    } else {
      final k = _justo(d.scale);
      r = Rect.fromCenter(center: _desde.center + m, width: _desde.width * k, height: _desde.height * k);
    }
    // Que no se pierda fuera de la hoja.
    final c = Offset(r.center.dx.clamp(0, 1), r.center.dy.clamp(0, 1));
    setState(() => _a.puestas[elegida!] = FotoPuesta(p.mano, p.hoja, r.shift(c - r.center), p.delante));
  }

  double _justo(double k) => k.clamp(0.06 / math.min(_desde.width, _desde.height), math.max(1.0, 1 / math.max(_desde.width, _desde.height)));

  void _acaba(ScaleEndDetails d) {
    if (_gesto == _Gesto.nada) return;
    _gesto = _Gesto.nada;
    if (_a.puestas[elegida]?.en == _desde) {
      _antes.removeLast();
    } else {
      _n.cambiar(_a, null, true);
    }
    setState(() {});
  }

  Widget _lienzo() => LayoutBuilder(builder: (context, z) {
        final f = _forma, w = math.min(z.maxWidth - 24, (z.maxHeight - 16) * f);
        _sitio = Rect.fromCenter(center: z.biggest.center(Offset.zero), width: math.max(10, w), height: math.max(10, w) / f);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: _empieza,
          onScaleUpdate: _mueve,
          onScaleEnd: _acaba,
          child: CustomPaint(size: z.biggest, painter: _PintorHoja(this, Theme.of(context).colorScheme.primary)),
        );
      });

  Widget _mandos() {
    final t = Theme.of(context), b = _base, f = elegida, p = f == null ? null : _a.puestas[f], si = f != null && b != null;
    Widget cual(String x, bool puesto, bool? v, IconData i) => ChoiceChip(
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
        avatar: Icon(i, size: 18),
        label: Text(x),
        selected: si && puesto,
        onSelected: si ? (_) => unawaited(_poner(v)) : null);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        IconButton(tooltip: 'Hoja anterior', onPressed: hoja > 0 ? () => _ir(-1) : null, icon: const Icon(Icons.chevron_left)),
        Text(b == null ? '' : 'Hoja ${hoja + 1} de ${_doc!.paginas}', style: t.textTheme.bodyMedium),
        IconButton(tooltip: 'Hoja siguiente', onPressed: b != null && hoja < _doc!.paginas - 1 ? () => _ir(1) : null, icon: const Icon(Icons.chevron_right)),
        if (p != null && b != null && b.hojaDe(p) != hoja)
          TextButton(onPressed: () => _cambia(() => _a.puestas[f!] = _aqui(p.en, p.delante)), child: const Text('Traer la foto aquí')),
      ]),
      SizedBox(
        height: 64,
        child: ListView(scrollDirection: Axis.horizontal, shrinkWrap: true, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
          for (final (i, x) in _a.fotos.indexed)
            Padding(
              key: ValueKey(x),
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
              child: Tooltip(
                message: 'Foto ${i + 1}',
                child: InkWell(
                  onTap: () => unawaited(_tocar(x)),
                  child: Container(
                    width: 60,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8), border: Border.all(width: 2.5, color: x == f ? t.colorScheme.primary : t.colorScheme.outlineVariant)),
                    child: ClipRRect(borderRadius: BorderRadius.circular(4), child: FotoNota(_n.rutaFoto(x))),
                  ),
                ),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 4),
      Text(f == null ? 'Toca una foto y elige dónde va.' : p == null ? 'Elige delante o detrás para moverla.' : 'Arrástrala. Por las esquinas cambia de tamaño.',
          textAlign: TextAlign.center, style: t.textTheme.bodySmall),
      const SizedBox(height: 4),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Wrap(alignment: WrapAlignment.center, spacing: 6, children: [
          cual('Delante', p?.delante ?? false, true, Icons.flip_to_front),
          cual('Detrás', p != null && !p.delante, false, Icons.flip_to_back),
          cual(_a.sinTexto ? 'En hoja aparte' : 'Después del texto', p == null, null, Icons.wrap_text),
        ]),
      ),
      const SizedBox(height: 6),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      backgroundColor: t.colorScheme.surfaceContainerHighest,
      appBar: AppBar(
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        leading: const BackButton(),
        title: const FittedBox(fit: BoxFit.scaleDown, child: Text('Las fotos en la hoja')),
        actions: [IconButton(tooltip: 'Deshacer', icon: const Icon(Icons.undo), onPressed: _antes.isEmpty ? null : _deshacer), const SizedBox(width: 4)],
      ),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, z) {
          final hojas = _fallo != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('No se ha podido preparar la hoja. ${motivo(_fallo!)}', textAlign: TextAlign.center)))
              : _base == null
                  ? const Center(child: CircularProgressIndicator())
                  : ClipRect(child: _lienzo());
          return z.maxWidth > z.maxHeight
              ? Row(children: [Expanded(child: hojas), SizedBox(width: 300, child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: SizedBox(width: 300, child: _mandos()))))])
              : Column(children: [Expanded(child: hojas), _mandos()]);
        }),
      ),
    );
  }
}

class _PintorHoja extends CustomPainter {
  _PintorHoja(this.s, this.color);
  final PantallaColocarState s;
  final Color color;

  @override
  void paint(Canvas c, Size z) {
    final h = s._sitio, l = s._deAqui;
    c
      ..drawShadow(Path()..addRect(h), Colors.black, 4, false)
      ..drawRect(h, Paint()..color = Colors.white)
      ..save()
      ..clipRect(h);
    void fotos(bool delante) {
      for (final (f, p) in l) {
        if (p.delante == delante) pintarFoto(c, s._vistas[f], s._enPantalla(p.en));
      }
    }

    fotos(false);
    if (s._hojas[s.hoja] case final i?) {
      // Lo blanco de la hoja deja ver lo de detrás.
      c.drawImageRect(
          i,
          Offset.zero & Size(i.width.toDouble(), i.height.toDouble()),
          h,
          Paint()
            ..filterQuality = FilterQuality.medium
            ..blendMode = BlendMode.multiply);
    }
    fotos(true);
    c.restore();
    final suya = l.where((x) => x.$1 == s.elegida).firstOrNull;
    if (suya == null) return;
    final r = s._enPantalla(suya.$2.en), linea = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    c.drawRect(r, linea);
    for (final p in [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight]) {
      c
        ..drawCircle(p, 9, Paint()..color = Colors.white)
        ..drawCircle(p, 9, linea..strokeWidth = 3);
    }
  }

  @override
  bool shouldRepaint(_PintorHoja o) => true;
}
