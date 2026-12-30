// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Exportar una colección a un PDF, con PDFium de verdad (PDFIUM_LIB). COPIA=ruta guarda el resultado.
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/archivos.dart';
import 'package:totalatril/coleccion.dart';
import 'package:totalatril/documento.dart';
import 'package:totalatril/exportar.dart';
import 'package:totalatril/figuras.dart';
import 'package:totalatril/notas_pdf.dart';
import 'package:totalatril/trazos.dart';

import 'fuentes_de_prueba.dart';

final lib = Platform.environment['PDFIUM_LIB'];

void main() {
  if (lib == null) {
    test('exportar', () {}, skip: 'Falta PDFIUM_LIB');
    return;
  }
  late Directory d;
  setUpAll(() async {
    Pdfrx.pdfiumModulePath = lib;
    await pdfrxInitialize();
    await cargarFuentes();
  });
  setUp(() => d = Directory.systemTemp.createTempSync('atril'));
  tearDown(() => d.deleteSync(recursive: true));

  Reciente r(String ruta) => Reciente([ruta], ruta.split('/').last);

  testWidgets('orden, índice con enlaces, marcas, anotaciones y saltos', (t) => t.runAsync(() async {
        final ejemplo = File('assets/ejemplo.pdf').absolute.path;
        final foto = '${d.path}/Himno.png', copia = '${d.path}/Vals ñ 2026-12-29.pdf';
        final g = PictureRecorder();
        Canvas(g).drawRect(const Rect.fromLTWH(0, 0, 200, 300), Paint()..color = const Color(0xff00ff00));
        final i = await g.endRecording().toImage(200, 300);
        File(foto).writeAsBytesSync((await i.toByteData(format: ImageByteFormat.png))!.buffer.asUint8List());
        final doc = await Documento.abrir([ejemplo]);
        final tam = [for (var i = 0; i < doc.paginas; i++) doc.tamano(i)];
        doc.cerrar();
        await escribirNotas(ejemplo, copia, [
          Trazo(pagina: 0, color: const Color(0xffff0000), grosor: 4)
            ..anadir(const Offset(100, 40), 0.5)
            ..anadir(const Offset(300, 40), 0.5),
          Trazo(pagina: 3, color: const Color(0xffd32f2f), grosor: 1.6, forma: Forma.saltoAtras, destino: (1, const Offset(80, 90)))
            ..anadir(const Offset(300, 600), 0.5)
            ..anadir(const Offset(324, 624), 0.5),
        ], tam);
        final vals = Reciente([ejemplo], 'Vals ñ ♯.pdf');
        final c = Coleccion('Concierto de Año Nuevo', [
          Pieza(vals),
          Pieza(r(foto)),
          Pieza(vals, nota: 'Bis'),
          for (var i = 0; i < 26; i++) Pieza(r(foto), nota: 'Una nota larguísima, para ver que no se sale del renglón, número $i'),
        ]);
        final s = await exportarColeccion(ArchivosDisco(), c, {vals: Copia(copia, 'x', '')}, d);
        if (Platform.environment['COPIA'] case final x?) File(s).copySync('$x.coleccion.pdf');
        // 2 de índice, 4 + 1 + 4 y 26 fotos.
        final pdf = await colaPdf.hacer(() => PdfDocument.openFile(s));
        expect(pdf.pages.length, 2 + 9 + 26);
        final marcas = await pdf.loadOutline();
        expect([for (final m in marcas.take(3)) (m.title, m.dest?.pageNumber)],
            [('1. Vals ñ ♯', 3), ('2. Himno', 7), ('3. Vals ñ ♯ (Bis)', 8)]);
        final enlaces = await pdf.pages[0].loadLinks(compact: true);
        expect([for (final e in enlaces.take(3)) e.dest?.pageNumber], [3, 7, 8]);
        final dynamic crudo = await pdf.pages[0].loadText(); // un texto o un objeto, según la versión de pdfrx
        final texto = crudo is String ? crudo : crudo.fullText as String;
        expect(texto, allOf(contains('Concierto de Año Nuevo'), contains('1. Vals ñ ♯'), contains('3. Vals ñ ♯ (Bis)')));
        await colaPdf.hacer(pdf.dispose);
        // Las anotaciones de la pieza repetida están en las dos, y sus saltos no se salen de la suya.
        final l = (await leerNotas(s, '${d.path}/limpio.pdf'))!;
        expect([for (final x in l) (x.pagina, x.destino?.$1)], [(2, null), (5, 3), (7, null), (10, 8)]);
        expect({for (final x in l) x.id}.length, 4);
        // Sin índice ni anotaciones.
        final otra = Directory('${d.path}/2')..createSync();
        final n = await exportarColeccion(ArchivosDisco(), Coleccion('x', c.piezas.take(3).toList()), const {}, otra,
            conIndice: false, conNotas: false);
        final sin = await colaPdf.hacer(() => PdfDocument.openFile(n));
        expect(sin.pages.length, 9);
        expect([for (final m in await sin.loadOutline()) m.dest?.pageNumber], [1, 5, 6]);
        await colaPdf.hacer(sin.dispose);
        expect(await leerNotas(n, '${d.path}/nada.pdf'), isNull);
        // Si una falla, dice cuál.
        await expectLater(
            exportarColeccion(ArchivosDisco(), Coleccion('x', [Pieza(r('${d.path}/no.pdf'))]), const {}, otra),
            throwsA(isA<FormatException>().having((e) => e.message, 'motivo', contains('«no.pdf»'))));
      }));
}
