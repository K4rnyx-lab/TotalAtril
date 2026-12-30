// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Menús que caben y no se mueven, y opciones de las herramientas antes de usarlas. Con PDFIUM_LIB.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/figuras.dart';
import 'package:totalatril/panel_utiles.dart';
import 'package:totalatril/trazos.dart';
import 'package:totalatril/utiles.dart';
import 'package:totalatril/visor.dart';

import 'cabe.dart';
import 'fuentes_de_prueba.dart';
import 'herramientas_test.dart' show abrir, arrastrar, esperar, foto, lib;

void main() {
  test('la goma fina parte los trazos', () {
    Trazo t({Forma? forma, Color? relleno, String? texto}) => Trazo(
        pagina: 0, color: Colors.red, grosor: 2, forma: forma, relleno: relleno, texto: texto, ancho: 100, alto: 20)
      ..anadir(Offset.zero, 0.5)
      ..anadir(const Offset(100, 0), 0.5);
    expect(t().recortar(const Offset(50, 30), 10, 1, 1), isNull);
    final [a, b] = t().recortar(const Offset(50, 0), 10, 1, 1)!;
    expect((a.puntos.length, b.puntos.length), (2, 2)); // una recta sigue siendo una recta
    expect(a.puntos.last.dx, inInclusiveRange(36, 40));
    expect(b.puntos.first.dx, inInclusiveRange(60, 64));
    // Un rectángulo se abre: queda un trozo por cada lado del corte.
    final r = Trazo(pagina: 0, color: Colors.red, grosor: 2, forma: Forma.rectangulo)
      ..anadir(Offset.zero, 0.5)
      ..anadir(const Offset(100, 60), 0.5);
    final l = r.recortar(const Offset(50, 0), 10, 1, 1)!;
    expect(l.every((x) => x.forma == null), isTrue);
    expect(l.expand((x) => x.puntos).any((p) => (p - const Offset(50, 0)).distance < 9.9), isFalse);
    expect(l.expand((x) => x.puntos).any((p) => (p - const Offset(50, 60)).distance < 5), isTrue);
    // Lo que no se puede partir se quita entero.
    expect(t(texto: 'hola').recortar(const Offset(50, 5), 10, 1, 1), isEmpty);
  });
  if (lib == null) return;
  setUpAll(() async {
    Pdfrx.pdfiumModulePath = lib;
    await pdfrxInitialize();
    await cargarFuentes();
  });

  Future<void> anotar(WidgetTester t) async {
    await t.tap(find.byTooltip('Anotar'));
    await t.pump();
  }

  /// Entre pulsación y pulsación, que no cuente como doble.
  Future<void> escape(WidgetTester t) async {
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
  }

  testWidgets('manteniendo pulsada una herramienta se elige antes de usarla', (t) async {
    final a = Ajustes();
    final v = await abrir(t, const Size(411, 850), a);
    enNegrita(t);
    await anotar(t);
    expect(find.textContaining('Mantén pulsada'), findsOneWidget);
    await foto(t, 'mn-aviso');
    await t.longPress(find.byTooltip('Figuras'));
    await esperar(t, 3);
    expect(v.herramienta, Herramienta.figuras);
    expect(find.textContaining('Mantén pulsada'), findsNothing);
    await foto(t, 'mn-figuras');
    await t.tap(find.byTooltip('Flecha'));
    await t.pump();
    await escape(t);
    await arrastrar(t, const Offset(100, 400), const Offset(300, 400));
    expect(v.anotaciones.todos.single.forma, Forma.flecha);
    // El icono es ya el de lo que va a salir.
    final icono = t.widgetList<CustomPaint>(find.descendant(of: find.byTooltip('Figuras'), matching: find.byType(CustomPaint)));
    expect(icono.map((c) => c.painter).whereType<IconoForma>().single.forma, Forma.flecha);
    // Un preparado, y guardar otro en su hueco.
    await t.longPress(find.byTooltip('Lápiz'));
    await t.pump();
    await t.tap(find.byTooltip('Preparado 4'));
    await t.pump();
    expect((a.utiles.lapiz, a.utiles.grosorLapiz), (const Color(0xff2e7d32), 3));
    await t.tap(find.text('Guardar este'));
    await t.pump();
    await foto(t, 'mn-lapiz');
    await t.tap(find.byTooltip('Preparado 1'));
    await t.pump();
    expect((Utiles.leer(a.utiles.json).lapices.first.grosor, a.utiles.lapiz), (3, const Color(0xff2e7d32)));
    await escape(t);
    // La negrita marcada se lee.
    await t.longPress(find.byTooltip('Texto'));
    await t.pump();
    await t.tap(find.byTooltip('Negrita'));
    await esperar(t, 3);
    await foto(t, 'mn-texto');
  });

  testWidgets('goma: entera o solo por donde pasa', (t) async {
    final a = Ajustes(), v = await abrir(t, const Size(411, 850), a);
    await anotar(t);
    await arrastrar(t, const Offset(60, 400), const Offset(350, 400));
    await t.longPress(find.byTooltip('Goma'));
    await t.pump();
    await t.tap(find.text('Por donde pasa'));
    await t.pump();
    expect(find.textContaining('Tamaño:'), findsOneWidget);
    await foto(t, 'mn-goma');
    await escape(t);
    await arrastrar(t, const Offset(200, 370), const Offset(200, 430));
    expect(v.anotaciones.todos.length, 2);
    await foto(t, 'mn-partido');
    await t.tap(find.byTooltip('Deshacer'));
    await t.pump();
    expect(v.anotaciones.todos.length, 1);
  });

  testWidgets('goma: borrar una zona, preguntando', (t) async {
    final a = Ajustes(), v = await abrir(t, const Size(411, 850), a);
    await anotar(t);
    await arrastrar(t, const Offset(60, 400), const Offset(350, 400));
    await arrastrar(t, const Offset(60, 450), const Offset(350, 450));
    await arrastrar(t, const Offset(60, 600), const Offset(350, 600));
    await t.longPress(find.byTooltip('Goma'));
    await t.pump();
    await t.tap(find.text('Una zona'));
    await t.pump();
    expect(find.text('Limpiar anotaciones…'), findsOneWidget);
    await foto(t, 'mn-zona');
    await escape(t);
    await arrastrar(t, const Offset(40, 370), const Offset(380, 480));
    await t.pumpAndSettle();
    expect(find.text('¿Borrar las 2 anotaciones de esa zona?'), findsOneWidget);
    await foto(t, 'mn-zona2');
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect(v.anotaciones.todos.length, 3);
    await arrastrar(t, const Offset(380, 480), const Offset(40, 370));
    await t.pumpAndSettle();
    await t.tap(find.text('Borrar'));
    await t.pumpAndSettle();
    expect(v.anotaciones.todos.length, 1);
    await arrastrar(t, const Offset(40, 370), const Offset(380, 480));
    await t.pumpAndSettle();
    expect(find.text('Ahí no hay nada anotado.'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    expect(Utiles.leer(a.utiles.json).gomaZona, isTrue);
  });

  testWidgets('lazo: rodear, mover, estirar, copiar a otra página y eliminar', (t) async {
    final v = await abrir(t, const Size(411, 850), Ajustes());
    await anotar(t);
    await arrastrar(t, const Offset(120, 400), const Offset(180, 400));
    await arrastrar(t, const Offset(120, 430), const Offset(180, 430));
    await arrastrar(t, const Offset(300, 600), const Offset(350, 600)); // fuera del lazo
    await t.tap(find.byTooltip('Seleccionar y mover'));
    await t.pump();
    final g = await t.startGesture(const Offset(90, 380));
    for (final p in const [Offset(220, 380), Offset(220, 460), Offset(90, 460), Offset(90, 390)]) {
      await g.moveTo(p);
    }
    await t.pump();
    await foto(t, 'mn-lazo');
    await g.up();
    await t.pump();
    expect((v.grupo.length, v.seleccion), (2, null));
    await foto(t, 'mn-grupo');
    final antes = VisorState.limitesDe(v.grupo), z = v.lienzo.encaje!;
    await arrastrar(t, const Offset(150, 415), const Offset(190, 515));
    var r = VisorState.limitesDe(v.grupo);
    expect((r.left - antes.left) * z.ex, closeTo(40, 1));
    expect(r.width, closeTo(antes.width, 0.01));
    // Por la esquina crece todo.
    final sitio = t.getTopLeft(find.byWidgetPredicate((w) => w is Listener && w.onPointerHover != null));
    final grosor = v.grupo.first.grosor;
    final c = sitio + v.lienzo.aPantalla(r.bottomRight), f = sitio + v.lienzo.aPantalla(r.topLeft);
    await arrastrar(t, c, c + (c - f) * 0.5);
    r = VisorState.limitesDe(v.grupo);
    expect(r.width, closeTo(antes.width * 1.5, 1));
    expect(v.grupo.first.grosor, closeTo(grosor * 1.5, 0.05));
    // Color de todas a la vez.
    await t.tap(find.byTooltip('Cambiar color y grosor'));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('color ff2e7d32')));
    await t.pump();
    await foto(t, 'mn-varios');
    await escape(t);
    expect(v.grupo.every((x) => x.color == const Color(0xff2e7d32)), isTrue);
    await t.tap(find.byTooltip('Copiar, para pegar en otra página'));
    await t.pump();
    v.pasar(1);
    await esperar(t);
    await t.tap(find.text('Pegar en la página 2'));
    await t.pump();
    expect(v.anotaciones.dePagina(1).length, 2);
    expect(VisorState.limitesDe(v.grupo).left, closeTo(r.left, 0.01));
    await t.tap(find.byTooltip('Eliminar'));
    await esperar(t, 3);
    await t.tap(find.text('Eliminar'));
    await esperar(t, 3);
    expect((v.anotaciones.dePagina(1).length, v.anotaciones.dePagina(0).length), (0, 3));
    // Borrar: esta página o todas.
    await t.tap(find.byTooltip('Más'));
    await esperar(t, 3);
    await t.tap(find.text('Limpiar anotaciones…'));
    await esperar(t, 3);
    await foto(t, 'mn-borrar');
    await t.tap(find.text('Las de toda la partitura'));
    await esperar(t, 3);
    expect(v.anotaciones.todos, isEmpty);
  });

  testWidgets('fuera del papel no se escribe', (t) async {
    final v = await abrir(t, const Size(411, 850), Ajustes());
    await anotar(t);
    await t.tap(find.byTooltip('Texto'));
    await t.pump();
    final arriba = t.getBottomLeft(find.byTooltip('Texto')).dy + 12;
    expect(v.lienzo.encaje!.destino.top, greaterThan(20)); // ahí no hay hoja
    await t.tapAt(Offset(200, arriba));
    await t.pump();
    await t.enterText(find.byType(EditableText), 'Hola');
    await escape(t);
    final x = v.anotaciones.todos.single;
    expect(x.limites.top, greaterThanOrEqualTo(v.lienzo.encaje!.origen.top - 0.01));
  });

  for (final (n, s) in const [('movil', Size(411, 850)), ('tumbado', Size(860, 387)), ('chico', Size(320, 568)), ('tableta', Size(1280, 752))]) {
    testWidgets('las opciones se ven enteras y los menús no se mueven: $n', (t) async {
      enNegrita(t);
      await abrir(t, s, Ajustes());
      await anotar(t);
      final todo = Offset.zero & s;
      for (final h in ['Lápiz', 'Fosforito', 'Figuras', 'Signos musicales', 'Texto', 'Goma']) {
        await t.longPress(find.byTooltip(h));
        await esperar(t, 3);
        await foto(t, 'mo-$n-$h');
        final p = t.getRect(find.byType(PanelUtiles));
        expect(todo.contains(p.topLeft) && todo.contains(p.bottomRight), isTrue, reason: '$h $p');
        expect([escondido(t), ...malCortados(t)], [0], reason: h);
        await escape(t);
      }
      await t.tap(find.byTooltip('Vista'));
      await esperar(t, 3);
      expect(malCortados(t), isEmpty);
      final antes = t.getTopLeft(find.text('Qué se ve'));
      await t.drag(find.text('Qué se ve'), const Offset(-60, 40));
      await t.pump();
      final d = t.getTopLeft(find.text('Qué se ve')) - antes;
      expect(d, Offset.zero);
      await escape(t);
      if (find.byTooltip('Más').evaluate().isNotEmpty) {
        await t.tap(find.byTooltip('Más'));
        await esperar(t, 3);
        await foto(t, 'mo-$n-mas');
        for (final x in ['Abrir otra', 'Datos del lápiz', 'Crear un salto']) {
          if (find.text(x).evaluate().isEmpty) continue;
          final r = t.getRect(find.text(x));
          expect(todo.contains(r.topLeft) && todo.contains(r.bottomRight), isTrue, reason: x);
        }
        expect([escondido(t), ...malCortados(t)], [0]);
        await t.tapAt(const Offset(5, 5));
        await esperar(t, 3);
        expect(find.text('Datos del lápiz'), findsNothing);
      }
      expect(t.takeException(), isNull);
    });
  }
}
