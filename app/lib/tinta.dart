// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'barra.dart';
import 'apuntes.dart';
import 'dibujo.dart';
import 'fotos_nota.dart' show FotosVistas, pintarFoto;
import 'movible.dart';
import 'panel_utiles.dart' show elegirColor;
import 'pintores.dart';
import 'trazos.dart';
import 'utiles.dart' show fosforito;
import 'vista.dart' show Encaje;

const _uno = Encaje(Rect.fromLTWH(0, 0, 1, 1), Rect.fromLTWH(0, 0, 1, 1));

/// Hasta dónde llega lo escrito, hacia abajo.
double fondoTinta(Iterable<Trazo> l) => l.fold(0, (y, t) => math.max(y, t.limites.bottom + t.grosor));

/// Las hojas que ocupa lo escrito.
int hojasTinta(PapelMano p, Iterable<Trazo> l) => math.max(1, (fondoTinta(l) / p.alto).ceil());

/// Las líneas de la pauta en una hoja, siempre enteras.
List<(Offset, Offset)> lineasPapel(PapelMano p) {
  final w = p.ancho, h = p.alto, v = switch (p.tamano) { TamanoPauta.normal => 1.0, TamanoPauta.grande => 1.3, TamanoPauta.enorme => 1.7 };
  (Offset, Offset) raya(double y, [double m = 0]) => (Offset(m, y), Offset(w - m, y));
  return switch (p.tipo) {
    PapelNota.liso => const [],
    PapelNota.rayas => [for (var y = 64 * v; y < h - 20; y += 32 * v) raya(y)],
    PapelNota.cuadros => [
        for (var y = 24 * v; y < h; y += 24 * v) raya(y),
        for (var x = 24 * v; x < w; x += 24 * v) (Offset(x, 0), Offset(x, h)),
      ],
    final x => () {
        // Entre pauta y pauta, sitio para las líneas adicionales y la letra.
        final hueco = x.hueco * p.tamano.veces, alto = (x.lineas - 1) * hueco, entre = math.max(48.0, hueco * 4.5), sitio = h - 90;
        final caben = math.max(1, ((sitio + entre) / (alto + entre)).floor()), paso = caben == 1 ? 0.0 : (sitio - alto) / (caben - 1);
        return [
          for (var k = 0; k < caben; k++)
            for (var i = 0; i < x.lineas; i++) raya(45 + k * paso + i * hueco, 24),
        ];
      }(),
  };
}

/// La pauta y lo escrito, en unidades de la hoja. [escala]: a la que se ve, para que las líneas no se queden en nada.
void pintarTinta(Canvas c, Rect zona, PapelMano papel, Iterable<Trazo> l, double escala) {
  final p = Paint()
    ..color = papel.tipo.color
    ..strokeWidth = math.max(1, math.min(3, 1.4 / escala));
  final lineas = lineasPapel(papel);
  for (var h = math.max(0, (zona.top / papel.alto).floor()); h * papel.alto < zona.bottom; h++) {
    final d = Offset(0, h * papel.alto);
    for (final (a, b) in lineas) {
      if (b.dy + d.dy >= zona.top && a.dy + d.dy <= zona.bottom) c.drawLine(a + d, b + d, p);
    }
  }
  for (final t in l) {
    PintorTrazos.pintar(c, t, _uno, 1);
  }
}

/// Lo escrito a mano, para verlo en una tarjeta o dentro de la nota.
class VistaTinta extends StatelessWidget {
  const VistaTinta(this.a, {super.key, this.alto = 170});
  final Apunte a;

  /// Lo más que ocupa; lo demás no se ve.
  final double alto;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, z) {
        final e = z.maxWidth / a.papel.ancho;
        return Semantics(
          label: 'Escrito a mano',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: CustomPaint(size: Size(z.maxWidth, math.min(alto, (fondoTinta(a.tinta) + 14) * e)), painter: _Quieta(a.papel, List.of(a.tinta))),
          ),
        );
      });
}

class _Quieta extends CustomPainter {
  _Quieta(this.papel, this.l);
  final PapelMano papel;
  final List<Trazo> l;

  @override
  void paint(Canvas c, Size z) {
    final e = z.width / papel.ancho;
    c
      ..drawRect(Offset.zero & z, Paint()..color = Colors.white)
      ..clipRect(Offset.zero & z)
      ..scale(e);
    pintarTinta(c, Rect.fromLTWH(0, 0, papel.ancho, z.height / e), papel, l, e);
  }

  @override
  bool shouldRepaint(_Quieta o) => o.papel != papel || o.l.length != l.length || [for (var i = 0; i < l.length; i++) i].any((i) => !identical(l[i], o.l[i]));
}

/// Lo escrito a mano como imagen, para mandarlo.
Future<String> imagenTinta(Apunte a, Directory donde) async {
  final alto = fondoTinta(a.tinta) + 24, ancho = a.papel.ancho;
  // Lo larguísimo, más pequeño: hay un tope para una imagen.
  final e = math.min(2.5, 12000 / alto);
  final g = ui.PictureRecorder(), c = Canvas(g)..scale(e);
  c.drawRect(Rect.fromLTWH(0, 0, ancho, alto), Paint()..color = Colors.white);
  pintarTinta(c, Rect.fromLTWH(0, 0, ancho, alto), a.papel, a.tinta, e);
  final p = g.endRecording(), i = await p.toImage((ancho * e).round(), (alto * e).ceil());
  p.dispose();
  final d = await i.toByteData(format: ui.ImageByteFormat.png);
  i.dispose();
  final n = a.nombre.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ').trim();
  final f = File('${donde.path}${Platform.pathSeparator}${n.isEmpty ? 'Nota' : n.length > 60 ? n.substring(0, 60).trim() : n}.png');
  await f.writeAsBytes(d!.buffer.asUint8List(), flush: true);
  return f.path;
}

enum _Util { lapiz, marcador, goma }

/// La hoja para escribir a mano en una nota. Crece hacia abajo según se llena, y se guarda sola.
class PantallaTinta extends StatefulWidget {
  const PantallaTinta({super.key, required this.apuntes, required this.apunte, this.conTexto, this.imprimir, this.compartir, this.alFoto, this.alColocar});

  /// Añadir fotos a la hoja, contando solo las escritas a mano, y moverlas.
  final Future<void> Function(BuildContext boton, int hoja)? alFoto;
  final Future<void> Function(int hoja)? alColocar;
  final VoidCallback? imprimir, compartir;
  final Apuntes apuntes;
  final Apunte apunte;

  /// Pasa a la nota, para ponerle título, texto… null si se ha venido de ella.
  final VoidCallback? conTexto;

  @override
  State<PantallaTinta> createState() => PantallaTintaState();
}

class PantallaTintaState extends State<PantallaTinta> {
  Apunte get _a => widget.apunte;
  Apuntes get _n => widget.apuntes;
  late final _l = Anotaciones(_a.tinta);
  final _capa = ValueNotifier(0), _vivo = ValueNotifier(0);
  _Util _util = _Util.lapiz;

  /// En cuanto se ve un lápiz de verdad, el dedo solo mueve la hoja: así la mano apoyada no pinta.
  static bool hayLapiz = false;
  bool? _dedo;
  bool get _dedoEscribe => _dedo ?? !hayLapiz;

  Trazo? _trazo;
  int? _puntero;
  bool _borra = false;
  Offset? _goma;
  final _cortes = <Trazo, List<Trazo>>{};
  final _dedos = <int, Offset>{};

  double _z = 1;
  Offset _d = Offset.zero;
  Size _hueco = Size.zero;

  /// De unidades de la hoja a la pantalla. De pie, en una pantalla ancha no se hace enorme.
  double get _e => math.min(_hueco.width, _papel.tumbada ? 1600 : 1000) / _papel.ancho * _z;
  PapelMano get _papel => _a.papel;
  /// Siempre queda una hoja en blanco detrás de lo escrito.
  int get _hojas => math.max(_a.tinta.isEmpty ? 1 : hojasTinta(_papel, _a.tinta) + 1, [for (final f in _a.fotos) if (_a.puestas[f] case final p? when p.mano) p.hoja + 1].fold(0, math.max));

  late final _fotos = FotosVistas(_n.rutaFoto)..addListener(() => _capa.value++);

  /// La que se está viendo.
  int get _hojaVista => ((_hueco.height / 2 - _d.dy) / _e / _papel.alto).floor().clamp(0, _hojas - 1);

  Future<void> _conFoto(Future<void> Function() f) async {
    await f();
    if (!mounted) return;
    _capa.value++;
    setState(() {});
  }
  double get _alto => _hojas * _papel.alto;

  void _limitar() {
    final ancho = _papel.ancho * _e;
    _d = Offset(
      ancho <= _hueco.width ? (_hueco.width - ancho) / 2 : _d.dx.clamp(_hueco.width - ancho, 0),
      _alto * _e <= _hueco.height ? 0 : _d.dy.clamp(_hueco.height - _alto * _e, 0),
    );
  }

  Offset _enHoja(Offset p) => (p - _d) / _e;

  @override
  void initState() {
    super.initState();
    _l.alCambiar = (_, _) {
      _n.cambiar(_a, () => _a.tinta = _l.todos, true);
      _capa.value++;
      if (mounted) setState(() {});
    };
  }

  @override
  void dispose() {
    final a = _a, n = _n;
    if (a.vacio && n.todos.contains(a) && a.tirado == null) scheduleMicrotask(() => n.borrar([a]));
    _fotos.dispose();
    _capa.dispose();
    _vivo.dispose();
    super.dispose();
  }

  static bool _esLapiz(PointerDeviceKind k) => k == PointerDeviceKind.stylus || k == PointerDeviceKind.invertedStylus;
  double _presion(PointerEvent e) =>
      !_esLapiz(e.kind) || e.pressureMax <= e.pressureMin ? 0.5 : ((e.pressure - e.pressureMin) / (e.pressureMax - e.pressureMin)).clamp(0.0, 1.0);

  void _baja(PointerDownEvent e) {
    final lapiz = _esLapiz(e.kind);
    if (lapiz && !hayLapiz) setState(() => hayLapiz = true);
    if (lapiz) _dedos.clear();
    if (e.kind == PointerDeviceKind.touch) {
      if (_puntero != null && !_dedos.containsKey(_puntero)) return; // la mano, mientras escribe el lápiz
      _dedos[e.pointer] = e.localPosition;
      // Con dos dedos se mueve y se amplía: lo que había empezado el primero no vale.
      if (_dedos.length > 1 || !_dedoEscribe) return _soltar();
    } else if (!lapiz && !(e.kind == PointerDeviceKind.mouse && e.buttons & kPrimaryMouseButton != 0)) {
      return;
    }
    if (_puntero != null) _soltar();
    _puntero = e.pointer;
    _borra = _util == _Util.goma || e.kind == PointerDeviceKind.invertedStylus || lapiz && e.buttons & ~kPrimaryButton != 0;
    if (_borra) return _borrar(e.localPosition);
    final marca = _util == _Util.marcador;
    _trazo = Trazo(pagina: 0, color: marca ? fosforito(_n.pluma.marcador) : _n.pluma.color, grosor: marca ? _n.pluma.grosor * 6 : _n.pluma.grosor, marcador: marca)
      ..anadir(_enHoja(e.localPosition), _presion(e));
    _vivo.value++;
  }

  void _soltar() {
    _trazo = null;
    _puntero = null;
    _goma = null;
    _cortes.clear();
    _vivo.value++;
    _capa.value++;
  }

  void _mueve(PointerMoveEvent e) {
    if (e.pointer == _puntero) {
      if (_dedos.containsKey(e.pointer)) _dedos[e.pointer] = e.localPosition;
      if (!_borra && _esLapiz(e.kind) && e.buttons & ~kPrimaryButton != 0) {
        _trazo = null;
        _borra = true;
        _vivo.value++;
      }
      if (_borra) return _borrar(e.localPosition);
      final t = _trazo, p = _enHoja(e.localPosition);
      if (t == null || (p - t.puntos.last).distance * _e < 1.2) return;
      t.anadir(p, _presion(e));
      _vivo.value++;
      return;
    }
    final antes = _dedos[e.pointer];
    if (antes == null) return;
    if (_dedos.length == 1) {
      _dedos[e.pointer] = e.localPosition;
      setState(() {
        _d += e.localPosition - antes;
        _limitar();
      });
    } else {
      final otro = _dedos.entries.firstWhere((x) => x.key != e.pointer).value;
      final c0 = (antes + otro) / 2, c1 = (e.localPosition + otro) / 2, d0 = (antes - otro).distance, d1 = (e.localPosition - otro).distance;
      _dedos[e.pointer] = e.localPosition;
      setState(() => _ampliar(d0 < 1 ? 1 : d1 / d0, c0, c1));
    }
  }

  void _ampliar(double por, Offset de, Offset a) {
    final p = _enHoja(de);
    _z = (_z * por).clamp(1.0, 5.0);
    _d = a - p * _e;
    _limitar();
  }

  void _sube(PointerEvent e) {
    _dedos.remove(e.pointer);
    if (e.pointer != _puntero) return;
    final t = _trazo;
    if (e is! PointerCancelEvent) {
      if (_borra) {
        if (_cortes.isNotEmpty) _l.cambiarVarios(_cortes.keys.toList(), [for (final x in _cortes.values) ...x]);
      } else if (t != null) {
        _l.poner(t);
      }
    }
    _soltar();
  }

  void _borrar(Offset donde) {
    final a = _goma ?? donde, d = donde - a;
    for (var i = 1, n = math.max(1, (d.distance / 5).ceil()); i <= n; i++) {
      final p = _enHoja(a + d * (i / n)), radio = _n.pluma.gomaFina ? 6.0 : 10.0;
      for (final t in _l.todos) {
        final queda = <Trazo>[];
        var cambia = false;
        for (final v in _cortes[t] ?? [t]) {
          final r = _n.pluma.gomaFina ? v.recortar(p, radio + v.grosor * _e / 2, _e, _e) : v.toca(p, radio + v.grosor * _e / 2, _e, _e) ? const <Trazo>[] : null;
          cambia |= r != null;
          queda.addAll(r ?? [v]);
        }
        if (cambia) _cortes[t] = queda;
      }
    }
    _goma = donde;
    _capa.value++;
  }

  Iterable<Trazo> get _vistos => _cortes.isEmpty ? _l.todos : [for (final t in _l.todos) ...?(_cortes.containsKey(t) ? _cortes[t] : [t])];

  Future<void> _limpiar() async {
    if (await confirmar(context, '¿Borrar todo lo escrito a mano?', 'Mientras no salgas de la hoja, se puede deshacer.', 'Borrar')) _l.quitar(_l.todos);
  }

  static const colores = [
    (Color(0xff1c1b1f), 'Negro'), (Color(0xff1565c0), 'Azul'), (Color(0xffd32f2f), 'Rojo'), (Color(0xff2e7d32), 'Verde'), (Color(0xff7b1fa2), 'Morado'), //
  ];
  static const fosforitos = [
    (Color(0xffffeb3b), 'Amarillo'), (Color(0xff69f0ae), 'Verde'), (Color(0xffff80ab), 'Rosa'), (Color(0xff40e0ff), 'Azul'), (Color(0xffffb74d), 'Naranja'), //
  ];
  static const grosores = [(1.4, 'Fino'), (2.4, 'Normal'), (4.0, 'Grueso'), (7.0, 'Muy grueso')];

  void _usar(_Util u) => setState(() => _util = u);

  Future<void> _opciones(BuildContext b, _Util u) async {
    _usar(u);
    final r = b.findRenderObject()! as RenderBox, p = _n.pluma;
    Widget fila(Widget i, String x, bool si) => Row(children: [i, const SizedBox(width: 12), Expanded(child: Text(x)), const SizedBox(width: 8), Marca(si)]);
    final f = await desplegar<VoidCallback>(context, r.localToGlobal(Offset.zero) & r.size, [
      if (u == _Util.goma) ...[
        PopupMenuItem(height: 44, value: () => p.gomaFina = false, child: fila(const Icon(Icons.gesture), 'El trazo entero', !p.gomaFina)),
        PopupMenuItem(height: 44, value: () => p.gomaFina = true, child: fila(const Icon(Icons.blur_on), 'Solo por donde pasa', p.gomaFina)),
        PopupMenuItem(height: 44, enabled: !_l.vacia, value: () => unawaited(_limpiar()), child: fila(const Icon(Icons.delete_sweep_outlined), 'Borrar todo…', false)),
      ] else
        for (final (g, x) in grosores) PopupMenuItem(height: 44, value: () => p.grosor = g, child: fila(_Punto(p.color, 4 + g * 2.4), x, p.grosor == g)),
      if (u != _Util.goma)
        PopupMenuItem(
          enabled: false,
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: SizedBox(
            width: 250,
            child: StatefulBuilder(builder: (c, pon) => Row(children: [
                  Expanded(
                    child: Barra(nombre: 'Grosor', texto: (v) => v.toStringAsFixed(1).replaceAll('.', ','), valor: p.grosor, min: 0.4, max: 12, paso: 0.2, alCambiar: (v) => pon(() => p.grosor = v), alSoltar: (_) => _n.plumaCambiada()),
                  ),
                  SizedBox(width: 34, child: Text(p.grosor.toStringAsFixed(1).replaceAll('.', ','), textAlign: TextAlign.end, style: TextStyle(color: Theme.of(c).colorScheme.onSurface))),
                ])),
          ),
        ),
    ]);
    if (mounted) setState(() {});
    if (f == null || !mounted) return;
    f();
    _n.plumaCambiada();
    setState(() {});
  }

  Future<void> _elegirPapel(BuildContext b) async {
    final r = b.findRenderObject()! as RenderBox, p = _papel;
    Widget fila(IconData i, String x, bool si) => Row(children: [Icon(i), const SizedBox(width: 12), Expanded(child: Text(x)), const SizedBox(width: 8), Marca(si)]);
    final n = await desplegar<PapelMano>(context, r.localToGlobal(Offset.zero) & r.size, [
      for (final x in PapelNota.values) PopupMenuItem(height: 42, value: p.con(tipo: x), child: fila(x.icono, x.nombre, p.tipo == x)),
      PopupMenuItem(height: 42, value: p.con(tumbada: false), child: fila(Icons.crop_portrait, 'DIN A4 de pie', !p.tumbada)),
      PopupMenuItem(height: 42, value: p.con(tumbada: true), child: fila(Icons.crop_landscape, 'DIN A4 tumbada', p.tumbada)),
      for (final x in TamanoPauta.values)
        PopupMenuItem(
            height: 42,
            enabled: p.tipo != PapelNota.liso,
            value: p.con(tamano: x),
            child: fila(const [Icons.density_small, Icons.density_medium, Icons.density_large][x.index], x.nombre, p.tamano == x)),
    ]);
    if (n == null || !mounted || n.tipo == p.tipo && n.tamano == p.tamano && n.tumbada == p.tumbada) return;
    if (!_l.vacia &&
        !await confirmar(context, '¿Cambiar el papel?',
            n.tumbada != p.tumbada ? 'Lo escrito se queda, pero cambia de sitio en las hojas y puede no coincidir con las líneas.' : 'Lo escrito no se mueve, y puede no coincidir con las líneas nuevas.', 'Cambiar')) {
      return;
    }
    if (!mounted) return;
    _a.papel = _n.pluma.papel = n;
    // Lo de una hoja tumbada, más pequeño para que quepa de pie.
    final ancho = _l.todos.fold(0.0, (x, t) => math.max(x, t.limites.right));
    if (ancho > n.ancho) {
      final e = (n.ancho - 8) / ancho;
      _l.cambiarVarios(_l.todos, [for (final t in _l.todos) t.copia(grosor: t.grosor * e, mover: (o) => o * e)]);
    }
    if (!_l.vacia) _n.cambiar(_a);
    _n.plumaCambiada();
    _z = 1;
    _d = Offset.zero;
    _capa.value++;
    setState(() {});
  }

  Widget _boton(IconData i, String x, _Util u) => Builder(
        builder: (b) => GestureDetector(
          onLongPress: () => unawaited(_opciones(b, u)),
          onSecondaryTap: () => unawaited(_opciones(b, u)),
          child: IconButton(
            tooltip: x,
            isSelected: _util == u,
            style: ButtonStyle(backgroundColor: WidgetStatePropertyAll(_util == u ? Theme.of(context).colorScheme.secondaryContainer : null)),
            icon: Icon(i),
            // Otra vez en la que está puesta: sus opciones.
            onPressed: () => _util == u ? unawaited(_opciones(b, u)) : _usar(u),
          ),
        ),
      );

  Widget _color(Color c, String x, bool si, VoidCallback f, {Widget? dentro}) => Semantics(
        button: true,
        selected: si,
        child: Tooltip(
          message: x,
          child: InkResponse(
            radius: 24,
            onTap: f,
            child: SizedBox(
              width: 40,
              height: 44,
              child: Center(
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                      color: c, shape: BoxShape.circle, border: Border.all(width: si ? 4 : 1, color: si ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.outline)),
                  child: dentro,
                ),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), p = _n.pluma, marca = _util == _Util.marcador, puesto = marca ? p.marcador : p.color, l = marca ? fosforitos : colores;
    void poner(Color c) => setState(() {
          if (_util == _Util.goma) _util = _Util.lapiz;
          marca ? p.marcador = c : p.color = c;
          _n.plumaCambiada();
        });
    final suyo = l.every((x) => x.$1.toARGB32() != puesto.toARGB32());
    return Scaffold(
      backgroundColor: t.colorScheme.surfaceContainerHighest,
      appBar: AppBar(
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        leading: const BackButton(),
        title: _a.titulo.trim().isEmpty ? const FittedBox(fit: BoxFit.scaleDown, child: Text('A mano')) : Text(_a.titulo.trim(), overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(tooltip: 'Deshacer', icon: const Icon(Icons.undo), onPressed: _l.puedeDeshacer ? _l.deshacer : null),
          IconButton(tooltip: 'Rehacer', icon: const Icon(Icons.redo), onPressed: _l.puedeRehacer ? _l.rehacer : null),
          if (widget.conTexto != null) IconButton(tooltip: 'Título, texto y opciones', icon: const Icon(Icons.edit_note), onPressed: widget.conTexto),
          BotonMenu<VoidCallback>(
            tooltip: 'Más opciones',
            onSelected: (f) => f(),
            itemBuilder: (_) => [
              if (widget.imprimir case final f?) PopupMenuItem(height: 44, enabled: !_l.vacia, value: f, child: const Row(children: [Dibujo('printer'), SizedBox(width: 12), Expanded(child: Text('Imprimir o guardar en PDF…'))])),
              if (widget.compartir case final f?) PopupMenuItem(height: 44, enabled: !_l.vacia, value: f, child: const Row(children: [Dibujo('outbox_tray'), SizedBox(width: 12), Expanded(child: Text('Compartir…'))])),
              if (widget.alColocar case final f?) PopupMenuItem(height: 44, enabled: _a.fotos.isNotEmpty, value: () => unawaited(_conFoto(() => f(_hojaVista))), child: const Row(children: [Icon(Icons.photo_size_select_large), SizedBox(width: 12), Expanded(child: Text('Mover las fotos'))])),
              PopupMenuItem(
                  height: 44,
                  value: () => setState(() => _dedo = !_dedoEscribe),
                  child: Row(children: [const Icon(Icons.touch_app_outlined), const SizedBox(width: 12), const Expanded(child: Text('Escribir con el dedo')), const SizedBox(width: 8), Marca(_dedoEscribe)])),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 6),
          child: Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              _boton(Icons.edit, 'Lápiz', _Util.lapiz),
              _boton(Icons.border_color, 'Fosforito', _Util.marcador),
              _boton(Icons.cleaning_services_outlined, 'Goma', _Util.goma),
              Builder(builder: (b) => Tooltip(
                      message: 'Papel: pautas, tamaño y hoja tumbada',
                      child: TextButton.icon(
                          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
                          icon: Icon(_papel.tipo.icono),
                          label: const Text('Papel'),
                          onPressed: () => unawaited(_elegirPapel(b))))),
              if (widget.alFoto case final f?)
                Builder(builder: (b) => IconButton(tooltip: 'Añadir una foto', icon: const Icon(Icons.add_a_photo_outlined), onPressed: () => unawaited(_conFoto(() => f(b, _hojaVista))))),
            ]),
            Row(mainAxisSize: MainAxisSize.min, children: [
              for (final (c, x) in l) _color(c, x, c.toARGB32() == puesto.toARGB32(), () => poner(c)),
              _color(suyo ? puesto : t.colorScheme.surface, 'Otro color…', suyo, () async {
                final c = await elegirColor(context, puesto);
                if (c != null && mounted) poner(c);
              }, dentro: suyo ? null : const Icon(Icons.colorize, size: 18)),
            ]),
          ]),
        ),
      ),
      body: LayoutBuilder(builder: (context, z) {
        _hueco = z.biggest;
        _limitar();
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _baja,
          onPointerMove: _mueve,
          onPointerUp: _sube,
          onPointerCancel: _sube,
          onPointerSignal: (e) {
            if (e is! PointerScrollEvent) return;
            setState(() {
              if (HardwareKeyboard.instance.isControlPressed) {
                _ampliar(e.scrollDelta.dy > 0 ? 1 / 1.15 : 1.15, e.localPosition, e.localPosition);
              } else {
                _d -= e.scrollDelta;
                _limitar();
              }
            });
          },
          child: ClipRect(
            child: Stack(fit: StackFit.expand, children: [
              RepaintBoundary(child: CustomPaint(painter: _Hoja(this, _capa, false))),
              RepaintBoundary(child: CustomPaint(painter: _Hoja(this, _vivo, true))),
              if (_l.vacia && _a.vacio)
                IgnorePointer(
                  child: Center(
                    child: Text(_dedoEscribe ? 'Escribe con el lápiz o con el dedo.\nCon dos dedos se mueve la hoja.' : 'Escribe con el lápiz.\nCon el dedo se mueve la hoja.',
                        textAlign: TextAlign.center, style: const TextStyle(color: Color(0xff757575))),
                  ),
                ),
            ]),
          ),
        );
      }),
    );
  }
}

class _Punto extends StatelessWidget {
  const _Punto(this.c, this.d);
  final Color c;
  final double d;
  @override
  Widget build(BuildContext context) => SizedBox(
      width: 24, height: 24, child: Center(child: Container(width: d, height: d, decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(width: 0.5, color: Colors.grey)))));
}

class _Hoja extends CustomPainter {
  _Hoja(this.s, Listenable r, this.vivo) : super(repaint: r);
  final PantallaTintaState s;
  final bool vivo;

  @override
  void paint(Canvas c, Size z) {
    final e = s._e, ancho = s._papel.ancho, hoja = Rect.fromLTWH(0, 0, ancho, s._alto);
    c
      ..translate(s._d.dx, s._d.dy)
      ..scale(e)
      ..clipRect(hoja);
    if (vivo) {
      if (s._trazo case final t?) PintorTrazos.pintar(c, t, _uno, 1);
      return;
    }
    c.drawRect(hoja, Paint()..color = Colors.white);
    final zona = Rect.fromLTWH(0, -s._d.dy / e, ancho, z.height / e);
    void fotos(bool delante) {
      for (final f in s._a.fotos) {
        final p = s._a.puestas[f];
        if (p == null || !p.mano || p.delante != delante) continue;
        final h = s._papel.alto;
        pintarFoto(c, s._fotos[f], Rect.fromLTWH(p.en.left * ancho, (p.hoja + p.en.top) * h, p.en.width * ancho, p.en.height * h));
      }
    }

    fotos(false);
    pintarTinta(c, zona, s._a.papel, s._vistos.where((t) => t.limites.inflate(t.grosor + 2).overlaps(zona)), e);
    fotos(true);
    // Dónde acaba cada DIN A4.
    for (var h = 1; h < s._hojas; h++) {
      final y = h * s._papel.alto;
      if (y < zona.top || y > zona.bottom + 20) continue;
      c.drawLine(
          Offset(0, y),
          Offset(ancho, y),
          Paint()
            ..color = const Color(0xff5f6b7a)
            ..strokeWidth = 2 / e);
      final t = TextPainter(text: TextSpan(text: 'Hoja ${h + 1}', style: TextStyle(color: const Color(0xff5f6b7a), fontSize: 11 / e, fontFamily: 'Roboto')), textDirection: TextDirection.ltr)..layout();
      t.paint(c, Offset(ancho - t.width - 6 / e, y + 3 / e));
      t.dispose();
    }
  }

  @override
  bool shouldRepaint(_Hoja o) => true;
}
