// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

part of 'notas_pdf.dart';

/// Pone las páginas de [origen] en las hojas de [caras], con las anotaciones ya pegadas al papel. [origen] no se toca.
Future<void> componerHojas(String origen, String salida, List<Cara> caras, {bool color = true}) async {
  final lib = Pdfrx.pdfiumModulePath;
  await _enCola(() => Isolate.run(() => _Pdfium(lib).componer(origen, salida, caras, color)));
}

extension on _Pdfium {
  void componer(String origen, String salida, List<Cara> caras, bool color) {
    final nuevo = _l.lookupFunction<_P Function(), _P Function()>('FPDF_CreateNewDocument');
    final hoja = _l.lookupFunction<_P Function(_P, Int, Double, Double), _P Function(_P, int, double, double)>('FPDFPage_New');
    final pegar = _l.lookupFunction<Int Function(_P, Int), int Function(_P, int)>('FPDFPage_Flatten');
    final sacar = _l.lookupFunction<_P Function(_P, _P, Int), _P Function(_P, _P, int)>('FPDF_NewXObjectFromPage');
    final objeto = _l.lookupFunction<_P Function(_P), _P Function(_P)>('FPDF_NewFormObjectFromXObject');
    final soltar = _l.lookupFunction<Void Function(_P), void Function(_P)>('FPDF_CloseXObject');
    final recta = _l.lookupFunction<_P Function(Float, Float, Float, Float), _P Function(double, double, double, double)>(
        'FPDFPageObj_CreateNewRect');

    final hechas = _conDocumento(origen, (doc) {
      final d = nuevo();
      if (d == nullptr) throw StateError('No se puede crear el PDF.');
      final sacadas = <int, (_P, double)>{};
      try {
        // El dibujo de cada página, una sola vez aunque se repita.
        for (final p in {for (final c in caras) for (final x in c.puestas) x.pagina}) {
          _conPagina(doc, p, (h) {
            if (pegar(h, 1) == 0) throw StateError('No se han podido unir las anotaciones de la página ${p + 1}.');
          });
          // PDFium la entrega ya girada y recortada, contando desde su esquina de abajo.
          sacadas[p] = _conPagina(doc, p, (h) {
            final f = sacar(d, doc, p);
            if (f == nullptr) throw StateError('No se puede copiar la página ${p + 1}.');
            return (f, _alto(h));
          });
        }
        for (final (i, c) in caras.indexed) {
          final h = hoja(d, i, c.hoja.width, c.hoja.height);
          if (h == nullptr) throw StateError('No se puede crear la hoja ${i + 1}.');
          try {
            for (final x in c.puestas) {
              final (f, alto) = sacadas[x.pagina]!;
              final n = objeto(f);
              if (n == nullptr) throw StateError('No se puede poner la página ${x.pagina + 1}.');
              // De los puntos del PDF a los de la página vista (d), y de ahí a la hoja, que cuenta desde abajo.
              Offset aHoja(Offset q) {
                final dx = q.dx, dy = alto - q.dy;
                final s = x.girada
                    ? Offset(x.sitio.right - dy * x.escala, x.sitio.top + dx * x.escala)
                    : Offset(x.sitio.left + dx * x.escala, x.sitio.top + dy * x.escala);
                return Offset(s.dx, c.hoja.height - s.dy);
              }

              final e = aHoja(Offset.zero), eu = aHoja(const Offset(1, 0)) - e, ev = aHoja(const Offset(0, 1)) - e;
              _colocar(n, eu.dx, eu.dy, ev.dx, ev.dy, e.dx, e.dy);
              _enPagina(h, n);
            }
            if (!color && c.puestas.isNotEmpty) {
              // Una mano de «saturación cero» por encima: quita el color sin tocar lo claro ni lo oscuro, y sigue siendo nítido.
              final r = recta(0, 0, c.hoja.width, c.hoja.height);
              _colorDentro(r, 255, 255, 255, 255);
              _modo(r, 1, 0);
              using((a) => _mezcla(r, 'Saturation'.toNativeUtf8(allocator: a)));
              _enPagina(h, r);
            }
            _Pdfium._bien(_generar(h), 'hoja');
          } finally {
            _cerrarPagina(h);
          }
        }
        _grabar(d, salida);
        return _paginas(d);
      } finally {
        for (final (f, _) in sacadas.values) {
          soltar(f);
        }
        _cerrar(d);
      }
    });
    if (hechas != caras.length || _conDocumento(salida, _paginas) != caras.length) throw StateError('El PDF no ha quedado completo.');
  }
}
