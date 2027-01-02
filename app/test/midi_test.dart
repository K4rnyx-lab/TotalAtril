// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:totalatril/abridor.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/archivos.dart';
import 'package:totalatril/carpeta.dart';
import 'package:totalatril/coleccion.dart';
import 'package:totalatril/grabacion.dart';
import 'package:totalatril/main.dart';
import 'package:totalatril/midi.dart';
import 'package:totalatril/sonido.dart';
import 'package:totalatril/tocar.dart';

import 'cabe.dart';
import 'fuentes_de_prueba.dart';
import 'grabadora_test.dart' show Conmigo, MotorFalso;
import 'inicio_test.dart' show Falsos, esperar, foto, poner, usb;
import 'musica_test.dart' show SonidoFalso;
import 'reproductor_test.dart' show TocarFalso;

class _ConMidis extends Falsos {
  @override
  Future<String> preparar(String id) async => '$id.mid';
  @override
  Future<List<Elemento>> listar(String carpeta) async => [
        const Elemento('$usb/jota', 'Jota.mid', tamano: 30000),
        const Elemento('$usb/pasodoble', 'Pasodoble de la banda.MIDI', tamano: 42000),
        const Elemento('$usb/vals', 'Vals.pdf', tamano: 90000),
        const Elemento('$usb/x', 'Ensayo.mp3', tamano: 90000),
      ];
}

class MidiFalso extends TocarFalso {
  String? conBanco;
  bool sala = true;
  List<ParteMidi> lasPartes = const [];
  @override
  void banco(String ruta, bool sala) => (conBanco = ruta, this.sala = sala);
  @override
  List<ParteMidi> partes() => esMidi(ruta ?? '') ? lasPartes : const [];
}

/// Un MIDI corto: flauta, clarinete y caja.
Uint8List unMidi() {
  final b = BytesBuilder();
  void n(int v, int k) => b.add([for (var i = k - 1; i >= 0; i--) v >> (8 * i) & 255]);
  void pista(List<int> x) {
    b.add(ascii.encode('MTrk'));
    n(x.length + 4, 4);
    b.add([...x, 0, 0xff, 0x2f, 0]);
  }

  List<int> nombre(List<int> s) => [0, 0xff, 3, s.length, ...s];
  b.add(ascii.encode('MThd'));
  for (final (v, k) in [(6, 4), (1, 2), (4, 2), (480, 2)]) {
    n(v, k);
  }
  pista([0, 0xff, 0x51, 3, 7, 0xa1, 0x20]);
  // La 4, dos negras (1 s), con el nombre en UTF‑8, y otra parte con el suyo en la letra antigua.
  pista([...nombre(utf8.encode('Flauta 1ª')), 0, 0xc0, 73, 0, 0x90, 69, 100, 0x87, 0x40, 0x80, 69, 0]);
  pista([...nombre(latin1.encode('Violín')), 0, 0xc1, 40, 0x87, 0x40, 0x91, 57, 100, 0x87, 0x40, 0x81, 57, 0]);
  pista([0, 0x99, 38, 100, 60, 0x89, 38, 0]);
  return b.takeBytes();
}

void main() {
  late MidiFalso m;
  late Directory datos;
  setUpAll(cargarFuentes);
  setUp(() {
    MotorTocar.actual = m = MidiFalso();
    MotorGrabar.actual = MotorFalso();
    Sonido.actual = SonidoFalso();
    datos = Directory.systemTemp.createTempSync('midi$pid');
  });
  tearDown(() => datos.deleteSync(recursive: true));

  test('los nombres, los volúmenes guardados y los instrumentos', () {
    expect(instrumentosMidi, hasLength(128));
    expect((instrumentosMidi[56], instrumentosMidi[71], instrumentosMidi[73], instrumentosMidi[127]), ('Trompeta', 'Clarinete', 'Flauta', 'Disparo'));
    final l = ParteMidi.leer(Uint8List.fromList([...utf8.encode('73\t0\t0\t9\tÑu\n71\t0\t1\t4\t\n71\t0\t2\t4\t\n0\t1\t9\t2\t\nroto\n'), ...latin1.encode('40\t0\t3\t1\tViolín\n')]));
    expect([for (final p in l) p.titulo], ['Ñu', 'Clarinete (1)', 'Clarinete (2)', 'Percusión', 'Violín']);
    final c = const ComoTocar().mezcla({0: 0, 1: 1, 3: 1.5});
    expect(c.partes, {0: 0.0, 3: 1.5});
    expect(c.deFabrica, isFalse);
    expect(ComoTocar.leer(jsonDecode(jsonEncode(c.json))), c);
    expect(c.con(semitonos: 2).trozo(null, null).partes, c.partes);
    expect(ComoTocar.leer({'p': {'x': 3, '2': 'no', '4': 9}})!.partes, {4: 2.0});
    expect((esAudio('a.MID'), esMidi('a.mp3'), esMidi('b.kar')), (true, false, true));
  });

  test('los bancos: uno tuyo, el que falta y quitarlo', () async {
    final a = Ajustes(), b = Bancos(a, datos);
    final malo = File('${datos.path}/malo.sf2')..writeAsStringSync('esto no es un banco de sonidos');
    await expectLater(b.traer(malo.path), throwsFormatException);
    final bueno = File('${datos.path}/bueno.sf2')..writeAsBytesSync([...ascii.encode('RIFF'), 9, 0, 0, 0, ...ascii.encode('sfbk'), 1]);
    a.bancoMidi = BancoSonidos.propio;
    expect(b.usado, BancoSonidos.dentro);
    await b.traer(bueno.path);
    await b.poner();
    expect((b.usado, m.conBanco), (BancoSonidos.propio, b.archivo(BancoSonidos.propio).path));
    await b.quitar(BancoSonidos.propio);
    expect((a.bancoMidi, b.hay(BancoSonidos.propio), bueno.existsSync()), (BancoSonidos.dentro, false, true));
  });

  for (final (n, s, letra) in const [
    ('movil', Size(411, 850), 1.0),
    ('chico', Size(320, 568), 1.0),
    ('tumbado', Size(860, 387), 1.0),
    ('grande', Size(360, 780), 1.6),
    ('tableta', Size(1280, 752), 1.0),
    ('tabletapie', Size(800, 1232), 1.0),
  ]) {
    testWidgets('cada instrumento con su volumen: $n', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = letra;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      m.lasPartes = const [
        ParteMidi('Flauta', 73),
        ParteMidi('Clarinete principal', 71),
        ParteMidi('Trompetas 1.ª y 2.ª', 56),
        ParteMidi('', 57),
        ParteMidi('Batería', 0, percusion: true),
      ];
      // Ya sacado: aquí no hay que copiar los sonidos.
      final b = Directory('${datos.path}/bancos')..createSync();
      File('${b.path}/FluidR3Mono_GM.sf3').openSync(mode: FileMode.write)
        ..truncateSync(BancoSonidos.dentro.tamano)
        ..closeSync();
      final f = Conmigo(), a = Ajustes();
      f.hay.insert(0, Elemento('${Conmigo.usb2}/p.mid', 'Pasodoble.mid', tamano: 42000, fecha: DateTime(2027, 1, 5)));
      Future<void> un([int ms = 400]) async {
        for (var i = 0; i < ms ~/ 50; i++) {
          await t.pump(const Duration(milliseconds: 50));
        }
      }

      void cabe(String que) {
        expect(malCortados(t), isEmpty, reason: que);
        expect(t.takeException(), isNull);
      }

      await poner(t, f, a, s, datos: datos);
      await t.tap(find.text('Grabar'));
      await esperar(t);
      await t.tap(find.text('Reproductor'));
      await esperar(t);
      await t.tap(find.text('Elegir la carpeta'));
      await esperar(t);
      await t.tap(find.text('Pasodoble'));
      await esperar(t);
      expect(m.conBanco, endsWith('FluidR3Mono_GM.sf3'));
      cabe('reproductor');
      await foto(t, 'midi-$n-0');
      await t.tap(find.byTooltip('Volumen de cada instrumento'));
      await un();
      cabe('instrumentos');
      await t.tap(find.byTooltip('Callar Flauta'));
      await un(100);
      expect(m.c.partes, {0: 0.0});
      await foto(t, 'midi-$n-partes');
      await t.tap(find.byTooltip('Oír solo Clarinete principal'));
      await un(100);
      expect(m.c.partes, {0: 0.0, 2: 0.0, 3: 0.0, 4: 0.0});
      expect(a.comoTocar('${Conmigo.usb2}/p.mid').partes, m.c.partes);
      // Al soltarlo, cada uno como estaba.
      await t.tap(find.byTooltip('Que vuelvan a sonar los demás'));
      await un(100);
      expect(m.c.partes, {0: 0.0});
      await t.tap(find.text('Todos como vienen'));
      await un(100);
      expect(m.c.partes, isEmpty);
      await t.tap(find.text('Cerrar'));
      await un();
      await t.tap(find.byTooltip('Opciones'));
      await un();
      cabe('opciones');
      await t.tap(find.text('Sonidos de los MIDI…'));
      await un();
      cabe('sonidos');
      expect(escondido(t), 0);
      await foto(t, 'midi-$n-sonidos');
      await t.tap(find.text('Eco de sala'));
      await esperar(t);
      expect((a.salaMidi, m.sala), (false, false));
      await t.tap(find.byTooltip('Descargar: Completo'));
      await un();
      expect(find.textContaining('Mejor con wifi'), findsOneWidget);
      await t.tap(find.text('Cancelar'));
      await un();
      await t.pumpWidget(const SizedBox());
    });
  }

  for (final (n, s, letra) in const [('movil', Size(411, 850), 1.0), ('chico', Size(320, 568), 1.0), ('grande', Size(360, 780), 1.6), ('tableta', Size(1280, 752), 1.0), ('tabletapie', Size(800, 1232), 1.0)]) {
    testWidgets('los MIDI, en su carpeta: se escuchan y no se mezclan con las partituras: $n', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = letra;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final a = Ajustes()..casillas = true;
      // Ya sacado: aquí no hay que copiar los sonidos.
      File('${(Directory('${datos.path}/bancos')..createSync()).path}/FluidR3Mono_GM.sf3').openSync(mode: FileMode.write)
        ..truncateSync(BancoSonidos.dentro.tamano)
        ..closeSync();
      await poner(t, _ConMidis(), a, s, datos: datos);
      final ab = t.widget<TotalAtril>(find.byType(TotalAtril)).abridor;
      unawaited(ab.navegador.currentState!.push(MaterialPageRoute<void>(builder: (_) => PantallaCarpeta(abridor: ab, raiz: const Elemento(usb, 'Pendrive', carpeta: true)))));
      await esperar(t);
      await foto(t, 'carpeta-midi-$n');
      expect(malCortados(t), isEmpty);
      expect(find.text('1 partitura · 2 MIDI'), findsOneWidget);
      // «Elegir todas» no los coge: no van a las colecciones.
      await t.tap(find.byTooltip('Elegir todas'));
      await t.pump();
      expect(find.textContaining('1 elegida'), findsOneWidget);
      await t.tap(find.byTooltip('Nada elegido'));
      await t.pump();
      await t.tap(find.byTooltip('Opciones de Jota.mid'));
      await t.pumpAndSettle();
      expect((find.text('Unir a una partitura…').evaluate().length, find.text('Imprimir o guardar en PDF…').evaluate().length, find.text('Añadir a una colección…').evaluate().length), (1, 0, 0));
      await foto(t, 'carpeta-midi-$n-menu');
      await t.tapAt(const Offset(2, 2));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(ChoiceChip, 'MIDI'));
      await t.pump();
      expect((find.text('Vals.pdf').evaluate().length, find.text('2 MIDI').evaluate().length), (0, 1));
      await t.tap(find.text('Jota.mid'));
      await esperar(t);
      expect((m.ruta, m.suena), ('$usb/jota.mid', true));
      // El siguiente es el otro MIDI de esa carpeta.
      await t.tap(find.byTooltip('Siguiente').first);
      await esperar(t);
      expect(m.ruta, '$usb/pasodoble.mid');
      await t.tap(find.byTooltip('Pausa').first);
      await esperar(t);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('eligiendo para una colección no salen los MIDI', (t) async {
    final a = Ajustes();
    await t.pumpWidget(MaterialApp(home: PantallaCarpeta(abridor: Abridor(_ConMidis(), a, datos), raiz: const Elemento(usb, 'Pendrive', carpeta: true), para: Coleccion('Bolo'))));
    await esperar(t);
    expect((find.text('Vals.pdf').evaluate().length, find.text('Jota.mid').evaluate().length, find.text('MIDI').evaluate().length), (1, 0, 0));
  });

  // Con el motor y el banco de verdad.
  test('de verdad: cambia el tono, calla una parte y se guarda', () async {
    final motor = MotorTocar.nativo(), de = File('${datos.path}/p.mid')..writeAsBytesSync(unMidi()), sale = '${datos.path}/sale.wav';
    await expectLater(motor.guardar(de.path, sale, const ComoTocar()), throwsA(isA<FormatException>().having((e) => e.message, 'mensaje', contains('sonidos'))));
    // BANCO: para probar otro.
    motor.banco(Platform.environment['BANCO'] ?? 'assets/sonidos/FluidR3Mono_GM.sf3', false);
    (double, double) mide(double desde) {
      final d = File(sale).readAsBytesSync(), x = <double>[];
      for (var i = 44 + (desde * 44100).round() * 6; x.length < 22050 && i + 2 < d.length; i += 6) {
        x.add(((d[i] | d[i + 1] << 8 | d[i + 2] << 16) << 40 >> 40) / 8388608);
      }
      final fuerza = math.sqrt(x.fold(0.0, (s, v) => s + v * v) / x.length);
      // Lo que se repite: la altura de la nota.
      var mejor = 0.0, cual = 1;
      for (var k = 40; k < 250; k++) {
        var s = 0.0;
        for (var i = 0; i < 4000; i++) {
          s += x[i] * x[i + k];
        }
        if (s > mejor * 1.02) (mejor, cual) = (s, k);
      }
      return (fuerza, 44100 / cual);
    }

    await motor.guardar(de.path, sale, const ComoTocar());
    expect(MotorGrabar.nativo().dura(sale)!.inMilliseconds, closeTo(3500, 20));
    expect(mide(0.3).$2, closeTo(440, 8));
    expect(mide(1.3).$2, closeTo(220, 4));
    await motor.guardar(de.path, sale, const ComoTocar(semitonos: 5, velocidad: 0.5));
    expect(MotorGrabar.nativo().dura(sale)!.inMilliseconds, closeTo(7000, 20));
    expect(mide(0.6).$2, closeTo(587, 12));
    await motor.guardar(de.path, sale, const ComoTocar(partes: {0: 0, 2: 0}));
    expect(mide(0.3).$1, lessThan(1e-4));
    expect(mide(1.3).$1, greaterThan(0.01));
    expect(await motor.onda(de.path, 50), hasLength(50));
  }, skip: Platform.environment['SONIDO_LIB'] == null);
}
