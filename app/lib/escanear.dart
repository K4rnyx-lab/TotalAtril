import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'abridor.dart';
import 'ajustes.dart';
import 'archivos.dart';
import 'buscar_escaner.dart';
import 'campo.dart';
import 'colecciones.dart' show pedirTexto;
import 'dibujo.dart';
import 'notas_pdf.dart' show colaPdf;
import 'escaner.dart';
import 'imagen_pdf.dart';
import 'movible.dart';
import 'renombrar.dart' show Mayusculas, nombreValido;

class _Hoja {
  _Hoja(this.ruta, this.ppp, this.papel);
  final String ruta;
  final int ppp;
  final HojaEscaneo papel;

  /// Cuartos de vuelta hacia la derecha.
  int giro = 0;
}

/// Escanea con cualquier aparato de la red que lo permita y lo guarda en un PDF en la carpeta elegida. Al cerrarse devuelve el
/// archivo, si se ha guardado.
class PantallaEscanear extends StatefulWidget {
  const PantallaEscanear({super.key, required this.archivos, required this.ajustes, this.buscador = BuscadorEscaneres.new, this.para});
  final Archivos archivos;
  final Ajustes ajustes;
  final BuscadorEscaneres Function() buscador;

  /// La colección a la que va, para decirlo.
  final String? para;

  @override
  State<PantallaEscanear> createState() => PantallaEscanearState();
}

class PantallaEscanearState extends State<PantallaEscanear> {
  Ajustes get _a => widget.ajustes;
  Escaner? _escaner;
  Capacidades? _puede;
  late ComoEscanear _como = _a.comoEscanear;
  BuscadorEscaneres? _busca;
  List<Escaner> _hay = const [];
  Conexion? _conexion;
  String? _fallo;
  bool _mirando = false, _escaneando = false, _guardando = false;
  int _van = 0, _turno = 0, _numero = 0;

  final _hojas = <_Hoja>[];
  int _ver = 0;
  bool _guardadas = true;
  late final _paginas = PageController();
  Directory? _tmp;

  @override
  void initState() {
    super.initState();
    if (_a.escaner case final e?) unawaited(_elegir(e));
    unawaited(_buscar());
  }

  @override
  void dispose() {
    _turno++;
    _busca?.cerrar();
    unawaited(_conexion?.cancelar());
    _paginas.dispose();
    unawaited(colaPdf.hacer(() async => _tmp?.delete(recursive: true)).then((_) {}, onError: (_) {}));
    super.dispose();
  }

  Future<void> _buscar({String? direccion}) async {
    _busca?.cerrar();
    final b = _busca = widget.buscador();
    b.encontrados.addListener(() {
      if (!mounted || b != _busca) return;
      setState(() => _hay = {for (final e in [..._hay, ...b.encontrados.value]) e.url.host: e}.values.toList());
      if (direccion != null) {
        unawaited(_elegir(b.encontrados.value.first));
      } else if (_escaner == null) {
        unawaited(_elegir(b.encontrados.value.first));
      }
    });
    setState(() => _mirando = true);
    try {
      await b.buscar(direccion: direccion, espera: Duration(seconds: direccion == null ? 7 : 4));
      if (mounted && b == _busca && direccion != null && b.encontrados.value.isEmpty) {
        _aviso('En $direccion no contesta ningún escáner.');
      }
    } catch (e) {
      debugPrint('Buscando escáneres: $e');
      if (mounted && direccion != null) _aviso('«$direccion» no es una dirección que valga.');
    } finally {
      b.cerrar();
      if (mounted && b == _busca) setState(() => _mirando = false);
    }
  }

  Future<void> _elegir(Escaner e) async {
    if (_escaneando) return;
    final turno = ++_turno;
    setState(() {
      _escaner = e;
      _puede = null;
      _fallo = null;
    });
    final c = Conexion(e);
    try {
      final p = await c.capacidades();
      if (!mounted || turno != _turno) return;
      setState(() {
        _puede = p;
        _como = _a.comoEscanear.para(p);
      });
      _a.escaner = e;
    } on FalloEscaner catch (x) {
      if (mounted && turno == _turno) setState(() => _fallo = x.mensaje);
    } catch (x) {
      debugPrint('Capacidades: $x');
      if (mounted && turno == _turno) setState(() => _fallo = 'El escáner ha contestado algo que no se entiende.');
    } finally {
      c.cerrar();
    }
  }

  void _poner(ComoEscanear c) {
    _a.comoEscanear = c;
    setState(() => _como = _puede == null ? c : c.para(_puede!));
  }

  Future<void> _escanear() async {
    final p = _puede, e = _escaner;
    if (p == null || e == null || _escaneando) return;
    setState(() {
      _escaneando = true;
      _van = 0;
    });
    final c = _conexion = Conexion(e), como = _como;
    try {
      final d = _tmp ??= await Directory.systemTemp.createTemp('atril');
      await for (final b in c.escanear(p, Pedido(como.origen, como.color, como.ppp, como.hoja.ancho, como.hoja.alto))) {
        final f = File('${d.path}${Platform.pathSeparator}${++_numero}.jpg');
        await f.writeAsBytes(b);
        if (!mounted) return;
        setState(() {
          _van++;
          _hojas.add(_Hoja(f.path, como.ppp, como.hoja));
          _guardadas = false;
        });
        _ir(_hojas.length - 1);
      }
    } on Cancelado {
      // Lo que ya había salido se queda.
    } on FalloEscaner catch (x) {
      _aviso(_van > 0 ? '${x.mensaje} Han salido ${_cuantas(_van)}: mira que no falte ninguna.' : x.mensaje);
    } catch (x) {
      debugPrint('Escanear: $x');
      _aviso('No se ha podido escanear. ${motivo(x)}');
    } finally {
      c.cerrar();
      _conexion = null;
      if (mounted) setState(() => _escaneando = false);
    }
  }

  void _ir(int i) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_paginas.hasClients || _hojas.isEmpty) return;
        unawaited(_paginas.animateToPage(i.clamp(0, _hojas.length - 1), duration: const Duration(milliseconds: 200), curve: Curves.easeOut));
      });

  static String _cuantas(int n) => n == 1 ? '1 hoja' : '$n hojas';

  void _aviso(String t, {SnackBarAction? accion}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: EdgeInsets.fromLTRB(12, 0, _lado ? 392 : 12, 40),
        content: Text(t),
        action: accion,
      ));
  }

  bool _lado = false;

  Future<void> _quitar() async {
    final i = _ver;
    if (!await confirmar(context, '¿Quitar la hoja ${i + 1}?', 'Habrá que volver a escanearla si la necesitas.', 'Quitar') || !mounted) return;
    setState(() {
      _hojas.removeAt(i);
      _ver = math.max(0, math.min(_ver, _hojas.length - 1));
      _guardadas = _hojas.isEmpty;
    });
  }

  void _mover(int d) {
    final i = _ver, j = i + d;
    if (j < 0 || j >= _hojas.length) return;
    setState(() {
      _hojas.insert(j, _hojas.removeAt(i));
      _guardadas = false;
    });
    _ir(j);
  }

  Future<bool> _elegirCarpeta() async {
    try {
      final c = await widget.archivos.elegirCarpeta(desde: _a.escaneadas?.id, escribir: true);
      if (c == null) return false;
      final l = lugarDe(c.id), n = !c.id.startsWith('content:') ? c.id : l.isEmpty ? c.nombre : l, u = Ubicacion(c.id, n, carpeta: true);
      _a.escaneadas = u;
      // Así sale también en Inicio y en las búsquedas.
      _a.anotarUbicacion(u);
      if (mounted) setState(() {});
      return true;
    } catch (e) {
      _aviso('No se ha podido elegir la carpeta. ${motivo(e)}');
      return false;
    }
  }

  Future<void> _guardar() async {
    if (_hojas.isEmpty || _guardando || _escaneando) return;
    if (_a.escaneadas == null && !await _elegirCarpeta() || !mounted) return;
    final x = await pedirTexto(context, 'Nombre de la partitura', si: 'Guardar', ayuda: 'Por ejemplo, Vals De Las Olas');
    final n = x == null ? '' : Mayusculas.primera.poner(nombreValido(x.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '')));
    if (n.isEmpty || !mounted) return;
    setState(() => _guardando = true);
    try {
      final s = '${_tmp!.path}${Platform.pathSeparator}salida.pdf';
      await imagenesAPdf([for (final h in _hojas) h.ruta], s, escaneos: [
        for (final h in _hojas) (ppp: h.ppp, hoja: Size(h.papel.ancho * 72, h.papel.alto * 72), cuartos: h.giro),
      ]);
      final e = await widget.archivos.guardarEn(s, _a.escaneadas!.id, '$n.pdf');
      _guardadas = true;
      if (!mounted) return;
      Navigator.pop(context, e);
    } catch (e) {
      _aviso('No se ha podido guardar. Prueba con otra carpeta. ${motivo(e)}');
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  // ---- La pantalla ----------------------------------------------------------

  Future<void> _verEscaneres() async {
    final r = await dialogo<Object>(
      context: context,
      builder: (d) => SimpleDialog(title: const Text('¿Con qué aparato?'), children: [
        for (final e in {for (final e in [?_escaner, ..._hay]) e.url.host: e}.values)
          ListTile(
            leading: const Dibujo('escaner'),
            title: Text(e.nombre),
            subtitle: Text(e.url.host),
            selected: e.url.host == _escaner?.url.host,
            onTap: () => Navigator.pop(d, e),
          ),
        ListTile(
            leading: const Dibujo('magnifying_glass_tilted_left'), title: const Text('Buscar otra vez'), onTap: () => Navigator.pop(d, true)),
        ListTile(
          leading: const Dibujo('pencil'),
          title: const Text('Escribir su dirección…'),
          subtitle: const Text('La dirección IP, que sale en la pantalla de la impresora, en los ajustes de red.'),
          onTap: () => Navigator.pop(d, false),
        ),
      ]),
    );
    if (!mounted || r == null) return;
    if (r is Escaner) return _elegir(r);
    if (r == true) return _buscar();
    final t = await pedirTexto(context, 'Dirección de la impresora', si: 'Buscar', ayuda: 'Por ejemplo, 192.168.1.20');
    if (t != null && mounted) await _buscar(direccion: t);
  }

  Widget _aparato(ThemeData t) {
    final e = _escaner, c = t.colorScheme;
    final (titulo, texto) = e == null
        ? _mirando
            ? ('Buscando escáneres…', 'Tienen que estar encendidos y en tu misma wifi.')
            : ('No se ha encontrado ninguno', 'Toca para buscar otra vez o escribir su dirección.')
        : (e.nombre, _fallo ?? (_puede == null ? 'Preguntándole qué sabe hacer…' : 'Listo para escanear'));
    final trabajando = _mirando && e == null || e != null && _puede == null && _fallo == null;
    return Material(
      color: c.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: c.outlineVariant)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _escaneando ? null : _verEscaneres,
        child: SizedBox(
          height: 60,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(children: [
              SizedBox.square(
                  dimension: 30,
                  child: trabajando
                      ? const Padding(padding: EdgeInsets.all(3), child: CircularProgressIndicator(strokeWidth: 2.5))
                      : const Dibujo('escaner', tamano: 30)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall),
                  Text(texto,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.textTheme.bodySmall?.copyWith(height: 1.15, color: _fallo != null && e != null ? c.error : c.onSurfaceVariant)),
                ]),
              ),
              Icon(Icons.arrow_drop_down, color: c.onSurfaceVariant),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _opciones(ThemeData t) {
    final p = _puede, c = _como, a = p?.origenes[c.origen], quieto = p != null && !_escaneando;
    Widget fila(Widget a, Widget b) => Padding(
        padding: const EdgeInsets.only(top: 6), child: Row(children: [Expanded(child: a), const SizedBox(width: 6), Expanded(child: b)]));
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _aparato(t),
      fila(
        Campo('Desde', c.origen.nombre, [for (final o in p?.origenes.keys ?? const <Origen>[]) (o, o.nombre, o.ayuda)], c.origen,
            quieto ? (Origen o) => _poner(_como.con(origen: o)) : null),
        Campo('Color', c.color.nombre, [for (final x in a?.colores ?? const <ColorEscaneo>{}) (x, x.nombre, x.ayuda)], c.color,
            quieto ? (ColorEscaneo x) => _poner(_como.con(color: x)) : null),
      ),
      fila(
        Campo('Calidad', '${c.ppp} ppp', [
          for (final x in a?.ppp ?? const <int>[])
            if (x >= 100 && x <= 600 || (a?.ppp.length ?? 0) == 1)
              (x, '$x ppp', switch (x) { 300 => 'La mejor para partituras', 600 => 'Tarda y ocupa mucho más', _ => '' }),
        ], c.ppp, quieto ? (int x) => _poner(_como.con(ppp: x)) : null),
        Campo('Hoja', c.hoja.nombre, [for (final x in HojaEscaneo.values) (x, x.nombre, '')], c.hoja,
            quieto ? (HojaEscaneo x) => _poner(_como.con(hoja: x)) : null),
      ),
      const SizedBox(height: 6),
      InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: _elegirCarpeta,
        child: Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
              color: t.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: t.colorScheme.outlineVariant)),
          child: Row(children: [
            const Dibujo('file_folder', tamano: 24),
            const SizedBox(width: 10),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Guardar en', style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                Text(_a.escaneadas?.nombre ?? 'Elegir la carpeta…', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall),
              ]),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: _escaneando
              ? OutlinedButton.icon(onPressed: () => _conexion?.cancelar(), icon: const Icon(Icons.stop), label: const Text('Parar'))
              : (_hojas.isEmpty ? FilledButton.icon : FilledButton.tonalIcon)(
                  onPressed: quieto && !_guardando ? _escanear : null,
                  icon: const Icon(Icons.document_scanner_outlined),
                  label: Text(_hojas.isEmpty ? 'Escanear' : 'Otra hoja')),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FilledButton.icon(
              onPressed: _hojas.isEmpty || _escaneando || _guardando ? null : _guardar, icon: const Icon(Icons.save_as), label: const Text('Guardar…')),
        ),
      ]),
    ]);
  }

  Widget _vista(ThemeData t) {
    if (_hojas.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (_escaneando) const CircularProgressIndicator() else const Dibujo('escaner', tamano: 64),
            const SizedBox(height: 16),
            Text(
              _escaneando
                  ? 'Escaneando…'
                  : 'Pon la partitura en el escáner y toca «Escanear».\nPuedes ir añadiendo hojas: todas quedarán en el mismo PDF.',
              textAlign: TextAlign.center,
            ),
          ]),
        ),
      );
    }
    final i = _ver.clamp(0, _hojas.length - 1);
    Widget boton(IconData d, String n, VoidCallback? f) =>
        IconButton(tooltip: n, visualDensity: VisualDensity.compact, onPressed: _guardando ? null : f, icon: Icon(d));
    return Column(children: [
      Expanded(
        child: PageView.builder(
          controller: _paginas,
          itemCount: _hojas.length,
          onPageChanged: (x) => setState(() => _ver = x),
          itemBuilder: (_, n) => Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
            child: InteractiveViewer(
              maxScale: 6,
              child: Center(
                child: RotatedBox(
                  quarterTurns: _hojas[n].giro,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(blurRadius: 6, color: Colors.black38)]),
                    child: Image.file(File(_hojas[n].ruta), key: ValueKey(_hojas[n].ruta), cacheWidth: 1400, gaplessPlayback: true),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      SizedBox(
        height: 40,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(children: [
            boton(Icons.chevron_left, 'Anterior', i > 0 ? () => _ir(i - 1) : null),
            Text(_escaneando ? 'Escaneando… ${_cuantas(_hojas.length)}' : '${i + 1} de ${_hojas.length}', style: t.textTheme.bodyMedium),
            boton(Icons.chevron_right, 'Siguiente', i < _hojas.length - 1 ? () => _ir(i + 1) : null),
            const SizedBox(width: 12),
            boton(Icons.rotate_right, 'Girar la hoja', () => setState(() {
                  _hojas[i].giro = (_hojas[i].giro + 1) % 4;
                  _guardadas = false;
                })),
            boton(Icons.arrow_back, 'Moverla antes', i > 0 && !_escaneando ? () => _mover(-1) : null),
            boton(Icons.arrow_forward, 'Moverla después', i < _hojas.length - 1 && !_escaneando ? () => _mover(1) : null),
            boton(Icons.delete_outline, 'Quitar la hoja', _escaneando ? null : _quitar),
          ]),
        ),
      ),
    ]);
  }

  Future<void> _salir() async {
    final nav = Navigator.of(context);
    if (await confirmar(context, '¿Salir sin guardar?',
        '${_hojas.length == 1 ? 'Se perderá la hoja escaneada' : 'Se perderán las ${_hojas.length} hojas escaneadas'}.', 'Salir')) {
      _guardadas = true;
      nav.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return PopScope(
      canPop: _guardadas || _hojas.isEmpty,
      onPopInvokedWithResult: (ya, _) => ya ? null : unawaited(_salir()),
      child: LayoutBuilder(builder: (context, z) {
        final lado = _lado = z.maxWidth >= 600 && z.maxWidth > z.maxHeight || z.maxWidth >= 900;
        final titulo = Row(children: [
          const BackButton(),
          const Dibujo('escaner', tamano: 26),
          const SizedBox(width: 8),
          Expanded(
            child: Text(widget.para == null ? 'Escanear partituras' : 'Escanear para «${widget.para}»',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleMedium),
          ),
          if (_guardando) const Padding(padding: EdgeInsets.all(12), child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))),
        ]);
        final fondo = ColoredBox(color: t.colorScheme.surfaceContainerHighest, child: SizedBox.expand(child: _vista(t)));
        final opciones = Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          // Con letra muy grande podría no caber: antes que cortarse, se encoge.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.topCenter,
            child: SizedBox(width: lado ? 356 : math.min(z.maxWidth - 24, 560), child: _opciones(t)),
          ),
        );
        return Scaffold(
          // Al escribir en una ventana, lo de detrás se queda quieto.
          resizeToAvoidBottomInset: false,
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
      }),
    );
  }
}
