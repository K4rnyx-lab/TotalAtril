// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:totalatril/barra.dart';

void main() {
  testWidgets('− y +: de uno en uno, sin pasarse, y seguido si se deja el dedo', (t) async {
    var v = 0.6, sueltos = <double>[];
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StatefulBuilder(
                builder: (_, pon) => Barra(nombre: 'Grosor', valor: v, min: 0.4, max: 3, paso: 0.2, alCambiar: (x) => pon(() => v = x), alSoltar: sueltos.add)))));
    final mas = find.byIcon(Icons.add), menos = find.byIcon(Icons.remove);
    await t.tap(mas);
    await t.pump();
    await t.tap(mas);
    await t.pump();
    expect((v, sueltos.length), (1.0, 2));
    for (var i = 0; i < 5; i++) {
      await t.tap(menos);
      await t.pump();
    }
    expect((v, sueltos.last, sueltos.length), (0.4, 0.4, 5));
    final g = await t.startGesture(t.getCenter(mas));
    await t.pump(const Duration(milliseconds: 600));
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 90));
    }
    expect((v, sueltos.length), (3.0, 5));
    await g.up();
    await t.pump();
    expect((sueltos.last, sueltos.length), (3.0, 6));
    // Con el dedo por la barra, también cae en su paso.
    await t.tapAt(t.getCenter(find.byType(Slider)));
    await t.pump();
    expect((v * 5 - (v * 5).round()).abs(), lessThan(1e-9));
    expect(find.bySemanticsLabel('Grosor: más'), findsOneWidget);
  });
}
