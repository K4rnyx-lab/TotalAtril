// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Componer un PDF nada más arrancar, sin haber abierto antes ninguno (con PDFIUM_LIB). En su archivo, para que sea lo primero.

import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/hojas.dart';
import 'package:totalatril/notas_pdf.dart';

void main() {
  final lib = Platform.environment['PDFIUM_LIB'];
  test('PDFium está en marcha', () async {
    Pdfrx.pdfiumModulePath = lib;
    await pdfrxInitialize();
    final d = Directory.systemTemp.createTempSync('atril$pid');
    await componerHojas('assets/ejemplo.pdf', '${d.path}/a.pdf', repartir([const Size(595, 842)], [0], const Impresion()));
    expect(File('${d.path}/a.pdf').lengthSync(), greaterThan(500));
    d.deleteSync(recursive: true);
  }, skip: lib == null);
}
