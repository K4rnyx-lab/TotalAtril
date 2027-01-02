// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Las hojas para imprimir: cómo se reparten y que el PDF salga como la vista previa (con PDFIUM_LIB).

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/archivos.dart';
import 'package:totalatril/documento.dart';
import 'package:totalatril/hojas.dart';
import 'package:totalatril/imprimir.dart';
import 'package:totalatril/ipp.dart';
import 'package:totalatril/notas_pdf.dart';
import 'package:totalatril/trazos.dart';

import 'cabe.dart';
import 'fuentes_de_prueba.dart';
import 'inicio_test.dart' show foto;

final lib = Platform.environment['PDFIUM_LIB'];

/// Una hoja con la esquina de arriba a la izquierda roja, la de la derecha verde y la de abajo a la izquierda azul, vista ya
/// girada y recortada.
String pdf({int giro = 0, String recorte = '0 0 200 300'}) {
  final [x0, y0, x1, y1] = [for (final n in recorte.split(' ')) double.parse(n)];
  // Los colores, según cómo quede.
  final esquinas = [(x0, y1 - 40), (x1 - 40, y1 - 40), (x1 - 40, y0), (x0, y0)]; // en el sentido del reloj
  final n = giro ~/ 90;
  String c(int i, String color) {
    final (x, y) = esquinas[(i - n) % 4];
    return '$color rg $x $y 40 40 re f ';
  }

  final s = '${c(0, '1 0 0')}${c(1, '0 1 0')}${c(3, '0 0 1')}';
  return '%PDF-1.4\n1 0 obj\n<</Type/Catalog/Pages 2 0 R>>\nendobj\n2 0 obj\n<</Type/Pages/Count 1/Kids[3 0 R]>>\nendobj\n'
      '3 0 obj\n<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 300]/CropBox[$recorte]/Rotate $giro/Resources<<>>/Contents 4 0 R>>\nendobj\n'
      '4 0 obj\n<</Length ${s.length}>>\nstream\n$s\nendstream\nendobj\ntrailer\n<</Root 1 0 R>>\n%%EOF\n';
}

void main() {
  const pie = Size(595, 842), tumbada = Size(842, 595);
  List<List<int>> orden(List<Cara> l) => [for (final c in l) [for (final p in c.puestas) p.pagina + 1]];

  test('las páginas que se escriben', () {
    expect(leerPaginas('1-3, 5', 9), [0, 1, 2, 4]);
    expect(leerPaginas('8-', 9), [7, 8]);
    expect(leerPaginas('1, 8 -', 9), [0, 7, 8]);
    expect(leerPaginas('-2', 9), [0, 1]);
    expect(leerPaginas(' 3 , 1 - 2;2 ', 9), [2, 0, 1, 1]);
    expect(leerPaginas('2 y 4', 9), [1, 3]);
    expect(leerPaginas('3-1', 9), [2, 1, 0]);
    for (final x in ['', '0', '10', 'a', '1-20', '-', '1-2-3']) {
      expect(() => leerPaginas(x, 9), throwsFormatException, reason: x);
    }
  });

  test('ajustar, tamaño real y a medida', () {
    const o = Impresion();
    final a = repartir([pie], [0], o).single;
    expect(a.hoja.width, closeTo(595.3, 0.1));
    expect(a.puestas.single.sitio.top, greaterThanOrEqualTo(bordeImpresora - 0.01));
    expect(a.puestas.single.escala, lessThan(1));
    expect(repartir([pie], [0], o.con(tamano: Tamano.real)).single.puestas.single.escala, 1);
    expect(repartir([const Size(300, 400)], [0], o.con(tamano: Tamano.reducir)).single.puestas.single.escala, 1);
    expect(repartir([const Size(900, 1400)], [0], o.con(tamano: Tamano.reducir)).single.puestas.single.escala, lessThan(0.62));
    expect(repartir([pie], [0], o.con(tamano: Tamano.medida, ciento: 50)).single.puestas.single.sitio.width, closeTo(297.5, 0.1));
    // Una apaisada entre las de pie va girada; todas, la hoja se tumba.
    final m = repartir([pie, tumbada, pie], [0, 1, 2], o);
    expect([for (final c in m) c.puestas.single.girada], [false, true, false]);
    expect(repartir([tumbada], [0], o).single.hoja.width, greaterThan(800));
    expect(repartir([tumbada], [0], o.con(sentido: Sentido.vertical)).single.puestas.single.girada, isFalse);
    // Una foto se mide en píxeles.
    const f = Size(3000, 4000);
    expect(repartir([f], [0], o.con(tamano: Tamano.real), foto: true).single.puestas.single.sitio.width, lessThan(595));
    expect(repartir([f], [0], o.con(aPdf: true), foto: true).single.hoja.longestSide, lessThan(843));
    expect(repartir([pie, tumbada], [0, 1], o.con(aPdf: true)).map((c) => c.hoja), [pie, tumbada]);
    // La impresora dice otro papel.
    expect(repartir([pie], [0], o, papel: const Size(420, 595)).single.hoja, const Size(420, 595));
  });

  test('los márgenes se respetan y se guardan', () {
    const mm = 72 / 25.4, m = (izquierda: 20, arriba: 5, derecha: 10, abajo: 15);
    const o = Impresion(tamano: Tamano.rellenar, margenes: m);
    final a4 = TipoPapel.a4.puntos;
    for (final x in [o, o.con(tamano: Tamano.ajustar), o.con(aPdf: true, papel: TipoPapel.a4), o.con(porCara: PorCara.dos), o.con(porCara: PorCara.cuadernillo)]) {
      for (final c in repartir([pie, pie], [0, 1], x)) {
        final caben = recuadros(c.hoja, x);
        expect(caben, hasLength(x.porCara == PorCara.una ? 1 : 2));
        for (final p in c.puestas) {
          expect(caben.any((r) => r.inflate(0.01).contains(p.sitio.topLeft) && r.inflate(0.01).contains(p.sitio.bottomRight)), isTrue, reason: '$x');
        }
      }
    }
    final p = repartir([pie], [0], o).single.puestas.single.sitio;
    expect([p.left, p.width], [closeTo(20 * mm, 0.01), closeTo(a4.width - 30 * mm, 0.01)]);
    // Con el papel de la partitura o a su tamaño, no hay nada que apartar.
    for (final x in [o.con(tamano: Tamano.real), o.con(aPdf: true, papel: TipoPapel.original)]) {
      expect([x.admiteMargenes, recuadros(a4, x)], [false, isEmpty]);
    }
    expect(Impresion.leer(o.json).margenes, m);
    expect(Impresion.leer({'margenes': [1, 2, 3, 900]}).margenes, Impresion.sinMargenes);
  });

  test('rellenar la hoja no recorta ni deforma demasiado', () {
    const o = Impresion(tamano: Tamano.rellenar);
    final a4 = TipoPapel.a4.puntos;
    final p = repartir([const Size(612, 792)], [0], o).single.puestas.single;
    expect((p.sitio.width - a4.width).abs() + (p.sitio.height - a4.height).abs(), lessThan(0.01));
    expect(p.escalaAlto / p.escala, inInclusiveRange(1.0, 1.2));
    final g = repartir([const Size(842, 595), pie, pie], [0, 1, 2], o).first.puestas.single;
    expect((g.girada, g.sitio.height > 840), (true, true));
    // Muy cuadrada: se deja hueco antes que estirarla más.
    final c = repartir([const Size(500, 500)], [0], o).single.puestas.single;
    expect(c.escalaAlto / c.escala, closeTo(1.2, 0.001));
    expect(c.sitio.height, lessThan(a4.height));
    for (final x in repartir([pie, pie], [0, 1], o.con(porCara: PorCara.dos)).single.puestas) {
      expect(x.sitio.height, closeTo(a4.width, 0.1));
    }
  });

  test('los números, en el orden en que se leen', () {
    List<List<String>> n(List<Cara> l) => [for (final c in l) [for (final x in c.numeros) x.$1]];
    final t = List.filled(9, pie);
    const o = Impresion(numerar: Numerar.fuera);
    expect(n(repartir(t, [4, 5], const Impresion())), [<String>[], <String>[]]);
    final l = repartir(t, [4, 5, 6], o);
    expect(n(l), [['1'], ['2'], ['3']]);
    expect((l[0].numeros.single.$2.dx > 500, l[1].numeros.single.$2.dx < 50), (true, true));
    expect(n(repartir(t, [0, 1, 2], o.con(porCara: PorCara.dos))), [['1', '2'], ['3']]);
    expect(n(repartir(t, [for (var i = 0; i < 8; i++) i], o.con(porCara: PorCara.cuadernillo))), [['8', '1'], ['2', '7'], ['6', '3'], ['4', '5']]);
    expect(n(repartir(t, [for (var i = 0; i < 5; i++) i], o.con(porCara: PorCara.cuadernillo))), [['1'], ['2'], ['3'], ['4', '5']]);
    for (final x in Numerar.values.skip(1)) {
      for (final c in PorCara.values) {
        for (final k in repartir(t, [0, 1, 2], o.con(numerar: x, porCara: c))) {
          for (final (_, p) in k.numeros) {
            expect((Offset.zero & k.hoja).deflate(bordeImpresora).contains(p), isTrue);
          }
        }
      }
    }
  });

  test('dos por cara, cuadernillo y las dos caras a mano', () {
    final t = List.filled(9, pie);
    final dos = repartir(t, [0, 1, 2], const Impresion(porCara: PorCara.dos));
    expect(orden(dos), [[1, 2], [3]]);
    expect(dos.first.hoja.width, greaterThan(dos.first.hoja.height));
    expect(orden(repartir(t, [for (var i = 0; i < 8; i++) i], const Impresion(porCara: PorCara.cuadernillo))),
        [[8, 1], [2, 7], [6, 3], [4, 5]]);
    // Con cinco faltan tres, en blanco.
    expect(orden(repartir(t, [for (var i = 0; i < 5; i++) i], const Impresion(porCara: PorCara.cuadernillo))), [[1], [2], [3], [4, 5]]);
    final c = repartir(t, [0, 1, 2, 3, 4], const Impresion());
    var (f, d) = aMano(c);
    expect((orden(f), orden(d)).toString(), ([[1], [3], [5]], [[2], [4]]).toString());
    (f, d) = aMano(c, alReves: true);
    expect(orden(d), [<int>[], [4], [2]]);
  });

  test('se guarda y se lee igual', () {
    final o = const Impresion().con(papel: TipoPapel.a5, tamano: Tamano.medida, ciento: 999, caras: Caras.mano, color: false, numerar: Numerar.fuera).con(aPdf: true, papel: TipoPapel.a3);
    expect((o.papel, o.papelPdf, o.ciento), (TipoPapel.a5, TipoPapel.a3, 400));
    expect(Impresion.leer(jsonDecode(jsonEncode(o.json))).json, o.json);
    expect(Impresion.leer({'papel': 'original', 'ciento': 'x', 'caras': 3}).json, const Impresion().json);
  });

  if (lib == null) return;
  group('con PDFium', () {
    late Directory d;
    setUpAll(() async {
      Pdfrx.pdfiumModulePath = lib;
      await pdfrxInitialize();
      await cargarFuentes();
    });
    setUp(() => d = Directory.systemTemp.createTempSync('atril'));
    tearDown(() => d.deleteSync(recursive: true));

    Future<Color Function(double, double)> ver(String ruta, int pagina, {String? foto}) async {
      final doc = await Documento.abrir([ruta]);
      final t = doc.tamano(pagina), i = await doc.dibujar(pagina, Offset.zero & t, t.width.round(), t.height.round());
      doc.cerrar();
      if (foto != null && Platform.environment['CAPTURAS'] != null) {
        File('${Platform.environment['CAPTURAS']}/$foto.png')
            .writeAsBytesSync((await i.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      }
      final b = (await i.toByteData())!;
      return (x, y) {
        final o = (y.floor() * i.width + x.floor()) * 4;
        return Color.fromARGB(255, b.getUint8(o), b.getUint8(o + 1), b.getUint8(o + 2));
      };
    }

    for (final (giro, recorte) in [(0, '0 0 200 300'), (0, '30 20 190 260'), (90, '0 0 200 300'), (180, '30 20 190 260'), (270, '30 20 190 260')]) {
      testWidgets('cada esquina en su sitio: giro $giro, recorte $recorte', (t) => t.runAsync(() async {
            final r = '${d.path}/a.pdf', s = '${d.path}/b.pdf';
            File(r).writeAsStringSync(pdf(giro: giro, recorte: recorte));
            final doc = await Documento.abrir([r]);
            final tam = doc.tamano(0);
            doc.cerrar();
            final caras = [
              ...repartir([tam], [0], const Impresion()),
              ...repartir([tam], [0], const Impresion(tamano: Tamano.real)),
              ...repartir([tam], [0], const Impresion(), papel: tam.width > tam.height ? const Size(400, 600) : const Size(600, 400)),
              ...repartir([tam], [0, 0], const Impresion(porCara: PorCara.dos)),
              ...repartir([tam], [0], const Impresion(tamano: Tamano.rellenar, numerar: Numerar.abajo)),
            ];
            expect(caras[2].puestas.single.girada, isTrue);
            await componerHojas(r, s, caras);
            for (final (n, c) in caras.indexed) {
              final v = await ver(s, n, foto: 'imp_${giro}_$n');
              for (final (_, p) in c.numeros) {
                expect([for (var x = 0.0; x < 6; x++) for (var y = 1.0; y < 7; y++) v(p.dx + x, p.dy - y).r].any((r) => r < 0.5), isTrue, reason: 'el número');
              }
              for (final p in c.puestas) {
                final q = p.sitio, k = 12 * p.escala;
                final es = [q.topLeft + Offset(k, k), q.topRight + Offset(-k, k), q.bottomRight + Offset(-k, -k), q.bottomLeft + Offset(k, -k)];
                final g = p.girada ? 1 : 0; // girada a la derecha, la primera esquina pasa a la derecha
                Color en(int i) => v(es[(i + g) % 4].dx, es[(i + g) % 4].dy);
                expect([en(0), en(1), en(2), en(3)],
                    const [Color(0xffff0000), Color(0xff00ff00), Color(0xffffffff), Color(0xff0000ff)], reason: 'hoja $n');
                if (q.left > 3) expect(v(q.left - 3, q.top + k), const Color(0xffffffff));
              }
            }
          }));
    }

    testWidgets('en gris, con anotaciones pegadas y el fosforito transparente', (t) => t.runAsync(() async {
          final ejemplo = File('assets/ejemplo.pdf').absolute.path, n = '${d.path}/n.pdf';
          await prepararOrigen(ejemplo, n);
          final doc = await Documento.abrir([n]);
          final tam = [for (var i = 0; i < doc.paginas; i++) doc.tamano(i)];
          doc.cerrar();
          final c = repartir(tam, [0, 1], const Impresion(porCara: PorCara.dos));
          await componerHojas(n, '${d.path}/c.pdf', c);
          await componerHojas(n, '${d.path}/g.pdf', c, color: false);
          final color = await ver('${d.path}/c.pdf', 0, foto: 'imp_color'), gris = await ver('${d.path}/g.pdf', 0, foto: 'imp_gris');
          final p = c.first.puestas.first;
          Offset en(double x, double y) => p.sitio.topLeft + Offset(x, y) * p.escala;
          final m = en(150, 40), rojo = color(m.dx, m.dy), g = gris(m.dx, m.dy);
          expect(rojo.r, greaterThan(rojo.g + 0.5));
          expect([g.r - g.g, g.g - g.b].every((x) => x.abs() < 0.02), isTrue, reason: '$g');
          expect(g.r, inInclusiveRange(0.15, 0.6));
          expect(gris(3, 3), const Color(0xffffffff));
          // Ya no son anotaciones que se puedan cambiar.
          expect(await leerNotas('${d.path}/c.pdf', '${d.path}/x.pdf'), isNull);
          // El original sigue igual.
          expect((await leerNotas(n, '${d.path}/x.pdf'))!.length, 2);
        }));

    Future<void> pasa(WidgetTester t, [int n = 6]) async {
      for (var i = 0; i < n; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await t.pump(const Duration(milliseconds: 60));
      }
    }

    for (final (n, z) in const [('movil', Size(384, 832)), ('tumbado', Size(832, 384)), ('tableta', Size(800, 1280)), ('tableta_tumbada', Size(1280, 800))]) {
      testWidgets('la pantalla: $n', (t) async {
        enNegrita(t);
        t.view.physicalSize = z;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final f = Falsa(d), a = Ajustes(), ejemplo = File('assets/ejemplo.pdf').absolute.path, conNotas = '${d.path}/n.pdf';
        await t.runAsync(() => prepararOrigen(ejemplo, conNotas));
        await t.pumpWidget(RepaintBoundary(
            key: const Key('foto'),
            child: MaterialApp(
                theme: ThemeData(colorSchemeSeed: const Color(0xff0057b8)),
                home: PantallaImprimir(
                    que: ParaImprimir('Estudio de ejemplo', (x) async => x ? conNotas : ejemplo, hayNotas: true, pagina: 1, originales: {ejemplo}),
                    archivos: f,
                    buscador: () => SinNinguna(),
                    ajustes: a))));
        await pasa(t, 12);
        expect(malCortados(t), isEmpty);
        expect(escondido(t), 0);
        await foto(t, 'pi_$n');
        Future<void> elegir(String campo, String valor) async {
          await t.tap(find.byTooltip(campo));
          await t.pumpAndSettle();
          if (campo == 'Papel' || campo == 'Hojas') await foto(t, 'pi_${n}_$campo');
          expect(malCortados(t), isEmpty, reason: campo);
          await t.tap(find.textContaining(valor).last, warnIfMissed: false);
          await t.pumpAndSettle();
        }

        await elegir('Número en cada página', 'por fuera');
        await elegir('Tamaño', 'Rellenar');
        await elegir('Márgenes', '10 mm');
        expect(a.impresion.margenes, (izquierda: 10, arriba: 10, derecha: 10, abajo: 10));
        await pasa(t);
        await foto(t, 'pi_${n}_rellenar');
        await elegir('Márgenes', 'Elegir cada lado');
        for (var i = 0; i < 8; i++) {
          await t.tap(find.byIcon(Icons.add).at(3));
          await t.pump();
        }
        await t.tap(find.byIcon(Icons.remove).at(1));
        await pasa(t);
        expect([malCortados(t), escondido(t)], [isEmpty, 0]);
        await foto(t, 'pi_${n}_margenes');
        // Cancelar lo deja como estaba.
        for (final (b, m) in [('Cancelar', (izquierda: 10, arriba: 10, derecha: 10, abajo: 10)), ('Aceptar', (izquierda: 11, arriba: 10, derecha: 10, abajo: 10))]) {
          if (b == 'Aceptar') {
            await elegir('Márgenes', 'Elegir cada lado');
            await t.tap(find.byIcon(Icons.add).at(3));
            await t.pump();
          }
          await t.tap(find.text(b));
          await t.pumpAndSettle();
          expect(a.impresion.margenes, m);
        }
        // Con dos toques se amplía, y se vuelve.
        for (final si in [true, false]) {
          final c = t.getCenter(find.byType(PageView));
          await t.tapAt(c);
          await t.pump(const Duration(milliseconds: 60));
          await t.tapAt(c);
          await pasa(t);
          expect(t.widget<PageView>(find.byType(PageView)).physics, si ? isNotNull : isNull);
          if (si) await foto(t, 'pi_${n}_ampliada');
        }
        await elegir('Hojas', 'a mano');
        await elegir('Color', 'Blanco y negro');
        await pasa(t);
        expect(find.textContaining('delante'), findsOneWidget);
        await foto(t, 'pi_${n}_gris');
        // Cuatro páginas: dos hojas, y el otro papel lo dice la impresora.
        f.otroPapel = const Size(420, 595);
        await t.tap(find.textContaining('Imprimir 2'));
        await pasa(t, 14);
        expect((f.trabajos.single.caras, f.trabajos.single.color, f.trabajos.single.doble), (2, false, false));
        expect(malCortados(t), isEmpty);
        await foto(t, 'pi_${n}_vuelta');
        await t.tap(find.text('Imprimir la otra cara'));
        await pasa(t, 14);
        expect(f.hojas, [2, 2]);
        await elegir('En cada cara', 'Cuadernillo');
        await pasa(t);
        await foto(t, 'pi_${n}_cuadernillo');
        expect(find.textContaining('Imprimir 1 hoja'), findsOneWidget);
        await elegir('Páginas', 'Elegir');
        await t.enterText(find.byType(TextField), '2-3, 9');
        await t.tap(find.text('Aceptar'));
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextField), '2-3');
        await t.tap(find.text('Aceptar'));
        await t.pumpAndSettle();
        // A PDF.
        await t.tap(find.text('PDF'));
        await elegir('En cada cara', 'Una página');
        await pasa(t);
        expect(malCortados(t), isEmpty);
        await foto(t, 'pi_${n}_pdf');
        await t.tap(find.text('Guardar…'));
        await pasa(t, 14);
        final doc = (await t.runAsync(() => Documento.abrir(['${d.path}/Estudio de ejemplo.pdf'])))!;
        expect((doc.paginas, doc.tamano(0).width.round()), (2, 595));
        doc.cerrar();
        await foto(t, 'pi_${n}_guardado');
        await t.tap(find.text('Compartir…'));
        await pasa(t, 10);
        expect(f.enviados!.single, endsWith('/Estudio de ejemplo.pdf'));
        expect((a.impresion.aPdf, a.impresion.color, a.impresion.caras), (true, false, Caras.mano));
        await t.pumpWidget(const SizedBox());
        await pasa(t, 2);
        await t.pump(const Duration(seconds: 8));
      });
    }
  });
}

class SinNinguna extends BuscadorImpresoras {
  @override
  Future<void> buscar({String? direccion, Duration espera = Duration.zero}) async {}
}

class Falsa extends ArchivosDisco {
  Falsa(this.d);
  final Directory d;
  final trabajos = <Trabajo>[];
  final hojas = <int>[];
  Size? otroPapel;
  @override
  bool get puedeImprimir => true;
  @override
  bool get puedeCompartir => true;
  List<String>? enviados;
  @override
  Future<void> enviar(List<String> rutas) async => enviados = rutas;
  @override
  Future<Elemento?> elegirDestino(String nombre, {String? desde}) async => Elemento('${d.path}/$nombre', nombre);
  @override
  Future<bool> imprimir(Trabajo t, Future<(String, int)> Function(Size) componer) async {
    trabajos.add(t);
    var r = (t.ruta, t.caras);
    if (otroPapel case final p?) r = await componer(p);
    expect(File(r.$1).existsSync(), isTrue);
    hojas.add(r.$2);
    return true;
  }
}

Future<void> prepararOrigen(String ejemplo, String salida) async {
  final doc = await Documento.abrir([ejemplo]);
  final tam = [for (var i = 0; i < doc.paginas; i++) doc.tamano(i)];
  doc.cerrar();
  await escribirNotas(ejemplo, salida, [
    Trazo(pagina: 0, color: const Color(0xffff0000), grosor: 8)
      ..anadir(const Offset(100, 40), 0.5)
      ..anadir(const Offset(300, 40), 0.5),
    Trazo(pagina: 0, color: const Color(0x80ffeb3b), grosor: 40, marcador: true)
      ..anadir(const Offset(60, 200), 0.5)
      ..anadir(const Offset(400, 200), 0.5),
  ], tam);
}
