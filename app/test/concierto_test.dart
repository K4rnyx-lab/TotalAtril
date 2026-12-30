// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Saltos, bloqueo de concierto y miniaturas, con PDFium de verdad (PDFIUM_LIB). CAPTURAS guarda imágenes.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/barras.dart';
import 'package:totalatril/figuras.dart';
import 'package:totalatril/trazos.dart';
import 'package:totalatril/utiles.dart';

import 'fuentes_de_prueba.dart';
import 'herramientas_test.dart' show abrir, arrastrar, esperar, foto, lib;

void main() {
  if (lib == null) {
    test('concierto', () {}, skip: 'Falta PDFIUM_LIB');
    return;
  }
  setUpAll(() async {
    Pdfrx.pdfiumModulePath = lib;
    await pdfrxInitialize();
    await cargarFuentes();
  });
  final hoja = find.byWidgetPredicate((w) => w is Listener && w.onPointerHover != null);

  testWidgets('saltos: crear, saltar y volver a leerlos', (t) async {
    final a = Ajustes()..utiles.paso = Paso.sin;
    final v = await abrir(t, const Size(800, 1232), a);
    Offset sitio() => t.getTopLeft(hoja); // cambia con las barras
    v.pasar(1);
    await esperar(t);
    expect(v.pagina, 1);
    await t.tap(find.byTooltip('Anotar'));
    await t.pump();
    await t.tap(find.byTooltip('Signos musicales'));
    await t.pump();
    await t.tap(find.byTooltip('Signos musicales'));
    await t.pump();
    await t.tap(find.textContaining('Crear un salto'));
    await t.pump();
    await t.tapAt(const Offset(500, 900));
    await t.pump();
    expect(v.anotaciones.todos, isEmpty); // aún falta el destino
    await foto(t, 'c-salto1');
    v.pasar(-1);
    await esperar(t);
    await t.tapAt(const Offset(200, 400));
    await t.pump();
    final s = v.anotaciones.todos.single;
    expect((s.pagina, s.destino!.$1, s.forma), (1, 0, Forma.saltoAtras));
    expect((v.lienzo.aPantalla(s.destino!.$2) + sitio() - const Offset(200, 400)).distance, lessThan(0.5));
    await t.pump(const Duration(seconds: 4));
    v.pasar(1);
    await esperar(t);
    // Anotando no salta; al dejar de anotar, sí.
    final boton = v.lienzo.aPantalla(s.limites.center) + sitio();
    await t.tap(find.byTooltip('Seleccionar y mover'));
    await t.pump();
    await t.tapAt(boton);
    await t.pump();
    expect((v.pagina, v.seleccion), (1, s));
    await foto(t, 'c-salto2');
    await t.tap(find.byTooltip('Dejar de anotar'));
    await t.pump();
    final ahora = v.lienzo.aPantalla(s.limites.center) + sitio();
    await t.tapAt(ahora);
    await esperar(t, 4);
    expect(v.pagina, 0);
    await foto(t, 'c-salto3');
    await t.pump(const Duration(seconds: 2));
    // Un toque a su lado sigue pasando la hoja.
    v.pasar(1);
    await esperar(t);
    await t.tapAt(ahora + const Offset(130, 100));
    await esperar(t);
    expect(v.pagina, 2);
    final l = Trazo.leer(s.json())!;
    expect((l.destino!.$1, l.forma), (0, Forma.saltoAtras));
    expect((l.destino!.$2 - s.destino!.$2).distance, lessThan(0.02));
    expect(Trazo.leer(s.json()..remove('d')), isNull);
    expect(Trazo.leer(s.json()..['f'] = 'elipse'), isNull);
  });

  testWidgets('un salto en la misma página baja hasta el sitio', (t) async {
    final a = Ajustes()..utiles.paso = Paso.sin;
    final v = await abrir(t, const Size(1200, 600), a);
    await t.tap(find.byTooltip('Vista'));
    await t.pump();
    await t.tap(find.text('Ancho completo'));
    await esperar(t);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    final sitio = t.getTopLeft(hoja), alto = v.lienzo.encaje!.origen.bottom;
    for (final (f, y) in [(Forma.saltoAdelante, alto - 60), (Forma.saltoAtras, 60.0)]) {
      v.anotaciones.poner(Trazo(pagina: 0, color: Colors.red, grosor: 1, forma: f, destino: (0, Offset(200, y)))
        ..anadir(const Offset(300, 120), 0.5)
        ..anadir(const Offset(324, 144), 0.5));
      await t.tapAt(v.lienzo.aPantalla(const Offset(312, 132)) + sitio);
      await esperar(t, 4);
      final p = v.lienzo.aPantalla(Offset(200, y)).dy;
      expect(p, inInclusiveRange(0, 600));
      v.anotaciones.deshacer();
      if (f == Forma.saltoAdelante) {
        expect(v.lienzo.zoom.d.dy, lessThan(-300));
        v.lienzo.zoom.d = Offset.zero;
      }
    }
  });

  testWidgets('bloqueo de concierto', (t) async {
    final barras = <Object?>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (m) async {
      if (m.method.startsWith('SystemChrome.setEnabledSystemUI')) barras.add(m.arguments);
      return null;
    });
    final a = Ajustes()..utiles.paso = Paso.sin;
    final v = await abrir(t, const Size(800, 1232), a);
    await t.tap(find.byTooltip('Anotar'));
    await t.pump();
    await t.tap(find.byTooltip('Bloqueo de concierto'));
    await esperar(t, 3);
    expect((v.enConcierto, v.anotar, barras.last), (true, false, 'SystemUiMode.immersiveSticky'));
    expect(find.byTooltip('Anotar'), findsNothing);
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    await foto(t, 'c-concierto');
    // Se pasa página con toques y deslizando, pero ni zoom, ni barra, ni lápiz, ni salir.
    await t.tapAt(const Offset(700, 600));
    await esperar(t);
    expect(v.pagina, 1);
    await arrastrar(t, const Offset(200, 600), const Offset(600, 600));
    await esperar(t);
    expect(v.pagina, 0);
    await t.tapAt(const Offset(400, 600));
    await t.tapAt(const Offset(400, 600));
    await t.pump(const Duration(milliseconds: 500));
    expect(v.lienzo.zoom.ajustado, isTrue);
    expect(find.byTooltip('Anotar'), findsNothing);
    final g1 = await t.startGesture(const Offset(300, 600)), g2 = await t.startGesture(const Offset(500, 600));
    await g1.moveTo(const Offset(100, 600));
    await g2.moveTo(const Offset(700, 600));
    await g1.up();
    await g2.up();
    await t.pump();
    expect((v.lienzo.zoom.ajustado, v.pagina), (true, 0));
    await arrastrar(t, const Offset(300, 500), const Offset(420, 640), k: PointerDeviceKind.stylus);
    await esperar(t, 2);
    expect(v.anotaciones.todos, isEmpty);
    await t.binding.handlePopRoute();
    await t.pump();
    expect(find.textContaining('mantén el dedo'), findsOneWidget);
    // Un dedo quieto a un lado no lo quita; en el centro, sí.
    for (final (x, sigue) in [(700.0, true), (400.0, false)]) {
      final g = await t.startGesture(Offset(x, 600));
      await t.pump(const Duration(milliseconds: 1000));
      await g.up();
      await esperar(t, 3);
      expect(v.enConcierto, sigue);
    }
    // Al salir vuelven las que se hayan elegido: por defecto, escondidas en toda la aplicación.
    expect(barras.last, 'SystemUiMode.immersiveSticky');
    ponerBarras(BarrasSistema.todas);
    expect(barras.last, isA<List<Object?>>());
    pantallaLlena(true);
    expect(barras.last, 'SystemUiMode.immersiveSticky');
    pantallaLlena(false);
    expect(barras.last, isA<List<Object?>>());
    ponerBarras(BarrasSistema.escondidas);
    expect(find.byTooltip('Anotar'), findsOneWidget);
  });

  testWidgets('miniaturas: se ven todas y se va a la que se toca', (t) async {
    final a = Ajustes()..utiles.paso = Paso.sin;
    for (final z in const [Size(360, 740), Size(800, 1232)]) {
      final v = await abrir(t, z, a);
      v.anotaciones.poner(Trazo(pagina: 1, color: Colors.red, grosor: 12)
        ..anadir(const Offset(100, 100), 0.5)
        ..anadir(const Offset(400, 500), 0.5));
      await t.tap(find.byTooltip('Ver todas las páginas'));
      await esperar(t, 12);
      await foto(t, 'c-miniaturas${z.width.round()}');
      await t.tap(find.bySemanticsLabel('Página 3'));
      await esperar(t);
      expect(v.pagina, 2);
    }
  });
}
