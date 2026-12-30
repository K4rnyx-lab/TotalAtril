// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Letras en Word y en texto. PDFIUM_LIB para ver las hojas; LETRAS, una carpeta con documentos de prueba.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/acordes.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/archivos.dart';
import 'package:totalatril/escrito.dart';
import 'package:totalatril/letras.dart';
import 'package:totalatril/sesion.dart';
import 'package:totalatril/versos.dart';
import 'package:totalatril/vista.dart';
import 'package:totalatril/visor.dart';

import 'cabe.dart';
import 'fuentes_de_prueba.dart';
import 'herramientas_test.dart' show esperar, foto, lib;

final carpeta = Platform.environment['LETRAS'];

void main() {
  test('qué es un acorde y qué no', () {
    for (final x in ['LAm', 'Am', 'Re7', 'SOL', 'Do#m7', 'Sib', 'Bb', 'F#m7b5', 'G/B', 'SOL/SI', 'Csus4', 'Cmaj7', '(Am)', 'Mi7', 'FA#º', 'Cadd9', 'E7#9']) {
      expect(esAcorde(x), isTrue, reason: x);
    }
    for (final x in ['la', 'si', 'Dame', 'Cada', 'Sino', 'Sola', 'Mira', 'Fama', 'Dolor', 'Amor', 'El', 'Luna', 'Lado', 'Ese', 'Bebe', 'Dado']) {
      expect(esAcorde(x), isFalse, reason: x);
    }
    for (final x in ['LAm   REm', 'Am', '  Sol', '| C | G | Am | F |', 'Intro: Do Sol x2', 'Sol']) {
      expect(esLineaDeAcordes(x), isTrue, reason: x);
    }
    for (final x in ['La luna', 'La La La', '¡Sol!', 'Sol, sol, sol', '', 'Si, La,', 'Am I']) {
      expect(esLineaDeAcordes(x), isFalse, reason: x);
    }
  });

  test('cambiar de tono', () {
    for (final (x, n, y) in [
      ('LAm', 2, 'SIm'), ('Am', 2, 'Bm'), ('SOL/SI', -2, 'FA/LA'), ('Sib7', 1, 'Si7'), ('(F#m7)', 1, '(Gm7)'), ('B', 1, 'C'), ('C', -1, 'B'), //
      ('Do', 12, 'Do'), ('hola', 3, 'hola'), ('Mi7', 1, 'Fa7'), ('G/B', 5, 'C/E'),
    ]) {
      expect(transportar(x, n), y, reason: '$x $n');
    }
    for (final x in ['C', 'F#m7', 'LA/DO#', 'Mib']) {
      expect(transportar(transportar(x, 5), -5), x);
    }
  });

  List<String> lineas(Escrito e) => [for (final b in e.secciones.single.bloques) (b as Parrafo).texto];
  test('texto: letras de Windows, UTF-8 y UTF-16; con acordes, de máquina', () {
    const s = 'LAm        MI7\nBaja la niña al río\n\nsin más';
    for (final b in [utf8.encode(s), latin1.encode(s), [0xff, 0xfe, for (final c in s.codeUnits) ...[c & 255, c >> 8]], [0xef, 0xbb, 0xbf, ...utf8.encode(s)]]) {
      final e = leerLetra(Uint8List.fromList(b))!;
      expect(lineas(e), s.split('\n'));
      expect(e.fuentes, {'maquina-R', 'maquina-B'});
    }
    expect(leerLetra(utf8.encode('Una letra\ncorriente, sin acordes'))!.fuentes, {'calibri-R'});
    expect(leerLetra(Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10, 0, 0])), isNull);
    expect(leerLetra(Uint8List(0)), isNull);
    expect(() => leerLetra(latin1.encode(r'{\rtf1 hola}')), throwsFormatException);
    expect(() => leerLetra(Uint8List.fromList([0x50, 0x4b, 3, 4, 9, 9])), throwsFormatException);
  });

  test('ChordPro: los acordes, encima de su sílaba', () {
    final e = leerLetra(utf8.encode('{title: Prueba}\n# nota\n{c: Lento}\n[LAm]Baja la [REm]luna\n[Do][Sol]Fin'))!;
    expect(lineas(e), ['Prueba', 'Lento', 'LAm     REm', 'Baja la luna', 'Do Sol', '   Fin']);
  });

  test('documentos de Word', skip: carpeta == null, () {
    final a = leerLetra(File('$carpeta/acordes.docx').readAsBytesSync())!;
    final l = lineas(a);
    expect(l.first, 'La luna del molino');
    expect(l[2], 'LAm              REm');
    expect(a.fuentes, containsAll(['maquina-R', 'maquina-B']));
    final v = leerLetra(File('$carpeta/variado.docx').readAsBytesSync())!;
    expect(v.secciones.length, 2);
    expect(v.secciones.last.columnas, 2);
    expect(v.texto, contains('1. Primera'));
    // El de Word antiguo, solo las letras.
    final d = leerLetra(File('$carpeta/viejo/acordes.doc').readAsBytesSync())!;
    expect(lineas(d).take(4), l.take(4));
    expect(leerLetra(File('$carpeta/viejo/paseo.doc').readAsBytesSync())!.texto, contains('con el pan bajo el brazo y sin reloj,'));
  });

  test('los acordes, a su sílaba', () {
    const e = Estilo(fuente: 'maquina');
    RenglonLeido r(String s) => RenglonLeido([for (final (i, c) in s.split('').indexed) (c, i * 7.0, e)]);
    List<String> ver(List<String> l) => [
          for (final v in versosDe(l.map(r).toList()))
            v.fijo ?? v.palabras.map((p) => p.map((s) => s.acorde == null ? s.texto : '[${s.acorde}]${s.texto}').join()).join(' '),
        ];
    expect(ver(['Am   F   C    G', 'Paseo la calle', '', '', 'Sol Do', 'Am G', 'Canto']),
        ['[Am]Paseo [F]la [C]calle [G]', '', '[Sol] [Do]', '[Am]Can[G]to']);
    expect(ver(['e|--0--3--|', 'Fin']), ['e|--0--3--|', 'Fin']);
  });

  testWidgets('hojas en PDF', skip: carpeta == null, (t) async {
    await t.runAsync(() async {
      final s = '$carpeta/nuestro';
      Directory(s).createSync();
      File('$carpeta/suelto.txt').writeAsStringSync('{title: Prueba}\n[LAm]Baja la [REm]luna por la [Sol7]calle ♫\n\n' * 3);
      final r = Stopwatch()..start();
      for (final n in ['acordes.docx', 'variado.docx', 'paseo.docx', 'suelto.txt', 'viejo/acordes.doc']) {
        final v = await abrirLetra('$carpeta/$n', hojas: '$s/${n.split('/').last.split('.').first}${n.endsWith('.doc') ? '-doc' : ''}.pdf');
        if (n.contains('acordes')) {
          expect(v!.first.texto, 'La luna del molino');
          final x = v.firstWhere((x) => x.conAcordes);
          expect(x.texto, 'Baja la luna despacio al molino');
          expect([for (final q in x.palabras.expand((p) => p)) if (q.acorde != null) '${q.acorde}:${q.texto}'], ['LAm:Baja', 'REm:acio']);
        }
        if (n == 'paseo.docx') expect(v!.where((x) => x.vacio).length, 13);
      }
      // ignore: avoid_print
      print('${r.elapsedMilliseconds} ms');
    });
  });

  if (lib == null) return;
  group('en el visor', () {
    setUpAll(() async {
      Pdfrx.pdfiumModulePath = lib;
      await pdfrxInitialize();
      await cargarFuentes();
    });
    late Directory d;
    setUp(() => d = Directory.systemTemp.createTempSync('letras'));
    tearDown(() => d.deleteSync(recursive: true));

    Future<(VisorState, Sesion, Ajustes)> abrir(WidgetTester t, Size z, {VistaPartitura vista = const VistaPartitura(), int veces = 4}) async {
      enNegrita(t);
      t.view.physicalSize = z;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final f = File('${d.path}/luna.cho')..writeAsStringSync(_cancion + _cancion.split('\n').skip(2).join('\n') * veces);
      final a = Ajustes(), r = Reciente([f.path], 'luna.cho');
      final s = (await t.runAsync(() => Sesion.abrir(ArchivosDisco(), a, r, Directory('${d.path}/rec'))))!;
      await t.pumpWidget(RepaintBoundary(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Visor(inicial: s.documento, sesion: s, ajustes: a, versos: s.versos, vista: vista, editar: () async {},
              alCambiarVista: (v) => a.ponerVista(r, v)),
        ),
      ));
      await esperar(t);
      return (t.state<VisorState>(find.byType(Visor)), s, a);
    }

    for (final (n, z) in const [('movil', Size(384, 832)), ('tumbado', Size(832, 384)), ('tableta', Size(800, 1280)), ('tableta_tumbada', Size(1280, 800))]) {
      testWidgets('modo letra, $n', (t) async {
        final (v, _, a) = await abrir(t, z);
        expect(v.enLetra, isTrue);
        expect(malCortados(t), isEmpty);
        await foto(t, 'letra_$n');
        // El pedal y los toques bajan una pantalla.
        await t.tapAt(Offset(z.width * 0.9, z.height * 0.5));
        await t.pumpAndSettle();
        final uno = v.mandoLetra.avance;
        expect(uno, greaterThan(0));
        await t.sendKeyEvent(LogicalKeyboardKey.pageUp);
        await t.pumpAndSettle();
        expect(v.mandoLetra.avance, 0);
        // Baja sola, y se para con el mismo botón.
        await t.tap(find.byTooltip('Que baje sola'));
        for (var i = 0; i < 30; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(v.mandoLetra.avance, greaterThan(0));
        await t.tap(find.byTooltip('Parar'));
        await t.pump();
        final parada = v.mandoLetra.avance;
        await t.pump(const Duration(seconds: 1));
        expect(v.mandoLetra.avance, parada);
        // El menú, entero y sin desplazarse.
        await t.tap(find.byTooltip('Vista'));
        await t.pumpAndSettle();
        expect(malCortados(t), isEmpty);
        await foto(t, 'letra_menu_$n');
        final antes = v.mandoLetra.tamano;
        await t.tap(find.byTooltip('Letra más grande'));
        await t.pumpAndSettle();
        expect(v.mandoLetra.tamano, greaterThan(antes));
        await t.tap(find.text('Acordes'));
        await t.pump();
        await t.tap(find.byTooltip('Subir el tono'));
        await t.pump();
        await t.tap(find.byTooltip('Subir el tono'));
        await t.pumpAndSettle();
        expect(find.text('SIm'), findsWidgets);
        expect(find.text('LAm'), findsNothing);
        await t.tap(find.text('Letra'));
        await t.pump();
        await t.tap(find.text('En su hoja'));
        await esperar(t);
        expect(v.enLetra, isFalse);
        expect(a.vistaDe(Reciente(['${d.path}/luna.cho'], '')).letra.tono, 2);
        await foto(t, 'letra_menu_hoja_$n');
        await t.tapAt(const Offset(4, 300));
        await esperar(t);
        await foto(t, 'letra_hoja_$n');
        await t.pumpWidget(const SizedBox());
        await esperar(t);
      });
    }

    testWidgets('anotar pasa a la hoja y vuelve; concierto y colores', (t) async {
      final (v, s, a) = await abrir(t, const Size(384, 832));
      a.papel = Papel.noche;
      await t.pump();
      a.ofrecida();
      await t.tap(find.byTooltip('Anotar'));
      await esperar(t);
      expect(v.anotar, isTrue);
      expect(v.enLetra, isFalse);
      await t.tap(find.byTooltip('Dejar de anotar'));
      await esperar(t);
      expect(v.enLetra, isTrue);
      await foto(t, 'letra_noche');
      expect(s.nombreHoy, startsWith('luna 20'));
      // La letra cambia en Word.
      expect(await t.runAsync(s.haCambiado), isFalse);
      File('${d.path}/luna.cho').writeAsStringSync('otra cosa');
      expect(await t.runAsync(s.haCambiado), isTrue);
      await t.pumpWidget(const SizedBox());
      await esperar(t);
    });

    testWidgets('pellizcar cambia el tamaño, y lo corto no baja solo', (t) async {
      final (v, _, _) = await abrir(t, const Size(800, 1280), veces: 0);
      expect(find.byTooltip('Que baje sola'), findsNothing);
      final antes = v.mandoLetra.tamano;
      final a = await t.startGesture(const Offset(300, 600)), b = await t.startGesture(const Offset(500, 600));
      await b.moveTo(const Offset(600, 600));
      await t.pump();
      await a.up();
      await b.up();
      await esperar(t);
      expect(v.mandoLetra.tamano, closeTo(math.min(80, antes * 1.5), 1));
      await t.pumpWidget(const SizedBox());
      await esperar(t);
    });
  });
}

/// Una letra larga inventada, con acordes.
const _cancion = '''{title: La luna del molino}
{subtitle: Canción de prueba}

[LAm]Baja la luna des[REm]pacio al molino
[SOL7]y el agua le canta un [DO]son de camino
[FA]vuelve la rueda a gi[REm]rar
[MI7]y no se cansa de an[LAm]dar

{soc}
[DO]Gira que gira la [SOL]noche se[LAm]rena
[FA]gira que gira y se [MI7]lleva mi pena
''';
