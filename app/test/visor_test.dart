// Con el PDF de ejemplo y PDFium de verdad: PDFIUM_LIB = ruta de libpdfium.so. Con CAPTURAS=carpeta guarda imágenes.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/documento.dart';
import 'package:totalatril/visor.dart';

final lib = Platform.environment['PDFIUM_LIB'];
final capturas = Platform.environment['CAPTURAS'];

Future<VisorState> abrir(WidgetTester t, Size s, {double dpr = 1}) async {
  t.view.physicalSize = s * dpr;
  t.view.devicePixelRatio = dpr;
  addTearDown(t.view.reset);
  final doc = (await t.runAsync(() => DocumentoPdf.deDatos('Ejemplo', File('assets/ejemplo.pdf').readAsBytesSync())))!;
  await t.pumpWidget(RepaintBoundary(child: MaterialApp(debugShowCheckedModeBanner: false, home: Visor(inicial: doc))));
  await esperar(t);
  final v = t.state<VisorState>(find.byType(Visor));
  // La primera página puede tardar si el ordenador está ocupado.
  for (var i = 0; i < 20 && v.lienzo.imagen == null; i++) {
    await esperar(t);
  }
  return v;
}

Future<void> esperar(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> foto(WidgetTester t, String n) async {
  if (capturas == null) return;
  final b = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
  await t.runAsync(() async {
    final d = await (await b.toImage()).toByteData(format: ui.ImageByteFormat.png);
    File('$capturas/$n.png').writeAsBytesSync(d!.buffer.asUint8List());
  });
}

Future<void> trazo(WidgetTester t, Offset a, Offset b, PointerDeviceKind k, {int botones = kPrimaryButton}) async {
  final g = await t.createGesture(kind: k, buttons: botones);
  await g.down(a);
  for (var i = 1; i <= 10; i++) {
    await g.moveTo(Offset.lerp(a, b, i / 10)!, timeStamp: Duration(milliseconds: i * 16));
  }
  await g.up(timeStamp: const Duration(milliseconds: 200));
  await t.pump();
}

void main() {
  if (lib == null) {
    test('visor', () {}, skip: 'Falta PDFIUM_LIB');
    return;
  }
  setUpAll(() async {
    Pdfrx.pdfiumModulePath = lib;
    await pdfrxInitialize();
  });

  testWidgets('vertical: hoja entera; tocar los lados pasa página', (t) async {
    final v = await abrir(t, const Size(800, 1232));
    expect((v.pagina, v.mitad), (0, 0));
    expect(v.lienzo.imagen, isNotNull);
    expect(v.lienzo.encaje!.origen.width, lessThan(520)); // sin márgenes: el papel mide 595
    await foto(t, 'vertical');
    await t.tapAt(const Offset(760, 600));
    await esperar(t);
    expect(v.pagina, 1);
    await t.tapAt(const Offset(40, 600));
    await esperar(t);
    expect(v.pagina, 0);
  });

  testWidgets('horizontal: media hoja; el pedal (teclado) avanza por mitades y al girar no se pierde la página', (t) async {
    final v = await abrir(t, const Size(1280, 752));
    expect((v.pagina, v.mitad), (0, 1));
    await foto(t, 'horizontal-arriba');
    await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await esperar(t);
    expect((v.pagina, v.mitad), (0, 2));
    await foto(t, 'horizontal-abajo');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await esperar(t);
    expect((v.pagina, v.mitad), (1, 1));
    t.view.physicalSize = const Size(800, 1232);
    await esperar(t);
    expect((v.pagina, v.mitad), (1, 0));
    await t.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await t.sendKeyEvent(LogicalKeyboardKey.pageUp); // antes de la primera no hay nada
    await esperar(t);
    expect(v.pagina, 0);
  });

  testWidgets('zoom con dos dedos, también anotando, y detalle nítido', (t) async {
    final v = await abrir(t, const Size(800, 1232));
    await t.tap(find.byTooltip('Anotar'));
    await t.pump();
    final a = await t.startGesture(const Offset(350, 700)), b = await t.startGesture(const Offset(450, 700));
    await a.moveTo(const Offset(250, 700));
    await b.moveTo(const Offset(550, 700));
    await a.up();
    await b.up();
    await t.pump(const Duration(milliseconds: 250));
    await esperar(t);
    expect(v.lienzo.zoom.z, closeTo(3, 0.05));
    expect(v.anotaciones.dePagina(0), isEmpty); // ampliar no deja marcas
    expect(v.lienzo.detalle, isNotNull);
    await foto(t, 'zoom');
    await t.tap(find.byTooltip('Ajustar (Ctrl y 0)'));
    expect(v.lienzo.zoom.z, 1);
  });

  testWidgets('el dedo escribe hasta que aparece un lápiz; entonces el lápiz escribe, su botón borra y el dedo no', (t) async {
    final v = await abrir(t, const Size(1280, 752));
    await t.tap(find.byTooltip('Anotar'));
    await t.tap(find.byTooltip('Datos del lápiz'));
    await t.pump();
    await trazo(t, const Offset(300, 300), const Offset(500, 320), PointerDeviceKind.touch);
    expect(v.anotaciones.dePagina(0).length, 1);
    await trazo(t, const Offset(300, 400), const Offset(600, 460), PointerDeviceKind.stylus);
    expect(v.anotaciones.dePagina(0).length, 2);
    expect(v.dedoEscribe, isFalse);
    await trazo(t, const Offset(300, 500), const Offset(500, 520), PointerDeviceKind.touch);
    expect(v.anotaciones.dePagina(0).length, 2);
    await foto(t, 'anotar');
    await trazo(t, const Offset(450, 380), const Offset(450, 480), PointerDeviceKind.stylus,
        botones: kPrimaryButton | kPrimaryStylusButton);
    expect(v.anotaciones.dePagina(0).length, 1);
    await t.tap(find.byTooltip('Deshacer'));
    expect(v.anotaciones.dePagina(0).length, 2);
  });

  testWidgets('vista: deformar para llenar', (t) async {
    final v = await abrir(t, const Size(1280, 752));
    await t.tap(find.byTooltip('Vista'));
    await t.pump();
    await t.drag(find.byType(Slider), const Offset(400, 0));
    await esperar(t);
    expect(v.llenar, 1);
    expect(v.lienzo.encaje!.destino.width, closeTo(1280, 0.5));
    await foto(t, 'llenar');
  });

  testWidgets('cabe en la pantalla de un móvil', (t) async {
    await abrir(t, const Size(360, 780));
    await t.tap(find.byTooltip('Anotar'));
    await t.pump();
    // Todo en una fila cada barra.
    expect(t.getRect(find.byTooltip('Inicio (Esc)')).top, t.getRect(find.byTooltip('Más')).top);
    expect(t.getRect(find.byTooltip('Lápiz')).top, t.getRect(find.byTooltip('Rehacer')).top);
    await t.tap(find.byTooltip('Más'));
    await esperar(t);
    await foto(t, 'movil-mas');
    await t.tap(find.text('Datos del lápiz'));
    await esperar(t);
    expect(t.takeException(), isNull);
    await foto(t, 'movil');
  });
}
