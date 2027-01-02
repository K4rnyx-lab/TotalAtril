// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:convert';
import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Size;

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdfrx/pdfrx.dart';

import 'figuras.dart';
import 'hojas.dart';
import 'letra.dart';
import 'trazos.dart';

part 'hojas_pdf.dart';

/// Cola para PDFium, que no admite dos tareas a la vez: ni al dibujar, ni al abrir, ni al guardar.
class Cola {
  Future<void> _ultima = Future.value();

  Future<T> hacer<T>(Future<T> Function() tarea) {
    // En la zona raíz: así no depende de que siga viva la de quien la pidió. El resultado, bueno o malo, va a la suya.
    final c = Completer<T>();
    Zone.root.run(() => _ultima = _ultima.then((_) => tarea()).then(c.complete, onError: c.completeError));
    return c.future;
  }
}

final colaPdf = Cola();

bool _despierto = false;

/// Para llamar a PDFium directamente. Lo pone en marcha pdfrx al abrir el primer documento: antes, cualquier llamada cierra la
/// aplicación, así que se abre uno mínimo.
Future<T> _enCola<T>(Future<T> Function() tarea) => colaPdf.hacer(() async {
      if (!_despierto) {
        final d = await PdfDocument.openData(ascii.encode('%PDF-1.4\n1 0 obj\n<</Type/Catalog/Pages 2 0 R>>\nendobj\n'
            '2 0 obj\n<</Type/Pages/Count 1/Kids[3 0 R]>>\nendobj\n3 0 obj\n<</Type/Page/Parent 2 0 R/MediaBox[0 0 9 9]>>\nendobj\n'
            'trailer\n<</Root 1 0 R>>\n%%EOF\n'));
        await d.dispose();
        _despierto = true;
      }
      return tarea();
    });

/// Escribe en [salida] el PDF [base] con [trazos] como anotaciones estándar de tinta. [base] no se toca.
/// [tamanos]: el de cada página en el que están medidos los trazos.
Future<void> escribirNotas(String base, String salida, List<Trazo> trazos, List<Size> tamanos) async {
  final lib = Pdfrx.pdfiumModulePath;
  final datos = [
    for (final t in trazos) (jsonEncode(t.json()), t.texto == null ? const <Renglon>[] : renglones(t)),
  ];
  final letras = <String, Uint8List>{};
  for (final (_, l) in datos) {
    for (final r in l) {
      letras[r.$2] ??= Uint8List.sublistView(await rootBundle.load(r.$2));
    }
  }
  final t = [for (final s in tamanos) (s.width, s.height)];
  await _enCola(() => Isolate.run(() => _Pdfium(lib).escribir(base, salida, datos, t, letras)));
}

/// Los trazos de TotalAtril que hay en [ruta]. Si hay, deja en [limpio] el PDF sin ellos (y con las anotaciones de otros
/// programas), para dibujarlos aparte y poder cambiarlos. null si no hay ninguno.
Future<List<Trazo>?> leerNotas(String ruta, String limpio) async {
  final lib = Pdfrx.pdfiumModulePath;
  final l = await _enCola(() => Isolate.run(() => _tieneMarca(ruta) ? _Pdfium(lib).leer(ruta, limpio) : null));
  if (l == null) return null;
  return [for (final (n, s) in l) ?Trazo.leer(jsonDecode(s), pagina: n)];
}

/// Añade a [base] todas las hojas de [otros], en orden, y escribe [textos] (página, renglones y tamaño) en las que ya tenía.
/// [hojasVacias]: las primeras de [base] que sobran.
Future<void> unirPdf(String base, List<String> otros, String salida, List<(int, List<Renglon>, double)> textos,
    {int hojasVacias = 0}) async {
  final lib = Pdfrx.pdfiumModulePath;
  final letras = <String, Uint8List>{};
  for (final (_, l, _) in textos) {
    for (final r in l) {
      letras[r.$2] ??= Uint8List.sublistView(await rootBundle.load(r.$2));
    }
  }
  await _enCola(() => Isolate.run(() => _Pdfium(lib).unir(base, otros, salida, textos, letras, hojasVacias)));
}

/// Texto, archivo de la fuente y sitio, en puntos de la página desde la esquina de la caja.
typedef Renglon = (String, String, double, double);

const _clave = 'TotalAtril';

/// Mirar los bytes es mucho más rápido que abrir todas las páginas. Si otro programa ha vuelto a escribir el PDF
/// comprimiéndolo todo, no se encuentra: las anotaciones se ven igual, pero ya no se pueden cambiar.
bool _tieneMarca(String ruta) {
  final f = File(ruta).openSync();
  try {
    final busca = ascii.encode('/$_clave');
    const n = 1 << 20;
    var cola = <int>[];
    while (true) {
      final b = f.readSync(n);
      if (b.isEmpty) return false;
      final t = [...cola, ...b.take(busca.length)];
      for (final l in [t, b]) {
        for (var i = l.indexOf(busca.first); i >= 0 && i <= l.length - busca.length; i = l.indexOf(busca.first, i + 1)) {
          var k = 1;
          while (k < busca.length && l[i + k] == busca[k]) {
            k++;
          }
          if (k == busca.length) return true;
        }
      }
      cola = b.sublist(math.max(0, b.length - busca.length));
    }
  } finally {
    f.closeSync();
  }
}

typedef _P = Pointer<Void>;
typedef IntSize = UintPtr;

final class _Escritor extends Struct {
  @Int()
  external int version;
  external Pointer<NativeFunction<Int Function(Pointer<_Escritor>, Pointer<Uint8>, UnsignedLong)>> bloque;
}

final class _Punto extends Struct {
  @Float()
  external double x;
  @Float()
  external double y;
}

final class _Rect extends Struct {
  @Float()
  external double left;
  @Float()
  external double top;
  @Float()
  external double right;
  @Float()
  external double bottom;
}

/// Las funciones de PDFium que no ofrece pdfrx. La biblioteca ya está iniciada por él.
class _Pdfium {
  _Pdfium(String? ruta)
      : _l = DynamicLibrary.open(ruta ??
            (Platform.isWindows
                ? 'pdfium.dll'
                : Platform.isAndroid
                    ? 'libpdfium.so'
                    : '${File(Platform.resolvedExecutable).parent.path}/lib/libpdfium.so'));
  final DynamicLibrary _l;

  late final _abrir = _l.lookupFunction<_P Function(_P, IntSize, _P), _P Function(_P, int, _P)>('FPDF_LoadMemDocument64');
  late final _error = _l.lookupFunction<UnsignedLong Function(), int Function()>('FPDF_GetLastError');
  late final _cerrar = _l.lookupFunction<Void Function(_P), void Function(_P)>('FPDF_CloseDocument');
  late final _paginas = _l.lookupFunction<Int Function(_P), int Function(_P)>('FPDF_GetPageCount');
  late final _pagina = _l.lookupFunction<_P Function(_P, Int), _P Function(_P, int)>('FPDF_LoadPage');
  late final _cerrarPagina = _l.lookupFunction<Void Function(_P), void Function(_P)>('FPDF_ClosePage');
  late final _ancho = _l.lookupFunction<Float Function(_P), double Function(_P)>('FPDF_GetPageWidthF');
  late final _aPagina = _l.lookupFunction<
      Int Function(_P, Int, Int, Int, Int, Int, Int, Int, Pointer<Double>, Pointer<Double>),
      int Function(_P, int, int, int, int, int, int, int, Pointer<Double>, Pointer<Double>)>('FPDF_DeviceToPage');
  late final _nota = _l.lookupFunction<_P Function(_P, Int), _P Function(_P, int)>('FPDFPage_CreateAnnot');
  late final _cuantas = _l.lookupFunction<Int Function(_P), int Function(_P)>('FPDFPage_GetAnnotCount');
  late final _dame = _l.lookupFunction<_P Function(_P, Int), _P Function(_P, int)>('FPDFPage_GetAnnot');
  late final _soltar = _l.lookupFunction<Void Function(_P), void Function(_P)>('FPDFPage_CloseAnnot');
  late final _quitar = _l.lookupFunction<Int Function(_P, Int), int Function(_P, int)>('FPDFPage_RemoveAnnot');
  late final _color = _l.lookupFunction<Int Function(_P, Int, UnsignedInt, UnsignedInt, UnsignedInt, UnsignedInt),
      int Function(_P, int, int, int, int, int)>('FPDFAnnot_SetColor');
  late final _borde = _l.lookupFunction<Int Function(_P, Float, Float, Float), int Function(_P, double, double, double)>(
      'FPDFAnnot_SetBorder');
  late final _rect =
      _l.lookupFunction<Int Function(_P, Pointer<_Rect>), int Function(_P, Pointer<_Rect>)>('FPDFAnnot_SetRect');
  late final _avisos = _l.lookupFunction<Int Function(_P, Int), int Function(_P, int)>('FPDFAnnot_SetFlags');
  late final _tinta = _l.lookupFunction<Int Function(_P, Pointer<_Punto>, IntSize), int Function(_P, Pointer<_Punto>, int)>(
      'FPDFAnnot_AddInkStroke');
  late final _dibujo =
      _l.lookupFunction<Int Function(_P, Int, Pointer<Utf16>), int Function(_P, int, Pointer<Utf16>)>('FPDFAnnot_SetAP');
  late final _anadir = _l.lookupFunction<Int Function(_P, _P), int Function(_P, _P)>('FPDFAnnot_AppendObject');
  late final _poner = _l.lookupFunction<Int Function(_P, Pointer<Utf8>, Pointer<Utf16>),
      int Function(_P, Pointer<Utf8>, Pointer<Utf16>)>('FPDFAnnot_SetStringValue');
  late final _tiene =
      _l.lookupFunction<Int Function(_P, Pointer<Utf8>), int Function(_P, Pointer<Utf8>)>('FPDFAnnot_HasKey');
  late final _texto = _l.lookupFunction<UnsignedLong Function(_P, Pointer<Utf8>, Pointer<Utf16>, UnsignedLong),
      int Function(_P, Pointer<Utf8>, Pointer<Utf16>, int)>('FPDFAnnot_GetStringValue');
  late final _camino = _l.lookupFunction<_P Function(Float, Float), _P Function(double, double)>('FPDFPageObj_CreateNewPath');
  late final _linea =
      _l.lookupFunction<Int Function(_P, Float, Float), int Function(_P, double, double)>('FPDFPath_LineTo');
  late final _curva = _l.lookupFunction<Int Function(_P, Float, Float, Float, Float, Float, Float),
      int Function(_P, double, double, double, double, double, double)>('FPDFPath_BezierTo');
  late final _modo = _l.lookupFunction<Int Function(_P, Int, Int), int Function(_P, int, int)>('FPDFPath_SetDrawMode');
  late final _colorLinea = _l.lookupFunction<Int Function(_P, UnsignedInt, UnsignedInt, UnsignedInt, UnsignedInt),
      int Function(_P, int, int, int, int)>('FPDFPageObj_SetStrokeColor');
  late final _grosor = _l.lookupFunction<Int Function(_P, Float), int Function(_P, double)>('FPDFPageObj_SetStrokeWidth');
  late final _punta = _l.lookupFunction<Int Function(_P, Int), int Function(_P, int)>('FPDFPageObj_SetLineCap');
  late final _union = _l.lookupFunction<Int Function(_P, Int), int Function(_P, int)>('FPDFPageObj_SetLineJoin');
  late final _mezcla =
      _l.lookupFunction<Void Function(_P, Pointer<Utf8>), void Function(_P, Pointer<Utf8>)>('FPDFPageObj_SetBlendMode');
  late final _ir = _l.lookupFunction<Int Function(_P, Float, Float), int Function(_P, double, double)>('FPDFPath_MoveTo');
  late final _juntar = _l.lookupFunction<Int Function(_P), int Function(_P)>('FPDFPath_Close');
  late final _colorDentro = _l.lookupFunction<Int Function(_P, UnsignedInt, UnsignedInt, UnsignedInt, UnsignedInt),
      int Function(_P, int, int, int, int)>('FPDFPageObj_SetFillColor');
  late final _letra = _l.lookupFunction<_P Function(_P, Pointer<Uint8>, Uint32, Int, Int),
      _P Function(_P, Pointer<Uint8>, int, int, int)>('FPDFText_LoadFont');
  late final _soltarLetra = _l.lookupFunction<Void Function(_P), void Function(_P)>('FPDFFont_Close');
  late final _objetoTexto =
      _l.lookupFunction<_P Function(_P, _P, Float), _P Function(_P, _P, double)>('FPDFPageObj_CreateTextObj');
  late final _ponerTexto =
      _l.lookupFunction<Int Function(_P, Pointer<Utf16>), int Function(_P, Pointer<Utf16>)>('FPDFText_SetText');
  late final _colocar = _l.lookupFunction<Void Function(_P, Double, Double, Double, Double, Double, Double),
      void Function(_P, double, double, double, double, double, double)>('FPDFPageObj_Transform');
  late final _importar = _l.lookupFunction<Int Function(_P, _P, Pointer<Utf8>, Int), int Function(_P, _P, Pointer<Utf8>, int)>(
      'FPDF_ImportPages');
  late final _quitarPagina = _l.lookupFunction<Void Function(_P, Int), void Function(_P, int)>('FPDFPage_Delete');
  late final _alto = _l.lookupFunction<Float Function(_P), double Function(_P)>('FPDF_GetPageHeightF');
  late final _enPagina = _l.lookupFunction<Void Function(_P, _P), void Function(_P, _P)>('FPDFPage_InsertObject');
  late final _generar = _l.lookupFunction<Int Function(_P), int Function(_P)>('FPDFPage_GenerateContent');
  late final _guardar = _l.lookupFunction<Int Function(_P, Pointer<_Escritor>, UnsignedLong),
      int Function(_P, Pointer<_Escritor>, int)>('FPDF_SaveAsCopy');

  /// Se lee entero en memoria: en Windows, PDFium no abre bien algunas rutas con acentos.
  T _conDocumento<T>(String ruta, T Function(_P doc) f) {
    final b = File(ruta).readAsBytesSync();
    final m = malloc<Uint8>(b.isEmpty ? 1 : b.length);
    try {
      m.asTypedList(b.length).setAll(0, b);
      final d = _abrir(m.cast(), b.length, nullptr);
      if (d == nullptr) {
        throw FormatException(_error() == 4 ? 'El PDF tiene contraseña.' : 'El PDF está dañado o no se puede leer.');
      }
      try {
        return f(d);
      } finally {
        _cerrar(d);
      }
    } finally {
      malloc.free(m);
    }
  }

  T _conPagina<T>(_P doc, int n, T Function(_P p) f) {
    final p = _pagina(doc, n);
    if (p == nullptr) throw FormatException('No se puede leer la página ${n + 1} del PDF.');
    try {
      return f(p);
    } finally {
      _cerrarPagina(p);
    }
  }

  static void _bien(int r, String que) {
    if (r == 0) throw StateError('No se ha podido guardar una anotación ($que).');
  }

  Map<String, _P> _cargar(_P doc, Map<String, Uint8List> letras) => {
        for (final MapEntry(:key, :value) in letras.entries)
          key: using((a) {
            final m = a<Uint8>(value.length)..asTypedList(value.length).setAll(0, value);
            final f = _letra(doc, m, value.length, 2, 1); // TrueType, con todas sus letras
            if (f == nullptr) _bien(0, 'fuente');
            return f;
          }),
      };

  void unir(String base, List<String> otros, String salida, List<(int, List<Renglon>, double)> textos,
      Map<String, Uint8List> letras, int hojasVacias) {
    final hojas = _conDocumento(base, (doc) {
      final cargadas = _cargar(doc, letras);
      final deEsta = <int, List<(List<Renglon>, double)>>{};
      for (final (n, l, tam) in textos) {
        (deEsta[n] ??= []).add((l, tam));
      }
      for (final MapEntry(key: n, value: l) in deEsta.entries) {
        _conPagina(doc, n, (p) => using((a) {
              final alto = _alto(p);
              for (final (renglones, tam) in l) {
                for (final (s, f, x, y) in renglones) {
                  final o = _objetoTexto(doc, cargadas[f]!, tam);
                  _bien(_ponerTexto(o, s.toNativeUtf16(allocator: a)), 'índice');
                  _colocar(o, 1, 0, 0, 1, x, alto - y);
                  _enPagina(p, o);
                }
              }
              _bien(_generar(p), 'índice');
            }));
      }
      cargadas.values.forEach(_soltarLetra);
      var cuantas = _paginas(doc);
      for (final r in otros) {
        cuantas += _conDocumento(r, (otro) {
          if (_importar(doc, otro, nullptr, _paginas(doc)) == 0) throw const FormatException('No se han podido copiar las hojas de una partitura.');
          return _paginas(otro);
        });
      }
      for (var i = 0; i < hojasVacias; i++) {
        _quitarPagina(doc, 0);
      }
      _grabar(doc, salida);
      return cuantas - hojasVacias;
    });
    final n = _conDocumento(salida, _paginas);
    if (n != hojas) throw StateError('El PDF no ha quedado completo ($n/$hojas hojas).');
  }

  void escribir(String base, String salida, List<(String, List<Renglon>)> datos, List<(double, double)> tamanos,
      Map<String, Uint8List> letras) {
    final porPagina = <int, List<(Trazo, List<Renglon>)>>{};
    for (final (s, r) in datos) {
      final t = Trazo.leer(jsonDecode(s))!;
      (porPagina[t.pagina] ??= []).add((t, r));
    }
    final hojas = _conDocumento(base, (doc) {
      final cargadas = _cargar(doc, letras);
      for (final MapEntry(key: n, value: l) in porPagina.entries) {
        _conPagina(doc, n, (p) => using((a) {
              // Del tamaño en que se midieron los trazos al sistema del PDF, con su giro y su recorte.
              final x = a<Double>(), y = a<Double>();
              Offset esquina(int dx, int dy) {
                _bien(_aPagina(p, 0, 0, 10000, 10000, 0, dx, dy, x, y), 'medidas');
                return Offset(x.value, y.value);
              }

              final (w, h) = tamanos[n];
              final o = esquina(0, 0), ux = (esquina(10000, 0) - o) / w, uy = (esquina(0, 10000) - o) / h;
              for (final (t, r) in l) {
                _escribirTrazo(a, doc, p, t, r, cargadas, o, ux, uy, _ancho(p) / w);
              }
            }));
      }
      cargadas.values.forEach(_soltarLetra);
      _grabar(doc, salida);
      return _paginas(doc);
    });
    // Comprobación: se abre lo escrito y están todas las hojas y todas las anotaciones.
    _conDocumento(salida, (doc) {
      var n = 0;
      for (final k in porPagina.keys) {
        n += _conPagina(doc, k, (p) => _propias(p).length);
      }
      if (_paginas(doc) != hojas || n != datos.length) throw StateError('La copia no ha quedado completa (${_paginas(doc)}/$hojas hojas, $n/${datos.length} anotaciones).');
    });
  }

  void _escribirTrazo(Arena a, _P doc, _P p, Trazo t, List<Renglon> texto, Map<String, _P> letras, Offset origen,
      Offset ux, Offset uy, double tamano) {
    Offset aPdf(Offset q) => origen + ux * q.dx + uy * q.dy;
    final gordo = t.grosor * ux.distance;
    final figura = [if (t.forma != null) for (final c in t.contornos) c.pasar(aPdf)];
    final l = t.limites;
    final marco = [for (final e in t.enmarcado) aPdf(e)];
    final q = t.texto != null
        ? [for (final e in t.esquinas) aPdf(e)]
        : t.forma != null
            ? [for (final c in figura) ...c.puntos]
            : [for (final o in t.puntos) aPdf(o)];
    // Tinta, o sello si es texto: son las dos que admiten llevar dibujo propio.
    final nota = _nota(p, t.texto == null ? 15 : 13);
    if (nota == nullptr) _bien(0, 'crear');
    try {
      final c = t.color.toARGB32();
      final (al, r, g, b) = (c >> 24 & 255, c >> 16 & 255, c >> 8 & 255, c & 255);
      if (t.texto == null) _bien(_color(nota, 0, r, g, b, al), 'color');
      if (t.texto == null) _bien(_borde(nota, 0, 0, t.marcador || t.forma != null ? gordo : gordo * Trazo.factor(t.presiones.first)), 'grosor');
      final m = math.max(gordo * 1.6, (t.marco?.$2 ?? 0) * ux.distance) + 1, todo = [...q, ...marco];
      final rect = a<_Rect>();
      rect.ref
        ..left = todo.map((o) => o.dx).reduce(math.min) - m
        ..right = todo.map((o) => o.dx).reduce(math.max) + m
        ..bottom = todo.map((o) => o.dy).reduce(math.min) - m
        ..top = todo.map((o) => o.dy).reduce(math.max) + m;
      _bien(_rect(nota, rect), 'sitio');
      _avisos(nota, 4); // que también se imprima
      for (final q in t.texto != null ? const <List<Offset>>[] : t.forma == null ? [q] : [for (final c in figura) c.puntos]) {
        final puntos = a<_Punto>(q.length);
        for (var i = 0; i < q.length; i++) {
          puntos[i]
            ..x = q[i].dx
            ..y = q[i].dy;
        }
        if (_tinta(nota, puntos, q.length) < 0) _bien(0, 'trazo');
      }
      if (marco.isNotEmpty) _marcar(nota, t.lineaMarco!.pasar(aPdf), t.marco!.$1.toARGB32(), t.marco!.$2 * ux.distance);
      if (t.texto != null) {
        for (final (s, f, x, y) in texto) {
          final o = _objetoTexto(doc, letras[f]!, t.grosor);
          _bien(_ponerTexto(o, s.toNativeUtf16(allocator: a)), 'texto');
          _colorDentro(o, r, g, b, al);
          final d = aPdf(girar(t.puntos.first + Offset(x, y), l.center, t.giro));
          // Cada letra, también girada: hacia dónde va el renglón y hacia dónde es arriba.
          final h = girar(const Offset(1, 0), Offset.zero, t.giro), v = girar(const Offset(0, 1), Offset.zero, t.giro);
          final gx = ux * h.dx + uy * h.dy, gy = ux * v.dx + uy * v.dy;
          _colocar(o, gx.dx, gx.dy, -gy.dx, -gy.dy, d.dx, d.dy);
          _bien(_anadir(nota, o), 'texto');
        }
      } else if (t.forma != null) {
        _figura(nota, figura, t, gordo, r, g, b, al);
      } else if (t.marcador) {
        _marcador(a, nota, q, gordo, r, g, b, al);
      } else {
        _bien(_dibujo(nota, 0, _lapiz(t, q, gordo, r, g, b).toNativeUtf16(allocator: a)), 'dibujo');
      }
      _bien(
          _poner(nota, _clave.toNativeUtf8(allocator: a), jsonEncode(t.json(tamano)).toNativeUtf16(allocator: a)), 'datos');
    } finally {
      _soltar(nota);
    }
  }

  /// Los mismos puntos medios que en pantalla: cada tramo es (control, final) de una curva cuadrática.
  static Iterable<(Offset, Offset)> _tramos(List<Offset> q) sync* {
    for (var i = 1; i < q.length - 1; i++) {
      yield (q[i], (q[i] + q[i + 1]) / 2);
    }
    yield (q.last, q.last);
  }

  static List<Offset> _cubica(Offset de, Offset control, Offset a) =>
      [de + (control - de) * (2 / 3), a + (control - a) * (2 / 3), a];

  static String _lapiz(Trazo t, List<Offset> q, double gordo, int r, int g, int b) {
    String n(double v) => v.toStringAsFixed(3);
    String o(Offset p) => '${n(p.dx)} ${n(p.dy)}';
    final s = StringBuffer('q 1 J 1 j ${n(r / 255)} ${n(g / 255)} ${n(b / 255)} RG ');
    if (q.length == 1 || t.grosorFijo) {
      s.write('${n(gordo * Trazo.factor(t.presiones.first))} w ${o(q.first)} m ');
      if (q.length == 1) {
        s.write('${o(q.first + const Offset(0.01, 0))} l ');
      } else {
        var de = q.first;
        for (final (c, a) in _tramos(q)) {
          s.write('${_cubica(de, c, a).map(o).join(' ')} c ');
          de = a;
        }
      }
      s.write('S ');
    } else {
      for (var i = 1; i < q.length; i++) {
        s.write('${n(gordo * Trazo.factor((t.presiones[i] + t.presiones[i - 1]) / 2))} w ${o(q[i - 1])} m ${o(q[i])} l S ');
      }
    }
    s.write('Q');
    return s.toString();
  }

  /// Como objeto y no como texto: así PDFium guarda también la transparencia, y las notas de debajo siguen negras.
  void _marcador(Arena a, _P nota, List<Offset> q, double gordo, int r, int g, int b, int al) {
    final c = _camino(q.first.dx, q.first.dy);
    if (q.length == 1) {
      _linea(c, q.first.dx + 0.01, q.first.dy);
    } else {
      var de = q.first;
      for (final (k, f) in _tramos(q)) {
        final x = _cubica(de, k, f);
        _curva(c, x[0].dx, x[0].dy, x[1].dx, x[1].dy, x[2].dx, x[2].dy);
        de = f;
      }
    }
    _modo(c, 0, 1);
    _colorLinea(c, r, g, b, al);
    _grosor(c, gordo);
    _punta(c, 1);
    _union(c, 1);
    _mezcla(c, 'Multiply'.toNativeUtf8(allocator: a));
    _bien(_anadir(nota, c), 'marcador');
  }

  void _marcar(_P nota, Camino m, int c, double gordo) {
    final o = _camino(m.inicio.dx, m.inicio.dy);
    for (final x in m.tramos) {
      x.length == 1 ? _linea(o, x[0].dx, x[0].dy) : _curva(o, x[0].dx, x[0].dy, x[1].dx, x[1].dy, x[2].dx, x[2].dy);
    }
    _juntar(o);
    _modo(o, 0, 1);
    _colorLinea(o, c >> 16 & 255, c >> 8 & 255, c & 255, c >> 24 & 255);
    _grosor(o, gordo);
    _union(o, 1);
    _bien(_anadir(nota, o), 'marco');
  }

  void _figura(_P nota, List<Camino> l, Trazo t, double gordo, int r, int g, int b, int al) {
    final o = _camino(l.first.inicio.dx, l.first.inicio.dy);
    for (final c in l) {
      if (c != l.first) _ir(o, c.inicio.dx, c.inicio.dy);
      for (final x in c.tramos) {
        x.length == 1
            ? _linea(o, x[0].dx, x[0].dy)
            : _curva(o, x[0].dx, x[0].dy, x[1].dx, x[1].dy, x[2].dx, x[2].dy);
      }
      if (c.cerrado) _juntar(o);
    }
    // Un signo va lleno y sin borde, como la letra.
    final sello = t.sello != null;
    final dentro = sello ? t.color.toARGB32() : t.dentro?.toARGB32();
    _modo(o, dentro == null ? 0 : sello || t.destino != null ? 2 : 1, sello ? 0 : 1);
    if (dentro != null) _colorDentro(o, dentro >> 16 & 255, dentro >> 8 & 255, dentro & 255, dentro >> 24 & 255);
    _colorLinea(o, r, g, b, al);
    _grosor(o, gordo);
    _punta(o, 1);
    _union(o, 1);
    _bien(_anadir(nota, o), 'figura');
  }

  /// Índice y datos de las anotaciones de TotalAtril de una página.
  List<(int, String)> _propias(_P p) => using((a) {
        final k = _clave.toNativeUtf8(allocator: a);
        final l = <(int, String)>[];
        for (var i = 0; i < _cuantas(p); i++) {
          final nota = _dame(p, i);
          if (nota == nullptr) continue;
          try {
            if (_tiene(nota, k) == 0) continue;
            final n = _texto(nota, k, nullptr, 0);
            final b = a<Uint8>(n + 2).cast<Utf16>();
            _texto(nota, k, b, n);
            final s = b.toDartString(length: math.max(0, n ~/ 2 - 1));
            if (_entendible(s)) l.add((i, s));
          } finally {
            _soltar(nota);
          }
        }
        return l;
      });

  static bool _entendible(String s) {
    try {
      return Trazo.leer(jsonDecode(s)) != null;
    } catch (_) {
      return false; // se deja donde está, como la de otro programa
    }
  }

  List<(int, String)>? leer(String ruta, String limpio) => _conDocumento(ruta, (doc) {
        final l = <(int, String)>[];
        for (var n = 0; n < _paginas(doc); n++) {
          _conPagina(doc, n, (p) {
            final x = _propias(p);
            l.addAll([for (final (_, s) in x) (n, s)]);
            for (final (i, _) in x.reversed) {
              _bien(_quitar(p, i), 'leer');
            }
          });
        }
        if (l.isEmpty) return null;
        _grabar(doc, limpio);
        return l;
      });

  /// Siempre entero (2): añadir solo lo nuevo (1) pierde los cambios en las páginas que ya había.
  void _grabar(_P doc, String ruta) {
    final f = File(ruta).openSync(mode: FileMode.write);
    Object? fallo;
    final c = NativeCallable<Int Function(Pointer<_Escritor>, Pointer<Uint8>, UnsignedLong)>.isolateLocal(
      (Pointer<_Escritor> _, Pointer<Uint8> d, int n) {
        try {
          f.writeFromSync(d.asTypedList(n));
          return 1;
        } catch (e) {
          fallo = e;
          return 0;
        }
      },
      exceptionalReturn: 0,
    );
    final e = malloc<_Escritor>();
    try {
      e.ref
        ..version = 1
        ..bloque = c.nativeFunction;
      final r = _guardar(doc, e, 2);
      if (fallo != null) throw fallo!;
      _bien(r, 'archivo');
      f.flushSync();
    } finally {
      malloc.free(e);
      c.close();
      f.closeSync();
    }
  }
}

