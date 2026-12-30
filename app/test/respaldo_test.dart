// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// La copia de seguridad: hacerla, mirarla, recuperarla y no romper nada si está dañada.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:totalatril/abridor.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/apuntes.dart';
import 'package:totalatril/archivos.dart';
import 'package:totalatril/main.dart';
import 'package:totalatril/respaldo.dart';

import 'cabe.dart';
import 'colecciones_test.dart' show CarpetaConPdf;
import 'fuentes_de_prueba.dart';
import 'inicio_test.dart' show esperar, foto, hastaVer, usb;

class _Copias extends CarpetaConPdf {
  _Copias(this.guardada);
  final String guardada;
  @override
  Future<void> sobrescribir(String ruta, String id) async => File(ruta).copySync(guardada);
  @override
  Future<Elemento?> elegirCopia() async => Elemento(guardada, 'copia.totalatril');
  @override
  Future<String> preparar(String id) async => id;
}

Future<Ajustes> _llenar(Directory d) async {
  final a = await Ajustes.cargar(File('${d.path}/ajustes.json'));
  a.anotar(Reciente(['$usb/document/v2'], 'Vals 2.pdf'));
  a.color = 'verde';
  final n = a.apuntes, f = await n.fotoNueva();
  await File(n.rutaFoto(f)).writeAsBytes([for (var i = 0; i < 5000; i++) i * 7 % 256]);
  n.cambiar(Apunte(titulo: 'Afinación de la bandurria', texto: 'Ñandú', fotos: [f]));
  await a.guardar();
  await n.guardar();
  return a;
}

void main() {
  late Directory d;
  setUpAll(cargarFuentes);
  setUp(() => d = Directory.systemTemp.createTempSync('respaldo'));
  tearDown(() => d.deleteSync(recursive: true));

  test('ida y vuelta, con las fotos', () async {
    final a = await _llenar(d), copia = '${d.path}/c.totalatril', antes = File('${d.path}/ajustes.json').readAsStringSync();
    final r = await hacerRespaldo(d, copia);
    expect((r.notas, r.fotos), (1, 1));
    final m = await mirarRespaldo(copia);
    expect((m.notas, m.fotos, m.fecha), (1, 1, r.fecha));
    if (Platform.environment['CAPTURAS'] case final c?) File(copia).copySync('$c/copia.zip');

    final otro = Directory('${d.path}/otro')..createSync();
    await recuperarRespaldo(copia, otro);
    expect(File('${otro.path}/ajustes.json').readAsStringSync(), antes);
    final b = await Ajustes.cargar(File('${otro.path}/ajustes.json')), x = b.apuntes.todos.single;
    expect(x.titulo, 'Afinación de la bandurria');
    expect(File(b.apuntes.rutaFoto(x.fotos.single)).readAsBytesSync(), File(a.apuntes.rutaFoto(x.fotos.single)).readAsBytesSync());
    expect(otro.listSync().any((e) => e.path.endsWith('.recuperado')), isFalse);
  });

  test('dañada, cortada o de otra cosa: lo dice y no toca nada', () async {
    await _llenar(d);
    final copia = File('${d.path}/c.totalatril');
    await hacerRespaldo(d, copia.path);
    final b = copia.readAsBytesSync(), antes = File('${d.path}/notas.json').readAsStringSync();
    final malas = {
      'cortada': b.sublist(0, b.length ~/ 2),
      'cambiada': [...b]..[b.length ~/ 2] ^= 0xff,
      'vacía': <int>[],
      'otra': 'Hola, no soy una copia de seguridad de nada.'.codeUnits,
      'pdf': File('assets/ejemplo.pdf').readAsBytesSync(),
    };
    for (final MapEntry(:key, :value) in malas.entries) {
      final f = File('${d.path}/mala')..writeAsBytesSync(value);
      await expectLater(mirarRespaldo(f.path), throwsA(isA<FormatException>()), reason: key);
      await expectLater(recuperarRespaldo(f.path, d), throwsA(isA<FormatException>()), reason: key);
      expect(File('${d.path}/notas.json').readAsStringSync(), antes, reason: key);
    }
  });

  for (final (n, s) in const [('movil', Size(384, 832)), ('tableta', Size(1280, 752)), ('tumbado', Size(860, 387))]) {
    testWidgets('desde los ajustes: guardar, recuperar y volver atrás: $n', (t) async {
      enNegrita(t);
      t.view.physicalSize = s;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final ar = _Copias('${d.path}/fuera.totalatril'), datos = Directory('${d.path}/datos')..createSync();
      late Abridor ab;
      Future<Abridor> arrancar() async {
        ab = Abridor(ar, await Ajustes.cargar(File('${datos.path}/ajustes.json')), Directory('${d.path}/rec'), datos: datos)..volverAEmpezar = arrancar;
        runApp(RepaintBoundary(key: const Key('foto'), child: TotalAtril(key: UniqueKey(), abridor: ab)));
        return ab;
      }

      await t.runAsync(() async {
        await (await _llenar(datos)).cerrar();
        await arrancar();
      });
      await esperar(t);
      Future<void> pulsar(String x) async {
        await abrirAjustes(t);
        await esperar(t);
        await foto(t, 're-$n');
        expect(malCortados(t, menos: {'Tarjeta'}), isEmpty);
        await t.tap(find.text(x));
        await esperar(t);
        expect(malCortados(t, menos: {'Tarjeta'}), isEmpty);
      }

      await pulsar('Guardar');
      await t.tap(find.text('Guardar…'));
      await hastaVer(t, find.textContaining('Copia guardada'));
      expect(File(ar.guardada).existsSync(), isTrue);
      expect(find.textContaining('Copia guardada: 1 nota, 1 foto'), findsOneWidget);

      final viejo = ab;
      ab.ajustes.apuntes.cambiar(Apunte(titulo: 'La de después'));
      await pulsar('Recuperar');
      await hastaVer(t, find.textContaining('tiene 1 nota'));
      expect(find.textContaining('tiene 1 nota, 1 foto y los ajustes'), findsOneWidget);
      await foto(t, 're-$n-pregunta');
      await t.tap(find.text('Recuperar'));
      await hastaVer(t, find.textContaining('Copia recuperada'));
      expect(ab, isNot(viejo));
      expect([for (final x in ab.ajustes.apuntes.todos) x.titulo], ['Afinación de la bandurria']);
      expect(find.textContaining('Copia recuperada'), findsOneWidget);
      // Lo que quedara del de antes ya no pisa nada.
      await t.runAsync(() => viejo.ajustes.apuntes.guardar());

      await pulsar('Recuperar');
      await hastaVer(t, find.text('Volver a como estaba antes de recuperar'));
      await t.tap(find.text('Volver a como estaba antes de recuperar'));
      await hastaVer(t, find.text('¿Recuperar esta copia?'));
      await t.tap(find.text('Recuperar'));
      await hastaVer(t, find.textContaining('Copia recuperada'));
      expect(ab.ajustes.apuntes.todos, hasLength(2));
      await t.pumpWidget(const SizedBox());
      await esperar(t);
    });
  }
}
