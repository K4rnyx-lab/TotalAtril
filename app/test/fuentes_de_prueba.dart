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
  for (final x in l.values) {
    await x.load();
  }
}
