import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'abridor.dart';
import 'ajustes.dart';
import 'archivos.dart';
import 'colecciones.dart' show pedirTexto;
import 'dibujo.dart';
import 'documento.dart';
import 'hojas.dart';
import 'movible.dart';
import 'notas_pdf.dart';

/// Lo que se imprime. [pdf] lo da con las hojas y los márgenes originales, con o sin lo anotado.
class ParaImprimir {
  const ParaImprimir(this.nombre, this.pdf, {this.hayNotas = false, this.foto = false, this.pagina = 0, this.originales = const {}});
  final String nombre;
  final Future<String> Function(bool notas) pdf;
  final bool hayNotas, foto;

  /// La que se estaba viendo.
  final int pagina;

  /// Los archivos sobre los que no se puede guardar.
  final Set<String> originales;
}

enum _Cuales { todas, esta, algunas }

/// Vista previa y opciones para imprimir o guardar en PDF, todo a la vista.
class PantallaImprimir extends StatefulWidget {
  const PantallaImprimir({super.key, required this.que, required this.archivos, required this.ajustes});
  final ParaImprimir que;
  final Archivos archivos;
  final Ajustes ajustes;

  @override
  State<PantallaImprimir> createState() => PantallaImprimirState();
}

class PantallaImprimirState extends State<PantallaImprimir> {
  ParaImprimir get _que => widget.que;
  late Impresion _o = () {
    final g = widget.ajustes.impresion;
    return widget.archivos.puedeImprimir ? g : g.con(aPdf: true);
  }();

  /// Con y sin anotaciones. Se abren al hacer falta.
  final _docs = <bool, Documento>{};
  final _rutas = <bool, String>{};
  Object? _fallo;
  bool _abriendo = false, _ocupado = false, _compartido = false;
  var _cuales = _Cuales.todas;
  List<int> _algunas = const [];
  String _escritas = '';
  int _cara = 0;
  Directory? _tmp;
  int _hechos = 0;
  final _fotos = <(bool, int), Future<ui.Image>>{};
  late final _hojas = PageController();

  bool get _conNotas => _que.hayNotas && _o.notas;
  Documento? get _doc => _docs[_conNotas];

  @override
  void initState() {
    super.initState();
    unawaited(_abrir());
  }

  @override
  void dispose() {
    _hojas.dispose();
    for (final d in _docs.values) {
      d.cerrar();
    }
    for (final f in _fotos.values) {
      unawaited(f.then((i) => i.dispose(), onError: (_) {}));
    }
    // Quien lo ha recibido puede estar leyéndolo todavía: ya lo quitará el sistema con la caché.
    if (!_compartido) unawaited(colaPdf.hacer(() async => _tmp?.delete(recursive: true)).then((_) {}, onError: (_) {}));
    super.dispose();
  }

  Future<void> _abrir() async {
    final n = _conNotas;
    if (_docs[n] != null || _abriendo) return;
    _abriendo = true;
    try {
      final r = await _que.pdf(n), d = await Documento.abrir([r]);
      if (!mounted) return d.cerrar();
      setState(() {
        _rutas[n] = r;
        _docs[n] = d;
        _fallo = null;
      });
    } catch (e) {
      if (mounted) setState(() => _fallo = e);
    } finally {
      _abriendo = false;
    }
    if (mounted && _fallo == null && _doc == null) await _abrir();
  }

  List<int> _paginas(Documento d) => switch (_cuales) {
        _Cuales.todas => [for (var i = 0; i < d.paginas; i++) i],
        _Cuales.esta => [_que.pagina.clamp(0, d.paginas - 1)],
        _Cuales.algunas => _algunas,
      };

  List<Cara> _caras(Documento d, {Size? papel}) =>
      repartir([for (var i = 0; i < d.paginas; i++) d.tamano(i)], _paginas(d), _o, foto: _que.foto, papel: papel);

  void _poner(Impresion o) {
    setState(() => _o = o);
    widget.ajustes.impresion = widget.archivos.puedeImprimir ? o : o.con(aPdf: widget.ajustes.impresion.aPdf);
    unawaited(_abrir());
  }

  Future<ui.Image> _foto(int p) => _fotos[(_conNotas, p)] ??= () {
        final d = _doc!, t = d.tamano(p), w = math.min(900, (t.width * 1.6).round());
        // Solo las últimas: una colección puede tener cientos.
        if (_fotos.length > 12) {
          final k = _fotos.keys.first;
          unawaited(_fotos.remove(k)!.then((i) => Timer(const Duration(seconds: 2), i.dispose), onError: (_) {}));
        }
        return d.dibujar(p, Offset.zero & t, w, math.max(1, (w * t.height / t.width).round()));
      }();

  String get _limpio => _que.nombre.replaceAll(RegExp(r'[/\\:*?"<>|]'), '-').trim();

  Future<String> _componer(List<Cara> caras) async {
    final d = _tmp ??= await Directory.systemTemp.createTemp('atril');
    // Cada una en su carpeta: el nombre es el que verá quien lo reciba.
    final c = await Directory('${d.path}${Platform.pathSeparator}${++_hechos}').create();
    final s = '${c.path}${Platform.pathSeparator}${_limpio.isEmpty ? 'Partitura' : _limpio}.pdf';
    await componerHojas(_rutas[_conNotas]!, s, caras, color: _o.color);
    return s;
  }

  /// Sobre la vista previa, sin tapar los botones.
  void _aviso(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(12, 0, _lado ? 392 : 12, 40),
        content: Text(t),
      ));
  }

  bool _lado = false;

  Future<void> _hacer(String que, Future<void> Function(Documento d) f) async {
    final d = _doc;
    if (d == null || _ocupado) return;
    setState(() => _ocupado = true);
    try {
      await f(d);
    } catch (e) {
      _aviso('$que. ${motivo(e)}');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<bool> _mandar(Documento d, List<Cara> Function(List<Cara>) tanda) async {
    final caras = tanda(_caras(d)), ruta = await _componer(caras);
    return widget.archivos.imprimir(
      Trabajo(ruta, _que.nombre,
          caras: caras.length, papel: _o.papel.name, hoja: caras.first.hoja, color: _o.color, doble: _o.caras == Caras.automatica),
      (papel) async {
        final l = tanda(_caras(d, papel: papel));
        return (await _componer(l), l.length);
      },
    );
  }

  Future<void> _imprimir() => _hacer('No se ha podido imprimir', (d) async {
        final n = _caras(d).length;
        if (_o.caras != Caras.mano || n < 2) {
          await _mandar(d, (l) => l);
          return;
        }
        if (!await _mandar(d, (l) => aMano(l).$1) || !mounted) return;
        final alReves = await _darLaVuelta((n + 1) ~/ 2, n.isOdd);
        if (alReves == null) return;
        await _mandar(d, (l) => aMano(l, alReves: alReves).$2);
      });

  /// Entre las dos tandas. null si se deja ahí.
  Future<bool?> _darLaVuelta(int hojas, bool impar) {
    var alReves = false;
    return dialogo<bool>(
      context: context,
      barrierDismissible: false,
      builder: (d) => StatefulBuilder(
        builder: (d, pon) => AlertDialog(
          title: const Text('Ahora, la otra cara'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('1. Espera a que salgan ${hojas == 1 ? 'la hoja' : 'las $hojas hojas'}.\n'
                '2. Vuelve a ponerlas en la bandeja, con lo impreso hacia el lado contrario.\n'
                '3. Pulsa «Imprimir la otra cara».'),
            const SizedBox(height: 8),
            Text('Cada impresora las coge de una manera. La primera vez, prueba con dos hojas.', style: Theme.of(d).textTheme.bodySmall),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Empezar por la última hoja'),
              subtitle: const Text('Si las caras no han casado al probar.'),
              value: alReves,
              onChanged: (v) => pon(() => alReves = v!),
            ),
            if (impar && !alReves) Text('La última hoja no tiene otra cara: apártala antes.', style: Theme.of(d).textTheme.bodySmall),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Dejarlo así')),
            FilledButton(onPressed: () => Navigator.pop(d, alReves), child: const Text('Imprimir la otra cara')),
          ],
        ),
      ),
    );
  }

  Future<void> _guardar() => _hacer('No se ha podido guardar', (d) async {
        final s = await _componer(_caras(d));
        final e = await widget.archivos.elegirDestino('${_limpio.isEmpty ? 'Partitura' : _limpio}.pdf', desde: widget.ajustes.anotadas?.id);
        if (e == null) return;
        if (_que.originales.any((x) => mismoArchivo(x, e.id))) {
          throw const FormatException('Ese es el archivo de la partitura, y no se puede cambiar. Elige otro nombre u otro sitio.');
        }
        await widget.archivos.sobrescribir(s, e.id);
        _aviso('Guardado como «${e.nombre}»');
      });

  Future<void> _compartir() => _hacer('No se ha podido compartir', (d) async {
        _compartido = true;
        await widget.archivos.enviar([await _componer(_caras(d))]);
      });

  Future<void> _elegirPaginas(_Cuales c) async {
    if (c != _Cuales.algunas) return setState(() => _cuales = c);
    final d = _doc;
    if (d == null) return;
    var s = _escritas;
    while (mounted) {
      final x = await pedirTexto(context, 'Qué páginas',
          inicial: s, ayuda: 'De la 1 a la ${d.paginas}. Por ejemplo: 1-3, 5');
      if (x == null) return;
      try {
        final l = leerPaginas(x, d.paginas);
        return setState(() {
          _algunas = l;
          _escritas = x;
          _cuales = c;
        });
      } on FormatException catch (e) {
        s = x;
        _aviso(e.message);
      }
    }
  }

  Future<void> _elegirTamano(Tamano t) async {
    if (t != Tamano.medida) return _poner(_o.con(tamano: t));
    final x = await pedirTexto(context, 'Tanto por ciento', inicial: '${_o.ciento}', ayuda: 'De ${Impresion.menor} a ${Impresion.mayor}. El 100 es el tamaño real.');
    final n = int.tryParse((x ?? '').replaceAll('%', '').trim());
    if (n != null) _poner(_o.con(tamano: t, ciento: n));
  }

  // ---- La pantalla ----------------------------------------------------------

  Widget _campo<T>(String titulo, String valor, List<(T, String, String)> l, T actual, ValueChanged<T>? alElegir) {
    final t = Theme.of(context), c = t.colorScheme, no = alElegir == null;
    final dentro = Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
          color: c.surfaceContainerLow, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.outlineVariant)),
      child: Row(children: [
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.labelSmall?.copyWith(color: c.onSurfaceVariant)),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(valor, maxLines: 1, style: t.textTheme.titleSmall)),
          ]),
        ),
        if (!no) Icon(Icons.arrow_drop_down, color: c.onSurfaceVariant),
      ]),
    );
    return Expanded(
      child: no
          ? Opacity(opacity: 0.5, child: dentro)
          : BotonMenu<T>(
              tooltip: titulo,
              onSelected: alElegir,
              itemBuilder: (_) => [
                for (final (v, n, ayuda) in l)
                  CheckedPopupMenuItem(
                    value: v,
                    height: ayuda.isEmpty ? 44 : 54,
                    checked: v == actual,
                    child: ayuda.isEmpty
                        ? Text(n)
                        : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                            Text(n),
                            Text(ayuda, style: t.textTheme.bodySmall),
                          ]),
                  ),
              ],
              child: dentro,
            ),
    );
  }

  Widget _opciones(List<Cara> caras) {
    final o = _o, imprime = widget.archivos.puedeImprimir, d = _doc;
    final doble = o.porCara != PorCara.una, comoOriginal = o.elPapel == TipoPapel.original && !doble;
    Widget fila(Widget a, Widget b) =>
        Padding(padding: const EdgeInsets.only(top: 6), child: Row(children: [a, const SizedBox(width: 6), b]));
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (imprime)
        SegmentedButton<bool>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: const [
            ButtonSegment(value: false, icon: Dibujo('printer', tamano: 20), label: Text('Impresora')),
            ButtonSegment(value: true, icon: Dibujo('closed_book', tamano: 20), label: Text('PDF')),
          ],
          selected: {o.aPdf},
          onSelectionChanged: (s) => _poner(_o.con(aPdf: s.first)),
        ),
      fila(
        _campo('Páginas', switch (_cuales) {
          _Cuales.todas => d == null ? 'Todas' : 'Todas (${d.paginas})',
          _Cuales.esta => 'La ${_que.pagina + 1}',
          _Cuales.algunas => _escritas,
        }, [
          (_Cuales.todas, 'Todas', ''),
          (_Cuales.esta, 'Solo la ${_que.pagina + 1}, la que estabas viendo', ''),
          (_Cuales.algunas, 'Elegir cuáles…', ''),
        ], _cuales, _elegirPaginas),
        _campo('En cada cara', o.porCara.nombre, [for (final x in PorCara.values) (x, x.nombre, x.ayuda)], o.porCara,
            // Un cuadernillo por una sola cara no se puede doblar.
            (x) => _poner(_o.con(porCara: x, caras: x == PorCara.cuadernillo && _o.caras == Caras.una ? Caras.automatica : null))),
      ),
      fila(
        _campo('Papel', o.elPapel.nombre, [
          for (final x in TipoPapel.values)
            if (o.aPdf || x != TipoPapel.original)
              (x, x == TipoPapel.original ? x.nombre : '${x.nombre} · ${_mm(x.ancho)} × ${_mm(x.alto)} mm', ''),
        ], o.elPapel, (x) => _poner(_o.con(papel: x))),
        _campo('Orientación', o.sentido.nombre, [for (final x in Sentido.values) (x, x.nombre, '')], o.sentido,
            comoOriginal ? null : (Sentido x) => _poner(_o.con(sentido: x))),
      ),
      fila(
        _campo(
            'Tamaño',
            comoOriginal || o.tamano == Tamano.medida ? '${comoOriginal ? 100 : o.ciento} %' : doble ? Tamano.ajustar.nombre : o.tamano.nombre,
            [
              for (final x in Tamano.values)
                if (!_que.foto || x == Tamano.ajustar || x == Tamano.medida) (x, x == Tamano.medida ? '${x.nombre}…' : x.nombre, x.ayuda),
            ],
            o.tamano,
            comoOriginal || doble ? null : _elegirTamano),
        _campo('Color', o.color ? 'Color' : 'Blanco y negro', const [(true, 'Color', ''), (false, 'Blanco y negro', '')], o.color,
            (x) => _poner(_o.con(color: x))),
      ),
      fila(
        _campo('Hojas', o.aPdf ? 'No hace falta' : o.caras.nombre, [for (final x in Caras.values) (x, x.nombre, x.ayuda)], o.caras,
            o.aPdf ? null : (Caras x) => _poner(_o.con(caras: x))),
        _campo('Mis anotaciones', !_que.hayNotas ? 'No hay' : o.notas ? 'Con ellas' : 'Sin ellas',
            const [(true, 'Con mis anotaciones', ''), (false, 'Solo la partitura', '')], o.notas, _que.hayNotas ? (bool x) => _poner(_o.con(notas: x)) : null),
      ),
      const SizedBox(height: 8),
      Row(children: [
        if (!o.aPdf)
          Expanded(
            child: FilledButton.icon(
                onPressed: caras.isEmpty || _ocupado ? null : _imprimir,
                icon: const Icon(Icons.print_outlined),
                label: Text('Imprimir ${_cuantas(caras.length)}')),
          )
        else ...[
          Expanded(
            child: FilledButton.icon(
                onPressed: caras.isEmpty || _ocupado ? null : _guardar, icon: const Icon(Icons.save_as), label: const Text('Guardar…')),
          ),
          if (widget.archivos.puedeCompartir) ...[
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                  onPressed: caras.isEmpty || _ocupado ? null : _compartir, icon: const Icon(Icons.share), label: const Text('Compartir…')),
            ),
          ],
        ],
      ]),
    ]);
  }

  static String _mm(double x) => x == x.roundToDouble() ? '${x.round()}' : '$x'.replaceAll('.', ',');

  String _cuantas(int caras) {
    final n = _o.caras == Caras.una ? caras : (caras + 1) ~/ 2;
    return n == 1 ? '1 hoja' : '$n hojas';
  }

  Widget _previa(List<Cara> caras) {
    final t = Theme.of(context);
    if (_fallo != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('No se ha podido preparar. ${motivo(_fallo!)}', textAlign: TextAlign.center)));
    }
    if (caras.isEmpty) return const Center(child: CircularProgressIndicator());
    final i = _cara.clamp(0, caras.length - 1);
    void ir(int d) => _hojas.animateToPage(i + d, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    final dos = !_o.aPdf && _o.caras != Caras.una;
    return Column(children: [
      Expanded(
        child: PageView.builder(
          controller: _hojas,
          itemCount: caras.length,
          onPageChanged: (x) => setState(() => _cara = x),
          itemBuilder: (_, n) => Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
            child: _Previa(caras[n], _foto, _conNotas, gris: !_o.color, borde: _o.aPdf ? 0 : bordeImpresora),
          ),
        ),
      ),
      SizedBox(
        height: 36,
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(
              tooltip: 'Anterior', visualDensity: VisualDensity.compact, onPressed: i > 0 ? () => ir(-1) : null, icon: const Icon(Icons.chevron_left)),
          Text(dos ? 'Hoja ${i ~/ 2 + 1} de ${(caras.length + 1) ~/ 2}, ${i.isEven ? 'delante' : 'detrás'}' : '${i + 1} de ${caras.length}',
              style: t.textTheme.bodyMedium),
          IconButton(
              tooltip: 'Siguiente',
              visualDensity: VisualDensity.compact,
              onPressed: i < caras.length - 1 ? () => ir(1) : null,
              icon: const Icon(Icons.chevron_right)),
        ]),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), d = _doc, caras = d == null ? const <Cara>[] : _caras(d);
    return LayoutBuilder(builder: (context, z) {
          final lado = _lado = z.maxWidth >= 600 && z.maxWidth > z.maxHeight || z.maxWidth >= 900;
          final titulo = Row(children: [
            const BackButton(),
            const Dibujo('printer', tamano: 24),
            const SizedBox(width: 8),
            Expanded(
              child: Text(_que.nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleMedium),
            ),
            if (_ocupado || d == null && _fallo == null)
              const Padding(padding: EdgeInsets.all(12), child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))),
          ]);
          final fondo = ColoredBox(color: t.colorScheme.surfaceContainerHighest, child: _previa(caras));
          // Con letra muy grande podría no caber: antes que cortarse, se encoge.
          final opciones = Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.topCenter,
              child: SizedBox(width: lado ? 356 : math.min(z.maxWidth - 24, 560), child: _opciones(caras)),
            ),
          );
          return Scaffold(
            // Como pie, los avisos salen por encima.
            bottomNavigationBar: lado ? null : SafeArea(top: false, child: opciones),
            body: SafeArea(
              child: lado
                  ? Row(children: [
                      Expanded(child: fondo),
                      SizedBox(width: 380, child: Column(children: [titulo, Flexible(child: opciones)])),
                    ])
                  : Column(children: [titulo, Expanded(child: fondo)]),
            ),
          );
    });
  }
}

/// Una cara como va a salir. La raya de puntos es hasta donde llega la impresora.
class _Previa extends StatelessWidget {
  const _Previa(this.cara, this.foto, this.notas, {required this.gris, required this.borde});
  final Cara cara;
  final Future<ui.Image> Function(int pagina) foto;
  final bool notas, gris;
  final double borde;

  static const _gris = ColorFilter.matrix([0.3, 0.59, 0.11, 0, 0, 0.3, 0.59, 0.11, 0, 0, 0.3, 0.59, 0.11, 0, 0, 0, 0, 0, 1, 0]);

  @override
  Widget build(BuildContext context) => Center(
        child: AspectRatio(
          aspectRatio: cara.hoja.width / cara.hoja.height,
          child: LayoutBuilder(builder: (context, z) {
            final k = z.maxWidth / cara.hoja.width;
            Widget paginas = Stack(children: [
              for (final p in cara.puestas)
                Positioned.fromRect(
                  rect: Rect.fromLTRB(p.sitio.left * k, p.sitio.top * k, p.sitio.right * k, p.sitio.bottom * k),
                  child: RotatedBox(
                    quarterTurns: p.girada ? 1 : 0,
                    child: FutureBuilder<ui.Image>(
                      key: ValueKey((p.pagina, notas)),
                      future: foto(p.pagina),
                      builder: (_, s) => s.data == null
                          ? const SizedBox.expand()
                          : RawImage(image: s.data, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
                    ),
                  ),
                ),
            ]);
            if (gris) paginas = ColorFiltered(colorFilter: _gris, child: paginas);
            return DecoratedBox(
              decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(blurRadius: 6, color: Colors.black38)]),
              child: ClipRect(
                child: CustomPaint(foregroundPainter: borde == 0 ? null : _Borde(borde * k), child: paginas),
              ),
            );
          }),
        ),
      );
}

class _Borde extends CustomPainter {
  _Borde(this.b);
  final double b;

  @override
  void paint(Canvas c, Size z) {
    final p = Paint()
      ..color = const Color(0x662196f3)
      ..strokeWidth = 1;
    for (var x = b; x < z.width - b; x += 6) {
      for (final y in [b, z.height - b]) {
        c.drawLine(Offset(x, y), Offset(math.min(x + 3, z.width - b), y), p);
      }
    }
    for (var y = b; y < z.height - b; y += 6) {
      for (final x in [b, z.width - b]) {
        c.drawLine(Offset(x, y), Offset(x, math.min(y + 3, z.height - b)), p);
      }
    }
  }

  @override
  bool shouldRepaint(_Borde o) => o.b != b;
}
