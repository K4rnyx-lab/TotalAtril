// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdfrx/pdfrx.dart';

import 'analisis.dart';
import 'archivos.dart';
import 'notas_pdf.dart';

/// Una partitura abierta. Los archivos solo se leen: nunca se escribe en ellos.
abstract class Documento {
  String get nombre;
  int get paginas;

  /// Tamaño de la página en puntos (o en píxeles, si es una imagen).
  ui.Size tamano(int pagina);

  /// Dibuja la zona [zona] de la página en una imagen de [ancho] × [alto] píxeles (puede deformar).
  Future<ui.Image> dibujar(int pagina, ui.Rect zona, int ancho, int alto);
  void cerrar();

  final Map<int, Future<Analisis>> _analisis = {};

  Future<Analisis> analisis(int pagina) => _analisis[pagina] ??= _analizar(pagina);

  Future<Analisis> _analizar(int pagina) async {
    final t = tamano(pagina);
    const w = 1200;
    final h = math.max(1, (w * t.height / t.width).round());
    final img = await dibujar(pagina, ui.Offset.zero & t, w, h);
    try {
      final datos = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      return await _enOtroHilo(w, h, datos!.buffer.asUint8List(), await numeros(pagina));
    } finally {
      img.dispose();
    }
  }

  /// En una tableta modesta tarda lo bastante para que se note en la pantalla.
  static Future<Analisis> _enOtroHilo(int w, int h, Uint8List px, List<ui.Rect>? textos) =>
      Isolate.run(() => analizar(Muestra.dePixeles(w, h, px), textos: textos));

  /// Lo que en el texto de la página parece su número, en fracciones. null si no tiene texto.
  Future<List<ui.Rect>?> numeros(int pagina) async => null;

  static bool esPdf(String ruta) => ruta.toLowerCase().endsWith('.pdf');

  /// Un PDF, o una o varias imágenes que forman una sola partitura.
  static Future<Documento> abrir(List<String> rutas) async {
    if (rutas.length == 1 && await parecePdf(rutas.first)) {
      final n = _nombre(rutas.first);
      return DocumentoPdf(n, await colaPdf.hacer(() => PdfDocument.openFile(rutas.first)));
    }
    if (rutas.length > 1 && rutas.any(esPdf)) {
      throw const FormatException('Elige un solo PDF, o varias imágenes sin ningún PDF.');
    }
    if (rutas.any(esLetra)) {
      throw const FormatException('Elige una sola letra, o varias imágenes sin ninguna letra.');
    }
    return DocumentoImagenes.abrir(rutas);
  }

  /// Por el contenido: en Android el selector puede dar nombres sin extensión.
  static Future<bool> parecePdf(String ruta) async {
    final f = await File(ruta).open();
    try {
      final b = await f.read(5), t = String.fromCharCodes(b);
      // Una foto que se llama «.pdf» sigue siendo una foto.
      if (t.startsWith('\xff\xd8') || t.startsWith('\x89PNG')) return false;
      return esPdf(ruta) || t == '%PDF-';
    } finally {
      await f.close();
    }
  }

  static String _nombre(String ruta) => ruta.split(RegExp(r'[/\\]')).last;
}

class DocumentoPdf extends Documento {
  DocumentoPdf(this.nombre, this._pdf);

  static Future<DocumentoPdf> deDatos(String nombre, Uint8List datos) async =>
      DocumentoPdf(nombre, await colaPdf.hacer(() => PdfDocument.openData(datos)));

  @override
  final String nombre;
  final PdfDocument _pdf;

  @override
  int get paginas => _pdf.pages.length;

  @override
  ui.Size tamano(int pagina) => ui.Size(_pdf.pages[pagina].width, _pdf.pages[pagina].height);

  @override
  Future<ui.Image> dibujar(int pagina, ui.Rect zona, int ancho, int alto) async {
    final p = _pdf.pages[pagina];
    final ex = ancho / zona.width, ey = alto / zona.height;
    final img = await colaPdf.hacer(() => p.render(
      x: (zona.left * ex).round(),
      y: (zona.top * ey).round(),
      width: ancho,
      height: alto,
      fullWidth: p.width * ex,
      fullHeight: p.height * ey,
      backgroundColor: 0xffffffff,
    ));
    if (img == null) throw StateError('No se ha podido dibujar la página ${pagina + 1}.');
    try {
      final c = Completer<ui.Image>();
      ui.decodeImageFromPixels(img.pixels, ancho, alto, ui.PixelFormat.bgra8888, c.complete);
      return await c.future;
    } finally {
      img.dispose();
    }
  }

  static final _esNumero =
      RegExp(r'^[\s\-–—·.]*(?:p[áa]g(?:ina)?\.?|page)?\s*\d{1,4}\s*(?:(?:/|de|of)\s*\d{1,4})?[\s\-–—·.]*$', caseSensitive: false);

  @override
  Future<List<ui.Rect>?> numeros(int pagina) async {
    try {
      final p = _pdf.pages[pagina], t = await colaPdf.hacer(() => p.loadStructuredText());
      final x = t.fullText, l = <ui.Rect>[];
      if (x.trim().isEmpty) return null;
      var i = 0;
      for (final linea in x.split('\n')) {
        final desde = i;
        i += linea.length + 1;
        if (linea.length > 24 || !_esNumero.hasMatch(linea)) continue;
        ui.Rect? r;
        for (var k = desde; k < desde + linea.length && k < t.charRects.length; k++) {
          if (x[k].trim().isEmpty) continue;
          final c = t.charRects[k].toRect(page: p);
          r = r?.expandToInclude(c) ?? c;
        }
        if (r == null) continue;
        final f = ui.Rect.fromLTRB(r.left / p.width, r.top / p.height, r.right / p.width, r.bottom / p.height);
        if (f.center.dy < 0.12 || f.center.dy > 0.88) l.add(f);
      }
      return l;
    } catch (_) {
      return null; // sin texto se busca por la forma
    }
  }

  @override
  void cerrar() => unawaited(colaPdf.hacer(_pdf.dispose));
}

class DocumentoImagenes extends Documento {
  DocumentoImagenes._(this.nombre, this._rutas, this._tamanos);

  static Future<DocumentoImagenes> abrir(List<String> rutas) async {
    final tam = <ui.Size>[];
    for (final r in rutas) {
      final i = await leer(r);
      tam.add(ui.Size(i.width.toDouble(), i.height.toDouble()));
      i.dispose();
    }
    return DocumentoImagenes._(Documento._nombre(rutas.first), rutas, tam);
  }

  /// Como mucho 3500 píxeles por lado: una foto de móvil entera no cabe en la memoria de una tableta antigua.
  static Future<ui.Image> leer(String ruta) async {
    final b = await ui.ImmutableBuffer.fromUint8List(await File(ruta).readAsBytes());
    final c = await ui.instantiateImageCodecWithSize(b, getTargetSize: (w, h) {
      final e = math.min(1.0, 3500 / math.max(w, h));
      return ui.TargetImageSize(width: (w * e).round(), height: (h * e).round());
    });
    try {
      return (await c.getNextFrame()).image;
    } finally {
      c.dispose();
    }
  }

  @override
  final String nombre;
  final List<String> _rutas;
  final List<ui.Size> _tamanos;

  /// La última página leída, para no abrir el archivo en cada zoom.
  int _pagina = -1;
  Future<ui.Image>? _imagen;

  @override
  int get paginas => _rutas.length;

  @override
  ui.Size tamano(int pagina) => _tamanos[pagina];

  @override
  Future<ui.Image> dibujar(int pagina, ui.Rect zona, int ancho, int alto) async {
    if (_pagina != pagina) {
      unawaited(_imagen?.then((i) => i.dispose(), onError: (_) {}));
      _pagina = pagina;
      _imagen = leer(_rutas[pagina]);
    }
    // Copia propia: otra petición puede cambiar de página mientras tanto.
    final img = await _imagen!.then((i) => i.clone());
    final g = ui.PictureRecorder();
    ui.Canvas(g)
      ..drawColor(const ui.Color(0xffffffff), ui.BlendMode.src)
      ..drawImageRect(img, zona, ui.Rect.fromLTWH(0, 0, ancho.toDouble(), alto.toDouble()),
          ui.Paint()..filterQuality = ui.FilterQuality.medium);
    final dibujo = g.endRecording();
    try {
      return await dibujo.toImage(ancho, alto);
    } finally {
      dibujo.dispose();
      img.dispose();
    }
  }

  @override
  void cerrar() => unawaited(_imagen?.then((i) => i.dispose(), onError: (_) {}));
}
