// Anotaciones en el PDF, con PDFium de verdad (PDFIUM_LIB).
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/documento.dart';
import 'package:totalatril/notas_pdf.dart';
import 'package:totalatril/trazos.dart';

final lib = Platform.environment['PDFIUM_LIB'];

Trazo linea(int pagina, List<Offset> p, {bool marca = false, bool presion = false, Color? color}) {
  final t = Trazo(
      pagina: pagina, color: color ?? (marca ? const Color(0x99ffeb3b) : const Color(0xffd32f2f)), grosor: marca ? 12 : 1.6, marcador: marca);
  for (var i = 0; i < p.length; i++) {
    t.anadir(p[i], presion ? i / p.length : 0.5);
  }
  return t;
}

Future<Color> pixel(Documento d, int pagina, Offset p) async {
  final i = await d.dibujar(pagina, Rect.fromCenter(center: p, width: 1, height: 1), 1, 1);
  final b = (await i.toByteData())!;
  return Color.fromARGB(255, b.getUint8(0), b.getUint8(1), b.getUint8(2));
}

void main() {
  if (lib == null) {
    test('notas', () {}, skip: 'Falta PDFIUM_LIB');
    return;
  }
  late Directory d;
  setUpAll(() async {
    Pdfrx.pdfiumModulePath = lib;
    await pdfrxInitialize();
  });
  setUp(() => d = Directory.systemTemp.createTempSync('atril'));
  tearDown(() => d.deleteSync(recursive: true));

  testWidgets('guardar, ver, volver a abrir y cambiar', (t) => t.runAsync(() async {
        final original = File('assets/ejemplo.pdf').readAsBytesSync();
        final doc = await Documento.abrir(['assets/ejemplo.pdf']);
        final tam = [for (var i = 0; i < doc.paginas; i++) doc.tamano(i)];
        final trazos = [
          linea(0, const [Offset(100, 50), Offset(150, 50), Offset(200, 50)]),
          linea(0, const [Offset(100, 30), Offset(200, 30)], presion: true),
          linea(2, const [Offset(300, 40), Offset(400, 40)], marca: true),
          linea(3, const [Offset(20, 20)]),
        ];
        final sal = '${d.path}/Año ñ.pdf';
        await escribirNotas('assets/ejemplo.pdf', sal, trazos, tam);
        if (Platform.environment['COPIA'] case final c?) File(sal).copySync(c);
        expect(File('assets/ejemplo.pdf').readAsBytesSync(), original);
        // Se ve en un programa cualquiera.
        final copia = await Documento.abrir([sal]);
        final rojo = await pixel(copia, 0, const Offset(150, 50));
        expect(rojo.r - rojo.g, greaterThan(0.4));
        final amarillo = await pixel(copia, 2, const Offset(350, 40));
        expect(amarillo.r - amarillo.b, greaterThan(0.3));
        copia.cerrar();
        // Y se vuelven a poder cambiar.
        final limpio = '${d.path}/limpio.pdf';
        final l = (await leerNotas(sal, limpio))!;
        expect([for (final x in l) x.id], [for (final x in trazos) x.id]);
        expect(l[1].presiones.last, 0.5);
        expect(l[2].marcador, isTrue);
        expect((l[0].puntos[1] - const Offset(150, 50)).distance, lessThan(0.02));
        final base = await Documento.abrir([limpio]);
        expect(await pixel(base, 0, const Offset(150, 50)), const Color(0xffffffff));
        base.cerrar();
        expect(await leerNotas(limpio, '${d.path}/no.pdf'), isNull);
        // Otro día: sobre la base limpia, con uno menos.
        await escribirNotas(limpio, '${d.path}/2.pdf', l.sublist(1), tam);
        expect((await leerNotas('${d.path}/2.pdf', limpio))!.length, 3);
        // Guardar muchos días no engorda el archivo.
        var de = sal;
        for (var i = 0; i < 5; i++) {
          final n = (await leerNotas(de, limpio))!;
          de = '${d.path}/dia$i.pdf';
          await escribirNotas(limpio, de, n, tam);
        }
        expect(File(de).lengthSync(), lessThan(File(sal).lengthSync() + 3000));
        doc.cerrar();
      }));

  testWidgets('hojas giradas y recortadas', (t) => t.runAsync(() async {
        String pdf(String extra) {
          final o = [
            '<</Type/Catalog/Pages 2 0 R>>', '<</Type/Pages/Kids[3 0 R]/Count 1>>', //
            '<</Type/Page/Parent 2 0 R/MediaBox[0 0 600 800]$extra>>',
          ];
          final s = StringBuffer('%PDF-1.4\n');
          final pos = <int>[];
          for (var i = 0; i < o.length; i++) {
            pos.add(s.length);
            s.write('${i + 1} 0 obj\n${o[i]}\nendobj\n');
          }
          final x = s.length;
          s.write('xref\n0 4\n0000000000 65535 f \n${pos.map((p) => '${'$p'.padLeft(10, '0')} 00000 n \n').join()}'
              'trailer\n<</Size 4/Root 1 0 R>>\nstartxref\n$x\n%%EOF\n');
          return s.toString();
        }

        for (final e in ['', '/Rotate 90', '/Rotate 180/CropBox[50 60 500 700]', '/Rotate 270/CropBox[50 60 500 700]']) {
          final f = '${d.path}/g.pdf', s = '${d.path}/s.pdf';
          File(f).writeAsStringSync(pdf(e));
          final doc = await Documento.abrir([f]);
          await escribirNotas(f, s, [linea(0, const [Offset(80, 40), Offset(160, 40)], color: const Color(0xff000000))],
              [doc.tamano(0)]);
          doc.cerrar();
          final c = await Documento.abrir([s]);
          expect((await pixel(c, 0, const Offset(120, 40))).r, lessThan(0.4), reason: e);
          expect((await pixel(c, 0, const Offset(120, 60))).r, 1, reason: e);
          c.cerrar();
          final l = (await leerNotas(s, '${d.path}/l.pdf'))!;
          expect((l.single.puntos.last - const Offset(160, 40)).distance, lessThan(0.02));
        }
      }));

  testWidgets('un PDF dañado da un aviso claro', (t) => t.runAsync(() async {
        File('${d.path}/x.pdf').writeAsStringSync('%PDF-1.4 nada /TotalAtril');
        await expectLater(leerNotas('${d.path}/x.pdf', '${d.path}/y.pdf'), throwsA(isA<FormatException>()));
      }));
}
