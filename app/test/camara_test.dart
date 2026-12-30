// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Escanear con la cámara: la foto se recorta, se limpia y se guarda en PDF, JPG o PNG.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/archivos.dart';
import 'package:totalatril/documento.dart';
import 'package:totalatril/escanear.dart';
import 'package:totalatril/escaner.dart';
import 'package:totalatril/esquinas.dart';
import 'package:totalatril/limpiar.dart';
import 'package:totalatril/taller.dart';

import 'cabe.dart';
import 'fuentes_de_prueba.dart';
import 'inicio_test.dart' show foto;

class _Movil extends ArchivosDisco {
  _Movil(this.d, this.fotos);
  final Directory d;
  final List<String> fotos;
  @override
  bool get puedeFoto => true;
  @override
  Future<bool> foto(String ruta) async {
    if (fotos.isEmpty) return false;
    await File('test/fotos/${fotos.removeAt(0)}.jpg').copy(ruta);
    return true;
  }

  @override
  Future<List<Elemento>?> elegirArchivos({String? desde, bool imagenes = false}) async =>
      [Elemento(File('test/fotos/clara.jpg').absolute.path, 'clara.jpg')];
  @override
  Future<Elemento?> elegirCarpeta({String? desde, Unidad? unidad, bool escribir = false}) async => Elemento(d.path, 'Escaneadas', carpeta: true);
}

void main() {
  setUpAll(() async {
    await cargarFuentes();
    Pdfrx.pdfiumModulePath = Platform.environment['PDFIUM_LIB'];
    await pdfrxInitialize();
  });
  late Directory d;
  late Ajustes a;
  Reciente? sale;
  setUp(() {
    // La carpeta del taller no se borra al salir.
    d = Directory.systemTemp.createTempSync('cam');
    Directory('${d.path}/sale').createSync();
    Taller.base = Directory('${d.path}/taller');
    a = Ajustes();
    sale = null;
  });
  tearDown(() => d.deleteSync(recursive: true));

  Future<void> pasa(WidgetTester t, [int n = 6]) async {
    for (var k = 0; k < n; k++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 80));
    }
  }

  Future<void> hasta(WidgetTester t, bool Function() ya) async {
    for (var k = 0; k < 150 && !ya(); k++) {
      await pasa(t, 1);
    }
    expect(ya(), isTrue);
    await pasa(t);
  }

  Future<void> tocar(WidgetTester t, Finder f) async {
    await t.tap(f);
    await pasa(t);
    expect(malCortados(t), isEmpty);
    expect(escondido(t), 0);
  }

  PantallaEscanearState estado(WidgetTester t) => t.state(find.byType(PantallaEscanear));
  Future<void> listas(WidgetTester t, int n) => hasta(t, () => estado(t).hojas.length == n && estado(t).hojas.every((h) => !h.ocupada));

  Future<void> abrir(WidgetTester t, List<String> fotos, [Size z = const Size(384, 832)]) async {
    enNegrita(t);
    t.view.physicalSize = z;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(
        key: const Key('foto'),
        child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(colorSchemeSeed: const Color(0xff0057b8)),
            home: Builder(
                builder: (c) => TextButton(
                    onPressed: () async => sale = await Navigator.of(c).push(MaterialPageRoute<Reciente>(
                        builder: (_) => PantallaEscanear(archivos: _Movil(Directory('${d.path}/sale'), fotos), ajustes: a))),
                    child: const Text('ir'))))));
    await tocar(t, find.text('ir'));
  }

  Future<void> guardar(WidgetTester t) async {
    await tocar(t, find.text('Guardar…'));
    await t.enterText(find.byType(TextField), 'jota de alcañiz');
    await t.pump();
    await tocar(t, find.text('Guardar'));
    await hasta(t, () => sale != null);
    await t.pump(const Duration(seconds: 8));
  }

  for (final (n, z) in const [('movil', Size(384, 832)), ('tumbado', Size(832, 384)), ('tableta', Size(800, 1280)), ('tableta_tumbada', Size(1280, 800))]) {
    testWidgets('dos fotos a PDF en A4: $n', (t) async {
      await abrir(t, ['madera', 'negra'], z);
      expect(find.text('Hacer foto'), findsOneWidget);
      await foto(t, 'ca_${n}_nada');
      await tocar(t, find.text('Hacer foto'));
      await listas(t, 1);
      await foto(t, 'ca_${n}_una');
      await tocar(t, find.text('Otra foto'));
      await listas(t, 2);
      await tocar(t, find.byTooltip('Aspecto'));
      await foto(t, 'ca_${n}_aspecto');
      await tocar(t, find.text('Limpia, en color'));
      expect(find.text('En todas'), findsOneWidget);
      await listas(t, 2);
      expect([for (final h in estado(t).hojas) h.aspecto], [Aspecto.gris, Aspecto.color]);
      await tocar(t, find.text('En todas'));
      await listas(t, 2);
      expect([for (final h in estado(t).hojas) h.aspecto], [Aspecto.color, Aspecto.color]);
      await foto(t, 'ca_${n}_dos');
      await t.pump(const Duration(seconds: 6));
      await pasa(t);
      await tocar(t, find.byTooltip('Bordes'));
      await tocar(t, find.text('A mano…'));
      expect(find.byType(PantallaEsquinas), findsOneWidget);
      // Se arrastra la de abajo a la derecha, desde cerca.
      final g = await t.startGesture(t.getCenter(find.byType(PantallaEsquinas)) + Offset(z.shortestSide * 0.2, z.height * 0.25));
      await g.moveBy(const Offset(-20, -20));
      await g.moveBy(const Offset(-20, -20));
      await pasa(t);
      await foto(t, 'ca_${n}_esquinas');
      await g.up();
      // Y el lado de la izquierda, entero.
      await t.timedDragFrom(t.getCenter(find.byType(PantallaEsquinas)) - Offset(z.shortestSide * 0.3, 0), const Offset(12, 30), const Duration(milliseconds: 200));
      await pasa(t);
      await tocar(t, find.text('Aceptar'));
      await listas(t, 2);
      expect(find.text('A mano'), findsOneWidget);
      await tocar(t, find.byTooltip('Bordes'));
      await tocar(t, find.text('Automáticos'));
      await listas(t, 2);
      await tocar(t, find.byTooltip('Girar la hoja'));
      await guardar(t);
      expect(sale!.nombre, 'Jota de alcañiz.pdf');
      await t.runAsync(() async {
        final doc = await Documento.abrir(sale!.ids);
        final (x, y) = (doc.tamano(0), doc.tamano(1));
        expect((doc.paginas, x.width.round(), x.height.round(), y.width.round(), y.height.round()), (2, 595, 842, 842, 595));
        // Las esquinas de la hoja, blancas: ni mesa ni márgenes raros.
        final i = await doc.dibujar(0, Offset.zero & x, 595, 842), b = (await i.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        for (final p in const [(4, 4), (590, 4), (4, 837), (590, 837)]) {
          expect(b.getUint8((p.$2 * 595 + p.$1) * 4), greaterThan(235));
        }
        doc.cerrar();
      });
      expect(a.comoFoto.aspecto, Aspecto.color);
    });
  }

  testWidgets('a imágenes, una por hoja, y desde la galería', (t) async {
    a.comoFoto = const ComoFoto(formato: Formato.png);
    await abrir(t, ['oscura']);
    await tocar(t, find.text('Hacer foto'));
    await listas(t, 1);
    await tocar(t, find.text('Usar fotos que ya tengo'));
    await listas(t, 2);
    await tocar(t, find.byTooltip('Girar la hoja'));
    await guardar(t);
    expect([for (final x in sale!.ids) x.split(Platform.pathSeparator).last], ['Jota de alcañiz 1.png', 'Jota de alcañiz 2.png']);
    await t.runAsync(() async {
      final i = await DocumentoImagenes.leer(sale!.ids[1]);
      expect(i.width / i.height, closeTo(1.4142, 0.003));
      final j = await DocumentoImagenes.leer(sale!.ids[0]);
      expect(j.height / j.width, closeTo(1.4142, 0.003));
    });
  });

  testWidgets('hoja blanca en mesa blanca: avisa y deja ajustarla', (t) async {
    await abrir(t, ['igual']);
    await tocar(t, find.text('Hacer foto'));
    await listas(t, 1);
    expect(find.textContaining('No se ve bien'), findsOneWidget);
    expect(find.text('Toda la imagen'), findsOneWidget);
    await foto(t, 'ca_igual');
    await tocar(t, find.text('Ajustar'));
    expect(find.byType(PantallaEsquinas), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('si Android la cierra durante la foto, se puede seguir', (t) async {
    await t.runAsync(() async {
      final v = await Taller.nuevo();
      Hoja h() => Hoja(v.ruta(), papel: HojaEscaneo.a4, aspecto: Aspecto.gris, limpieza: Limpieza.normal);
      final x = h(), y = h();
      for (final q in [x, y]) {
        await File('test/fotos/clara.jpg').copy(q.ruta);
      }
      v.hojas.add(x);
      v.apuntar(foto: y);
    });
    await abrir(t, []);
    await listas(t, 2);
    // Al salir y volver, también al guardar, siguen ahí hasta que se vacíe.
    await tocar(t, find.byType(BackButton));
    await tocar(t, find.text('ir'));
    await listas(t, 2);
    await guardar(t);
    await tocar(t, find.text('ir'));
    await listas(t, 2);
    await foto(t, 'ca_quedaron');
    await tocar(t, find.text('Vaciar'));
    await tocar(t, find.text('Vaciar').last);
    expect(find.text('Hacer foto'), findsOneWidget);
    await hasta(t, () => Directory('${d.path}/taller').listSync().isEmpty);
  });

  test('un aparato sin memoria: la foto grande se rebaja sin romper nada', () {
    final p = enderezar(Uint8List(400 * 300 * 4), 400, 300, todaLaFoto, Aspecto.tinta, Limpieza.fuerte, tope: 200);
    expect((p.ancho, p.alto, p.canales), (200, 150, 1));
  });
}
