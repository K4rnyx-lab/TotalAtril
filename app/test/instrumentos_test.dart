// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/instrumentos.dart';

void main() {
  test('los instrumentos de fábrica', () {
    final n = {for (final i in instrumentosDeFabrica) i.nombre: i};
    expect(n.length, instrumentosDeFabrica.length, reason: 'nombres repetidos');
    String notas(String x) => [for (final t in n[x]!.notas) '${t.nota.castellano}${t.nota.octava}'].join(' ');
    expect(notas('Laúd español'), 'Sol♯2 Do♯3 Fa♯3 Si3 Mi4 La4');
    expect(notas('Bandurria'), 'Sol♯3 Do♯4 Fa♯4 Si4 Mi5 La5');
    expect(notas('Guitarra'), 'Mi2 La2 Re3 Sol3 Si3 Mi4');
    expect(notas('Mandolina'), 'Sol3 Re4 La4 Mi5');
    expect(notas('Timple canario'), 'Sol4 Do4 Mi4 La4 Re5');
    expect(notas('Ukelele barítono'), 'Re3 Sol3 Si3 Mi4');
    expect(notas('Trompa aragonesa en Fa (sensible Mi)'), startsWith('Mi4 Fa4'));
    expect(notas('Trompa aragonesa en Sol (sensible Fa♯)'), startsWith('Fa♯4 Sol4'));
    expect(n['Gaita escocesa (3 bordones)']!.notas.where((t) => t.nombre.startsWith('Bordón')).length, 3);
    expect(n['Laúd español']!.etiqueta(5), '1ª');
    final (i, c) = n['Laúd español']!.cerca(442, 440)!;
    expect((i, c.toStringAsFixed(1)), (5, '7.9'));
    expect(n['Laúd español']!.cerca(880, 440), isNull);
  });

  test('los propios mandan, se guardan y lo dañado no estorba', () {
    final m = AjustesMusica()
      ..propios.add(const Instrumento('Bandurria', Familia.cuerda, [Toca(57, 'Mía', -12.5)], propio: true))
      ..instrumento = 'Bandurria';
    final x = AjustesMusica.leer(jsonDecode(jsonEncode(m.json)));
    expect(x.instrumentos.where((i) => i.nombre == 'Bandurria').length, 1);
    expect((x.actual!.notas.single.cents, x.actual!.propio), (-12.5, true));
    expect(AjustesMusica.leer({'instrumentos': [3, {'nombre': 'a', 'notas': [1, {'midi': 900}]}], 'instrumento': 'no está'}).instrumento, 'Laúd español');
    expect(AjustesMusica.leer({'instrumento': ''}).actual, isNull);
    // Los de antes se siguen encontrando.
    expect(AjustesMusica.leer({'instrumento': 'Violín'}).instrumento, 'Violín');
  });
}
