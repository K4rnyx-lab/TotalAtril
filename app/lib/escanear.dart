// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import 'abridor.dart';
import 'ajustes.dart';
import 'archivos.dart';
import 'buscar_escaner.dart';
import 'campo.dart';
import 'colecciones.dart' show pedirTexto;
import 'dibujo.dart';
import 'escaner.dart';
import 'red.dart';
import 'esquinas.dart';
import 'limpiar.dart';
import 'movible.dart';
import 'notas_pdf.dart' show Cola;
import 'renombrar.dart' show Mayusculas, nombreValido;
import 'taller.dart';

/// Escanea con la cámara o con cualquier aparato de la red que lo permita, endereza y limpia las hojas y las guarda en la carpeta
/// elegida. Al cerrarse devuelve la partitura, si se ha guardado.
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
  int _van = 0, _turno = 0;
  late bool _camara = _a.comoFoto.camara ?? (widget.archivos.puedeFoto && _a.escaner == null);

  Taller? _taller;
  final _cola = Cola();
  @visibleForTesting
  List<Hoja> get hojas => _hojas;
  List<Hoja> get _hojas => _taller?.hojas ?? const [];
  Hoja? get _esta => _hojas.isEmpty ? null : _hojas[_ver.clamp(0, _hojas.length - 1)];
  int _ver = 0;
  late final _paginas = PageController();

  @override
  void initState() {
    super.initState();
    if (!_camara) _conImpresora();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_recuperar()));
  }

  @override
  void dispose() {
    _turno++;
    _busca?.cerrar();
    unawaited(const RedPropia().porLaWifi(false));
    unawaited(_conexion?.cancelar());
    _paginas.dispose();
    _taller?.apuntar();
    super.dispose();
  }

  void _conImpresora() {
    if (_escaner == null && _a.escaner != null) unawaited(_elegir(_a.escaner!));
    if (_hay.isEmpty && !_mirando) unawaited(_buscar());
  }

  Future<void> _recuperar() async {
    final t = await Taller.pendiente();
    if (t == null) return;
    if (!mounted || _taller != null) return;
    setState(() => _taller = t);
    for (final h in t.hojas) {
      unawaited(_hacer(h));
    }
  }

  Future<void> _anadir(Hoja h) async {
    setState(() {
      _hojas.add(h);
    });
    _taller!.apuntar();
    _ir(_hojas.length - 1);
    await _hacer(h);
  }

  /// Endereza y limpia, de una en una y sin parar la pantalla. Si mientras espera se pide otra cosa, se hace solo lo último.
  Future<void> _hacer(Hoja h) async {
    final n = ++h.pedidas;
    if (mounted) setState(() {});
    try {
      final vista = await _cola.hacer(() async => n == h.pedidas && mounted ? await _taller!.hacer(h) : true);
      if (!vista) {
        _aviso('No se ve bien dónde acaba la hoja.', accion: SnackBarAction(label: 'Ajustar', onPressed: () => unawaited(_aMano(h))));
      }
    } catch (e) {
      debugPrint('Limpiar: $e');
      _aviso('No se ha podido preparar esa hoja. ${motivo(e)}');
    } finally {
      if (n == h.pedidas) h.terminadas = n;
      if (mounted) setState(() {});
      if (mounted) _taller?.apuntar();
    }
  }

  Hoja _nuevaFoto(String ruta) => Hoja(ruta, papel: _a.comoEscanear.hoja, aspecto: _a.comoFoto.aspecto, limpieza: _a.comoFoto.limpieza);

  bool _pidiendo = false;
  Future<void> _foto() async {
    if (_pidiendo) return;
    _pidiendo = true;
    try {
      final t = _taller ??= await Taller.nuevo(), h = _nuevaFoto(t.ruta());
      t.apuntar(foto: h);
      final hay = await widget.archivos.foto(h.ruta);
      t.apuntar();
      if (hay && mounted) await _anadir(h);
    } catch (e) {
      _aviso('No se ha podido hacer la foto. ${motivo(e)}');
    } finally {
      _pidiendo = false;
    }
  }

  Future<void> _fotosHechas() async {
    if (_pidiendo) return;
    _pidiendo = true;
    try {
      final l = await widget.archivos.elegirArchivos(imagenes: true);
      if (l == null || l.isEmpty || !mounted) return;
      final t = _taller ??= await Taller.nuevo();
      for (final e in l) {
        final r = await widget.archivos.preparar(e.id), h = _nuevaFoto(t.ruta());
        await File(r).copy(h.ruta);
        if (!mounted) return;
        unawaited(_anadir(h));
      }
    } catch (e) {
      _aviso('No se ha podido abrir esa foto. ${motivo(e)}');
    } finally {
      _pidiendo = false;
    }
  }

  Future<void> _aMano(Hoja h) async {
    if (h.ancho == 0 || !mounted) return;
    final l = await Navigator.of(context).push(MaterialPageRoute<List<Offset>>(
        builder: (_) =>
            PantallaEsquinas(ruta: h.ruta, ancho: h.ancho, alto: h.alto, esquinas: h.esquinas ?? h.automaticas ?? todaLaFoto, automaticas: h.automaticas)));
    if (l == null || !mounted) return;
    h.esquinas = l;
    await _hacer(h);
  }

  /// Cambia algo de la hoja que se ve y, si es [paraTodas], lo ofrece para las demás.
  void _cambiar(void Function(Hoja) f, String que) {
    final h = _esta;
    if (h == null) return setState(() {});
    f(h);
    unawaited(_hacer(h));
    final otras = _hojas.where((x) => x != h && x.esFoto == h.esFoto).toList();
    if (otras.isEmpty) return;
    _aviso('$que en esta hoja.', accion: SnackBarAction(
      label: 'En todas',
      onPressed: () {
        for (final x in otras) {
          f(x);
          unawaited(_hacer(x));
        }
      },
    ));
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
      await const RedPropia().porLaWifi(true);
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
      final d = _taller ??= await Taller.nuevo();
      await for (final b in c.escanear(p, Pedido(como.origen, como.color, como.ppp, como.hoja.ancho, como.hoja.alto))) {
        final f = File(d.ruta());
        await f.writeAsBytes(b);
        if (!mounted) return;
        _van++;
        unawaited(_anadir(Hoja(f.path, ppp: como.ppp, papel: como.hoja, aspecto: Aspecto.foto, limpieza: _a.comoFoto.limpieza)));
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
    if (!await confirmar(context, '¿Quitar la hoja ${i + 1}?', 'Habrá que volver a captarla si la necesitas.', 'Quitar') || !mounted) return;
    setState(() {
      _hojas.removeAt(i);
      _ver = math.max(0, math.min(_ver, _hojas.length - 1));
    });
    _taller?.apuntar();
  }

  Future<void> _vaciar() async {
    final n = _hojas.length;
    if (!await confirmar(context, '¿Vaciar el escáner?',
            '${n == 1 ? 'Se quita la hoja' : 'Se quitan las $n hojas'} de aquí. Lo que hayas guardado no se toca.', 'Vaciar') ||
        !mounted) {
      return;
    }
    final t = _taller;
    setState(() {
      _taller = null;
      _ver = 0;
    });
    if (t != null) unawaited(_cola.hacer(() => t.dir.delete(recursive: true)).then((_) {}, onError: (_) {}));
  }

  void _mover(int d) {
    final i = _ver, j = i + d;
    if (j < 0 || j >= _hojas.length) return;
    setState(() {
      _hojas.insert(j, _hojas.removeAt(i));
    });
    _taller?.apuntar();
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
    final x = await pedirTexto(context, 'Nombre de la partitura', si: 'Guardar', ayuda: 'Vals de las olas');
    final n = x == null ? '' : Mayusculas.primera.poner(nombreValido(x.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '')));
    if (n.isEmpty || !mounted) return;
    setState(() => _guardando = true);
    try {
      final f = _a.comoFoto.formato, guardadas = <Elemento>[];
      final l = await _cola.hacer(() => _taller!.salida(f)), cifras = '${l.length}'.length;
      for (final (i, r) in l.indexed) {
        final num = l.length == 1 ? '' : ' ${'${i + 1}'.padLeft(cifras, '0')}';
        guardadas.add(await widget.archivos.guardarEn(r, _a.escaneadas!.id, '$n$num.${f.extension}'));
      }
      if (!mounted) return;
      Navigator.pop(context, Reciente([for (final e in guardadas) e.id], guardadas.length == 1 ? guardadas.first.nombre : n));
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
            leading: const Dibujo('escanear'),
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
                      : const Dibujo('escanear', tamano: 30)),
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

  Widget _modos() => SizedBox(
        height: 40,
        child: SegmentedButton<bool>(
          showSelectedIcon: false,
          style: const ButtonStyle(
              visualDensity: VisualDensity.standard,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              minimumSize: WidgetStatePropertyAll(Size(0, 40))),
          segments: const [
            ButtonSegment(value: true, icon: Icon(Icons.photo_camera_outlined), label: Text('Cámara', maxLines: 1)),
            ButtonSegment(value: false, icon: Icon(Icons.print_outlined), label: Text('Impresora', maxLines: 1)),
          ],
          selected: {_camara},
          onSelectionChanged: _escaneando
              ? null
              : (x) {
                  _a.comoFoto = _a.comoFoto.con(camara: x.first);
                  setState(() => _camara = x.first);
                  if (!_camara) _conImpresora();
                },
        ),
      );

  Widget _fotos(ThemeData t) {
    final c = t.colorScheme;
    return Material(
      color: c.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: c.outlineVariant)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _fotosHechas,
        child: SizedBox(
          height: 60,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(children: [
              const Dibujo('framed_picture', tamano: 30),
              const SizedBox(width: 10),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Usar fotos que ya tengo', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall),
                  Text('De la galería o de una carpeta. No se cambian.',
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall?.copyWith(height: 1.15, color: c.onSurfaceVariant)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  /// Cómo se endereza y se limpia [h]; sin ella, cómo saldrán las próximas fotos.
  List<Widget> _mejoras(Hoja? h, void Function(VoidCallback) pintar) {
    final f = _a.comoFoto, aspecto = h?.aspecto ?? f.aspecto, limpieza = h?.limpieza ?? f.limpieza, papel = h?.papel ?? _a.comoEscanear.hoja;
    final bordes = h?.esquinas == null || listEquals(h!.esquinas, todaLaFoto)
        ? h == null ? 0 : 1
        : listEquals(h.esquinas, h.automaticas) ? 0 : 2;
    Widget fila(Widget a, Widget b) => Padding(
        padding: const EdgeInsets.only(top: 6), child: Row(children: [Expanded(child: a), const SizedBox(width: 6), Expanded(child: b)]));
    final foto = h?.esFoto ?? true;
    return [
      fila(
        Campo('Aspecto', aspecto.nombre, [for (final x in Aspecto.values) (x, x.nombre, x.ayuda)], aspecto, (Aspecto x) {
          if (foto) _a.comoFoto = f.con(aspecto: x);
          _cambiar((h) => h.aspecto = x, x.nombre);
          pintar(() {});
        }),
        Campo('Limpieza', limpieza.nombre, [for (final x in Limpieza.values) (x, x.nombre, x.ayuda)], limpieza,
            aspecto == Aspecto.foto
                ? null
                : (Limpieza x) {
                    _a.comoFoto = f.con(limpieza: x);
                    _cambiar((h) => h.limpieza = x, 'Limpieza ${x.nombre.toLowerCase()}');
                    pintar(() {});
                  }),
      ),
      fila(
        Campo('Bordes', const ['Automáticos', 'Toda la imagen', 'A mano'][bordes], const [
          (0, 'Automáticos', 'La aplicación busca la hoja'),
          (1, 'Toda la imagen', 'Sin recortar'),
          (2, 'A mano…', 'Arrastrando los lados o las esquinas'),
        ], bordes, h == null || h.ancho == 0
            ? null
            : (int x) {
                if (x == 2) {
                  unawaited(_aMano(h).then((_) => mounted ? pintar(() {}) : null));
                } else if (x == 0 && h.automaticas == null) {
                  _aviso('No se ve bien dónde acaba la hoja. Ajústala a mano.');
                } else {
                  h.esquinas = x == 0 ? h.automaticas : h.esFoto ? todaLaFoto : null;
                  unawaited(_hacer(h));
                }
                pintar(() {});
              }),
        Campo('Hoja', papel == HojaEscaneo.todo ? 'Como la imagen' : papel.nombre, [
          for (final x in HojaEscaneo.values) (x, x == HojaEscaneo.todo ? 'Como la imagen' : x.nombre, x == HojaEscaneo.a4 ? 'Lo normal' : ''),
        ], papel, foto
            ? (HojaEscaneo x) {
                _a.comoEscanear = _a.comoEscanear.con(hoja: x);
                _como = _como.con(hoja: x);
                _cambiar((h) => h.papel = x, 'Hoja ${x == HojaEscaneo.todo ? 'como la imagen' : x.nombre}');
                pintar(() {});
              }
            : null),
      ),
    ];
  }

  Future<void> _mejorar() => dialogo<void>(
        context: context,
        builder: (d) => StatefulBuilder(
          builder: (d, pintar) => AlertDialog(
            title: const Text('Mejorar la hoja'),
            content: SizedBox(
              width: 360,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('Blanquea el papel y endereza. Lo que salió del escáner se conserva y puedes volver a ello con «Tal cual».'),
                ..._mejoras(_esta, pintar),
              ]),
            ),
            actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Listo'))],
          ),
        ),
      );

  Widget _opciones(ThemeData t, bool bajo) {
    final p = _puede, c = _como, a = p?.origenes[c.origen], quieto = p != null && !_escaneando;
    Widget fila(Widget a, Widget b) => Padding(
        padding: const EdgeInsets.only(top: 6), child: Row(children: [Expanded(child: a), const SizedBox(width: 6), Expanded(child: b)]));
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!bajo) ...[_modos(), const SizedBox(height: 6)],
      if (_camara) ...[
        _fotos(t),
        ..._mejoras(_esta, setState),
      ] else ...[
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
      ],
      const SizedBox(height: 6),
      Row(children: [
        Expanded(
          flex: 5,
          child: InkWell(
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
        ),
        const SizedBox(width: 6),
        Expanded(
          flex: 3,
          child: Campo('Formato', _a.comoFoto.formato.nombre, [for (final x in Formato.values) (x, x.nombre, x.ayuda)], _a.comoFoto.formato,
              (Formato x) => setState(() => _a.comoFoto = _a.comoFoto.con(formato: x))),
        ),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: _escaneando
              ? OutlinedButton.icon(onPressed: () => _conexion?.cancelar(), icon: const Icon(Icons.stop), label: const Text('Parar'))
              : (_hojas.isEmpty ? FilledButton.icon : FilledButton.tonalIcon)(
                  onPressed: _guardando ? null : _camara ? (widget.archivos.puedeFoto ? _foto : _fotosHechas) : quieto ? _escanear : null,
                  icon: Icon(_camara ? Icons.photo_camera_outlined : Icons.document_scanner_outlined),
                  label: Text(_camara
                      ? !widget.archivos.puedeFoto
                          ? 'Elegir fotos'
                          : _hojas.isEmpty ? 'Hacer foto' : 'Otra foto'
                      : _hojas.isEmpty ? 'Escanear' : 'Otra hoja')),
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
            if (_escaneando) const CircularProgressIndicator() else Dibujo(_camara ? 'camera' : 'escanear', tamano: 64),
            const SizedBox(height: 16),
            Text(
              _escaneando
                  ? 'Escaneando…'
                  : _camara
                      ? 'Pon la partitura en una mesa de otro color, con buena luz, y haz la foto con la hoja entera.\n'
                          'La aplicación la recorta, la endereza y deja el papel blanco.'
                      : 'Pon la partitura en el escáner y toca «Escanear».\nPuedes ir añadiendo hojas, también con la cámara.',
              textAlign: TextAlign.center,
            ),
          ]),
        ),
      );
    }
    final i = _ver.clamp(0, _hojas.length - 1);
    Widget boton(IconData d, String n, VoidCallback? f, [String? pone]) => pone == null
        ? IconButton(tooltip: n, visualDensity: VisualDensity.compact, onPressed: _guardando ? null : f, icon: Icon(d))
        : Tooltip(
            message: n,
            child: TextButton(
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4), minimumSize: const Size(56, 50), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              onPressed: _guardando ? null : f,
              child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(d, size: 22), Text(pone, style: t.textTheme.labelSmall)]),
            ),
          );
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
                    child: Stack(alignment: Alignment.center, children: [
                      Image.file(File(_hojas[n].hecha ?? _hojas[n].ruta),
                          key: ValueKey(_hojas[n].hecha ?? _hojas[n].ruta), cacheWidth: 1400, gaplessPlayback: true),
                      if (_hojas[n].ocupada)
                        const DecoratedBox(
                            decoration: BoxDecoration(color: Color(0xccffffff), shape: BoxShape.circle),
                            child: Padding(padding: EdgeInsets.all(14), child: CircularProgressIndicator())),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      SizedBox(
        height: 52,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(children: [
            boton(Icons.chevron_left, 'Anterior', i > 0 ? () => _ir(i - 1) : null),
            Text(_escaneando ? 'Escaneando… ${_cuantas(_hojas.length)}' : '${i + 1} de ${_hojas.length}', style: t.textTheme.bodyMedium),
            boton(Icons.chevron_right, 'Siguiente', i < _hojas.length - 1 ? () => _ir(i + 1) : null),
            const SizedBox(width: 6),
            if (!_camara) boton(Icons.auto_fix_high, 'Mejorar la hoja', _escaneando ? null : _mejorar, 'Mejorar'),
            boton(Icons.rotate_right, 'Girar la hoja', () => setState(() {
                  _hojas[i].giro = (_hojas[i].giro + 1) % 4;
                  _taller?.apuntar();
                }), 'Girar'),
            boton(Icons.arrow_back, 'Moverla antes', i > 0 && !_escaneando ? () => _mover(-1) : null, 'Antes'),
            boton(Icons.arrow_forward, 'Moverla después', i < _hojas.length - 1 && !_escaneando ? () => _mover(1) : null, 'Después'),
            boton(Icons.delete_outline, 'Quitar la hoja', _escaneando ? null : _quitar, 'Quitar'),
            boton(Icons.layers_clear_outlined, 'Quitar todas las hojas y empezar de nuevo', _escaneando ? null : _vaciar, 'Vaciar'),
          ]),
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return PopScope(
      canPop: !_guardando,
      child: LayoutBuilder(builder: (context, z) {
        final lado = _lado = z.maxWidth >= 600 && z.maxWidth > z.maxHeight || z.maxWidth >= 900;
        final bajo = lado && z.maxHeight < 500;
        final titulo = Row(children: [
          const BackButton(),
          if (bajo) Expanded(child: _modos()),
          if (!bajo) const Dibujo('escanear', tamano: 26),
          const SizedBox(width: 8),
          if (!bajo) Expanded(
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
            child: SizedBox(width: lado ? 356 : math.min(z.maxWidth - 24, 560), child: _opciones(t, bajo)),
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
