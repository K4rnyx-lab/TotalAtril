// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'barra.dart';
import 'abridor.dart';
import 'ajustes.dart';
import 'archivos.dart';
import 'campo.dart';
import 'colecciones.dart' show pedirTexto;
import 'dibujo.dart';
import 'fotos_nota.dart' show Ampliable;
import 'documento.dart';
import 'hojas.dart';
import 'ipp.dart';
import 'elegir_impresora.dart';
import 'movible.dart';
import 'notas_pdf.dart';
import 'raster.dart';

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
  const PantallaImprimir({super.key, required this.que, required this.archivos, required this.ajustes, this.buscador = BuscadorImpresoras.new});
  final BuscadorImpresoras Function() buscador;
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
  final _fotos = <(bool, int, bool), Future<ui.Image>>{};

  /// La cara que se ve, ampliada: entonces se dibuja con más detalle y no se pasa de hoja al moverla.
  bool _ampliada = false;
  late final _hojas = PageController();
  late final _impresora = LaImpresora(widget.ajustes, widget.buscador);
  int _copias = 1;

  /// Lo que se le está mandando a la impresora, y por dónde va.
  ConexionImpresora? _mandando;
  bool _parado = false;
  Future<void>? _parando;
  String _fase = '';
  double? _avance;

  bool get _conNotas => _que.hayNotas && _o.notas;
  Documento? get _doc => _docs[_conNotas];

  @override
  void initState() {
    super.initState();
    unawaited(_abrir());
    if (widget.archivos.puedeImprimir && !_o.aPdf) _impresora.empezar();
  }

  @override
  void dispose() {
    // Lo que ya le ha llegado, sale: solo se deja de preguntar.
    _parado = true;
    _mandando?.cerrar();
    _impresora.dispose();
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
    if (!o.aPdf) _impresora.empezar();
  }

  Future<ui.Image> _foto(int p, {bool grande = false}) => _fotos[(_conNotas, p, grande)] ??= () {
        final d = _doc!, t = d.tamano(p), w = grande ? 2600 : math.min(900, (t.width * 1.6).round());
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
    if (_impresora.directa) return _directa(ruta, caras);
    return widget.archivos.imprimir(
      Trabajo(ruta, _que.nombre,
          caras: caras.length, papel: _o.papel.name, hoja: caras.first.hoja, color: _o.color, doble: _o.caras.sola, corto: _o.caras.porElCorto(caras.first.hoja)),
      (papel) async {
        final l = tanda(_caras(d, papel: papel));
        return (await _componer(l), l.length);
      },
    );
  }

  void _va(String fase, [double? avance]) {
    if (!mounted || _parado) return;
    setState(() {
      _fase = fase;
      _avance = avance;
    });
  }

  /// Derecho a la impresora de la red. false si se ha parado.
  Future<bool> _directa(String ruta, List<Cara> caras) async {
    final papel = _o.papel, doble = _o.caras.sola && caras.length > 1, corto = _o.caras.porElCorto(caras.first.hoja), copias = _copias;
    _parado = false;
    _parando = null;
    ScaffoldMessenger.of(context).clearSnackBars();
    _va('Hablando con la impresora…');
    try {
      final (i, s) = await _impresora.ahora();
      final f = s.formato!;
      if (!s.conPapel(papel.medida)) throw FalloImpresora('${i.nombre} no puede con papel ${papel.nombre}. Elige otro.');
      if (doble && !s.dobleCara) throw FalloImpresora('${i.nombre} no imprime sola por las dos caras. En «Hojas», elige a mano.');
      final color = _o.color && s.color;
      var archivo = File(ruta);
      if (f != FormatoImpresion.pdf) {
        final d = await Documento.abrir([ruta]);
        archivo = File('$ruta.hojas');
        try {
          await escribirRaster(
              d,
              archivo.path,
              ComoRaster(f, s.ppp, papel.puntos,
                  color: color && s.puedeRgb || !s.puedeGris, doble: doble, corto: corto, detras: s.detras, medida: papel.medida),
              gris: !color,
              va: (p) => _va('Preparando ${p + 1} de ${caras.length}…', p / caras.length),
              parar: () => _parado);
        } finally {
          d.cerrar();
        }
      }
      // Si no sabe repetir, se le manda las veces que haga falta.
      final deUna = s.copias >= copias;
      var visto = true;
      for (var k = 0; k < (deUna ? 1 : copias); k++) {
        final c = _mandando = ConexionImpresora(i);
        try {
          await c.mandar(s, PedidoImpresion(_que.nombre, papel.medida, color: color, doble: doble, corto: corto, copias: deUna ? copias : 1), f,
              archivo, va: (x) => _va('Mandando…', x));
          visto = await c.seguir(_va);
        } finally {
          _mandando = null;
          // Que le dé tiempo a llegar a la orden de parar.
          await _parando;
          c.cerrar();
        }
        if (_parado) throw ImpresionParada();
      }
      _aviso(visto ? 'Impreso en ${i.nombre}' : 'Mandado a ${i.nombre}');
      return true;
    } on ImpresionParada {
      _aviso('Se ha parado la impresión. Lo que ya estaba en marcha puede salir.');
      return false;
    } finally {
      if (mounted) setState(() => _fase = '');
    }
  }

  void _parar() {
    setState(() {
      _parado = true;
      _fase = 'Parando…';
      _avance = null;
    });
    _parando = _mandando?.parar();
  }

  Future<void> _elegirCopias(int n) async {
    if (n > 0) return setState(() => _copias = n);
    final x = await pedirTexto(context, 'Cuántas copias', inicial: '$_copias', ayuda: 'De 1 a 99');
    final c = int.tryParse((x ?? '').trim());
    if (c != null && mounted) setState(() => _copias = c.clamp(1, 99));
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

  static int? _iguales(Margenes4 m) => m.izquierda == m.arriba && m.arriba == m.derecha && m.derecha == m.abajo ? m.arriba : null;
  static String _dicho(Margenes4 m) => switch (_iguales(m)) { 0 => 'Sin margen', final n? => '$n mm', _ => '${m.arriba} · ${m.derecha} · ${m.abajo} · ${m.izquierda} mm' };

  Future<void> _elegirMargenes(int n) async {
    if (n >= 0) return _poner(_o.con(margenes: (izquierda: n, arriba: n, derecha: n, abajo: n)));
    final antes = _o, caras = _caras(_doc!), cual = _cara.clamp(0, caras.length - 1);
    final si = await dialogo<bool>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, pon) {
        final m = _o.margenes, caras = _caras(_doc!), cara = caras[cual.clamp(0, caras.length - 1)];
        void a(Margenes4 x) {
          _poner(_o.con(margenes: x));
          pon(() {});
        }

        final previa = _Previa(cara, _foto, _conNotas, gris: !_o.color, borde: _o.aPdf ? 0 : bordeImpresora, margenes: recuadros(cara.hoja, _o), grande: false);
        final barras = Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (t, v, f) in [
            ('Todos', _iguales(m), (int x) => (izquierda: x, arriba: x, derecha: x, abajo: x)),
            ('Arriba', m.arriba, (int x) => (izquierda: m.izquierda, arriba: x, derecha: m.derecha, abajo: m.abajo)),
            ('Abajo', m.abajo, (int x) => (izquierda: m.izquierda, arriba: m.arriba, derecha: m.derecha, abajo: x)),
            ('Izquierda', m.izquierda, (int x) => (izquierda: x, arriba: m.arriba, derecha: m.derecha, abajo: m.abajo)),
            ('Derecha', m.derecha, (int x) => (izquierda: m.izquierda, arriba: m.arriba, derecha: x, abajo: m.abajo)),
          ])
            Row(children: [
              SizedBox(width: 66, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(t))),
              Expanded(
                child: Barra(
                  nombre: t,
                  texto: (x) => '${x.round()} mm',
                  valor: (v ?? [m.arriba, m.abajo, m.izquierda, m.derecha].reduce(math.min)).toDouble(),
                  max: Impresion.mayorMargen.toDouble(),
                  paso: 1,
                  alCambiar: (x) => a(f(x.round())),
                ),
              ),
              SizedBox(width: 46, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: Text(v == null ? '–' : '$v mm'))),
            ]),
        ]);
        final z = MediaQuery.sizeOf(d), baja = z.height < 480;
        return AlertDialog(
          title: const Text('Márgenes'),
          titlePadding: EdgeInsets.fromLTRB(20, baja ? 8 : 20, 20, 0),
          contentPadding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          content: SizedBox(
            width: baja ? 640 : 440,
            child: baja
                ? Row(children: [SizedBox(width: 150, height: 190, child: previa), const SizedBox(width: 12), Expanded(child: barras)])
                : Column(mainAxisSize: MainAxisSize.min, children: [SizedBox(height: (z.height - 400).clamp(130, 420), child: previa), const SizedBox(height: 12), barras]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Aceptar')),
          ],
        );
      }),
    );
    if (si != true && mounted) _poner(_o.con(margenes: antes.margenes));
  }

  // ---- La pantalla ----------------------------------------------------------

  Widget _campo<T>(String titulo, String valor, List<(T, String, String)> l, T actual, ValueChanged<T>? alElegir) =>
      Expanded(child: Campo<T>(titulo, valor, l, actual, alElegir));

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
          onSelectionChanged: _fase.isEmpty ? (s) => _poner(_o.con(aPdf: s.first)) : null,
        ),
      if (imprime)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(children: [
            Expanded(flex: 5, child: CampoImpresora(_impresora, apagado: o.aPdf || _ocupado)),
            const SizedBox(width: 6),
            Expanded(
              flex: 2,
              child: ListenableBuilder(
                listenable: _impresora,
                // La ventana del sistema tiene las suyas.
                builder: (_, _) {
                  final si = !o.aPdf && _impresora.directa;
                  return Campo<int>('Copias', si ? '$_copias' : '–', [for (final n in const [1, 2, 3, 4, 5, 6, 8, 10]) (n, '$n', ''), (0, 'Otra cantidad…', '')], _copias,
                      si ? _elegirCopias : null);
                },
              ),
            ),
          ]),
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
            comoOriginal || !doble && o.tamano == Tamano.medida ? '${comoOriginal ? 100 : o.ciento} %' : doble && o.tamano != Tamano.rellenar ? Tamano.ajustar.nombre : o.tamano.nombre,
            [
              for (final x in Tamano.values)
                if (x == Tamano.ajustar || x == Tamano.rellenar || !doble && (!_que.foto || x == Tamano.medida)) (x, x == Tamano.medida ? '${x.nombre}…' : x.nombre, x.ayuda),
            ],
            o.tamano,
            comoOriginal ? null : _elegirTamano),
        _campo('Color', o.color ? 'Color' : 'Blanco y negro', const [(true, 'Color', ''), (false, 'Blanco y negro', '')], o.color,
            (x) => _poner(_o.con(color: x))),
      ),
      fila(
        _campo('Hojas', o.aPdf ? 'No hace falta' : o.caras.nombre, [for (final x in Caras.values) (x, x.nombre, x.ayuda)], o.caras,
            o.aPdf ? null : (Caras x) => _poner(_o.con(caras: x))),
        _campo('Mis anotaciones', !_que.hayNotas ? 'No hay' : o.notas ? 'Con ellas' : 'Sin ellas',
            const [(true, 'Con mis anotaciones', ''), (false, 'Solo la partitura', '')], o.notas, _que.hayNotas ? (bool x) => _poner(_o.con(notas: x)) : null),
      ),
      fila(
        _campo<int>('Márgenes', !o.admiteMargenes ? 'No hacen falta' : _dicho(o.margenes), [
          for (final n in const [0, 5, 10, 15, 20]) (n, n == 0 ? 'Sin margen' : '$n mm por cada lado', n == 0 && !o.aPdf ? 'La impresora deja unos milímetros.' : ''),
          (-1, 'Elegir cada lado…', ''),
        ], _iguales(o.margenes) ?? -1, o.admiteMargenes ? _elegirMargenes : null),
        _campo('Número en cada página', o.numerar.nombre, [for (final x in Numerar.values) (x, x.nombre, x.ayuda)], o.numerar,
            (x) => _poner(_o.con(numerar: x))),
      ),
      const SizedBox(height: 8),
      Row(children: [
        if (_fase.isNotEmpty) ...[
          Expanded(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              FittedBox(fit: BoxFit.scaleDown, child: Text(_fase, maxLines: 1)),
              const SizedBox(height: 6),
              LinearProgressIndicator(value: _avance),
            ]),
          ),
          const SizedBox(width: 10),
          OutlinedButton.icon(onPressed: _parado ? null : _parar, icon: const Icon(Icons.stop), label: const Text('Parar')),
        ] else if (!o.aPdf)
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
          physics: _ampliada ? const NeverScrollableScrollPhysics() : null,
          itemCount: caras.length,
          onPageChanged: (x) => setState(() {
            _cara = x;
            _ampliada = false;
          }),
          itemBuilder: (_, n) => Ampliable(
            key: ValueKey(n),
            alAmpliar: (si) => si == _ampliada ? null : setState(() => _ampliada = si),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
              child: _Previa(caras[n], _foto, _conNotas, gris: !_o.color, borde: _o.aPdf ? 0 : bordeImpresora, margenes: recuadros(caras[n].hoja, _o), grande: _ampliada && n == _cara),
            ),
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
  const _Previa(this.cara, this.foto, this.notas, {required this.gris, required this.borde, required this.margenes, required this.grande});
  final Cara cara;
  final Future<ui.Image> Function(int pagina, {bool grande}) foto;
  final bool notas, gris, grande;
  final double borde;

  /// Lo que dejan dentro los márgenes elegidos.
  final List<Rect> margenes;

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
                    child: Stack(fit: StackFit.expand, children: [
                      // Debajo sigue la de siempre: la grande tarda un poco.
                      for (final g in [false, if (grande) true])
                        FutureBuilder<ui.Image>(
                          key: ValueKey((p.pagina, notas, g)),
                          future: foto(p.pagina, grande: g),
                          builder: (_, s) => s.data == null
                              ? const SizedBox.expand()
                              : RawImage(image: s.data, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
                        ),
                    ]),
                  ),
                ),
            ]);
            if (cara.numeros.isNotEmpty) {
              paginas = Stack(fit: StackFit.expand, children: [paginas, CustomPaint(painter: _Numeros(cara, k))]);
            }
            if (gris) paginas = ColorFiltered(colorFilter: _gris, child: paginas);
            return DecoratedBox(
              decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(blurRadius: 6, color: Colors.black38)]),
              child: ClipRect(
                child: CustomPaint(foregroundPainter: _Borde([if (borde > 0) (Offset.zero & z.biggest).deflate(borde * k)], [for (final r in margenes) Rect.fromLTRB(r.left * k, r.top * k, r.right * k, r.bottom * k)]), child: paginas),
              ),
            );
          }),
        ),
      );
}

class _Numeros extends CustomPainter {
  _Numeros(this.cara, this.k);
  final Cara cara;
  final double k;

  @override
  void paint(Canvas c, Size z) {
    for (final (s, p) in cara.numeros) {
      final t = TextPainter(
          text: TextSpan(text: s, style: TextStyle(fontFamily: 'Roboto', fontSize: Cara.letra * k, color: Colors.black)), textDirection: TextDirection.ltr)
        ..layout();
      t.paint(c, p * k - Offset(0, t.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
      t.dispose();
    }
  }

  @override
  bool shouldRepaint(_Numeros o) => o.cara != cara || o.k != k;
}

class _Borde extends CustomPainter {
  _Borde(this.borde, this.margenes);
  final List<Rect> borde, margenes;

  @override
  void paint(Canvas c, Size z) {
    void raya(Rect r, Color color, double largo) {
      final p = Paint()
        ..color = color
        ..strokeWidth = 1;
      for (var x = r.left; x < r.right; x += largo * 2) {
        for (final y in [r.top, r.bottom]) {
          c.drawLine(Offset(x, y), Offset(math.min(x + largo, r.right), y), p);
        }
      }
      for (var y = r.top; y < r.bottom; y += largo * 2) {
        for (final x in [r.left, r.right]) {
          c.drawLine(Offset(x, y), Offset(x, math.min(y + largo, r.bottom)), p);
        }
      }
    }

    for (final r in borde) {
      raya(r, const Color(0x662196f3), 3);
    }
    for (final r in margenes) {
      raya(r, const Color(0xccef6c00), 5);
    }
  }

  @override
  bool shouldRepaint(_Borde o) => !listEquals(o.borde, borde) || !listEquals(o.margenes, margenes);
}
