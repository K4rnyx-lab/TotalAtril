// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Guarda lo que se ve. Con ESCALA=2, para enseñarlo: al doble y con las sombras de verdad (las pruebas las pintan como un borde negro).
Future<void> retratar(WidgetTester t, String archivo, {Finder? de}) async {
  final escala = double.tryParse(Platform.environment['ESCALA'] ?? ''), r = t.renderObject<RenderRepaintBoundary>(de ?? find.byKey(const Key('foto')));
  void otraVez(RenderObject o) {
    o.markNeedsPaint();
    o.visitChildren(otraVez);
  }

  if (escala != null) {
    debugDisableShadows = false;
    otraVez(r);
    await t.pump();
  }
  await t.runAsync(() async {
    final d = await (await r.toImage(pixelRatio: escala ?? 1)).toByteData(format: ui.ImageByteFormat.png);
    File(archivo).writeAsBytesSync(d!.buffer.asUint8List());
  });
  if (escala != null) {
    debugDisableShadows = true;
    otraVez(r);
  }
}
