// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/datos_audio.dart';
import 'package:totalatril/efectos.dart';
import 'package:totalatril/grabacion.dart';
import 'package:totalatril/sonido.dart';
import 'package:totalatril/tocar.dart';

import 'cabe.dart';
import 'fuentes_de_prueba.dart';
import 'grabadora_test.dart' show Conmigo, MotorFalso;
import 'inicio_test.dart' show esperar, foto, poner;
import 'musica_test.dart' show SonidoFalso;
import 'reproductor_test.dart' show TocarFalso;

Uint8List wav(int hz, double Function(int i, int lado) f, int n) {
  final d = ByteData(44 + n * 4);
  void s(int i, String x) => x.codeUnits.asMap().forEach((k, c) => d.setUint8(i + k, c));
  s(0, 'RIFF');
  d.setUint32(4, 36 + n * 4, Endian.little);
  s(8, 'WAVEfmt ');
  for (final (i, v) in const [(16, 16), (24, 0), (28, 0)]) {
    d.setUint32(i, v == 0 ? hz * (i == 28 ? 4 : 1) : v, Endian.little);
  }
  for (final (i, v) in const [(20, 1), (22, 2), (32, 4), (34, 16)]) {
    d.setUint16(i, v, Endian.little);
  }
  s(36, 'data');
  d.setUint32(40, n * 4, Endian.little);
  for (var i = 0; i < n; i++) {
    d.setInt16(44 + i * 4, (f(i, 0) * 32767).round(), Endian.little);
    d.setInt16(46 + i * 4, (f(i, 1) * 32767).round(), Endian.little);
  }
  return d.buffer.asUint8List();
}

void main() {
  late TocarFalso m;
  late Directory datos;
  setUpAll(cargarFuentes);
  setUp(() {
    MotorTocar.actual = m = TocarFalso();
    Sonido.actual = SonidoFalso();
    MotorGrabar.actual = MotorFalso();
    datos = Directory.systemTemp.createTempSync('mas$pid');
  });
  tearDown(() => datos.deleteSync(recursive: true));

  test('los efectos: lo que se guarda, los límites y los preparados', () {
    const e = Efectos();
    expect((e.hay, e.preparado, e.numeros.length), (false, 'Plano', 18));
    final f = e.con(canales: Canales.sinVoz, balance: -0.3, ancho: 9, sala: 0.25, compresor: 0.5, iguala: true, previo: -40).banda(3, 7).banda(4, 99);
    expect((f.hay, f.ecualiza, f.ancho, f.previo, f.bandas[3], f.bandas[4], f.preparado), (true, true, 2.0, -20, 7, 20, null));
    expect(Efectos.leer(f.json), f);
    expect(Efectos.leer({'bandas': [1, 2], 'canales': 'x', 'sala': double.nan, 'previo': 'a'}), e);
    for (final p in Efectos.preparados) {
      expect((p.$3.length, e.con(previo: p.$2, bandas: p.$3).preparado), (10, p.$1));
    }
    final a = Ajustes()
      ..efectos = f
      ..alAzar = true
      ..seguirAudio = true
      ..ponerMarcadores('/m/a.mp3', const [Marcador(Duration(seconds: 50), 'Coda'), Marcador(Duration(seconds: 9), 'Entrada')])
      ..ponerPorDonde('/m/a.mp3', const Duration(minutes: 1), const Duration(minutes: 4))
      ..ponerPorDonde('/m/b.mp3', const Duration(seconds: 5), const Duration(minutes: 4))
      ..ponerPorDonde('/m/c.mp3', const Duration(seconds: 235), const Duration(minutes: 4));
    expect([for (final x in a.marcadores('/m/a.mp3')) x.nombre], ['Entrada', 'Coda']);
    expect((a.porDonde('/m/a.mp3'), a.porDonde('/m/b.mp3'), a.porDonde('/m/c.mp3')), (const Duration(minutes: 1), null, null));
  });

  test('lo que llevan escrito los audios', () async {
    List<int> trozo(String id, List<int> d) => [...id.codeUnits, 0, 0, 0, d.length, 0, 0, ...d];
    final cuerpo = [
      ...trozo('TIT2', [1, 0xff, 0xfe, 0x4a, 0, 0x6f, 0, 0x74, 0, 0x61, 0]),
      ...trozo('XXXX', [0, 1, 2]),
      ...trozo('TPE1', [3, ...'Peña'.runes.expand((r) => r == 0xf1 ? [0xc3, 0xb1] : [r])]),
      ...trozo('TCON', [0, ...'(17)Folk'.codeUnits]),
    ];
    final mp3 = Uint8List.fromList([...'ID3'.codeUnits, 3, 0, 0, 0, 0, cuerpo.length >> 7, cuerpo.length & 127, ...cuerpo, 0xff, 0xfb]);
    expect(leerDatos(mp3), {'Título': 'Jota', 'Intérprete': 'Peña', 'Estilo': 'Folk'});
    List<int> n(int v) => [v & 255, v >> 8 & 255, 0, 0];
    List<int> c(String x) => [...n(x.length), ...x.codeUnits];
    final com = [...c('yo'), ...n(3), ...c('TITLE=Vals'), ...c('artist=Ana'), ...c('ARTIST=Luis')];
    final flac = Uint8List.fromList([...'fLaC'.codeUnits, 0, 0, 0, 2, 9, 9, 0x84, 0, 0, com.length, ...com]);
    expect(leerDatos(flac), {'Título': 'Vals', 'Intérprete': 'Ana, Luis'});
    final opus = [...'OpusTags'.codeUnits, ...com];
    final ogg = Uint8List.fromList([for (final d in [[1, 2, 3], opus]) ...[...'OggS'.codeUnits, ...List.filled(22, 0), 1, d.length, ...d]]);
    expect(leerDatos(ogg), {'Título': 'Vals', 'Intérprete': 'Ana, Luis'});
    // A medias o de otra cosa: nada, pero sin romperse.
    for (final b in [mp3, flac, ogg]) {
      for (var i = 0; i < b.length; i++) {
        leerDatos(Uint8List.sublistView(b, 0, i));
      }
    }
    final viejo = File('${datos.path}/v.mp3')..writeAsBytesSync([...List.filled(300, 7), ...'TAG'.codeUnits, ...'Polca'.codeUnits, ...List.filled(120, 0)]);
    expect(await datosDentro(viejo.path), {'Título': 'Polca'});
  });

  Future<void> un(WidgetTester t, [int ms = 400]) async {
    for (var i = 0; i < ms ~/ 50; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> abrir(WidgetTester t, Ajustes a, Size z, Conmigo f) async {
    await poner(t, f, a, z, datos: datos);
    for (final x in ['Grabar', 'Reproductor', 'Elegir la carpeta', 'Vals 3-1-2027']) {
      await t.tap(find.text(x));
      await esperar(t);
    }
  }

  testWidgets('apagar solo: cuenta lo que suena, baja el volumen y se para', (t) async {
    final a = Ajustes()..alFinal = AlFinal.lista;
    await abrir(t, a, const Size(411, 850), Conmigo());
    await t.tap(find.byTooltip('Más opciones'));
    await un(t);
    await t.tap(find.text('Reproducción'));
    await un(t);
    await t.tap(find.text('Apagar solo…'));
    await un(t);
    await foto(t, 'mas-apagar');
    expect(malCortados(t), isEmpty);
    await t.tap(find.text('15 min'));
    await un(t);
    expect(find.text('En 15 min'), findsOneWidget);
    await t.tap(find.text('Cerrar'));
    await un(t);
    await t.pump(const Duration(minutes: 14, seconds: 50));
    expect((m.suena, m.c.volumen), (true, 1.0));
    await un(t, 6000);
    expect(m.suena, isTrue);
    expect(m.c.volumen, lessThan(0.8));
    await un(t, 9000);
    expect((m.suena, m.c.volumen), (false, 1.0));
    // Al acabar este, aunque siga la lista. Y solo esa vez.
    await t.tap(find.byTooltip('Escuchar'));
    await un(t, 100);
    await t.tap(find.byTooltip('Más opciones'));
    await un(t);
    await t.tap(find.text('Apagar solo…'));
    await un(t);
    await t.tap(find.text('Al acabar este').last);
    await un(t);
    await t.tap(find.text('Cerrar'));
    await un(t);
    m.corre(const Duration(minutes: 9));
    await un(t);
    expect((m.suena, m.ruta), (false, '/copia/v.mp3'));
    await t.tap(find.byTooltip('Escuchar'));
    await un(t, 100);
    m.corre(const Duration(minutes: 9));
    await un(t);
    expect((m.suena, m.ruta), (true, '/copia/e.wav'));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('los marcadores, el orden al azar y seguir por donde iba', (t) async {
    final a = Ajustes(), f = Conmigo();
    await abrir(t, a, const Size(411, 850), f);
    final id = f.hay.first.id;
    m.va = const Duration(seconds: 75);
    await un(t);
    await t.tap(find.byTooltip('Más opciones'));
    await un(t);
    await t.tap(find.text('Reproducción'));
    await un(t);
    await t.tap(find.text('Marcadores…'));
    await un(t);
    await t.tap(find.textContaining('Marcar aquí'));
    await un(t);
    m.va = const Duration(seconds: 20);
    await un(t);
    await t.tap(find.textContaining('Marcar aquí'));
    await un(t);
    expect([for (final x in a.marcadores(id)) x.nombre], ['Marca 2', 'Marca 1']);
    await t.tap(find.byTooltip('Cambiar el nombre de Marca 1'));
    await un(t);
    await t.enterText(find.byType(TextField), 'Solo de clarinete');
    await t.tap(find.text('Guardar'));
    await un(t);
    await foto(t, 'mas-marcadores');
    await t.tap(find.text('Solo de clarinete'));
    await un(t, 100);
    expect(m.va.inSeconds, 75);
    // Quitar pregunta antes.
    await t.tap(find.byTooltip('Quitar Marca 2'));
    await un(t);
    await t.tap(find.text('Cancelar'));
    await un(t);
    expect(a.marcadores(id).length, 2);
    await t.tap(find.byTooltip('Quitar Marca 2'));
    await un(t);
    await t.tap(find.text('Quitar'));
    await un(t);
    expect(a.marcadores(id).single.nombre, 'Solo de clarinete');
    await t.tap(find.text('Cerrar').last);
    await un(t);
    await t.tap(find.text('La lista, en cualquier orden'));
    await t.tap(find.text('Seguir cada audio por donde lo dejé'));
    await un(t);
    expect((a.alAzar, a.seguirAudio, a.alFinal), (true, true, AlFinal.lista));
    await t.tap(find.text('Cerrar'));
    await un(t);
    await foto(t, 'mas-onda');
    // Una vuelta entera sin repetir ninguno, y hacia atrás por el mismo camino.
    final n = f.hay.where((e) => esAudio(e.nombre)).length, van = <String>[m.ruta!];
    while (van.length < n) {
      await t.tap(find.byTooltip('Siguiente'));
      await un(t);
      van.add(m.ruta!);
    }
    expect(van.toSet().length, n);
    m.va = Duration.zero;
    await un(t);
    await t.tap(find.byTooltip('Anterior'));
    await un(t);
    expect(m.ruta, van[n - 2]);
    // El primero se quedó a medias: sigue por ahí.
    for (var i = 0; i < n && m.ruta != van.first; i++) {
      m.va = Duration.zero;
      await un(t);
      await t.tap(find.byTooltip('Anterior'));
      await un(t);
    }
    expect((m.ruta, m.va.inSeconds), (van.first, 75));
    // Acabada la vuelta, empieza otra.
    while (m.ruta != van.last) {
      await t.tap(find.byTooltip('Siguiente'));
      await un(t);
    }
    m.corre(const Duration(minutes: 9));
    await un(t);
    expect((m.suena, m.ruta == van.last), (true, false));
    await t.pumpWidget(const SizedBox());
  });

  for (final (n, z, letra) in const [
    ('movil', Size(411, 850), 1.0),
    ('chico', Size(320, 568), 1.0),
    ('tumbado', Size(860, 387), 1.0),
    ('tumbadito', Size(568, 320), 1.0),
    ('grande', Size(360, 780), 1.6),
    ('tableta', Size(1280, 752), 1.0),
    ('tabletapie', Size(800, 1232), 1.0),
  ]) {
    testWidgets('«Más» cabe entero: $n', (t) async {
      enNegrita(t);
      t.platformDispatcher.textScaleFactorTestValue = letra;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final a = Ajustes(), f = Conmigo();
      await abrir(t, a, z, f);
      Future<void> mira(String x) async {
        await un(t);
        await foto(t, 'mas-$x-$n');
        expect(malCortados(t, menos: {'Vals', 'Ensayo'}), isEmpty);
        expect(escondido(t), 0);
      }

      await t.tap(find.byTooltip('Más opciones'));
      await un(t);
      await t.tap(find.text('Sonido'));
      await mira('sonido');
      final alto = t.getSize(find.byType(Dialog)).height;
      await t.tap(find.text('Ecualizador…'));
      await un(t);
      await t.tap(find.text('Preparados'));
      await mira('preparados');
      await t.tap(find.text('Rock'));
      await un(t);
      expect((a.efectos.ecualiza, m.efecto), (true, a.efectos));
      await t.tapAt(t.getCenter(find.bySemanticsLabel('1 kHz')));
      await un(t, 100);
      await t.tap(find.bySemanticsLabel('1 kHz: más'));
      await mira('ecualizador');
      expect((m.efecto.bandas[4], find.text('A mi gusto').evaluate().isNotEmpty), (-2, true));
      // Arrastrando una columna.
      await t.dragFrom(t.getCenter(find.bySemanticsLabel('60 Hz')), const Offset(0, -300));
      await un(t, 100);
      expect(m.efecto.bandas[0], 20);
      await t.tap(find.text('Cerrar').last);
      await un(t);
      await t.tap(find.text('Canales'));
      await mira('canales');
      await t.tap(find.text('Mono'));
      await un(t);
      await t.tap(find.bySemanticsLabel('Balance: menos'));
      await t.tap(find.bySemanticsLabel('Eco de sala: más'));
      await t.tap(find.text('Igualar el volumen de todos los audios'));
      await mira('sonido-puesto');
      expect((m.efecto.canales, m.efecto.balance, m.efecto.sala, m.efecto.iguala), (Canales.mono, -0.05, 0.05, true));
      for (final x in ['Reproducción', 'Archivo']) {
        await t.tap(find.text(x));
        await mira(x);
        expect(t.getSize(find.byType(Dialog)).height, alto);
      }
      await t.tap(find.text('Datos del archivo…'));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await mira('datos');
      await t.tap(find.text('Cerrar').last);
      await un(t);
      await t.tap(find.text('Sonido'));
      await un(t);
      await t.tap(find.text('Sonido normal'));
      await un(t);
      expect(m.efecto, const Efectos());
      await t.pumpWidget(const SizedBox());
    });
  }

  test('con el motor de verdad: se guarda con los efectos', () async {
    final de = '${datos.path}/a.wav', a = '${datos.path}/b.wav';
    File(de).writeAsBytesSync(wav(44100, (i, l) => l == 0 ? 0.2 * math.sin(2 * math.pi * 1000 * i / 44100) : 0, 44100));
    final motor = MotorTocar.nativo();
    Future<(double, double)> fuerte(Efectos? e) async {
      await motor.guardar(de, a, const ComoTocar(), efectos: e);
      final b = File(a).readAsBytesSync();
      double pico(int l) {
        var p = 0;
        for (var i = 44 + 6 * 10000 + 3 * l; i + 3 <= b.length; i += 6) {
          p = math.max(p, (b[i] | b[i + 1] << 8 | b[i + 2] << 16).toSigned(24).abs());
        }
        return p / 8388608;
      }

      return (pico(0), pico(1));
    }

    final n = await fuerte(null), s = await fuerte(const Efectos().banda(4, 6)), c = await fuerte(const Efectos().con(canales: Canales.izquierdo));
    expect([n.$1, n.$2, s.$1, c.$2], [closeTo(0.2, 0.002), 0, closeTo(0.4, 0.005), closeTo(0.2, 0.002)]);
  }, skip: Platform.environment['SONIDO_LIB'] == null);
}
