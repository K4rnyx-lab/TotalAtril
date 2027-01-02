// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Las afinaciones de fábrica, en JSON, para afinaciones.js: dart afinaciones.dart > X.json
import 'dart:convert';
import '../../app/lib/instrumentos.dart';
import '../../app/lib/afinacion.dart';
void main() => print(jsonEncode([for (final i in instrumentosDeFabrica) {
  'n': i.nombre, 'cuerda': i.familia == Familia.cuerda, 't': i.tradicional, 'pc': i.porComprobar,
  'notas': [for (final (k, x) in i.notas.indexed) {'e': i.etiqueta(k), 'nota': x.nota.castellano, 'i': x.nota.indice(IndiceAcustico.internacional), 'f': x.nota.indice(IndiceAcustico.francoBelga), 'hz': x.hz(440).toStringAsFixed(1).replaceAll('.', ',')}]}]));
