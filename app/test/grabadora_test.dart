// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/archivos.dart';
import 'package:totalatril/grabacion.dart';
import 'package:totalatril/grabadora_ui.dart';
import 'package:totalatril/sonido.dart';

import 'cabe.dart';
import 'inicio_test.dart' show Falsos, esperar, foto, poner;
import 'musica_test.dart' show SonidoFalso;

class MotorFalso extends MotorGrabar {
  bool da = true, abierto = false, graba = false, para = false, segundo = false;
  int canales = 0, hz = 0, micro = -9, marcos = 0, fallo = 0, veces = 0;
  double g = 1;
  bool cortado = false;
  String? ruta;
  (String, String, String)? convertido;

  @override
  Future<bool> permiso() async => da;
  @override
  Future<List<Microfono>> microfonos() async => const [Microfono(7, 'El de este aparato'), Microfono(9, 'USB: Zoom H1n')];
  @override
  void abrir(int canales, int hz, int microfono) {
    abierto = true;
    veces++;
    this.canales = canales;
    this.hz = hz;
    micro = microfono;
    cortado = false;
  }

  @override
  void ganancia(double g) => this.g = g;
  @override
  void empezar(String ruta, int bits) {
    this.ruta = ruta;
    File(ruta).writeAsStringSync('x');
    graba = true;
    marcos = fallo = 0;
  }

  @override
  void pausa(bool si) => para = si;
  @override
  Future<void> parar() async => graba = para = false;
  @override
  void cerrar() => abierto = false;
  @override
  EstadoGrabar estado() {
    if (graba && !para) marcos += hz ~/ 20;
    return EstadoGrabar(izquierda: 0.35, derecha: 0.2, marcos: marcos, fallo: fallo, cortado: cortado);
  }

  @override
  Duration? dura(String ruta) => Duration(milliseconds: hz == 0 ? 65000 : marcos * 1000 ~/ hz);
  @override
  Future<void> convertir(String de, String a, ComoGrabar c, {void Function(double)? van, bool Function()? dejar}) async {
    convertido = (de, a, c.texto);
  }

  @override
  Future<int?> libre(String carpeta) async => 5000000000;
  @override
  int get tope => 4000000000;
  @override
  Future<void> segundoPlano(bool si) async => segundo = si;
}

/// Con carpeta de grabaciones, sin tocar el disco.
class Conmigo extends Falsos {
  final hay = <Elemento>[
    Elemento('$usb2/v.mp3', 'Vals 3-1-2027.mp3', tamano: 3400000, fecha: DateTime(2027, 1, 3)),
    Elemento('$usb2/e.wav', 'Ensayo (original).wav', tamano: 88000000, fecha: DateTime(2026, 12, 30)),
    const Elemento('$usb2/n.txt', 'Notas.txt'),
  ];
  static const usb2 = 'content://com.android.externalstorage.documents/tree/primary%3AMusica';
  final compartidos = <String>[], borrados = <String>[];

  @override
  Future<Elemento?> elegirCarpeta({String? desde, Unidad? unidad, bool escribir = false}) async {
    expect(escribir, isTrue);
    return const Elemento(usb2, 'Musica', carpeta: true);
  }

  @override
  Future<List<Elemento>> listar(String carpeta) async => [...hay];
  @override
  Future<String> preparar(String id) async => '/copia/${id.split('/').last}';
  @override
  bool get puedeCompartir => true;
  @override
  Future<void> enviar(List<String> rutas) async => compartidos.addAll(rutas);
  @override
  Future<void> borrar(String id) async {
    borrados.add(id);
    hay.removeWhere((e) => e.id == id);
  }

  @override
  Future<Elemento> guardarEn(String ruta, String carpeta, String nombre) async {
    final e = Elemento('$carpeta/$nombre', nombre, fecha: DateTime(2027, 2));
    hay.add(e);
    return e;
  }
}

void main() {
  setUpAll(() async {
    if (Platform.environment['FUENTES'] case final f?) {
      for (final (n, a) in [
        ('Roboto', '$f/Roboto-Regular.ttf'),
        ('MaterialIcons', '$f/MaterialIcons-Regular.otf'),
        ('TA normal', 'assets/fuentes/normal-R.ttf'),
      ]) {
        await (FontLoader(n)..addFont(Future.value(ByteData.sublistView(File(a).readAsBytesSync())))).load();
      }
    }
  });

  late MotorFalso m;
  late Directory datos;
  final oido = <String>[];
  setUp(() {
    MotorGrabar.actual = m = MotorFalso();
    Sonido.actual = SonidoFalso();
    datos = Directory.systemTemp.createTempSync('grabadora');
    oido.clear();
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('totalatril/audio'), (l) async {
      oido.add(l.method);
      return switch (l.method) { 'oir' => 65000, 'oirEstado' => [12000, 1], _ => null };
    });
  });
  tearDown(() => datos.deleteSync(recursive: true));

  test('la calidad: preparados, lo que ocupa y lo guardado', () {
    expect(const ComoGrabar().texto, 'MP3 variable V2');
    expect(const ComoGrabar().preparado, 'Buena calidad');
    expect(ComoGrabar.compartir.preparado, 'Para compartir');
    expect(const ComoGrabar().con(ganancia: 12, guardarOriginal: true).como(ComoGrabar.sinPerdida).json,
        ComoGrabar.sinPerdida.con(ganancia: 12, guardarOriginal: true).json);
    final c = const ComoGrabar().con(formato: FormatoAudio.opus, kbpsOpus: 96, variable: false);
    expect((c.texto, c.preparado, c.bitsOriginal), ('Opus 96 kbps', null, 16));
    expect(ComoGrabar.leer(c.json).json, c.json);
    expect(ComoGrabar.leer({'kbps': 77, 'formato': 'x', 'hz': 3}).json, const ComoGrabar().json);
    expect(duracion(const Duration(seconds: 3725)), '1:02:05');
    expect(cabe(const Duration(hours: 6, minutes: 20)), 'unas 6 horas');
  });

  // Con el motor de verdad, si está: SONIDO_LIB.
  test('convierte de verdad', () async {
    final d = datos.path, hz = 44100, n = hz * 3;
    final b = ByteData(44 + n * 4);
    for (final (i, c) in 'RIFF....WAVEfmt '.codeUnits.indexed) {
      b.setUint8(i, c);
    }
    b
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, 2, Endian.little)
      ..setUint32(24, hz, Endian.little)
      ..setUint32(28, hz * 4, Endian.little)
      ..setUint16(32, 4, Endian.little)
      ..setUint16(34, 16, Endian.little);
    for (final (i, c) in 'data'.codeUnits.indexed) {
      b.setUint8(36 + i, c);
    }
    b.setUint32(40, n * 4, Endian.little);
    for (var i = 0; i < n; i++) {
      final v = (9000 * math.sin(2 * math.pi * 440 * i / hz)).round();
      b
        ..setInt16(44 + i * 4, v, Endian.little)
        ..setInt16(46 + i * 4, v, Endian.little);
    }
    File('$d/o.wav').writeAsBytesSync(b.buffer.asUint8List());
    final v = MotorGrabar.nativo();
    expect(v.dura('$d/o.wav'), const Duration(seconds: 3));
    final tam = <String, int>{};
    for (final (x, c) in [
      ('mp3', const ComoGrabar()),
      ('opus', const ComoGrabar(formato: FormatoAudio.opus)),
      ('flac', ComoGrabar.sinPerdida),
      ('wav', const ComoGrabar(formato: FormatoAudio.wav, bits: 16)),
    ]) {
      await v.convertir('$d/o.wav', '$d/s.$x', c);
      final r = File('$d/s.$x').readAsBytesSync();
      tam[x] = r.length;
      expect(String.fromCharCodes(r.take(4)), {'opus': 'OggS', 'flac': 'fLaC', 'wav': 'RIFF'}[x] ?? startsWith('\u00ff'));
    }
    // Los dos lados son iguales: en automático queda en mono.
    expect(tam['wav'], 44 + n * 2);
    expect(tam['mp3']!, lessThan(tam['wav']! ~/ 3));
    await expectLater(v.convertir('$d/o.wav', '$d/x.mp3', const ComoGrabar(), dejar: () => true), anyOf(completes, throwsA(isA<Dejado>())));
    await expectLater(v.convertir('$d/nada.wav', '$d/x.mp3', const ComoGrabar()), throwsFormatException);
  }, skip: Platform.environment['SONIDO_LIB'] == null);

  for (final (n, tam, letra) in const [
    ('movil', Size(411, 914), 1.0),
    ('chico', Size(320, 568), 1.0),
    ('tumbado', Size(568, 320), 1.0),
    ('grande', Size(360, 780), 1.6),
    ('tableta', Size(1280, 752), 1.0),
    ('tabletapie', Size(800, 1232), 1.0),
  ]) {
    testWidgets('todo cabe: $n', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = letra;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      if (n == 'movil') enNegrita(t);
      final a = Ajustes();
      await poner(t, Conmigo(), a, tam, datos: datos);
      await t.tap(find.text('Grabar'));
      await esperar(t);
      expect(m.abierto, isTrue);
      await foto(t, 'gr-$n');
      expect(malCortados(t, menos: {'Elegir la carpeta'}), isEmpty);
      expect(escondido(t), 0);
      a.vistaGrabar = VistaGrabar.luces;
      await t.tap(find.byTooltip('Grabar').last);
      for (var i = 0; i < 25; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(m.graba && m.segundo, isTrue);
      await foto(t, 'gr-$n-luces');
      await t.tap(find.byTooltip('Parar'));
      await esperar(t);
      await foto(t, 'gr-$n-toma');
      expect(malCortados(t, menos: {'Elegir la carpeta'}), isEmpty);
      await t.tap(find.text('Calidad'));
      await esperar(t);
      await foto(t, 'gr-$n-calidad');
      expect(malCortados(t), isEmpty);
      expect(escondido(t), 0);
      await t.tap(find.text('Cerrar'));
      await esperar(t);
      await t.tap(find.text('Reproductor'));
      await esperar(t);
      await t.tap(find.text('Elegir la carpeta'));
      await esperar(t);
      await foto(t, 'gr-$n-repro');
      await t.tap(find.text('Grabadora'));
      await esperar(t);
      await t.tap(find.byTooltip('Pantalla completa'));
      await esperar(t);
      await foto(t, 'gr-$n-entera');
      await t.tap(find.byTooltip('Salir de pantalla completa'));
      await esperar(t);
    });
  }

  testWidgets('grabar, pausar, seguir en otra pantalla, guardar, renombrar y eliminar', (t) async {
    final a = Ajustes(), f = Conmigo();
    await poner(t, f, a, const Size(411, 914), datos: datos);
    await t.tap(find.text('Grabar'));
    await esperar(t);
    expect((m.canales, m.hz, m.micro), (2, 48000, -1));
    Future<void> medio(int n) async {
      for (var i = 0; i < n; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    // El micrófono, a mano.
    await t.tap(find.text('Automático'));
    await esperar(t);
    await t.tap(find.text('USB: Zoom H1n'));
    await esperar(t);
    expect(m.micro, 9);
    await t.tap(find.byTooltip('Grabar').last);
    await medio(22);
    expect(find.text('GRABANDO'), findsOneWidget);
    await t.tap(find.byTooltip('Pausa'));
    await medio(4);
    final van = m.marcos;
    await medio(10);
    expect(m.marcos, van);
    expect(find.text('EN PAUSA'), findsOneWidget);
    await t.tap(find.byTooltip('Seguir'));
    await medio(4);
    // En otra pantalla sigue, con su pastilla.
    expect(find.bySemanticsLabel('Parar la grabación'), findsNothing);
    await t.tap(find.byTooltip('Inicio'));
    await esperar(t);
    expect(m.graba && m.abierto, isTrue);
    expect(find.bySemanticsLabel('Parar la grabación'), findsOneWidget);
    await foto(t, 'gr-pastilla');
    await t.tap(find.bySemanticsLabel('Parar la grabación'));
    await esperar(t);
    expect((m.graba, m.abierto, m.segundo), (false, false, false));
    await t.tap(find.text('Guardarla'));
    await esperar(t);
    // Se escucha antes de guardar.
    await t.tap(find.byTooltip('Escuchar'));
    await t.pump();
    expect(oido, contains('oir'));
    await t.tap(find.byTooltip('Guardar'));
    await esperar(t);
    await foto(t, 'gr-guardar');
    await t.enterText(find.byType(TextField), 'ensayo del coro');
    await t.tap(find.text('Guardar también el original sin comprimir'));
    await t.pump();
    await t.runAsync(() async {
      await t.tap(find.widgetWithText(FilledButton, 'Guardar'));
      for (var i = 0; i < 12; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await t.pump(const Duration(milliseconds: 100));
      }
    });
    await esperar(t);
    expect(m.convertido!.$2, endsWith('Ensayo del coro.mp3'));
    expect(f.hay.map((e) => e.nombre), containsAll(['Ensayo del coro.mp3', 'Ensayo del coro (original).wav']));
    expect(datos.listSync(recursive: true).whereType<File>(), isEmpty);
    // Ha pasado a la lista.
    expect(find.text('Ensayo del coro'), findsOneWidget);
    expect(find.text('Notas'), findsNothing);
    await foto(t, 'gr-lista');
    await t.tap(find.byTooltip('Opciones de Vals 3-1-2027.mp3'));
    await esperar(t);
    expect(find.text('Guardar en otro formato…'), findsNothing);
    await foto(t, 'gr-lista-menu');
    await t.tap(find.text('Eliminar…'));
    await esperar(t);
    expect(f.borrados, isEmpty);
    await t.tap(find.text('Eliminar'));
    await esperar(t);
    expect(f.borrados.single, endsWith('v.mp3'));
    expect(find.text('Vals 3-1-2027'), findsNothing);
    await t.tap(find.byTooltip('Opciones de Ensayo (original).wav'));
    await esperar(t);
    expect(find.text('Guardar en otro formato…'), findsOneWidget);
    await t.tap(find.text('Compartir…'));
    await esperar(t);
    expect(f.compartidos.single, '/copia/e.wav');
  });

  testWidgets('sin permiso, con el micrófono desconectado y lo que quedó a medias', (t) async {
    m.da = false;
    await poner(t, Conmigo(), Ajustes(), const Size(411, 914), datos: datos);
    await t.tap(find.text('Grabar'));
    await esperar(t);
    expect(find.textContaining('hace falta permiso'), findsOneWidget);
    m.da = true;
    await t.tap(find.text('Permitir el micrófono'));
    await esperar(t);
    await t.tap(find.byTooltip('Grabar').last);
    await esperar(t);
    m.cortado = true;
    await esperar(t);
    expect(m.graba, isFalse);
    expect(find.textContaining('Lo grabado está a salvo'), findsOneWidget);
    // Eliminarla pregunta antes.
    await t.tap(find.byTooltip('Eliminar'));
    await esperar(t);
    await t.tap(find.text('Cancelar'));
    await esperar(t);
    expect(File(m.ruta!).existsSync(), isTrue);
    // Si la aplicación se cerró de golpe, al volver sigue ahí.
    final g = Grabadora(datos)..recuperar();
    expect(g.toma!.path, m.ruta);
    await t.runAsync(g.quitarToma);
    expect(File(m.ruta!).existsSync(), isFalse);
  });
}
