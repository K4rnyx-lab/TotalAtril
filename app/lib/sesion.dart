// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:pdfrx/pdfrx.dart';

import 'ajustes.dart';
import 'archivos.dart';
import 'documento.dart';
import 'imagen_pdf.dart';
import 'letras.dart';
import 'notas_pdf.dart';
import 'recuperacion.dart';
import 'trazos.dart';
import 'versos.dart';

String diaTexto(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

final _conFecha = RegExp(r'^(.+?) (\d{4}-\d{2}-\d{2})(?: \(\d+\))?$');

String _sinExtension(String n) {
  final i = n.lastIndexOf('.');
  return i > 0 ? n.substring(0, i) : n;
}

/// El nombre de la obra: sin extensión, sin la fecha de una copia anotada y sin «y 3 más».
String nombreObra(String nombre) {
  final n = _sinExtension(nombre.replaceFirst(RegExp(r' y \d+ más$'), ''));
  return _conFecha.firstMatch(n)?[1] ?? n;
}

/// El día que lleva en el nombre una copia anotada.
String diaDe(String nombre) => _conFecha.firstMatch(_sinExtension(nombre))?[2] ?? '';

/// Una partitura abierta para anotar: de dónde sale y dónde se guarda su copia. El original solo se lee.
class Sesion {
  Sesion._(this.archivos, this.ajustes, this.reciente, this._tmp, this._recuperacion);

  final Archivos archivos;
  final Ajustes ajustes;
  final Reciente reciente;
  final Directory _tmp;
  final Recuperacion _recuperacion;

  late final Documento documento;
  late final Anotaciones anotaciones;

  /// Las imágenes originales; vacío si es un PDF.
  List<String> _imagenes = const [];

  /// El PDF sobre el que se escriben las anotaciones. null: aún no se ha hecho el de las imágenes.
  String? _base;

  /// Si es una letra en Word o en texto, sus versos.
  List<Verso>? versos;
  Uint8List? _letra;

  /// La letra ha cambiado en su programa desde que se abrió.
  Future<bool> haCambiado() async {
    if (_letra == null) return false;
    try {
      return !listEquals(await File(await archivos.preparar(reciente.ids.first)).readAsBytes(), _letra);
    } on Exception {
      return false;
    }
  }

  Future<void> _leerLetra(String ruta, {String? hojas}) async {
    final v = await abrirLetra(ruta, hojas: hojas);
    if (v == null) return;
    versos = v;
    _letra = await File(ruta).readAsBytes();
  }

  /// La copia anotada de la que sale o en la que se está guardando.
  Copia? copia;

  /// Se abrió directamente una copia anotada, no un original.
  bool _propia = false;

  String _ruta(String n) => '${_tmp.path}${Platform.pathSeparator}$n';

  /// Con [copia], sigue con esa copia anotada en lugar de abrir el original.
  static Future<Sesion> abrir(Archivos archivos, Ajustes ajustes, Reciente r, Directory recuperacion,
      {Copia? copia, Pendiente? pendiente}) async {
    final s = Sesion._(archivos, ajustes, r, await Directory.systemTemp.createTemp('atril'),
        Recuperacion(recuperacion, r, pendiente?.archivo));
    try {
      s.copia = copia;
      final rutas = <String>[];
      for (final id in copia != null ? [copia.id] : r.ids) {
        rutas.add(await archivos.preparar(id));
      }
      List<Trazo>? trazos;
      if (rutas.length == 1 && await Documento.parecePdf(rutas.first)) {
        await prepararPdfium(rutas.first);
        final limpio = s._ruta('base.pdf');
        trazos = await leerNotas(rutas.first, limpio);
        if (trazos != null) {
          s._base = limpio;
          s._propia = copia == null;
          s.copia ??= Copia(r.ids.first, r.nombre, diaDe(r.nombre));
        } else if (copia != null) {
          // Se va a escribir en ella: se trabaja con otra para no tenerla abierta.
          s._base = (await File(rutas.first).copy(limpio)).path;
        } else {
          s._base = rutas.first;
        }
        s.documento = await Documento.abrir([s._base!]);
        if (copia != null && r.ids.length == 1 && esLetra(r.nombre)) {
          // Lo anotado está en la hoja, pero la letra se sigue pudiendo leer a lo ancho.
          try {
            await s._leerLetra(await archivos.preparar(r.ids.first));
          } catch (_) {
            // El original ya no está.
          }
        }
      } else {
        if (rutas.length == 1) await s._leerLetra(rutas.first, hojas: s._ruta('letra.pdf'));
        if (s.versos != null) {
          s._base = s._ruta('letra.pdf');
          await prepararPdfium(s._base!);
          s.documento = await Documento.abrir([s._base!]);
        } else {
        s._imagenes = rutas;
        s.documento = await Documento.abrir(rutas);
        }
      }
      s.anotaciones = Anotaciones(trazos ?? const []);
      if (trazos != null) s._apuntarTextos();
      pendiente?.aplicar(s.anotaciones);
      s.anotaciones.alCambiar = (p, q) => s._recuperacion.apuntar(p, q, s.copia);
      return s;
    } catch (_) {
      await s._limpiar();
      rethrow;
    }
  }

  String get nombreHoy => '${nombreObra(reciente.nombre)} ${diaTexto(DateTime.now())}.pdf';

  /// La copia que se actualizará al guardar: solo la de hoy, y solo si se está trabajando sobre ella.
  Copia? get _deHoy => copia?.dia == diaTexto(DateTime.now()) ? copia : null;

  /// El nombre con el que se va a guardar.
  String get nombreAlGuardar => _deHoy?.nombre ?? nombreHoy;
  bool get necesitaCarpeta => _deHoy == null && ajustes.anotadas == null;

  /// Hecha con fotos: no tiene una medida en papel.
  bool get deFotos => _imagenes.isNotEmpty;

  /// Para imprimirla: con sus hojas y márgenes originales, y lo anotado hasta ahora, esté guardado o no.
  Future<String> pdf(bool notas) async {
    if (notas && !anotaciones.vacia) return (await File(await _escribir()).copy(_ruta('imprimir.pdf'))).path;
    await _hacerBase();
    return _base!;
  }

  Future<String> _escribir() async {
    await _hacerBase();
    final s = _ruta('salida.pdf');
    await escribirNotas(_base!, s, anotaciones.todos, [for (var i = 0; i < documento.paginas; i++) documento.tamano(i)]);
    return s;
  }

  Future<void> _hacerBase() async {
    if (_base != null) return;
    final b = _ruta('base.pdf');
    await imagenesAPdf(_imagenes, b);
    await prepararPdfium(b);
    _base = b;
  }

  /// Guarda en la copia de hoy o, si no la hay, crea una nueva en la carpeta de anotadas.
  Future<Copia> guardar() async {
    final s = await _escribir();
    final hoy = _deHoy;
    if (hoy != null && await archivos.existe(hoy.id)) {
      await archivos.sobrescribir(s, hoy.id);
      return _hecho(hoy);
    }
    var carpeta = ajustes.anotadas?.id;
    if (carpeta == null) throw const FormatException('Falta elegir la carpeta de las partituras anotadas.');
    for (final n in reciente.sub) {
      carpeta = await archivos.crearCarpeta(carpeta!, n);
    }
    final e = await archivos.guardarEn(s, carpeta!, nombreHoy);
    return _hecho(Copia(e.id, e.nombre, diaTexto(DateTime.now())));
  }

  /// null si se cancela.
  Future<Copia?> guardarComo() async {
    final e = await archivos.elegirDestino(nombreHoy, desde: ajustes.anotadas?.id);
    if (e == null) return null;
    if (!_propia && reciente.ids.any((x) => mismoArchivo(x, e.id))) {
      throw const FormatException('Ese es el archivo original, y no se puede cambiar. Elige otro nombre u otro sitio.');
    }
    await archivos.sobrescribir(await _escribir(), e.id);
    return _hecho(Copia(e.id, e.nombre, diaTexto(DateTime.now())));
  }

  /// Para encontrarla por lo escrito encima.
  void _apuntarTextos() => ajustes.ponerEscrito(
      {...reciente.ids, ?copia?.id}, [for (final t in anotaciones.todos) if (t.texto case final x? when x.trim().isNotEmpty) x].join('\n'));

  Copia _hecho(Copia c) {
    copia = c;
    ajustes.ponerCopia(reciente, c);
    _apuntarTextos();
    anotaciones.guardadas();
    unawaited(_recuperacion.borrar());
    return c;
  }

  /// Salir sin guardar: se olvida lo que no está en el archivo.
  Future<void> descartar() => _recuperacion.borrar();

  /// La carpeta de los originales, sin las subcarpetas recorridas.
  (String lugar, String nombre) get _origen {
    final l = lugarDe(reciente.ids.first);
    if (reciente.ids.first.startsWith('content:')) {
      final p = l.split(' › ');
      final n = p.length - reciente.sub.length;
      return (l, n > 1 ? p[n - 1] : 'Partituras');
    }
    var d = Directory(l);
    for (final _ in reciente.sub) {
      d = d.parent;
    }
    return (d.path, ArchivosDisco.nombreDe(d.path));
  }

  String get nombreCarpetaPropuesta => '${_origen.$2} anotadas';

  /// Crea la carpeta de anotadas al lado de la de los originales. false si se cancela.
  Future<bool> crearCarpetaAlLado() async {
    final (lugar, nombre) = _origen;
    if (reciente.ids.first.startsWith('content:')) {
      // Android solo deja escribir donde se le da permiso: hay que señalar la carpeta de fuera.
      final c = await archivos.elegirCarpeta(desde: reciente.ids.first, escribir: true);
      if (c == null) return false;
      final l = lugarDe(c.id);
      // Si ya se ha señalado (o creado allí mismo) la de anotadas, no se hace otra dentro.
      if (c.nombre.toLowerCase().contains('anotad')) {
        _ponerCarpeta(c.id, l.isEmpty ? c.nombre : l);
        return true;
      }
      final n = '$nombre anotadas';
      final id = await archivos.crearCarpeta(c.id, n);
      _ponerCarpeta(id, l.isEmpty ? n : '$l › $n');
    } else {
      final d = Directory(lugar);
      // En la raíz de una unidad no hay «al lado»: va dentro.
      final raiz = d.parent.path == d.path;
      final id = await archivos.crearCarpeta(d.parent.path, raiz ? 'Partituras anotadas' : '$nombre anotadas');
      _ponerCarpeta(id, id);
    }
    return true;
  }

  void _ponerCarpeta(String id, String nombre) {
    final u = Ubicacion(id, nombre, carpeta: true);
    ajustes
      ..anotadas = u
      ..anotarUbicacion(_corta(u));
  }

  /// Cierra el documento y quita los archivos de trabajo.
  void cerrar() {
    documento.cerrar();
    // Deshecho todo: no hay nada que recuperar.
    if (!anotaciones.sinGuardar) unawaited(_recuperacion.borrar());
    unawaited(_limpiar());
  }

  Future<void> _limpiar() => colaPdf.hacer(() => _tmp.delete(recursive: true)).then((_) {}, onError: (_) {});
}

const carpetaAnotadas = 'Partituras anotadas';

/// En la lista de ubicaciones la ruta ya sale debajo.
Ubicacion _corta(Ubicacion u) =>
    u.id.startsWith('content:') ? u : Ubicacion(u.id, ArchivosDisco.nombreDe(u.id), carpeta: true);

/// Otra carpeta cualquiera para las anotadas. false si se cancela.
/// [dentro] pregunta si crear una carpeta dentro de la elegida; null cancela.
Future<bool> elegirCarpetaAnotadas(Archivos archivos, Ajustes ajustes, Future<bool?> Function(String nombre) dentro) async {
  final c = await archivos.elegirCarpeta(escribir: true);
  if (c == null) return false;
  final l = lugarDe(c.id), android = c.id.startsWith('content:');
  var u = Ubicacion(c.id, !android ? c.id : (l.isEmpty ? c.nombre : l), carpeta: true);
  // La que ya es de anotadas se usa tal cual. En otra, quizá la de los originales, se mezclarían.
  if (!c.nombre.toLowerCase().contains('anotad')) {
    final crear = await dentro(c.nombre);
    if (crear == null) return false;
    if (crear) {
      final id = await archivos.crearCarpeta(c.id, carpetaAnotadas);
      u = Ubicacion(id, android ? '${u.nombre} › $carpetaAnotadas' : id, carpeta: true);
    }
  }
  ajustes
    ..anotadas = u
    ..anotarUbicacion(_corta(u));
  return true;
}

/// pdfrx no pone en marcha PDFium hasta que abre algo.
Future<void> prepararPdfium(String ruta) => colaPdf.hacer(() async => (await PdfDocument.openFile(ruta)).dispose());
