import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ajustes.dart';
import 'archivos.dart';
import 'documento.dart';
import 'visor.dart';

/// Abre partituras desde Inicio, desde una carpeta o desde el propio visor, y las anota en los recientes.
class Abridor {
  Abridor(this.archivos, this.ajustes);
  final Archivos archivos;
  final Ajustes ajustes;
  bool _ocupado = false;
  int _abiertos = 0;

  Future<void> elegir(NavigatorState nav, {String? desde, bool cambiar = false}) async {
    try {
      final l = [...?await archivos.elegirArchivos(desde: desde)];
      if (l.isEmpty) return;
      l.sort((a, b) => compararNombres(a.nombre, b.nombre));
      final nombre = l.length == 1 ? l.first.nombre : '${l.first.nombre} y ${l.length - 1} más';
      await abrir(nav, Reciente([for (final e in l) e.id], nombre), cambiar: cambiar);
    } catch (e) {
      _aviso(nav, 'No se ha podido elegir la partitura', e);
    }
  }

  /// [cambiar]: ocupa el sitio del visor que ya está abierto.
  Future<void> abrir(NavigatorState nav, Reciente r, {bool cambiar = false}) async {
    if (_ocupado) return;
    _ocupado = true;
    try {
      final doc = await _conEspera(nav, 'Abriendo ${r.nombre}…', () async {
        final rutas = <String>[];
        for (final id in r.ids) {
          rutas.add(await archivos.preparar(id));
        }
        return Documento.abrir(rutas);
      });
      if (doc == null) return;
      final (queda, fuera) = ajustes.anotar(r);
      final lugar = lugarDe(r.ids.first);
      final sobran = lugar.isEmpty
          ? const <Ubicacion>[]
          : ajustes.anotarUbicacion(r.ids.first.startsWith('content:')
              ? Ubicacion(r.ids.first, lugar, carpeta: false)
              : Ubicacion(lugar, lugar, carpeta: true));
      for (final id in [for (final f in fuera) ...f.ids, for (final u in sobran) u.id]) {
        unawaited(soltar(id));
      }
      _mostrar(nav, doc, queda, cambiar);
    } catch (e) {
      _aviso(nav, 'No se ha podido abrir «${r.nombre}»', e);
    } finally {
      _ocupado = false;
    }
  }

  Future<void> ejemplo(NavigatorState nav) async {
    try {
      final d = await rootBundle.load('assets/ejemplo.pdf');
      _mostrar(nav, await DocumentoPdf.deDatos('Ejemplo', d.buffer.asUint8List()), null, false);
    } catch (e) {
      _aviso(nav, 'No se ha podido abrir el ejemplo', e);
    }
  }

  void _mostrar(NavigatorState nav, Documento doc, Reciente? r, bool cambiar) {
    if (!nav.mounted) return doc.cerrar();
    final ruta = MaterialPageRoute<void>(
      builder: (_) => Visor(
        inicial: doc,
        pagina: r?.pagina ?? 0,
        alCambiarPagina: r == null ? null : (p, n) => ajustes.pagina(r, p, n),
        abrirOtra: () => elegir(nav, cambiar: true),
      ),
    );
    unawaited(archivos.pantallaEncendida(true));
    _abiertos++;
    // Al cambiar de partitura, el visor nuevo se abre antes de cerrar el otro.
    unawaited(ruta.popped.then((_) {
      if (--_abiertos == 0) unawaited(archivos.pantallaEncendida(false));
    }));
    unawaited(cambiar ? nav.pushReplacement(ruta) : nav.push(ruta));
  }

  /// Quita el permiso guardado si ya no lo necesita nada de las listas.
  Future<void> soltar(String id) async {
    if (!ajustes.usa(id)) await archivos.soltar(id);
  }

  /// Desde una nube puede tardar: se ve que está en ello y se puede cancelar.
  Future<Documento?> _conEspera(NavigatorState nav, String texto, Future<Documento> Function() tarea) async {
    var cancelado = false;
    var abierto = true;
    final dialogo = DialogRoute<void>(
      context: nav.context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        content: Row(children: [
          const CircularProgressIndicator(),
          const SizedBox(width: 20),
          Expanded(child: Text(texto, maxLines: 4, overflow: TextOverflow.ellipsis)),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar'))],
      ),
    );
    unawaited(nav.push(dialogo).then((_) {
      if (abierto) cancelado = true;
    }));
    try {
      final d = await tarea();
      if (cancelado) {
        d.cerrar();
        return null;
      }
      return d;
    } catch (_) {
      if (cancelado) return null;
      rethrow;
    } finally {
      abierto = false;
      if (!cancelado && nav.mounted) nav.removeRoute(dialogo);
    }
  }

  void _aviso(NavigatorState nav, String que, Object e) => avisar(nav, que, e);
}

/// El motivo en palabras normales, sin la clase del error.
void avisar(NavigatorState nav, String que, Object e) {
  debugPrint('$que: $e');
  if (!nav.mounted) return;
  final motivo = switch (e) {
    PlatformException(:final message?) => message,
    FormatException(:final message) => message,
    _ => '$e',
  };
  ScaffoldMessenger.of(nav.context).showSnackBar(SnackBar(content: Text('$que. $motivo')));
}
