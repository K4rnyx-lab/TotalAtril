// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Herramientas, menús, texto, figuras y paso de hoja, con PDFium de verdad (PDFIUM_LIB). CAPTURAS guarda imágenes.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/documento.dart';
import 'package:totalatril/figuras.dart';
import 'package:totalatril/pasar_hoja.dart';
import 'package:totalatril/pintores.dart' show mangoGiro;
import 'package:totalatril/trazos.dart';
import 'package:totalatril/utiles.dart';
import 'package:totalatril/visor.dart';
import 'package:totalatril/vista.dart';

import 'fuentes_de_prueba.dart';
import 'retrato.dart';

final lib = Platform.environment['PDFIUM_LIB'];
final capturas = Platform.environment['CAPTURAS'];

Future<void> esperar(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 90));
  }
}

Future<VisorState> abrir(WidgetTester t, Size s, Ajustes a) async {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final doc = (await t.runAsync(() => DocumentoPdf.deDatos('Ejemplo', File('assets/ejemplo.pdf').readAsBytesSync())))!;
  await t.pumpWidget(RepaintBoundary(
      child: MaterialApp(debugShowCheckedModeBanner: false, home: Visor(inicial: doc, ajustes: a, key: UniqueKey()))));
  await esperar(t);
  final v = t.state<VisorState>(find.byType(Visor));
  // La primera página puede tardar si el ordenador está ocupado.
  for (var i = 0; i < 20 && v.lienzo.imagen == null; i++) {
    await esperar(t);
  }
  return v;
}

Future<void> foto(WidgetTester t, String n) async {
  if (capturas == null) return;
  await retratar(t, '$capturas/$n.png', de: find.byType(RepaintBoundary).first);
}

Future<void> arrastrar(WidgetTester t, Offset a, Offset b, {PointerDeviceKind k = PointerDeviceKind.touch}) async {
  final g = await t.createGesture(kind: k);
  await g.down(a);
  for (var i = 1; i <= 10; i++) {
    await g.moveTo(Offset.lerp(a, b, i / 10)! + Offset(0, i == 5 ? 5 : 0), timeStamp: Duration(milliseconds: i * 30));
  }
  await g.up(timeStamp: const Duration(milliseconds: 400));
  await t.pump();
}

void main() {
  test('los útiles se recuerdan, y lo dañado no estorba', () {
    final u = Utiles()
      ..lapiz = const Color(0xff123456)
      ..grosorMarcador = 25
      ..recto = true
      ..forma = Forma.crescendo
      ..fuente = 'mano'
      ..paso = Paso.deslizar
      ..anadirPropio(const Color(0xffabcdef));
    expect(Utiles.leer(u.json).json, u.json);
    expect(Utiles.leer({'lapiz': 'x', 'tamano': 9999, 'forma': 'nada', 'propios': 3}).json, (Utiles()..tamano = 72).json);
  });
  if (lib == null) return;
  setUpAll(() async {
    Pdfrx.pdfiumModulePath = lib;
    await pdfrxInitialize();
    await cargarFuentes();
    if (Platform.environment['FUENTES'] case final f?) {
      for (final (n, a) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
        await (FontLoader(n)..addFont(Future.value(ByteData.sublistView(File('$f/$a').readAsBytesSync())))).load();
      }
    }
  });

  testWidgets('los menús se cierran tocando fuera, con Escape o con otro botón, sin hacer nada más', (t) async {
    final v = await abrir(t, const Size(800, 1232), Ajustes());
    bool abierto() => find.text('Qué se ve').evaluate().isNotEmpty;
    Future<void> menu() async {
      await t.tap(find.byTooltip('Vista'));
      await t.pump();
    }

    await menu();
    expect(abierto(), isTrue);
    await foto(t, 'h-vista');
    await t.tapAt(const Offset(780, 900)); // el lado que pasaría la página
    await esperar(t, 3);
    expect((abierto(), v.pagina), (false, 0));
    await menu();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(abierto(), isFalse);
    await menu();
    await menu();
    expect(abierto(), isFalse);
    await menu();
    await t.tap(find.byTooltip('Anotar'));
    await t.pump();
    expect((abierto(), v.anotar), (false, true));
    await t.tap(find.byTooltip('Color y grosor'));
    await t.pump();
    expect(find.textContaining('Grosor:'), findsOneWidget);
    await t.tapAt(const Offset(100, 1100));
    await t.pump();
    expect(find.textContaining('Grosor:'), findsNothing);
    expect(v.anotaciones.todos, isEmpty); // cerrar no escribe
  });

  testWidgets('colores, grosores y fosforito recto', (t) async {
    final a = Ajustes();
    final v = await abrir(t, const Size(800, 1232), a);
    await t.tap(find.byTooltip('Anotar'));
    await t.pump();
    await t.tap(find.byTooltip('Fosforito'));
    await t.pump();
    await t.tap(find.byTooltip('Fosforito'));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('color ffff80ab')));
    await t.pump();
    await t.tap(find.text('Línea recta'));
    await t.pump();
    await t.drag(find.byType(Slider), const Offset(300, 0));
    await t.pump();
    await foto(t, 'h-fosforito');
    await t.tapAt(const Offset(100, 1100));
    await t.pump();
    await arrastrar(t, const Offset(150, 420), const Offset(600, 440));
    final m = v.anotaciones.todos.single;
    expect((m.marcador, m.color, m.puntos.length), (true, const Color(0x99ff80ab), 2));
    expect(m.puntos[0].dy, m.puntos[1].dy); // recto del todo
    expect(m.grosor, 40);
    // Se recuerda en los ajustes.
    expect((a.utiles.recto, a.utiles.grosorMarcador), (true, 40.0));
  });

  testWidgets('figuras: dibujar, seleccionar, mover, estirar, cambiar y eliminar', (t) async {
    final a = Ajustes();
    final v = await abrir(t, const Size(800, 1232), a);
    await t.tap(find.byTooltip('Anotar'));
    await t.pump();
    await t.tap(find.byTooltip('Figuras'));
    await t.pump();
    await t.tap(find.byTooltip('Figuras'));
    await t.pump();
    await t.tap(find.byTooltip('Rectángulo'));
    await t.pump();
    await t.tap(find.text('Suave'));
    await t.pump();
    await foto(t, 'h-figuras');
    await t.tapAt(const Offset(100, 1100));
    await t.pump();
    await t.tapAt(const Offset(500, 900)); // un toque no deja nada
    expect(v.anotaciones.todos, isEmpty);
    await arrastrar(t, const Offset(200, 500), const Offset(400, 600));
    final uno = v.anotaciones.todos.single;
    expect((uno.forma, uno.relleno != null), (Forma.rectangulo, true));
    await t.tap(find.byTooltip('Seleccionar y mover'));
    await t.pump();
    await arrastrar(t, const Offset(300, 550), const Offset(350, 650)); // desde dentro, por el relleno
    var x = v.anotaciones.todos.single;
    final z = v.lienzo.encaje!;
    expect((x.limites.left - uno.limites.left) * z.ex, closeTo(50, 0.5));
    expect(v.seleccion, x);
    final esquina = v.lienzo.aPantalla(x.limites.bottomRight);
    final fuera = v.lienzo.aPantalla(x.limites.topLeft);
    final sitio = t.getTopLeft(find.byWidgetPredicate((w) => w is Listener && w.onPointerHover != null));
    await arrastrar(t, sitio + esquina, sitio + esquina + const Offset(60, 30));
    x = v.anotaciones.todos.single;
    expect(x.limites.width * z.ex, closeTo(260, 1));
    expect((v.lienzo.aPantalla(x.limites.topLeft) - fuera).distance, lessThan(0.5));
    // Cambiar de forma y color lo seleccionado.
    await t.tap(find.byTooltip('Cambiar color y grosor'));
    await t.pump();
    await t.tap(find.byTooltip('Estrella'));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('color ff2e7d32')));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    x = v.anotaciones.todos.single;
    expect((x.forma, x.color), (Forma.estrella, const Color(0xff2e7d32)));
    await t.tap(find.byTooltip('Duplicar'));
    await t.pump();
    expect(v.anotaciones.todos.length, 2);
    await foto(t, 'h-seleccion');
    await t.tap(find.byTooltip('Eliminar'));
    await esperar(t, 3);
    await t.tap(find.text('Eliminar'));
    await esperar(t, 3);
    expect(v.anotaciones.todos.length, 1);
    await t.tap(find.byTooltip('Deshacer'));
    await t.pump();
    expect(v.anotaciones.todos.length, 2);
  });

  testWidgets('signos musicales: poner, mover, agrandar y cambiar', (t) async {
    final a = Ajustes();
    final v = await abrir(t, const Size(360, 780), a);
    await t.tap(find.byTooltip('Anotar'));
    await t.pump();
    // Los diez botones caben en una fila.
    expect(t.getTopLeft(find.byTooltip('Rehacer')).dy, t.getTopLeft(find.byTooltip('Lápiz')).dy);
    await t.tap(find.byTooltip('Signos musicales'));
    await t.pump();
    await t.tap(find.byTooltip('Signos musicales'));
    await t.pump();
    await t.tap(find.text('Dedos y cuerdas'));
    await t.pumpAndSettle();
    await t.tap(find.text('Arco').last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('sello arriba')));
    await t.pump();
    await foto(t, 'h-signos');
    await t.tapAt(const Offset(20, 760));
    await t.pump();
    final sitio = t.getTopLeft(find.byWidgetPredicate((w) => w is Listener && w.onPointerHover != null));
    // Un toque lo pone centrado; arrastrando se coloca antes de soltar.
    await t.tapAt(const Offset(180, 500));
    await t.pump();
    var x = v.anotaciones.todos.single;
    expect(x.sello, 'arriba');
    expect(a.utiles.sellosUsados, ['arriba']);
    expect((v.lienzo.aPantalla(x.limites.center) + sitio - const Offset(180, 500)).distance, lessThan(0.5));
    await arrastrar(t, const Offset(100, 600), const Offset(260, 640));
    x = v.anotaciones.todos.last;
    expect((v.lienzo.aPantalla(x.limites.center) + sitio - const Offset(260, 640)).distance, lessThan(0.5));
    // Seleccionar y agrandar: crece sin deformarse, y su tamaño lo sabe el panel.
    await t.tap(find.byTooltip('Seleccionar y mover'));
    await t.pump();
    await t.tapAt(const Offset(260, 640));
    await t.pump();
    expect(v.seleccion, x);
    final esquina = v.lienzo.aPantalla(x.limites.bottomRight) + sitio;
    await arrastrar(t, esquina, esquina + const Offset(30, 10));
    final y = v.anotaciones.todos.last;
    expect(y.limites.width, greaterThan(x.limites.width * 1.5));
    expect(y.limites.width / y.limites.height, closeTo(x.limites.width / x.limites.height, 0.001));
    expect(y.grosor / x.grosor, closeTo(y.limites.width / x.limites.width, 0.001));
    await t.tap(find.byTooltip('Cambiar color y grosor'));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('sello abajo')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('color ff2e7d32')));
    await t.pump();
    final z = v.anotaciones.todos.last;
    expect((z.sello, z.color), ('abajo', const Color(0xff2e7d32)));
    expect((z.limites.center - y.limites.center).distance, lessThan(0.01));
    await t.tapAt(const Offset(20, 760));
    await t.pump();
    await foto(t, 'h-signos2');
    // La goma los borra.
    await t.tap(find.byTooltip('Goma'));
    await t.pump();
    await t.tapAt(v.lienzo.aPantalla(z.limites.topCenter) + sitio);
    await t.pump();
    expect(v.anotaciones.todos.length, 1);
    expect(Utiles.leer(a.utiles.json).json, a.utiles.json);
  });

  testWidgets('tocar algo ya puesto lo coge; girar y agrandar desde fuera', (t) async {
    final v = await abrir(t, const Size(800, 1232), Ajustes());
    await t.tap(find.byTooltip('Anotar'));
    await t.pump();
    final sitio = t.getTopLeft(find.byWidgetPredicate((w) => w is Listener && w.onPointerHover != null));
    Offset en(Offset p) => v.lienzo.aPantalla(p) + sitio;
    Offset mango() => mangoGiro(v.lienzo, v.seleccion!.esquinas, 1232).$2 + sitio;
    // Un signo: el segundo toque no pone otro.
    await t.tap(find.byTooltip('Signos musicales'));
    await t.pump();
    await t.tapAt(const Offset(300, 400));
    await t.pump();
    await t.tapAt(const Offset(300, 400));
    await t.pump();
    var x = v.anotaciones.todos.single;
    expect(v.seleccion, x);
    // Fuera, solo se suelta; y otra vez, pone uno nuevo.
    await t.tapAt(const Offset(500, 700));
    await t.pump();
    expect((v.seleccion, v.anotaciones.todos.length), (null, 1));
    await t.tapAt(const Offset(500, 700));
    await t.pump();
    expect(v.anotaciones.todos.length, 2);
    // Girar un cuarto de vuelta: el centro no se mueve.
    await t.tapAt(const Offset(300, 400));
    await t.pump();
    final centro = en(x.limites.center);
    await arrastrar(t, mango(), centro + const Offset(90, 2));
    x = v.seleccion!;
    expect(x.giro, closeTo(math.pi / 2, 0.02));
    expect((en(x.limites.center) - centro).distance, lessThan(0.01));

    // Una figura: tocar su borde la coge, y girada se estira sin que se mueva la esquina de enfrente.
    await t.tap(find.byTooltip('Figuras'));
    await t.pump();
    await t.tap(find.byTooltip('Figuras'));
    await t.pump();
    await t.tap(find.byTooltip('Rectángulo'));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    await arrastrar(t, const Offset(200, 800), const Offset(400, 900));
    expect(v.anotaciones.todos.length, 3);
    await t.tapAt(const Offset(300, 800));
    await t.pump();
    var f = v.seleccion!;
    expect((f.forma, v.anotaciones.todos.length), (Forma.rectangulo, 3));
    await arrastrar(t, mango(), mango() + const Offset(70, 20));
    f = v.seleccion!;
    expect(f.giro, inInclusiveRange(0.3, 1.2));
    final e = f.esquinas;
    await arrastrar(t, en(e[3]), en(e[3]) + const Offset(30, 50));
    final g = v.seleccion!;
    expect((en(g.esquinas[0]) - en(e[0])).distance, lessThan(0.5));
    expect((en(g.esquinas[3]) - en(e[3]) - const Offset(30, 50)).distance, lessThan(9));
    expect(g.giro, f.giro);
    await foto(t, 'h-girado');

    // Un texto: por la esquina crece la letra.
    await t.tap(find.byTooltip('Texto'));
    await t.pump();
    await t.tapAt(const Offset(200, 560));
    await esperar(t, 2);
    await t.enterText(find.byType(TextField), 'Más lento');
    await t.tapAt(const Offset(100, 1150));
    await t.pump();
    final a = v.seleccion!;
    expect(a.ancho, inInclusiveRange(40, 120)); // la caja, justa
    await arrastrar(t, en(a.esquinas[3]), en(a.esquinas[3]) + const Offset(120, 60));
    final b = v.seleccion!;
    expect(b.grosor, greaterThan(a.grosor * 1.3));
    expect(b.puntos.single, a.puntos.single);
    await arrastrar(t, mango(), mango() + const Offset(-60, 30));
    final c = v.seleccion!;
    expect(c.giro, lessThan(-0.05));
    await foto(t, 'h-girado2');
    // Lo girado se guarda y se vuelve a leer.
    for (final z in v.anotaciones.todos) {
      final l = Trazo.leer(jsonDecode(jsonEncode(z.json())))!;
      expect(l.giro, closeTo(z.giro, 0.0001));
      expect((l.ocupa.topLeft - z.ocupa.topLeft).distance, lessThan(0.05));
    }
  });

  testWidgets('texto con teclado: escribir, mover, cambiar letra y volver a editar', (t) async {
    final a = Ajustes();
    final v = await abrir(t, const Size(800, 1232), a);
    await t.tap(find.byTooltip('Anotar'));
    await t.pump();
    await t.tap(find.byTooltip('Texto'));
    await t.pump();
    await t.tapAt(const Offset(250, 560));
    await esperar(t, 2);
    expect(find.byType(TextField), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Repetir ♭ dos veces 😀 y seguir hasta el final');
    await t.pump();
    // Cambiar la letra mientras se escribe no cierra la caja.
    await t.tap(find.byTooltip('Texto'));
    await t.pump();
    await t.tap(find.text('Infantil'));
    await t.pump();
    await t.tap(find.byTooltip('Negrita'));
    await t.pump();
    await t.tap(find.text('Marco'));
    await t.pump();
    await t.tap(find.byTooltip('Marco: óvalo'));
    await t.pump();
    final mas = find.descendant(of: find.byKey(const ValueKey('marco')), matching: find.byIcon(Icons.add)), antes = v.utiles.grosorMarco;
    for (var i = 0; i < 4; i++) {
      await t.tap(mas);
      await t.pump();
    }
    expect((v.utiles.marco, v.utiles.marcoOval), (true, true));
    expect(v.utiles.grosorMarco, closeTo(antes + 0.8, 0.001));
    await foto(t, 'h-texto-panel');
    await t.tapAt(const Offset(100, 1150));
    await t.pump();
    expect(find.byType(TextField), findsOneWidget);
    await t.drag(find.byKey(const ValueKey('Mover el texto')), const Offset(40, 90));
    await t.pump();
    // Las flechas y espacios son del texto, no pasan página.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await foto(t, 'h-texto-escribiendo');
    await t.tapAt(const Offset(100, 1150));
    await t.pump();
    await foto(t, 'h-texto');
    var x = v.anotaciones.todos.single;
    expect((x.texto, x.fuente, x.negrita, v.pagina), ('Repetir ♭ dos veces  y seguir hasta el final', 'infantil', true, 0));
    expect(x.alto, greaterThan(x.grosor * 1.5));
    // Arrastrarlo lo mueve; tocarlo lo edita.
    final sitio = t.getTopLeft(find.byWidgetPredicate((w) => w is Listener && w.onPointerHover != null));
    final c = sitio + v.lienzo.aPantalla(x.limites.topLeft + const Offset(20, 8));
    await arrastrar(t, c, c + const Offset(0, 100));
    final y = v.anotaciones.todos.single;
    expect(y.puntos.single.dy, greaterThan(x.puntos.single.dy + 20));
    await t.tapAt(c + const Offset(0, 100));
    await esperar(t, 2);
    await t.enterText(find.byType(TextField), 'Fin');
    await t.tap(find.byTooltip('Goma'));
    await esperar(t, 2);
    x = v.anotaciones.todos.single;
    expect((x.texto, find.byType(TextField).evaluate().length), ('Fin', 0));
    // Vaciarla la quita, y Deshacer la recupera.
    await t.tap(find.byTooltip('Texto'));
    await t.pump();
    await t.tapAt(sitio + v.lienzo.aPantalla(x.limites.topLeft + const Offset(10, 8)));
    await esperar(t, 2);
    await t.enterText(find.byType(TextField), '  ');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await esperar(t, 2);
    expect(v.anotaciones.todos, isEmpty);
    await t.tap(find.byTooltip('Deshacer'));
    await t.pump();
    expect(v.anotaciones.todos.single.texto, 'Fin');
  });

  testWidgets('el teclado del móvil no tapa lo que se escribe ni recoloca la hoja', (t) async {
    final v = await abrir(t, const Size(360, 780), Ajustes());
    await t.tap(find.byTooltip('Anotar'));
    await t.pump();
    await t.tap(find.byTooltip('Texto'));
    await t.pump();
    final antes = v.lienzo.encaje!.destino;
    await t.tapAt(const Offset(120, 620));
    await esperar(t, 2);
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    await t.enterText(find.byType(TextField), 'Aquí');
    await esperar(t, 3);
    expect(v.lienzo.encaje!.destino, antes);
    expect(t.getRect(find.byType(TextField)).bottom, lessThan(480));
    await foto(t, 'h-teclado');
    await t.tap(find.byTooltip('Texto'));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(t.getRect(find.byType(Card)).bottom, lessThanOrEqualTo(480));
    await foto(t, 'h-teclado-panel');
  });

  testWidgets('a lo ancho: se baja sin saltarse nada, y al acabar pasa la página', (t) async {
    final a = Ajustes()..utiles.paso = Paso.sin;
    final v = await abrir(t, const Size(1232, 700), a);
    expect(v.enMitades, isTrue);
    await t.tap(find.byTooltip('Vista'));
    await t.pump();
    await foto(t, 'v-tumbado');
    await t.tap(find.text('Ancho completo'));
    await esperar(t);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(v.enMitades, isFalse);
    final e = v.lienzo.encaje!;
    expect(e.destino.width, 1232);
    final alto = t.getSize(find.byWidgetPredicate((w) => w is Listener && w.onPointerHover != null)).height;
    var fin = alto, pasos = 0;
    await foto(t, 'v-ancho1');
    while (v.pagina == 0 && pasos < 9) {
      await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await esperar(t, 2);
      if (v.pagina == 0) {
        final arriba = -v.lienzo.zoom.d.dy;
        expect(arriba, lessThanOrEqualTo(fin + 0.5)); // no queda nada sin ver
        fin = arriba + alto;
      } else {
        expect(fin, closeTo(e.destino.height, 1));
      }
      if (++pasos == 1) await foto(t, 'v-ancho2');
    }
    expect(v.pagina, 1);
    expect(pasos, greaterThan(1));
    await esperar(t);
    expect(v.lienzo.zoom.d.dy, 0);
    // Hacia atrás, por el final de la anterior.
    await t.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await esperar(t);
    expect(v.pagina, 0);
    expect(-v.lienzo.zoom.d.dy, closeTo(v.lienzo.encaje!.destino.height - alto, 1));
    // Con el dedo se sube, sin pasar página.
    await arrastrar(t, const Offset(600, 200), const Offset(610, 500));
    await esperar(t, 2);
    expect(-v.lienzo.zoom.d.dy, closeTo(v.lienzo.encaje!.destino.height - alto - 300, 8));
    expect(v.pagina, 0);
    await arrastrar(t, const Offset(900, 300), const Offset(400, 300));
    await esperar(t);
    expect(v.pagina, 1);
  });

  testWidgets('de noche y sepia, con lo anotado', (t) async {
    final a = Ajustes();
    final v = await abrir(t, const Size(800, 1232), a);
    await t.tap(find.byTooltip('Anotar'));
    await t.pump();
    await arrastrar(t, const Offset(150, 420), const Offset(600, 440));
    await t.tap(find.byTooltip('Fosforito'));
    await t.pump();
    await arrastrar(t, const Offset(150, 520), const Offset(600, 540));
    /// La claridad del papel: la de en medio de un trozo, porque en él hay también líneas.
    Future<double> papel() async {
      final b = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      return (await t.runAsync(() async {
        final d = (await (await b.toImage()).toByteData(format: ui.ImageByteFormat.rawRgba))!;
        final l = [
          for (var y = 1090; y < 1130; y++)
            for (var x = 300; x < 340; x++)
              Color(0xff000000 | d.getUint32((y * 800 + x) * 4) >> 8).computeLuminance(),
        ]..sort();
        return l[l.length ~/ 2];
      }))!;
    }

    expect(await papel(), greaterThan(0.95));
    for (final (n, p) in [('Noche', Papel.noche), ('Sepia', Papel.sepia)]) {
      await t.tap(find.byTooltip('Vista'));
      await t.pump();
      await t.tap(find.text('Página'));
      await t.pump();
      await t.tap(find.text(n));
      await t.pump();
      await t.tapAt(const Offset(100, 1100));
      await t.pump();
      expect(a.papel, p);
      await foto(t, 'v-$n');
      final l = await papel();
      expect(l, p == Papel.noche ? lessThan(0.03) : inInclusiveRange(0.7, 0.9));
    }
    a.papel = Papel.noche;
    await t.tap(find.byTooltip('Dejar de anotar'));
    await t.pump();
    await t.tapAt(const Offset(760, 600));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    await t.pump(const Duration(milliseconds: 90));
    await foto(t, 'v-hoja-noche');
    await esperar(t);
    expect(v.pagina, 1);
  });

  for (final paso in Paso.values) {
    testWidgets('pasar las hojas de arriba abajo, según esté la pantalla: ${paso.name}', (t) async {
      final a = Ajustes()..utiles.paso = paso;
      final v = await abrir(t, const Size(832, 384), a);
      Future<void> va(Offset de, Offset d, [String? n]) async {
        final g = await t.startGesture(de);
        for (var i = 1; i <= 6; i++) {
          await g.moveBy(d / 6, timeStamp: Duration(milliseconds: 60 * i));
          await t.pump();
          if (i == 4 && n != null) await foto(t, n);
        }
        await g.up(timeStamp: const Duration(milliseconds: 500));
        await esperar(t, 4);
      }

      const arriba = Offset(0, -210), lado = Offset(-300, 0);
      // De fábrica, de lado.
      await va(const Offset(400, 320), arriba);
      expect((v.pagina, v.mitad), (0, 1));
      await t.tap(find.byTooltip('Vista'));
      await t.pump();
      await t.tap(find.text('Pasar'));
      await t.pump();
      await t.tap(find.text('De arriba abajo').last);
      await t.pump();
      expect((a.utiles.haciaArribaVertical, a.utiles.haciaArribaHorizontal), (false, true));
      expect(Utiles.leer(a.utiles.json).haciaArribaHorizontal, isTrue);
      await t.tapAt(const Offset(60, 300));
      await esperar(t);
      final visto = <(int, int)>[];
      for (var i = 0; i < 3; i++) {
        await va(const Offset(400, 320), arriba, i == 0 ? 'arriba-${paso.name}' : null);
        visto.add((v.pagina, v.mitad));
      }
      await esperar(t, 8);
      for (var i = 0; i < 3; i++) {
        await va(const Offset(400, 100), -arriba, i == 0 ? 'abajo-${paso.name}' : null);
        visto.add((v.pagina, v.mitad));
      }
      expect(visto, [(0, 2), (1, 1), (1, 2), (1, 1), (0, 2), (0, 1)]);
      await va(const Offset(600, 200), lado);
      expect((v.pagina, v.mitad), (0, 1));
      // A lo ancho: baja, y ya abajo del todo pasa; hacia atrás llega a la anterior por abajo.
      v.modo = ModoVista.ancho;
      t.view.physicalSize = const Size(840, 384);
      await esperar(t, 4);
      expect(v.mitad, 0);
      var n = 0;
      while (v.pagina == 0 && n < 12) {
        await va(const Offset(400, 320), arriba);
        n++;
      }
      expect((v.pagina, n > 2 && n < 12), (1, true));
      final d = v.lienzo.zoom.d.dy;
      await va(const Offset(400, 100), -arriba);
      expect((v.pagina, v.lienzo.zoom.d.dy < d - 100), (0, true));
      // En vertical sigue de lado.
      v.modo = ModoVista.automatico;
      t.view.physicalSize = const Size(384, 832);
      await esperar(t, 4);
      await va(const Offset(200, 600), arriba);
      expect(v.pagina, 0);
      await va(const Offset(340, 600), lado);
      expect(v.pagina, 1);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('pasar la hoja: se dobla, sigue al dedo y se puede arrepentir', (t) async {
    final a = Ajustes();
    final v = await abrir(t, const Size(800, 1232), a);
    Finder giro() => find.byWidgetPredicate((w) => w is CustomPaint && w.painter is PintorGiro);
    await esperar(t);
    await t.tapAt(const Offset(760, 600));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    await t.pump(const Duration(milliseconds: 90));
    expect(giro(), findsOneWidget);
    await foto(t, 'h-hoja');
    await esperar(t);
    expect((giro().evaluate().length, v.pagina), (0, 1));
    // Con el dedo: poco, vuelve; bastante, pasa.
    final g = await t.startGesture(const Offset(600, 700));
    await g.moveBy(const Offset(-60, 0), timeStamp: const Duration(milliseconds: 200));
    await g.moveBy(const Offset(-60, 0), timeStamp: const Duration(milliseconds: 500));
    await t.pump();
    expect(giro(), findsOneWidget);
    await g.up(timeStamp: const Duration(milliseconds: 700));
    await esperar(t);
    expect((giro().evaluate().length, v.pagina), (0, 1));
    final h = await t.startGesture(const Offset(200, 700));
    await h.moveBy(const Offset(100, 0), timeStamp: const Duration(milliseconds: 200));
    await h.moveBy(const Offset(320, 0), timeStamp: const Duration(milliseconds: 600));
    await t.pump();
    await foto(t, 'h-hoja-atras');
    await h.up(timeStamp: const Duration(milliseconds: 700));
    await esperar(t);
    expect((giro().evaluate().length, v.pagina), (0, 0));
    // Deprisa con el pedal no se pierde ninguna.
    for (var i = 0; i < 3; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await t.pump(const Duration(milliseconds: 20));
    }
    await esperar(t, 16);
    expect((giro().evaluate().length, v.pagina), (0, 3));
    // En la última no hay hoja que pasar.
    await arrastrar(t, const Offset(600, 700), const Offset(200, 700));
    await esperar(t, 3);
    expect(v.pagina, 3);
    a.utiles.paso = Paso.sin;
    await t.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await t.pump();
    expect(giro(), findsNothing);
    await esperar(t);
    expect(v.pagina, 2);
  });
}
