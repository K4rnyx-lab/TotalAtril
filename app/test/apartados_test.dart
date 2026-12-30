// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Los botones grandes: ir y volver sin perder la partitura ni lo anotado. Con PDFIUM_LIB.
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/apartados.dart';
import 'package:totalatril/buscar.dart';
import 'package:totalatril/carpeta.dart';
import 'package:totalatril/dibujo.dart';
import 'package:totalatril/musica.dart';
import 'package:totalatril/sonido.dart';
import 'package:totalatril/trazos.dart';
import 'package:totalatril/visor.dart';

import 'cabe.dart';
import 'colecciones_test.dart' show CarpetaConPdf;
import 'fuentes_de_prueba.dart';
import 'inicio_test.dart' show esperar, foto, hastaVer, lib, poner, usb;
import 'musica_test.dart' show SonidoFalso;

Ajustes datos() => Ajustes()
  ..anotarUbicacion(const Ubicacion(usb, 'Tarjeta o USB › Partituras de la rondalla', carpeta: true))
  ..anotar(Reciente(['$usb/document/v2'], 'Vals 2.pdf'));

void main() {
  test('todos los dibujos tienen su clásico', () {
    for (final a in Apartado.values) {
      expect(Dibujo.clasicos[a.dibujo], isNotNull, reason: a.dibujo);
    }
  });

  setUpAll(() async {
    if (lib != null) {
      Pdfrx.pdfiumModulePath = lib;
      await pdfrxInitialize();
    }
    await cargarFuentes();
  });

  for (final (n, s) in const [
    ('tableta', Size(1280, 752)), ('tabletapie', Size(800, 1232)), ('movil', Size(411, 850)), ('tumbado', Size(860, 387)), ('chico', Size(320, 568)), //
  ]) {
    testWidgets('los botones grandes caben y llevan: $n', (t) async {
      Sonido.actual = SonidoFalso();
      enNegrita(t);
      final a = datos();
      await poner(t, CarpetaConPdf(), a, s);
      await foto(t, 'ap-$n-inicio');
      expect(malCortados(t, menos: {'Tarjeta'}), isEmpty);
      final barra = find.byType(ConApartados);
      final grande = s.width >= 700 && s.height >= 560;
      expect(t.getSize(find.byTooltip('Atril')).height, greaterThanOrEqualTo(50));
      expect(t.getSize(find.byTooltip('Atril')).width, greaterThanOrEqualTo(48));
      await t.tap(find.byTooltip('Buscar'));
      await esperar(t);
      expect(find.byType(PantallaBuscar), findsOneWidget);
      await foto(t, 'ap-$n-buscar');
      expect(malCortados(t, menos: {'Tarjeta'}), isEmpty);
      // De un apartado a otro no se amontonan pantallas.
      await t.tap(find.byTooltip(grande ? 'Afinador' : 'Kit musical'));
      await esperar(t);
      expect(find.byType(PantallaMusica), findsOneWidget);
      await foto(t, 'ap-$n-musica');
      for (final x in ['De oído: una nota para afinar o cantar', 'Decibelios', 'Afinador', 'Metrónomo']) {
        await t.tap(find.byTooltip(x));
        await esperar(t);
        expect(malCortados(t), isEmpty, reason: x);
      }
      await t.tap(find.byTooltip('Inicio'));
      await esperar(t);
      expect(barra, findsOneWidget);
      expect(find.byTooltip('Una para tocar ya.'), findsOneWidget);
      // Iconos clásicos
      await abrirAjustes(t);
      await esperar(t);
      await foto(t, 'ap-$n-ajustes');
      expect(malCortados(t, menos: {'Tarjeta'}), isEmpty);
      expect(find.descendant(of: find.byTooltip('Atril'), matching: find.byType(SvgPicture)), findsOneWidget);
      await t.tap(find.byTooltip('Iconos clásicos'));
      await esperar(t);
      await t.tap(find.text('Listo'));
      await esperar(t);
      expect(a.iconosColores, isFalse);
      expect(find.descendant(of: find.byTooltip('Atril'), matching: find.byIcon(Icons.queue_music)), findsOneWidget);
      await foto(t, 'ap-$n-clasicos');
      expect(t.takeException(), isNull);
    });
  }
  for (final (n, z, negrita) in const [('estrecho', Size(320, 600), true), ('a55', Size(384, 780), true), ('tumbado', Size(740, 340), true)]) {
    testWidgets('Ajustes entero, sin encoger ni correr, y las ubicaciones se ordenan: $n', (t) async {
      if (negrita) enNegrita(t);
      final a = datos();
      a.tuyas
        ..clear()
        ..addAll([for (final x in ['Uno', 'Dos', 'Tres']) Ubicacion('/$x', x, carpeta: true)]);
      await poner(t, CarpetaConPdf(), a, z);
      await abrirAjustes(t);
      await esperar(t);
      await foto(t, 'aj-$n');
      expect(find.text('Listo').hitTestable(), findsOneWidget);
      expect(find.descendant(of: find.byType(Dialog), matching: find.byType(Scrollable)), findsNothing);
      expect(malCortados(t, menos: {'Tarjeta'}), isEmpty);
      // Sin encoger: se lee igual que el resto.
      final alto = t.getRect(find.text('Claro')).height;
      expect(alto, greaterThan(z.height < 620 ? 12 : 14));
      await t.tap(find.text('Listo'));
      await esperar(t);
      // Arrastrando por el asa.
      if (find.text('Tres').hitTestable().evaluate().isEmpty) if (find.byTooltip('Tus sitios').evaluate().isNotEmpty) await t.tap(find.byTooltip('Tus sitios'));
      await esperar(t);
      await foto(t, 'ub-$n');
      final asas = find.byTooltip('Arrastra para cambiar el orden').hitTestable();
      // En el móvil se ven dos: se desliza hasta la última.
      if (asas.evaluate().length < 3) await t.drag(find.text('Dos').hitTestable().last, const Offset(0, -150));
      await esperar(t);
      final g = await t.startGesture(t.getCenter(asas.last));
      await t.pump(const Duration(milliseconds: 100));
      for (var i = 0; i < 12; i++) {
        await g.moveBy(const Offset(0, -15));
        await t.pump(const Duration(milliseconds: 30));
      }
      await g.up();
      await esperar(t);
      expect(a.tuyas.map((u) => u.nombre), ['Tres', 'Uno', 'Dos']);
      // Usarlas no las cambia de sitio; en las recientes, sí.
      a.anotarUbicacion(const Ubicacion('/Otra', 'Otra', carpeta: true));
      a.anotarUbicacion(const Ubicacion('/Dos', 'Dos', carpeta: true));
      expect(a.tuyas.map((u) => u.nombre), ['Tres', 'Uno', 'Dos']);
      expect(a.ubicaciones.take(2).map((u) => u.nombre), ['Dos', 'Otra']);
      expect(a.carpetas.take(4).map((u) => u.nombre), ['Tres', 'Uno', 'Dos', 'Otra']);
      expect(t.takeException(), isNull);
    });
  }
  if (lib == null) return;

  testWidgets('la partitura sigue abierta mientras se busca o se afina', (t) async {
    Sonido.actual = SonidoFalso();
    final a = datos();
    await poner(t, CarpetaConPdf(), a, const Size(411, 850));
    // Lector sigue con la última.
    await t.tap(find.byTooltip('Atril'));
    await hastaVer(t, find.byType(Visor));
    VisorState v() => t.state<VisorState>(find.byType(Visor, skipOffstage: false));
    final primero = v();
    primero.anotaciones.poner(Trazo(pagina: 0, color: Colors.red, grosor: 2)
      ..anadir(Offset.zero, 0.5)
      ..anadir(const Offset(50, 50), 0.5));
    Future<void> ir(String x) async {
      await t.tap(find.byTooltip('Ir a…'));
      await esperar(t);
      await t.tap(find.byTooltip(x));
      await esperar(t);
    }

    await t.tap(find.byTooltip('Ir a…'));
    await esperar(t);
    await foto(t, 'ap-ir');
    expect(malCortados(t), isEmpty);
    await t.tap(find.byTooltip('Afinador'));
    await esperar(t);
    expect(find.byType(PantallaMusica), findsOneWidget);
    await t.tap(find.byTooltip('Atril'));
    await esperar(t);
    expect((find.byType(PantallaMusica).evaluate().length, v() == primero), (0, true));
    // Buscando otra: pregunta por lo que no está guardado, y si se cancela sigue todo.
    await ir('Buscar');
    expect(find.byType(PantallaBuscar), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'vals 10');
    await esperar(t);
    await hastaVer(t, find.text('Vals 10.pdf'));
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.tap(find.text('Vals 10.pdf'));
    await esperar(t);
    expect(find.textContaining('guardar'), findsWidgets);
    await foto(t, 'ap-pregunta');
    await t.tap(find.text('Cancelar'));
    await esperar(t);
    expect((v() == primero, primero.anotaciones.todos.length), (true, 1));
    // Sin nada pendiente, la nueva ocupa su sitio y debajo no queda otra.
    primero.anotaciones.deshacer();
    await t.tap(find.text('Vals 10.pdf'));
    await esperar(t);
    await hastaVer(t, find.byType(Visor));
    expect(find.byType(Visor, skipOffstage: false), findsOneWidget);
    expect(v() == primero, isFalse);
    await ir('Inicio (Esc)');
    expect(find.byTooltip('Una para tocar ya.'), findsOneWidget);
    expect(find.byType(PantallaBuscar, skipOffstage: false), findsNothing);
    // Desde una carpeta también se vuelve.
    await t.tap(find.byTooltip('Carpetas recientes'));
    await esperar(t);
    await t.tap(find.text('Partituras de la rondalla'));
    await esperar(t);
    expect(find.byType(PantallaCarpeta), findsOneWidget);
    await foto(t, 'ap-carpeta');
    await t.tap(find.byTooltip('Inicio'));
    await esperar(t);
    expect(find.byType(PantallaCarpeta), findsNothing);
    expect(t.takeException(), isNull);
  });
}
