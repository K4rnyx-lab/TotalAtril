// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Las columnas de las listas: elegirlas, cambiarlas de sitio y de ancho. CAPTURAS, como en los demás.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/columnas.dart';

import 'cabe.dart';
import 'colecciones_test.dart' show Carpeta, pestana;
import 'fuentes_de_prueba.dart';
import 'inicio_test.dart' show esperar, foto, hastaVer, poner;

void main() {
  setUpAll(cargarFuentes);

  const ficha = ['compositor', 'instrumento', 'genero', 'tonalidad', 'dificultad', 'duracion'];
  test('orden, anchos y lo dañado', () {
    var d = Disposicion.normal('buscar');
    expect(d.visibles, [Columna.lugar, Columna.tipo, Columna.tamano, Columna.fecha]);
    d = d.mover(Columna.fecha, Columna.lugar, antes: true).ver(Columna.tipo, false).ver(Columna.compositor, true).con(Columna.fecha, 5);
    expect(d.visibles, [Columna.fecha, Columna.lugar, Columna.tamano, Columna.compositor]);
    expect(d.ancho(Columna.fecha), Disposicion.menor);
    expect(d.mover(Columna.tamano, Columna.nombre, antes: true).visibles.first, Columna.tamano);
    expect(Disposicion.leer('buscar', d.json).json, d.json);
    expect(Disposicion.leer('carpeta', {'orden': ['x', 'fecha', 'fecha', 'lugar'], 'ocultas': 3, 'anchos': {'tipo': 'a', 'fecha': 9999}}).json, {
      'orden': ['fecha', 'tipo', 'tamano', ...ficha], 'ocultas': ficha, 'anchos': {'fecha': Disposicion.mayor}, //
    });
    // Nunca más de lo que cabe.
    final r = d.con(Columna.lugar, 600).reparto(700);
    expect(r.fold(0.0, (n, x) => n + x.$2), closeTo(700 - Disposicion.nombreMenor, 0.1));
  });

  Future<Ajustes> abrir(WidgetTester t, Size s) async {
    enNegrita(t);
    final a = Ajustes();
    await poner(t, Carpeta(), a, s);
    await pestana(t, 'Tus sitios');
    await t.pump();
    await hastaVer(t, find.text('Pendrive'));
    await t.tap(find.text('Pendrive'));
    await esperar(t);
    await hastaVer(t, find.text('Sonatas'));
    return a;
  }

  Finder titulo(String s) => find.descendant(of: find.byType(Titulos), matching: find.text(s));

  testWidgets('en la tableta: arrastrar, ensanchar y elegir', (t) async {
    final a = await abrir(t, const Size(800, 1232));
    await foto(t, 'col_tableta');
    double x(String s) => t.getTopLeft(titulo(s)).dx;
    expect(x('Tipo') < x('Tamaño') && x('Tamaño') < x('Fecha'), isTrue);
    // Mantener el título y llevarlo.
    final g = await t.startGesture(t.getCenter(titulo('Fecha')));
    await t.pump(const Duration(milliseconds: 400));
    for (var i = 1; i <= 10; i++) {
      await g.moveTo(Offset(t.getCenter(titulo('Fecha').first).dx, 0) + Offset(-i * 22, t.getCenter(titulo('Tipo')).dy));
      await t.pump();
    }
    await foto(t, 'col_arrastre');
    await g.up();
    await t.pumpAndSettle();
    expect(x('Fecha') < x('Tamaño'), isTrue, reason: '${a.columnas('carpeta').json}');
    expect(a.orden, Columna.nombre); // arrastrar no ordena
    // La raya de la izquierda, hacia el nombre: crece.
    final antes = a.columnas('carpeta').ancho(Columna.tamano);
    final raya = Offset(x('Tamaño') - 200, t.getCenter(titulo('Tamaño')).dy);
    final r = t.getRect(find.ancestor(of: titulo('Tamaño'), matching: find.byType(Stack)).first);
    expect(raya.dy, closeTo(r.center.dy, 2));
    final h = await t.startGesture(Offset(r.left + 4, r.center.dy));
    await h.moveBy(const Offset(-20, 0));
    await h.moveBy(const Offset(-20, 0));
    await h.up();
    await t.pumpAndSettle();
    expect(a.columnas('carpeta').ancho(Columna.tamano), closeTo(antes + 40, 1));
    // Quitar una desde la ventana.
    await t.tap(find.byTooltip('Columnas'));
    await t.pumpAndSettle();
    expect(malCortados(t), isEmpty);
    expect(escondido(t), 0);
    await foto(t, 'col_ventana_tableta');
    await t.tap(find.text('Tipo').last);
    await t.pumpAndSettle();
    expect(titulo('Tipo'), findsNothing);
    await t.tap(find.text('Ajustar anchos'));
    await t.pumpAndSettle();
    await t.tap(find.text('Listo'));
    await t.pumpAndSettle();
    await foto(t, 'col_ajustadas');
    await t.tap(find.byTooltip('Columnas'));
    await t.pumpAndSettle();
    await t.tap(find.text('Lo normal'));
    await t.pumpAndSettle();
    expect(a.columnas('carpeta').json, Disposicion.normal('carpeta').json);
  });

  for (final (n, s) in const [('movil', Size(360, 780)), ('tumbado', Size(780, 360))]) {
    testWidgets('en el móvil: $n', (t) async {
      final a = await abrir(t, s);
      await foto(t, 'col_$n');
      // Mantener sin mover abre la ventana.
      await t.longPress(titulo('Fecha'));
      await t.pumpAndSettle();
      expect(find.text('Nombre, siempre la primera'), findsOneWidget);
      expect(malCortados(t), isEmpty);
      await foto(t, 'col_ventana_$n');
      await t.tap(find.byTooltip('Subir Fecha'));
      await t.pumpAndSettle();
      expect(a.columnas('carpeta').orden.take(3), [Columna.tipo, Columna.fecha, Columna.tamano]);
      await t.tap(find.text('Listo'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
