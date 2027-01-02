// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Pedal, toques del bloqueo de concierto y números de página. PDFIUM_LIB y CAPTURAS, como en los demás.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/analisis.dart';
import 'package:totalatril/archivos.dart';
import 'package:totalatril/documento.dart';
import 'package:totalatril/mandos.dart';
import 'package:totalatril/numero.dart';
import 'package:totalatril/figuras.dart';
import 'package:totalatril/trazos.dart';
import 'package:totalatril/utiles.dart';
import 'package:totalatril/vista.dart';
import 'package:totalatril/visor.dart';

import 'cabe.dart';
import 'fuentes_de_prueba.dart';
import 'herramientas_test.dart' show abrir, arrastrar, esperar, foto, lib;

/// Dos sistemas y lo que se ponga suelto.
Muestra hoja(List<Rect> mas) {
  final g = Uint8List(1000 * 1400)..fillRange(0, 1000 * 1400, 250);
  void punto(int x, int y) => g[y * 1000 + x] = 30;
  for (final y in const [200, 900]) {
    for (var x = 100; x < 900; x++) {
      for (var k = 0; k < 5; k++) {
        punto(x, y + k * 9);
        punto(x, y + k * 9 + 1);
      }
    }
  }
  for (final r in mas) {
    for (var y = r.top.toInt(); y < r.bottom; y++) {
      for (var x = r.left.toInt(); x < r.right; x++) {
        punto(x, y);
      }
    }
  }
  return Muestra(1000, 1400, g);
}

/// Un PDF de una página por texto: tres rayas y el texto abajo del todo.
Uint8List pdf(List<String> pies) {
  final b = StringBuffer('%PDF-1.4\n'), sitios = <int>[];
  void obj(String x) {
    sitios.add(b.length);
    b.write('${sitios.length} 0 obj\n$x\nendobj\n');
  }

  obj('<< /Type /Catalog /Pages 2 0 R >>');
  obj('<< /Type /Pages /Count ${pies.length} /Kids [${[for (var i = 0; i < pies.length; i++) '${4 + i * 2} 0 R'].join(' ')}] >>');
  obj('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
  for (final (i, x) in pies.indexed) {
    obj('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 800] /Resources << /Font << /F 3 0 R >> >> /Contents ${5 + i * 2} 0 R >>');
    final c = 'BT /F 20 Tf 60 700 Td (Vals en La) Tj ET 60 400 480 8 re 60 500 480 8 re f BT /F 12 Tf 290 20 Td ($x) Tj ET';
    obj('<< /Length ${c.length} >>\nstream\n$c\nendstream');
  }
  final x = b.length;
  b.write('xref\n0 ${sitios.length + 1}\n0000000000 65535 f \n');
  for (final s in sitios) {
    b.write('${'$s'.padLeft(10, '0')} 00000 n \n');
  }
  b.write('trailer << /Size ${sitios.length + 1} /Root 1 0 R >>\nstartxref\n$x\n%%EOF\n');
  return Uint8List.fromList(latin1.encode('$b'));
}

void main() {
  test('el número de página, por la forma', () {
    const siete = Rect.fromLTRB(494, 1360, 506, 1378);
    final a = analizar(hoja([siete]));
    expect(a.numero, isNotNull);
    expect(a.numero!.contains(const Offset(0.5, 1369 / 1400)), isTrue);
    expect(a.musica.bottom, greaterThan(0.98));
    expect(a.sinNumero!.musica.bottom, lessThan(0.72));
    expect(a.sinNumero!.tinta.bottom, lessThan(0.72));
    // Ni «Fine», ni una nota suelta en mitad del ancho, ni lo que va pegado al pentagrama.
    for (final r in const [
      Rect.fromLTRB(820, 1360, 880, 1376), Rect.fromLTRB(300, 1360, 312, 1378), Rect.fromLTRB(494, 960, 506, 978), //
    ]) {
      expect(analizar(hoja([r])).numero, isNull, reason: '$r');
    }
  });

  test('el número de página, por el texto', () {
    const pie = Rect.fromLTRB(480, 1360, 520, 1378), en = Rect.fromLTRB(0.48, 1360 / 1400, 0.52, 1378 / 1400);
    expect(analizar(hoja([pie]), textos: const [en]).numero, isNotNull); // «- 3 -», más ancho
    expect(analizar(hoja([const Rect.fromLTRB(494, 1360, 506, 1378)]), textos: const []).numero, isNull); // el texto dice que no
    // El número de un compás, encima del pentagrama.
    expect(analizar(hoja([const Rect.fromLTRB(100, 170, 112, 185)]), textos: const [Rect.fromLTRB(0.1, 170 / 1400, 0.112, 185 / 1400)]).numero,
        isNull);
  });

  test('pedales y zonas: qué hacen, y se guardan', () async {
    const p = Pedales();
    expect(p.accion(LogicalKeyboardKey.pageDown), Accion.siguiente);
    expect(p.accion(LogicalKeyboardKey.arrowUp), Accion.anterior);
    expect(p.accion(LogicalKeyboardKey.f5), isNull);
    final q = p.con(false, Pedal(Accion.metronomo, tecla: LogicalKeyboardKey.arrowDown.keyId, nombre: 'x'));
    expect(q.accion(LogicalKeyboardKey.arrowDown), Accion.metronomo);
    expect(q.accion(LogicalKeyboardKey.arrowUp), Accion.anterior); // el teclado sigue
    // La misma tecla pasa de un pedal al otro.
    final r = q.con(true, Pedal(Accion.siguiente, tecla: LogicalKeyboardKey.arrowDown.keyId));
    expect((r.izquierdo.tecla, r.accion(LogicalKeyboardKey.arrowDown)), (null, Accion.siguiente));
    expect(jsonEncode(Pedales.leer(jsonDecode(jsonEncode(q.json))).json), jsonEncode(q.json));
    expect(Pedales.leer('mal').deFabrica, isTrue);
    expect(Zonas.leer(['nada']).l, const Zonas().l);
    expect(Zonas.preparadas.map((x) => x.$2.bloques.where((b) => b.$1 != Accion.nada).length), [3, 2, 4]);
    for (final (_, z) in Zonas.preparadas) {
      expect(z.bloques.fold(0, (n, b) => n + b.$4 * b.$5), 9);
      expect(Zonas.leer(jsonDecode(jsonEncode(z.json))).l, z.l);
    }
  });

  if (lib == null) return;
  setUpAll(() async {
    Pdfrx.pdfiumModulePath = lib;
    await pdfrxInitialize();
    await cargarFuentes();
  });

  testWidgets('números: se recorta el impreso y se pone el de la aplicación', (t) async {
    t.view
      ..physicalSize = const Size(384, 780)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    // Las de esta prueba van a medias.
    final a = Ajustes()
      ..utiles.paso = Paso.sin
      ..cortas = Cortas.ampliar;
    final doc = (await t.runAsync(() => DocumentoPdf.deDatos('x', pdf(['7', 'Fine', '- 9 -']))))!;
    for (final (i, hay) in [(0, true), (1, false), (2, true)]) {
      expect((await t.runAsync(() => doc.analisis(i)))!.numero, hay ? isNotNull : isNull, reason: 'página $i');
    }
    await t.pumpWidget(RepaintBoundary(child: MaterialApp(debugShowCheckedModeBanner: false, home: Visor(inicial: doc, ajustes: a))));
    await esperar(t, 4);
    final v = t.state<VisorState>(find.byType(Visor));
    final sinPie = v.lienzo.encaje!.origen.bottom;
    expect(sinPie, lessThan(500));
    expect(find.text('1 / 3'), findsOneWidget);
    await t.tap(find.byTooltip('Vista'));
    await esperar(t);
    await foto(t, 'ma-vista');
    expect(malCortados(t), isEmpty);
    await t.tap(find.text('Márgenes'));
    await t.pump();
    await t.tap(find.text('Cuenta'));
    await esperar(t, 3);
    expect(v.lienzo.encaje!.origen.bottom, greaterThan(770));
    expect(find.text('1 / 3'), findsNothing); // ya se ve el impreso
    await t.tap(find.text('Página'));
    await t.pump();
    await t.tap(find.text('Siempre'));
    await esperar(t);
    expect(find.text('1 / 3'), findsOneWidget);
    await t.tap(find.text('Nunca'));
    await esperar(t);
    expect(find.text('1 / 3'), findsNothing);
    expect((a.numeroCuenta, a.verNumero), (true, VerNumero.nunca));
  });

  test('el número: cada mitad es una, y se guarda', () {
    const e = EstiloNumero();
    expect([for (final m in [1, 2]) for (final p in [0, 1]) e.texto(p, 2, m)], ['1 / 4', '3 / 4', '2 / 4', '4 / 4']);
    expect(e.texto(1, 2, 0), '2 / 2');
    expect(e.con(letras: true).texto(1, 2, 2), '2B / 2');
    expect(e.con(total: false).texto(1, 2, 2), '4');
    final x = e.con(sitio: 1, tamano: 22, color: 0xffd32f2f, fondo: false, total: false, letras: true);
    expect(EstiloNumero.leer(jsonDecode(jsonEncode(x.json))).json, x.json);
    expect(EstiloNumero.leer({'sitio': 9, 'tamano': 900}).json, e.con(tamano: 40).json);
  });

  for (final (n, s) in const [('movil', Size(384, 780)), ('tumbado', Size(780, 360)), ('chico', Size(320, 568)), ('tableta', Size(800, 1232))]) {
    testWidgets('el número de página se configura: $n', (t) async {
      final a = Ajustes()..utiles.paso = Paso.sin;
      final v = await abrir(t, s, a);
      if (n == 'tumbado') {
        expect(find.text('1 / 8'), findsOneWidget);
        await t.tapAt(const Offset(760, 200));
        await esperar(t, 3);
        expect((v.pagina, v.mitad), (0, 2));
        expect((find.text('2 / 8').evaluate().length, find.text('2/8').evaluate().length), (1, 1));
      }
      await t.tap(find.byTooltip('Vista'));
      await t.pump();
      await t.tap(find.text('Página'));
      await t.pump();
      await foto(t, 'num-vista-$n');
      await t.tap(find.text('Cómo se ve…'));
      await t.pumpAndSettle();
      expect(malCortados(t), isEmpty);
      for (final x in [find.byTooltip('Arriba, en el centro'), find.byTooltip('Rojo'), find.text('Sin fondo'), find.text('Dejarlo')]) {
        await t.tap(x);
        await t.pump();
      }
      await t.drag(find.byType(Slider), const Offset(20, 0));
      await t.pumpAndSettle();
      await foto(t, 'num-$n');
      expect(malCortados(t), isEmpty);
      final e = a.estiloNumero;
      expect((e.sitio, e.color, e.fondo), (1, 0xffd32f2f, false));
      expect(e.tamano, greaterThan(20));
      await t.tap(find.text('Listo'));
      await t.pumpAndSettle();
      await foto(t, 'num-hoja-$n');
      final r = t.getRect(find.byType(NumeroPagina));
      expect(r.center.dx, closeTo(s.width / 2, 2));
      expect(r.top, lessThan(100));
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('en concierto: lo que se elige en Más opciones', (t) async {
    final vibra = <Object?>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (m) async {
      if (m.method == 'HapticFeedback.vibrate') vibra.add(m.arguments);
      return null;
    });
    final a = Ajustes()
      ..utiles.paso = Paso.sin
      ..concierto = const OpcionesConcierto(lado: 0.2, salir: 2000, arrastrar: false, ampliar: true, vibrar: true, ensenar: false)
      ..zonas = const Zonas().con(4, Accion.salto);
    expect(OpcionesConcierto.leer(jsonDecode(jsonEncode(a.concierto.json))).json, a.concierto.json);
    expect(OpcionesConcierto.leer({'lado': 7, 'salir': 'x'}).json, const OpcionesConcierto().json);
    final v = await abrir(t, const Size(384, 780), a);
    await t.tap(find.byTooltip('Más'));
    await esperar(t);
    await t.tap(find.text('Bloqueo de concierto'));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byType(AvisoZonas), findsNothing);
    // Con los lados estrechos, aquí ya es el centro.
    await t.tapAt(const Offset(290, 400));
    await esperar(t, 3);
    expect(v.pagina, 0);
    expect(find.text('En esta página no hay ningún salto.'), findsOneWidget);
    v.anotaciones.poner(Trazo(pagina: 0, color: Colors.red, grosor: 1, forma: Forma.saltoAdelante, destino: (2, const Offset(100, 100)))
      ..anadir(const Offset(300, 120), 0.5)
      ..anadir(const Offset(324, 144), 0.5));
    await t.tapAt(const Offset(290, 400));
    await esperar(t, 4);
    expect((v.pagina, vibra.length), (2, 2));
    await arrastrar(t, const Offset(300, 500), const Offset(60, 500));
    await esperar(t, 3);
    expect(v.pagina, 2);
    final g1 = await t.startGesture(const Offset(150, 400)), g2 = await t.startGesture(const Offset(230, 400));
    await g1.moveTo(const Offset(60, 400));
    await g2.moveTo(const Offset(320, 400));
    await g1.up();
    await g2.up();
    await esperar(t, 3);
    expect(v.lienzo.zoom.z, greaterThan(1.3));
    for (final (ms, sigue) in [(1200, true), (2300, false)]) {
      final g = await t.startGesture(const Offset(190, 400));
      await t.pump(Duration(milliseconds: ms));
      await g.up();
      await esperar(t, 3);
      expect(v.enConcierto, sigue);
    }
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('en concierto, la hoja ampliada se queda quieta si se elige', (t) async {
    final a = Ajustes()..utiles.paso = Paso.sin;
    final v = await abrir(t, const Size(384, 780), a);
    await t.tap(find.byTooltip('Más'));
    await esperar(t);
    await t.tap(find.text('Bloqueo de concierto'));
    await esperar(t, 3);
    for (final mover in [true, false]) {
      a.concierto = OpcionesConcierto(mover: mover, arrastrar: false);
      v.lienzo.zoom
        ..z = 2
        ..d = const Offset(-150, -300);
      final antes = v.lienzo.zoom.d;
      await arrastrar(t, const Offset(200, 500), const Offset(140, 420));
      await esperar(t, 3);
      expect((v.lienzo.zoom.d - antes).distance, mover ? greaterThan(20) : 0);
      expect(v.pagina, 0);
    }
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('los menús del lector se cierran con Atrás, tocando su icono y tocando fuera', (t) async {
    final a = Ajustes()..utiles.paso = Paso.sin;
    await abrir(t, const Size(384, 780), a);
    await t.tap(find.byTooltip('Anotar'));
    await t.pump();
    for (final (icono, dentro, largo) in const [
      ('Vista', 'Márgenes', false), ('Ir a…', 'Inicio', false), ('Lápiz', 'Preparados', true), ('Goma', 'Limpiar anotaciones…', true), ('Más', 'Bloqueo de concierto', false), //
    ]) {
      for (final como in ['atras', 'icono', 'fuera']) {
        largo ? await t.longPress(find.byTooltip(icono)) : await t.tap(find.byTooltip(icono));
        await t.pumpAndSettle();
        expect(find.text(dentro), findsOneWidget, reason: '$icono $como');
        switch (como) {
          case 'atras':
            await t.binding.handlePopRoute();
          case 'icono':
            await t.tap(find.byTooltip(icono), warnIfMissed: false);
          default:
            await t.tapAt(const Offset(20, 770));
        }
        await t.pumpAndSettle();
        expect(find.text(dentro), findsNothing, reason: '$icono $como');
        expect(find.byTooltip('Dejar de anotar'), findsOneWidget, reason: '$icono $como');
      }
    }
  });

  testWidgets('en concierto: cada parte hace lo suyo', (t) async {
    final a = Ajustes()..utiles.paso = Paso.sin;
    final v = await abrir(t, const Size(384, 780), a);
    final ultima = v.documento!.paginas - 1;
    a.zonas = const Zonas().con(6, Accion.primera).con(8, Accion.ultima);
    await t.tap(find.byTooltip('Más'));
    await esperar(t);
    await t.tap(find.text('Bloqueo de concierto'));
    await t.pump(const Duration(milliseconds: 600));
    await foto(t, 'ma-aviso');
    expect(find.byType(AvisoZonas), findsOneWidget);
    // Con el aviso puesto ya se puede tocar.
    await t.tapAt(const Offset(350, 700));
    await esperar(t, 3);
    expect((v.pagina, v.enConcierto), (ultima, true));
    await t.tapAt(const Offset(30, 400));
    await esperar(t, 3);
    expect(v.pagina, ultima - 1);
    await t.tapAt(const Offset(30, 700));
    await esperar(t, 3);
    expect(v.pagina, 0);
    await t.tapAt(const Offset(190, 400));
    await esperar(t, 3);
    expect(v.pagina, 0);
    await t.pump(const Duration(seconds: 4));
    await t.pump();
    expect(find.byType(AvisoZonas), findsNothing);
    // Elegir página sin salir del bloqueo.
    await t.tapAt(const Offset(190, 60));
    await esperar(t, 4);
    await foto(t, 'ma-elegir');
    await t.tap(find.text('2').last);
    await esperar(t, 4);
    expect((v.pagina, v.enConcierto), (1, true));
    // Manteniendo el dedo se sale aunque el centro haga algo.
    a.zonas = a.zonas.con(4, Accion.siguiente);
    final g = await t.startGesture(const Offset(190, 400));
    await t.pump(const Duration(milliseconds: 1000));
    await g.up();
    await esperar(t);
    expect((v.pagina, v.enConcierto), (1, false));
  });

  testWidgets('el pedal pasa página y se le enseñan otras teclas', (t) async {
    final a = Ajustes()..utiles.paso = Paso.sin;
    final v = await abrir(t, const Size(800, 1232), a);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await esperar(t, 3);
    expect(v.pagina, 1);
    a.pedales = Pedales(const Pedal(Accion.primera), Pedal(Accion.siguiente, tecla: LogicalKeyboardKey.f5.keyId, nombre: 'F5'));
    await t.sendKeyEvent(LogicalKeyboardKey.f5);
    await esperar(t, 3);
    expect(v.pagina, 2);
    await t.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await esperar(t, 3);
    expect(v.pagina, 0);
  });

  for (final (n, z, negrita) in const [('a55', Size(384, 780), true), ('tumbado', Size(780, 340), false), ('tableta', Size(1232, 800), false)]) {
    testWidgets('configurar el pedal y las zonas: $n', (t) async {
      t.view
        ..physicalSize = z
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      if (negrita) enNegrita(t);
      final a = Ajustes();
      await t.pumpWidget(RepaintBoundary(
          child: MaterialApp(
              debugShowCheckedModeBanner: false,
              home: Scaffold(
                  body: Builder(
                      builder: (c) => Row(children: [
                            TextButton(onPressed: () => configurarPedal(c, a, ArchivosAndroid()), child: const Text('P')),
                            TextButton(onPressed: () => configurarZonas(c, a), child: const Text('Z')),
                          ]))))));
      await t.tap(find.text('P'));
      await t.pumpAndSettle();
      final sitios = [for (final x in ['Izquierdo', 'Derecho', 'Hecho']) t.getRect(find.text(x))];
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump();
      expect(find.textContaining('Manda «Flecha abajo»: página siguiente'), findsOneWidget);
      await foto(t, 'pe-$n');
      await t.sendKeyEvent(LogicalKeyboardKey.f5);
      await t.pump();
      expect(find.textContaining('aún no es de ninguno'), findsOneWidget);
      expect(malCortados(t), isEmpty);
      await t.tap(find.text('Izquierdo'));
      await t.pump();
      expect(find.text('Esperando…'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.enter); // con Intro no se pulsa ningún botón
      await t.pump();
      expect((a.pedales.izquierdo.tecla, a.pedales.izquierdo.accion), (LogicalKeyboardKey.enter.keyId, Accion.anterior));
      expect([for (final x in ['Izquierdo', 'Derecho', 'Hecho']) t.getRect(find.text(x))], sitios);
      await foto(t, 'pe-$n-2');
      await t.pump(const Duration(seconds: 1));
      await t.tap(find.text('Como de fábrica'));
      await t.pumpAndSettle();
      await t.tap(find.text('Como de fábrica').last);
      await t.pumpAndSettle();
      expect(a.pedales.deFabrica, isTrue);
      await t.tap(find.text('Hecho'));
      await t.pumpAndSettle();

      await t.tap(find.text('Z'));
      await t.pumpAndSettle();
      await foto(t, 'zo-$n');
      expect(malCortados(t), isEmpty);
      await t.tap(find.text('Arriba y abajo'));
      await t.pump();
      expect(a.zonas.l, Zonas.preparadas[1].$2.l);
      await t.tap(find.byTooltip('Parte 9: Página siguiente'));
      await t.pumpAndSettle();
      await foto(t, 'zo-$n-menu');
      await t.tap(find.text('Última página'));
      await t.pumpAndSettle();
      expect(a.zonas[8], Accion.ultima);
      final hecho = t.getRect(find.text('Hecho').last);
      await t.tap(find.text('Más opciones'));
      await t.pumpAndSettle();
      await foto(t, 'zo-$n-mas');
      expect(malCortados(t), isEmpty);
      expect(t.getRect(find.text('Hecho').hitTestable()).height, closeTo(hecho.height, 1));
      await t.tap(find.text('Vibrar al tocar'));
      await t.pump();
      await t.tap(find.text('Normales'));
      await t.pumpAndSettle();
      await t.tap(find.text('Anchos').last);
      await t.pumpAndSettle();
      expect((a.concierto.vibrar, a.concierto.lado), (true, 0.4));
      expect(t.takeException(), isNull);
    });
  }
}
