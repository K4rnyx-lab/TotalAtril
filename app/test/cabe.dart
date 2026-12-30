// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Los textos que se ven cortados con puntos suspensivos, o con una palabra partida por la mitad.
List<String> malCortados(WidgetTester t, {Set<String> menos = const {}}) {
  final r = <String>[];
  for (final e in find.byType(RichText).evaluate()) {
    final p = e.renderObject;
    if (p is! RenderParagraph || !p.attached || !p.hasSize) continue;
    final s = p.text.toPlainText(includePlaceholders: false).trim();
    if (s.isEmpty || s.runes.every((c) => c >= 0xe000 && c < 0xf900) || menos.any(s.contains)) continue;
    if (p.didExceedMaxLines) {
      r.add('cortado: $s');
      continue;
    }
    // Una palabra más ancha que su sitio se parte.
    var i = 0;
    for (final q in s.split(RegExp(r'\s+'))) {
      final k = p.text.toPlainText().indexOf(q, i);
      if (k < 0 || q.length < 2) continue;
      i = k + q.length;
      final l = p.getBoxesForSelection(TextSelection(baseOffset: k, extentOffset: i));
      // Los nombres de archivo y las rutas sí se pueden partir por un signo.
      if (l.length > 1 && l.last.top > l.first.top + 2 && RegExp(r'^[\wáéíóúñü,.:;«»¿?¡!()]+$', caseSensitive: false).hasMatch(q) && !q.contains(RegExp(r'\.\w'))) {
        r.add('partido: $q');
      }
    }
  }
  return r;
}

/// Con la letra en negrita del sistema, como la tiene el móvil del usuario.
void enNegrita(WidgetTester t) {
  t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(boldText: true);
  addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// Todo lo que se puede desplazar en vertical y aún tiene algo escondido.
int escondido(WidgetTester t) => find
    .byWidgetPredicate((w) => w is Scrollable && axisDirectionToAxis(w.axisDirection) == Axis.vertical)
    .evaluate()
    .where((e) => ((e as StatefulElement).state as ScrollableState).position.maxScrollExtent > 1)
    .length;

/// Ajustes, que en el móvil va dentro de «Más».
Future<void> abrirAjustes(WidgetTester t) async {
  if (find.byTooltip('Ajustes').evaluate().isEmpty) {
    await t.tap(find.byTooltip('Más'));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.text('Ayuda').hitTestable(), findsOneWidget);
    await t.tap(find.text('Ajustes'));
  } else {
    await t.tap(find.byTooltip('Ajustes'));
  }
}
