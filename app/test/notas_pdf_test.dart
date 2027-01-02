// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Anotaciones en el PDF, con PDFium de verdad (PDFIUM_LIB).
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/documento.dart';
import 'package:totalatril/figuras.dart';
import 'package:totalatril/letra.dart';
import 'package:totalatril/notas_pdf.dart';
import 'package:totalatril/sellos.dart';
import 'package:totalatril/pintores.dart';
import 'package:totalatril/vista.dart';
import 'package:totalatril/trazos.dart';

import 'fuentes_de_prueba.dart';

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

  testWidgets('el marco se ve en cualquier programa y se puede quitar al volver a abrir', (t) => t.runAsync(() async {
        await cargarFuentes();
        final doc = await Documento.abrir(['assets/ejemplo.pdf']);
        final tam = [for (var i = 0; i < doc.paginas; i++) doc.tamano(i)];
        const marco = (Color(0xff1565c0), 3.0);
        final texto = medir(Trazo(pagina: 0, color: const Color(0xffd32f2f), grosor: 14, texto: 'Ojo', ancho: 80, marco: marco)..anadir(const Offset(100, 20), 0.5));
        final figura = Trazo(pagina: 0, color: const Color(0xffd32f2f), grosor: 1, forma: Forma.elipse, marco: marco, giro: 0.5)
          ..anadir(const Offset(300, 15), 0.5)
          ..anadir(const Offset(360, 40), 0.5);
        final mano = linea(0, const [Offset(20, 20), Offset(40, 20)]).copia(marco: marco);
        expect(mano.enmarcado, isEmpty);
        expect(texto.ocupa.left, lessThan(texto.limites.left));
        await escribirNotas('assets/ejemplo.pdf', '${d.path}/m.pdf', [texto, figura], tam);
        if (Platform.environment['COPIA'] case final c?) File('${d.path}/m.pdf').copySync(c);
        final copia = await Documento.abrir(['${d.path}/m.pdf']);
        for (final x in [texto, figura]) {
          final e = x.enmarcado, p = await pixel(copia, 0, (e[0] + e[1]) / 2);
          expect(p.b - p.r, greaterThan(0.4), reason: '$p');
        }
        copia.cerrar();
        final l = (await leerNotas('${d.path}/m.pdf', '${d.path}/limpio.pdf'))!;
        expect([for (final x in l) x.marco], [marco, marco]);
        expect(l.first.copia(sinMarco: true).enmarcado, isEmpty);
        doc.cerrar();
      }));

  testWidgets('el marco en óvalo rodea el texto entero, se ve en cualquier programa y se recuerda', (t) => t.runAsync(() async {
        await cargarFuentes();
        final doc = await Documento.abrir(['assets/ejemplo.pdf']);
        final tam = [for (var i = 0; i < doc.paginas; i++) doc.tamano(i)];
        doc.cerrar();
        const marco = (Color(0xff1565c0), 3.0);
        final l = [
          for (final (s, x, ancho, giro) in [('Ojo', 60.0, 60.0, 0.0), ('Más despacio, hasta el final', 300.0, 200.0, 0.0), ('Sí', 180.0, 30.0, 0.6)])
            medir(Trazo(pagina: 0, color: const Color(0xffd32f2f), grosor: 14, texto: s, ancho: ancho, marco: marco, marcoOval: true, giro: giro)..anadir(Offset(x, 30), 0.5)),
        ];
        for (final x in l) {
          // Las cuatro esquinas de lo escrito, dentro del óvalo.
          final e = x.enmarcado, c = (e[0] + e[2]) / 2, u = (e[1] - e[0]) / 2, v = (e[3] - e[0]) / 2;
          for (final p in x.esquinas) {
            final d = p - c, a = (d.dx * u.dx + d.dy * u.dy) / u.distanceSquared, b = (d.dx * v.dx + d.dy * v.dy) / v.distanceSquared;
            expect(a * a + b * b, lessThan(1), reason: x.texto);
          }
        }
        await escribirNotas('assets/ejemplo.pdf', '${d.path}/o.pdf', l, tam);
        final copia = await Documento.abrir(['${d.path}/o.pdf']);
        for (final x in l) {
          for (final p in x.lineaMarco!.puntos.where((p) => p.dy > 4).take(3)) {
            final q = await pixel(copia, 0, p);
            expect(q.b - q.r, greaterThan(0.4), reason: '${x.texto}');
          }
          // En la esquina del recuadro no hay nada.
          final q = await pixel(copia, 0, x.enmarcado[2]);
          expect(q.b - q.r, lessThan(0.1), reason: '${x.texto}');
        }
        copia.cerrar();
        final r = (await leerNotas('${d.path}/o.pdf', '${d.path}/limpio.pdf'))!;
        expect([for (final x in r) (x.marco, x.marcoOval)], List.filled(3, (marco, true)));
        expect(r.first.copia(marcoOval: false).lineaMarco!.tramos.every((x) => x.length == 1), isTrue);
      }));

  testWidgets('figuras y textos: se ven, llevan su fuente y se pueden volver a cambiar', (t) => t.runAsync(() async {
        await cargarFuentes();
        final doc = await Documento.abrir(['assets/ejemplo.pdf']);
        final tam = [for (var i = 0; i < doc.paginas; i++) doc.tamano(i)];
        final l = <Trazo>[];
        for (final (i, f) in Forma.dibujables.indexed) {
          final o = Offset(30 + (i % 8) * 68, 30 + (i ~/ 8) * 60);
          l.add(Trazo(pagina: 3, color: const Color(0xff1565c0), grosor: 2, forma: f,
              relleno: f.cerrada ? const Color(0x401565c0) : null)
            ..anadir(o, 0.5)
            ..anadir(o + const Offset(50, 40), 0.5));
        }
        for (final (i, f) in fuentes.indexed) {
          l.add(medir(Trazo(
              pagina: 3, color: const Color(0xff2e7d32), grosor: 14, fuente: f.$1, ancho: 150,
              negrita: i.isOdd, cursiva: i == 2, texto: 'Añade ♭ y ♯ aquí, qué pingüino\n2ª línea')
            ..anadir(Offset(40 + (i % 3) * 180, 230 + (i ~/ 3) * 90), 0.5)));
        }
        final s = '${d.path}/f.pdf';
        await escribirNotas('assets/ejemplo.pdf', s, l, tam);
        if (Platform.environment['COPIA'] case final c?) File(s).copySync('$c.figuras.pdf');
        final limpio = '${d.path}/l.pdf';
        final v = (await leerNotas(s, limpio))!;
        expect([for (final x in v) x.forma], [for (final x in l) x.forma]);
        final x = v.last;
        expect((x.texto, x.fuente, x.negrita, x.ancho, x.puntos.single), (l.last.texto, 'mano', true, 150.0, l.last.puntos.single));
        expect(x.alto, closeTo(34, 1)); // dos renglones
        // Las fuentes de días anteriores no se acumulan.
        var de = s;
        for (var i = 0; i < 4; i++) {
          final n = (await leerNotas(de, limpio))!;
          de = '${d.path}/dia$i.pdf';
          await escribirNotas(limpio, de, n, tam);
        }
        expect(File(de).lengthSync(), lessThan(File(s).lengthSync() + 5000));
        doc.cerrar();
      }));

  testWidgets('los signos musicales se ven igual en el PDF y se pueden volver a cambiar', (t) => t.runAsync(() async {
        final doc = await Documento.abrir(['assets/ejemplo.pdf']);
        final tam = [for (var i = 0; i < doc.paginas; i++) doc.tamano(i)];
        doc.cerrar();
        // En una hoja en blanco, para comparar.
        final l = <Trazo>[];
        for (final (i, s) in sellos.values.indexed) {
          final r = s.en(Offset(45.0 + i % 10 * 55, 50.0 + i ~/ 10 * 60), 12);
          // Unos cuantos, girados.
          l.add(Trazo(pagina: 3, color: const Color(0xff1565c0), grosor: 12, forma: Forma.sello, sello: s.id, giro: i % 3 == 1 ? 0.7 : i % 3 == 2 ? -2 : 0)
            ..anadir(r.topLeft, 0.5)
            ..anadir(r.bottomRight, 0.5));
        }
        final s = '${d.path}/s.pdf', limpio = '${d.path}/l.pdf';
        await escribirNotas('assets/ejemplo.pdf', s, l, tam);
        if (Platform.environment['COPIA'] case final c?) File(s).copySync('$c.signos.pdf');
        final v = (await leerNotas(s, limpio))!;
        expect([for (final x in v) (x.sello, x.giro)], [for (final x in l) (x.sello, x.giro)]);
        expect(v.first.forma, Forma.sello);
        // Pantalla y PDF: el mismo dibujo.
        final copia = await Documento.abrir([s]), sin = await Documento.abrir([limpio]);
        const z = Rect.fromLTWH(0, 0, 595, 520);
        final a = (await (await copia.dibujar(3, z, 1190, 1040)).toByteData())!;
        final b = (await (await sin.dibujar(3, z, 1190, 1040)).toByteData())!;
        final g = PictureRecorder(), c = Canvas(g)..scale(2);
        for (final x in l) {
          final p = Path();
          for (final k in x.contornos) {
            k.enPath(p);
          }
          c.drawPath(p, Paint()..color = x.color);
        }
        final e = (await (await g.endRecording().toImage(1190, 1040)).toByteData())!;
        var tinta = 0, distintos = 0;
        for (var i = 0; i < a.lengthInBytes; i += 4) {
          if (b.getUint8(i) < 250) continue; // hay música debajo
          final enPdf = a.getUint8(i) < 120, enPantalla = e.getUint8(i + 3) > 150;
          if (enPantalla) tinta++;
          // Con un píxel de margen en los bordes.
          if (enPdf && e.getUint8(i + 3) < 20 || enPantalla && a.getUint8(i) > 230) distintos++;
        }
        expect(tinta, greaterThan(20000));
        expect(distintos, lessThan(tinta * 0.01));
        copia.cerrar();
        sin.cerrar();
        // De una versión futura: no se toca.
        expect(Trazo.leer(l.first.json()..['f'] = 'sello.nada'), isNull);
        expect(Trazo.leer(l.first.json()..['f'] = 'sello'), isNull);
      }));

  testWidgets('un texto girado cae en el mismo sitio en la pantalla y en el PDF', (t) => t.runAsync(() async {
        await cargarFuentes();
        final doc = await Documento.abrir(['assets/ejemplo.pdf']);
        final tam = [for (var i = 0; i < doc.paginas; i++) doc.tamano(i)];
        doc.cerrar();
        final l = [
          for (final (i, g) in const [0.0, 0.6, 1.5708, -2.2].indexed)
            medir(Trazo(pagina: 3, color: const Color(0xff1565c0), grosor: 24, ancho: 130, texto: 'Coda ${i + 1}\nmás lento', giro: g)
              ..anadir(Offset(40 + i * 135, 90), 0.5)),
        ];
        final s = '${d.path}/g.pdf', limpio = '${d.path}/l.pdf';
        await escribirNotas('assets/ejemplo.pdf', s, l, tam);
        expect([for (final x in (await leerNotas(s, limpio))!) x.giro], [for (final x in l) closeTo(x.giro, 0.0001)]);
        final copia = await Documento.abrir([s]), sin = await Documento.abrir([limpio]);
        const z = Rect.fromLTWH(0, 0, 595, 260);
        final a = (await (await copia.dibujar(3, z, 1190, 520)).toByteData())!, b = (await (await sin.dibujar(3, z, 1190, 520)).toByteData())!;
        final lienzo = Lienzo()..encaje = Encaje(z, Offset.zero & const Size(1190, 520));
        final g = PictureRecorder();
        PintorTrazos(lienzo, () => l).paint(Canvas(g), const Size(1190, 520));
        final e = (await (await g.endRecording().toImage(1190, 520)).toByteData())!;
        // Las letras no se dibujan punto por punto igual: se compara dónde está la tinta de cada uno.
        for (final (i, t) in l.indexed) {
          final r = t.ocupa.inflate(3);
          (int, double, double) tinta(bool Function(int) hay) {
            var n = 0, sx = 0.0, sy = 0.0;
            for (var y = (r.top * 2).round(); y < r.bottom * 2; y++) {
              for (var x = (r.left * 2).round(); x < r.right * 2; x++) {
                if (x < 0 || y < 0 || x >= 1190 || y >= 520 || b.getUint8((y * 1190 + x) * 4) < 250 || !hay((y * 1190 + x) * 4)) continue;
                n++;
                sx += x;
                sy += y;
              }
            }
            return (n, sx / n, sy / n);
          }

          final p = tinta((k) => a.getUint8(k) < 140), q = tinta((k) => e.getUint8(k + 3) > 128);
          expect(q.$1, greaterThan(800), reason: '$i');
          expect(p.$1 / q.$1, closeTo(1, 0.15), reason: '$i');
          expect((p.$2 - q.$2).abs() + (p.$3 - q.$3).abs(), lessThan(2.5), reason: '$i');
        }
        copia.cerrar();
        sin.cerrar();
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

  // Aquí tampoco está libpdfrx.so: si la pidiera, como antes a partir de 1 MB, fallaría igual que en Android 5.
  testWidgets('uno grande que ya está en memoria se abre sin libpdfrx', (t) => t.runAsync(() async {
        final cabeza = '%PDF-1.4\n1 0 obj\n<</Type/Catalog/Pages 2 0 R>>\nendobj\n2 0 obj\n<</Type/Pages/Count 1/Kids[3 0 R]>>\nendobj\n'
            '3 0 obj\n<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 300]>>\nendobj\n';
        final datos = Uint8List.fromList('$cabeza%${'a' * (2 << 20)}\ntrailer\n<</Root 1 0 R>>\n%%EOF\n'.codeUnits);
        final x = await DocumentoPdf.deDatos('x', datos);
        expect(x.paginas, 1);
        x.cerrar();
      }));
}
