// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Lo que dura un concierto y el reloj mientras se toca.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/coleccion.dart';
import 'package:totalatril/ficha.dart';
import 'package:totalatril/mandos.dart';
import 'package:totalatril/tiempos.dart';
import 'package:totalatril/visor.dart';

import 'cabe.dart';
import 'colecciones_test.dart' show CarpetaConPdf;
import 'fuentes_de_prueba.dart';
import 'inicio_test.dart' show esperar, foto, hastaVer, lib, poner, usb;

Coleccion _c() => Coleccion('Concierto De Primavera', [
      for (final (i, n) in ['Vals', 'Vals En Re', 'Polca', 'Mazurca'].indexed) Pieza(Reciente(['$usb/document/$i'], '$n.pdf'), version: i == 1),
    ]);

void main() {
  setUpAll(() async {
    await cargarFuentes();
    if (lib != null) {
      Pdfrx.pdfiumModulePath = lib;
      await pdfrxInitialize();
    }
  });
  test('suma piezas, versiones, pausas y descansos', () {
    final c = _c()..entre = 30;
    const d = {'0': 100, '1': 180, '2': 200, '3': 0};
    int f(Pieza p) => d[p.partitura.ids.first.split('/').last]!;
    expect(c.dura(f), (180 + 30 + 200 + 30, 1));
    expect(c.dura(f, desde: 2), (200 + 30, 1));
    c.piezas[1].descanso = 15;
    expect(c.dura(f), (180 + 900 + 200 + 30, 1));
    // Tras la última no hay descanso.
    c.piezas[3].descanso = 15;
    expect(c.dura(f, desde: 3), (0, 1));
    c.empieza = 20 * 60;
    expect(Coleccion.leer(c.json)!.json, c.json);
    expect(Coleccion.leer({'nombre': 'x', 'piezas': <Object>[], 'entre': 'a', 'empieza': -4})!.json, {'nombre': 'x', 'piezas': <Object>[], 'empieza': 0});
    expect(horaTexto(23 * 60 + 65), '0:05');
  });

  for (final (n, s) in const [('movil', Size(384, 832)), ('tumbado', Size(860, 387)), ('tableta', Size(1280, 752))]) {
    testWidgets('duración y reloj: $n', (t) async {
      enNegrita(t);
      final a = Ajustes(), c = _c();
      a.colecciones.add(c);
      for (final (i, x) in [100, 180, 200].indexed) {
        a.ponerFicha('$usb/document/$i', Ficha(duracion: x));
      }
      a.concierto = const OpcionesConcierto(ensenar: false, reloj: RelojConcierto.todo);
      await poner(t, CarpetaConPdf(), a, s);
      await hastaVer(t, find.text('Concierto De Primavera'));
      await t.tap(find.text('Concierto De Primavera'));
      await esperar(t);
      expect(find.textContaining('6 min'), findsOneWidget);
      await t.tap(find.byTooltip('Más opciones'));
      await esperar(t);
      await t.tap(find.text('Duración del concierto…'));
      await esperar(t);
      for (var i = 0; i < 4; i++) {
        await t.tap(find.byTooltip('Más').hitTestable().last);
        await t.pump();
      }
      expect(c.entre, 60);
      await t.tap(find.text('Poner'));
      await esperar(t);
      await t.tap(find.text('Aceptar'));
      await esperar(t);
      await t.tap(find.text('Añadir un descanso'));
      await esperar(t);
      // La primera tiene detrás su otra versión.
      expect(find.text('1. Vals'), findsNothing);
      await t.tap(find.text('2. Polca'));
      await esperar(t);
      expect(c.piezas[2].descanso, 15);
      await foto(t, 'ti-$n');
      expect(find.text('De 20:00 a 20:23'), findsOneWidget);
      expect(malCortados(t, menos: {'Concierto De Primavera'}), isEmpty);
      expect(t.takeException(), isNull);
      await t.tap(find.text('Hecho'));
      await esperar(t);
      await foto(t, 'ti-$n-lista');
      if (lib == null) return;
      await t.tap(find.text('Tocar desde el principio'));
      await esperar(t);
      await hastaVer(t, find.byType(Visor));
      await esperar(t);
      if (find.byTooltip('Bloqueo de concierto').evaluate().isNotEmpty) {
        await t.tap(find.byTooltip('Bloqueo de concierto'));
      } else {
        await t.tap(find.byTooltip('Más').last);
        await esperar(t);
        await t.tap(find.text('Bloqueo de concierto'));
      }
      await esperar(t);
      expect(find.byType(RelojDeConcierto), findsOneWidget);
      expect(find.textContaining('quedan 22 min'), findsOneWidget);
      await foto(t, 'ti-$n-reloj');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });
  }
}
