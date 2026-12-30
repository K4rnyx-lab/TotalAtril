// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:pdfrx/pdfrx.dart';

import 'ajustes.dart';
import 'archivos.dart';
import 'busqueda.dart';
import 'documento.dart';
import 'letras.dart';
import 'notas_pdf.dart';

/// Lo que hay en los sitios donde se busca. Se guarda, para que la próxima vez salga al momento.
class Indice extends ChangeNotifier implements Datos {
  Indice(this.archivos, this.ajustes, [this._carpeta]);
  final Archivos archivos;
  final Ajustes ajustes;

  /// Donde se guarda. null: no se guarda (pruebas).
  final Directory? _carpeta;

  final Map<String, List<Hallado>> _sitios = {};
  final Set<String> _faltan = {};

  /// Texto de cada PDF: la huella del archivo cuando se leyó y lo que ponía.
  final Map<String, (String, String)> _textos = {};
  final Map<String, String> _escritos = {};
  bool _cargado = false;

  /// Lo que está haciendo, para enseñarlo. null: nada.
  String? haciendo;
  bool _leyendo = false;
  bool get leyendo => _leyendo && haciendo != null;
  int _turno = 0;

  static const _tope = 100000, _largoTexto = 40000;

  /// Las carpetas donde se busca: las fijadas, las recientes y la de las anotadas.
  List<Ubicacion> get sitios {
    final l = ajustes.carpetas;
    if (ajustes.anotadas case final a? when !l.any((u) => claveArchivo(u.id) == claveArchivo(a.id))) l.add(a);
    return l;
  }

  bool falta(String raiz) => _faltan.contains(raiz);
  int cuantos(String raiz) => _sitios[raiz]?.where((h) => !h.e.carpeta).length ?? 0;

  /// Todo lo conocido, también lo abierto hace poco y las colecciones que no están en esas carpetas.
  Iterable<Hallado> get todo sync* {
    for (final u in sitios) {
      yield* _sitios[u.id] ?? const [];
    }
    for (final r in [...ajustes.recientes, for (final c in ajustes.colecciones) for (final p in c.piezas) p.partitura]) {
      for (final id in r.ids) {
        yield Hallado(Elemento(id, r.ids.length == 1 ? r.nombre : ArchivosDisco.nombreDe(Uri.decodeFull(id))), '', lugarDe(id), r.sub);
      }
    }
  }

  // ---- Leer las carpetas ----------------------------------------------------

  File? _archivo(String n) => _carpeta == null ? null : File('${_carpeta.path}${Platform.pathSeparator}$n');

  Future<void> _cargar() async {
    if (_cargado) return;
    _cargado = true;
    try {
      final f = _archivo('indice.json');
      if (f != null && await f.exists()) {
        final t = await f.readAsString();
        final j = await Isolate.run(() => jsonDecode(t));
        for (final MapEntry(:key, :value) in (j as Map).entries) {
          _sitios['$key'] = [
            for (final x in value as List)
              if (x is List && x.length == 7)
                Hallado(
                    Elemento(x[0] as String, x[1] as String,
                        carpeta: x[2] == 1,
                        tamano: x[3] as int,
                        fecha: x[4] == 0 ? null : DateTime.fromMillisecondsSinceEpoch(x[4] as int)),
                    '$key',
                    x[5] as String,
                    [...(x[6] as List).cast<String>()]),
          ];
        }
      }
      final g = _archivo('textos.json');
      if (g != null && await g.exists()) {
        final t = await g.readAsString();
        for (final MapEntry(:key, :value) in (await Isolate.run(() => jsonDecode(t)) as Map).entries) {
          _textos['$key'] = ((value as List)[0] as String, value[1] as String);
        }
      }
    } catch (e) {
      debugPrint('El índice de búsqueda se hace de nuevo: $e');
      _sitios.clear();
    }
  }

  Future<void> _escribir(String n, Object Function() datos) async {
    final f = _archivo(n);
    if (f == null) return;
    try {
      final t = File('${f.path}.nuevo');
      await t.writeAsString(jsonEncode(datos()), flush: true);
      await t.rename(f.path);
    } catch (e) {
      debugPrint('No se ha podido guardar $n: $e');
    }
  }

  /// Recorre las carpetas enteras. Mientras tanto vale lo de la vez anterior.
  Future<void> actualizar() async {
    final turno = ++_turno;
    _leyendo = false;
    haciendo = 'Mirando las carpetas…';
    notifyListeners();
    await _cargar();
    if (turno != _turno) return;
    notifyListeners();
    final sitios = this.sitios;
    _sitios.removeWhere((k, _) => !sitios.any((u) => u.id == k));
    for (final u in sitios) {
      final l = <Hallado>[], cola = [(u.id, const <String>[])], vistas = <String>{claveArchivo(u.id)};
      final base = lugarDe(u.id).isEmpty || !u.id.startsWith('content:') ? u.nombre : lugarDe(u.id);
      final sep = u.id.startsWith('content:') ? ' › ' : Platform.pathSeparator;
      var fallo = false, ultimo = DateTime.now();
      // De dos en dos: el tercer hilo queda para abrir una partitura mientras.
      Future<void> obrero() async {
        while (cola.isNotEmpty && turno == _turno && l.length < _tope) {
          final (id, sub) = cola.removeLast();
          final List<Elemento> hijos;
          try {
            hijos = await archivos.listar(id);
          } catch (_) {
            if (sub.isEmpty) fallo = true;
            continue; // una carpeta sin permiso no estropea las demás
          }
          for (final e in hijos) {
            if (e.nombre.startsWith('.') || !e.carpeta && !esPartitura(e.nombre)) continue;
            l.add(Hallado(e, u.id, [base, ...sub].join(sep), sub));
            if (e.carpeta && sub.length < 30 && vistas.add(claveArchivo(e.id))) cola.add((e.id, [...sub, e.nombre]));
          }
          if (DateTime.now().difference(ultimo).inMilliseconds > 300 && turno == _turno) {
            ultimo = DateTime.now();
            haciendo = 'Mirando ${u.nombre.split(' › ').last}: ${l.length}…';
            notifyListeners();
          }
        }
      }

      await obrero2(obrero, cola);
      if (turno != _turno) return;
      if (fallo) {
        // Un pendrive desconectado: se conserva lo que tenía.
        _faltan.add(u.id);
      } else {
        _faltan.remove(u.id);
        _sitios[u.id] = l;
      }
      notifyListeners();
    }
    haciendo = null;
    notifyListeners();
    await _guardarSitios();
  }

  /// El primero abre la raíz; cuando ya hay más carpetas en la cola, se suma otro.
  static Future<void> obrero2(Future<void> Function() obrero, List<Object> cola) async {
    final uno = obrero();
    await Future<void>.delayed(const Duration(milliseconds: 1));
    while (cola.isEmpty) {
      if (await Future.any([uno.then((_) => true), Future<bool>.delayed(const Duration(milliseconds: 15), () => false)])) return;
    }
    await Future.wait([uno, obrero()]);
  }

  /// El archivo [antes] se llama ahora de otra manera: no hace falta mirar otra vez las carpetas.
  void renombrado(String antes, Elemento ahora) {
    final de = claveArchivo(antes);
    for (final l in _sitios.values) {
      for (final (i, h) in l.indexed) {
        if (h.clave != de) continue;
        l[i] = Hallado(
            Elemento(trasRenombrar(h.e.id, antes, ahora.id), ahora.nombre, tamano: h.e.tamano, fecha: h.e.fecha), h.raiz, h.lugar, h.sub);
      }
    }
    if (_textos.remove(de) case final t?) _textos[claveArchivo(ahora.id)] = t;
    notifyListeners();
    _luego?.cancel();
    // De una vez aunque cambien cien seguidos.
    _luego = Timer(const Duration(seconds: 1), () {
      if (_cargado && haciendo == null) unawaited(_guardarSitios().then((_) => _guardarTextos()));
    });
  }

  Timer? _luego;

  Future<void> _guardarSitios() => _escribir('indice.json', () => {
        for (final MapEntry(:key, :value) in _sitios.entries)
          key: [
            for (final h in value)
              [h.e.id, h.e.nombre, h.e.carpeta ? 1 : 0, h.e.tamano, h.e.fecha?.millisecondsSinceEpoch ?? 0, h.lugar, h.sub],
          ],
      });

  /// Deja lo que esté haciendo. Lo ya leído se queda.
  void parar() {
    _turno++;
    haciendo = null;
    notifyListeners();
  }

  // ---- El texto de dentro ---------------------------------------------------

  static String _huella(Hallado h) => '${h.e.tamano} ${h.e.fecha?.millisecondsSinceEpoch ?? 0}';

  bool leido(Hallado h) => _textos[h.clave]?.$1 == _huella(h);

  /// Lee los PDF que falten de [l].
  Future<void> leerDentro(List<Hallado> l) async {
    final turno = ++_turno;
    await _cargar();
    final pendientes = [for (final h in l) if (Clase.de(h).conTexto && !leido(h)) h];
    for (final (i, h) in pendientes.indexed) {
      if (turno != _turno) break;
      _leyendo = true;
      haciendo = 'Leyendo ${i + 1} de ${pendientes.length}: ${h.e.nombre}';
      notifyListeners();
      var t = '';
      try {
        t = await _texto(await archivos.preparar(h.e.id));
      } catch (e) {
        // Dañado, con contraseña o en un pendrive que ya no está: se prueba otra vez el próximo día.
        debugPrint('Sin texto de ${h.e.nombre}: $e');
        continue;
      }
      _textos[h.clave] = (_huella(h), sinAcentos(t));
      if (i % 40 == 39) await _guardarTextos();
    }
    if (pendientes.isNotEmpty) await _guardarTextos();
    if (turno == _turno) {
      haciendo = null;
      notifyListeners();
    }
  }

  Future<void> _guardarTextos() =>
      _escribir('textos.json', () => {for (final MapEntry(:key, :value) in _textos.entries) key: [value.$1, value.$2]});

  static Future<String> _texto(String ruta) async {
    if (!await Documento.parecePdf(ruta)) return (await textoDeLetra(ruta)).replaceAll(RegExp(r'\s+'), ' ');
    final d = await colaPdf.hacer(() => PdfDocument.openFile(ruta));
    try {
      final b = StringBuffer();
      for (final p in d.pages) {
        // Según la versión de pdfrx da un texto o un objeto que lo lleva.
        final dynamic t = await colaPdf.hacer<dynamic>(p.loadText);
        b.writeln(t is String ? t : t?.fullText ?? '');
        if (b.length > _largoTexto) break;
      }
      return b.toString().replaceAll(RegExp(r'\s+'), ' ');
    } finally {
      unawaited(colaPdf.hacer(d.dispose));
    }
  }

  // ---- Iguales por dentro ---------------------------------------------------

  Future<List<List<Hallado>>> iguales(List<Hallado> l) async {
    try {
      final rutas = await archivos.prepararVarios([for (final h in l) h.e.id]);
      final g = await Isolate.run(() => _iguales(rutas));
      return [for (final x in g) [for (final i in x) l[i]]];
    } catch (e) {
      debugPrint('No se han podido comparar: $e');
      return const [];
    }
  }

  static List<List<int>> _iguales(List<String> rutas) {
    final g = <List<int>>[];
    for (var i = 0; i < rutas.length; i++) {
      final x = g.where((x) => _igual(rutas[x.first], rutas[i])).firstOrNull;
      x == null ? g.add([i]) : x.add(i);
    }
    return g;
  }

  static bool _igual(String a, String b) {
    final x = File(a).openSync(), y = File(b).openSync();
    try {
      if (x.lengthSync() != y.lengthSync()) return false;
      while (true) {
        final Uint8List p = x.readSync(1 << 18), q = y.readSync(1 << 18);
        if (!listEquals(p, q)) return false;
        if (p.isEmpty) return true;
      }
    } finally {
      x.closeSync();
      y.closeSync();
    }
  }

  // ---- Lo que se sabe de cada una -------------------------------------------

  @override
  Ficha? ficha(Hallado h) => ajustes.ficha(h.e.id);
  @override
  String escrito(Hallado h) {
    final t = ajustes.escrito(h.e.id);
    return t.isEmpty ? '' : _escritos[t] ??= sinAcentos(t);
  }

  @override
  String dentro(Hallado h) => _textos[h.clave]?.$2 ?? '';
  @override
  bool conCopia(Hallado h) => ajustes.tieneCopia(h.e.id);
  @override
  bool enColeccion(Hallado h) =>
      ajustes.colecciones.any((c) => c.piezas.any((p) => p.partitura.ids.any((id) => claveArchivo(id) == h.clave)));
}
