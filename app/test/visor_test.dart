// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Con el PDF de ejemplo y PDFium de verdad: PDFIUM_LIB = ruta de libpdfium.so. Con CAPTURAS=carpeta guarda imágenes.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/documento.dart';
import 'package:totalatril/visor.dart';
import 'package:totalatril/vista.dart';

import 'cabe.dart';
import 'fuentes_de_prueba.dart';

final lib = Platform.environment['PDFIUM_LIB'];
final capturas = Platform.environment['CAPTURAS'];

Future<VisorState> abrir(WidgetTester t, Size s, {double dpr = 1, Ajustes? ajustes}) async {
  t.view.physicalSize = s * dpr;
  t.view.devicePixelRatio = dpr;
  addTearDown(t.view.reset);
  final doc = (await t.runAsync(() => DocumentoPdf.deDatos('Ejemplo', File('assets/ejemplo.pdf').readAsBytesSync())))!;
  await t.pumpWidget(RepaintBoundary(child: MaterialApp(debugShowCheckedModeBanner: false, home: Visor(inicial: doc, ajustes: ajustes))));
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
    await cargarFuentes();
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

  testWidgets('vista: estirar para llenar y volver a lo normal', (t) async {
    final v = await abrir(t, const Size(1280, 752));
    // De fábrica, las mitades llenan la pantalla.
    expect(v.mitad, 1);
    expect(v.llenarMitad, isNull);
    expect(v.lienzo.encaje!.destino.width, closeTo(1280, 0.5));
    await t.tap(find.byTooltip('Vista'));
    await t.pump();
    await foto(t, 'vista-tableta');
    final g = await t.startGesture(t.getCenter(find.byType(Slider)));
    await g.moveBy(const Offset(-30, 0));
    await g.moveBy(const Offset(-400, 0));
    await t.pump();
    // Se ve al momento, sin esperar a que se vuelva a dibujar.
    expect(v.lienzo.encaje!.ex, closeTo(v.lienzo.encaje!.ey, 1e-6));
    await g.up();
    await esperar(t);
    expect((v.llenar, v.llenarMitad), (0, 0));
    expect(v.lienzo.encaje!.ex, closeTo(v.lienzo.encaje!.ey, 1e-6));
    expect(find.text('Ahora, sin deformar.'), findsOneWidget);
    await t.tap(find.text('Lo normal'));
    await esperar(t);
    expect(v.llenarMitad, isNull);
    expect(v.lienzo.encaje!.destino.width, closeTo(1280, 0.5));
    await foto(t, 'llenar');
  });

  for (final (n, s) in const [('movil', Size(411, 870)), ('tumbado', Size(860, 387)), ('chico', Size(320, 568)), ('tableta', Size(800, 1232))]) {
    testWidgets('el menú Vista se ve entero: $n', (t) async {
      await abrir(t, s, ajustes: Ajustes());
      await t.tap(find.byTooltip('Vista'));
      await esperar(t);
      await foto(t, 'vista-$n');
      final todo = Offset.zero & s;
      final sitio = t.getRect(find.ancestor(of: find.text('Márgenes'), matching: find.byType(Card)).first);
      // Deja ver la hoja: más de media pantalla queda libre, salvo en una mínima.
      expect(sitio.width * sitio.height, lessThan(s.width * s.height * (n == 'chico' ? 0.63 : 0.45)), reason: '$sitio');
      for (final (p, l) in const [
        ('Hoja', ['Automático', 'Es lo normal']), ('Márgenes', ['Sin quitar', 'Elegir área…', 'Cuenta']), //
        ('Página', ['Noche', 'Nunca', 'Cómo se ve…']), ('Pasar', ['Sin animación', 'Se dobla']), ('Toques', ['Libre', 'Nada']),
      ]) {
        await t.tap(find.text(p));
        await t.pump();
        await foto(t, 'vista-$n-$p');
        expect(t.getRect(find.ancestor(of: find.text('Márgenes'), matching: find.byType(Card)).first), sitio);
        for (final x in l) {
          final r = t.getRect(find.text(x));
          expect(todo.contains(r.topLeft) && todo.contains(r.bottomRight), isTrue, reason: '$x $r');
        }
      }
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('a lo ancho: dos toques, tope del zoom, bajar y pasar', (t) async {
    final v = await abrir(t, const Size(860, 387));
    final z = v.lienzo.zoom;
    Future<void> dos() async {
      await t.tapAt(const Offset(430, 250));
      await t.pump(const Duration(milliseconds: 80));
      await t.tapAt(const Offset(430, 250));
      await esperar(t);
    }

    Future<void> pellizco(double a, double b) async {
      final x = await t.startGesture(Offset(430 - a, 250)), y = await t.startGesture(Offset(430 + a, 250));
      await x.moveTo(Offset(430 - b, 250));
      await y.moveTo(Offset(430 + b, 250));
      await x.up();
      await y.up();
      await esperar(t);
    }

    double izquierda() => z.d.dx + v.lienzo.encaje!.destino.left * z.z;
    await foto(t, 'mitad-tumbado');
    expect(v.lienzo.encaje!.destino.width, lessThan(859)); // con los menús puestos, estirarla del todo sería demasiado
    await dos();
    expect(v.lienzo.encaje!.destino.width * z.z, closeTo(860, 1));
    expect(izquierda(), closeTo(0, 1));
    await foto(t, 'ancho-tumbado');
    // Pellizcando no pasa del ancho, y al juntar los dedos no baja del ajuste.
    await pellizco(60, 300);
    expect(v.lienzo.encaje!.destino.width * z.z, closeTo(860, 1));
    // La mitad cabe entera: pasar lleva a la otra mitad, y sigue a lo ancho.
    expect(v.lienzo.encaje!.destino.height * z.z, lessThanOrEqualTo(388));
    await t.tapAt(const Offset(840, 250));
    await esperar(t);
    expect((v.pagina, v.mitad), (0, 2));
    await t.tapAt(const Offset(840, 250));
    await esperar(t);
    expect((v.pagina, v.mitad), (1, 1));
    await t.tapAt(const Offset(20, 250));
    await esperar(t);
    expect((v.pagina, v.mitad), (0, 2));
    expect(v.lienzo.encaje!.destino.width * z.z, closeTo(860, 1));
    expect(izquierda(), closeTo(0, 1));
    await pellizco(300, 40);
    expect(z.z, 1);
    await dos();
    await dos();
    expect(z.z, 1);
    // Libre: más allá del ancho.
    await t.tap(find.byTooltip('Vista'));
    await t.pump();
    await t.tap(find.text('Toques'));
    await t.pump();
    await t.tap(find.text('Libre'));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    await pellizco(60, 300);
    expect(z.z, greaterThan(3));
  });

  for (final (n, s) in const [('movil', Size(411, 870)), ('tumbado', Size(860, 387)), ('tableta', Size(800, 1232))]) {
    testWidgets('elegir con el dedo lo que se ve: $n', (t) async {
      final v = await abrir(t, s);
      Future<void> marcar() async {
        await t.tap(find.byTooltip('Vista'));
        await t.pump();
        await t.tap(find.text('Márgenes'));
        await t.pump();
        await t.tap(find.text('Elegir área…'));
        await esperar(t);
      }

      await marcar();
      final h = t.getRect(find.byWidgetPredicate((w) => w is CustomPaint && w.foregroundPainter != null).first);
      Offset en(double x, double y) => h.topLeft + Offset(h.width * x, h.height * y);
      Future<void> tira(Offset a, Offset b) async {
        final g = await t.startGesture(a);
        await g.moveTo(Offset.lerp(a, b, 0.5)!);
        await g.moveTo(b);
        await g.up();
        await t.pump();
      }

      await tira(en(0.3, 0.3), en(0.8, 0.7));
      await tira(en(0.8, 0.7), en(0.9, 0.75)); // la esquina
      await foto(t, 'area-$n');
      expect(malCortados(t), isEmpty);
      for (final x in ['Cancelar', 'Ver así', 'Toda la hoja']) {
        expect(find.text(x).hitTestable(), findsOneWidget);
      }
      await t.tap(find.text('Ver así'));
      await esperar(t);
      await foto(t, 'area-$n-vista');
      final z = v.areas[VistaPartitura.todas]!, tam = v.lienzo.encaje!;
      expect(v.margenes, Margenes.area);
      for (final (a, b) in [(z.left, 0.3), (z.top, 0.3), (z.right, 0.9), (z.bottom, 0.75)]) {
        expect(a, closeTo(b, 0.03));
      }
      expect(tam.origen.width, closeTo(595 * z.width, 3));
      // Se guarda con la partitura.
      final otra = VistaPartitura.leer(jsonDecode(jsonEncode(VistaPartitura(margenes: v.margenes, areas: v.areas).json)));
      expect(otra.margenes, Margenes.area);
      expect(otra.areas, v.areas);
      // Otra solo para esta página; las demás siguen con la suya.
      await marcar();
      await t.tap(find.text('Solo en esta'));
      await tira(en(0.6, 0.5), en(0.55, 0.5)); // moverla entera
      await t.tap(find.text('Ver así'));
      await esperar(t);
      expect(v.areas.keys, [VistaPartitura.todas, 0]);
      expect(v.areas[0]!.left, closeTo(z.left - 0.05, 0.02));
      expect(v.areas[0]!.width, closeTo(z.width, 1e-6));
      // Cancelar no cambia nada; toda la hoja vuelve a lo de siempre.
      await marcar();
      await t.tap(find.text('Toda la hoja'));
      await t.pump();
      await t.tap(find.text('Cancelar'));
      await esperar(t);
      expect(v.margenes, Margenes.area);
      await marcar();
      await t.tap(find.text('Toda la hoja'));
      await t.tap(find.text('En todas las páginas'));
      await t.pump();
      await t.tap(find.text('Ver así'));
      await esperar(t);
      expect((v.margenes, v.areas.length), (Margenes.hoja, 0));
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('pantalla completa: el botón de arriba, el toque en el centro y Atrás', (t) async {
    final v = await abrir(t, const Size(411, 870));
    await t.tap(find.byTooltip('Pantalla completa'));
    await esperar(t);
    expect(find.byTooltip('Anotar'), findsNothing);
    await foto(t, 'completa');
    await t.tap(find.byTooltip('Enseñar los menús'));
    await esperar(t);
    expect(find.byTooltip('Anotar'), findsOneWidget);
    await t.tapAt(const Offset(205, 500));
    await t.pump(const Duration(milliseconds: 400));
    expect(v.completa, isTrue);
    await t.binding.handlePopRoute();
    await t.pump();
    expect(v.completa, isFalse);
  });

  testWidgets('cabe en la pantalla de un móvil', (t) async {
    await abrir(t, const Size(360, 780));
    await t.tap(find.byTooltip('Anotar'));
    await t.pump();
    // Todo en una fila cada barra.
    expect(t.getRect(find.byTooltip('Ir a…')).top, t.getRect(find.byTooltip('Más')).top);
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
