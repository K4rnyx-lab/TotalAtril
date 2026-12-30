// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:io';

import 'package:flutter/services.dart';

/// Las de las cajas de texto, que en las pruebas no se cargan solas.
Future<void> cargarFuentes() async {
  final l = <String, FontLoader>{};
  final a = Directory('assets/fuentes').listSync().whereType<File>().where((f) => f.path.endsWith('.ttf')).toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final f in a) {
    final n = f.uri.pathSegments.last.split('-').first;
    (l[n] ??= FontLoader('TA $n')).addFont(Future.value(ByteData.sublistView(Uint8List.fromList(f.readAsBytesSync()))));
  }
  // Las de las pantallas.
  if (Platform.environment['FUENTES'] case final f?) {
    for (final (n, a) in [('Roboto', 'Roboto-Regular.ttf'), ('Roboto', 'Roboto-Bold.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
      (l[n] ??= FontLoader(n)).addFont(Future.value(ByteData.sublistView(File('$f/$a').readAsBytesSync())));
    }
  }
  for (final x in l.values) {
    await x.load();
  }
}
