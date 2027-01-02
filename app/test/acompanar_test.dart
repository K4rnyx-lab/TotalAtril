// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:totalatril/acompanar.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/barra.dart';
import 'package:totalatril/grabacion.dart';
import 'package:totalatril/sonido.dart';
import 'package:totalatril/tocar.dart';

import 'cabe.dart';
import 'fuentes_de_prueba.dart';
import 'grabadora_test.dart' show Conmigo, MotorFalso;
import 'inicio_test.dart' show esperar, foto, poner;
import 'musica_test.dart' show SonidoFalso;
import 'reproductor_test.dart' show TocarFalso;

class ParFalso extends MotorPar {
  Salida sale = const Salida(TipoSalida.cable);
  int dados = 0, mide = 187, oido = 0;
  bool suena = false, falla = false;
  double oigo = 0;
  (int, double, int, Duration?)? entrada;
  (double, double, int)? mezclado;

  @override
  Future<Salida> salida() async => sale;
  @override
  Future<void> empezar(String fondo, {required int golpes, required double cada, required int compas, Duration? hasta}) async {
    if (falla) throw const FormatException('No se puede escribir en la memoria del aparato.');
    File(fondo).writeAsStringSync('x');
    entrada = (golpes, cada, compas, hasta);
    dados = 0;
    suena = true;
  }

  @override
  int golpe() => dados;
  @override
  Cuadre? cuadre(int hz) => (p0: 0, p1: 1, musica: 4800, falta: false);
  @override
  Future<Cuadre?> parar(int hz) async {
    suena = false;
    return cuadre(hz);
  }

  @override
  void mezcla(double mia, double fondo, int retraso) => mezclado = (mia, fondo, retraso);
  @override
  void oirme(double volumen) => oigo = volumen;
  @override
  Future<int?> medir(String toma, Cuadre c, int n, double cada) async => mide < 0 ? null : mide;
  @override
  (int, int)? pulso(String midi, Duration en) => (72, 3);
}

Uint8List wav(Float64List x, int hz) {
  final b = ByteData(44 + x.length * 4);
  void letras(int en, String s) {
    for (final (i, c) in s.codeUnits.indexed) {
      b.setUint8(en + i, c);
    }
  }

  letras(0, 'RIFF');
  letras(8, 'WAVEfmt ');
  letras(36, 'data');
  for (final (en, v) in [(4, 36 + x.length * 4), (16, 16), (24, hz), (28, hz * 4), (40, x.length * 4)]) {
    b.setUint32(en, v, Endian.little);
  }
  for (final (en, v) in [(20, 1), (22, 2), (32, 4), (34, 16)]) {
    b.setUint16(en, v, Endian.little);
  }
  for (var i = 0; i < x.length; i++) {
    final v = (x[i].clamp(-1, 1) * 32767).round();
    b
      ..setInt16(44 + i * 4, v, Endian.little)
      ..setInt16(46 + i * 4, v, Endian.little);
  }
  return b.buffer.asUint8List();
}

void main() {
  setUpAll(cargarFuentes);
  late MotorFalso m;
  late TocarFalso tocar;
  late ParFalso par;
  late Directory datos;
  setUp(() {
    MotorGrabar.actual = m = MotorFalso();
    MotorTocar.actual = tocar = TocarFalso();
    MotorPar.actual = par = ParFalso();
    Sonido.actual = SonidoFalso();
    datos = Directory.systemTemp.createTempSync('acompanar');
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('totalatril/audio'), (l) async => null);
  });
  tearDown(() => datos.deleteSync(recursive: true));

  Future<void> medio(WidgetTester t, int n) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> elegir(WidgetTester t, String n) async {
    await t.tap(find.text('Ninguno: solo tu instrumento'));
    await esperar(t);
    await t.tap(find.text(n));
    await esperar(t);
  }

  test('lo elegido y la toma se guardan y se leen', () {
    const c = ComoAcompanar(compases: 2, bpm: 88, tiempos: 3, de: Duration(seconds: 4), a: Duration(seconds: 20));
    expect(ComoAcompanar.leer(c.json), c);
    expect(ComoAcompanar.leer({'compases': 9, 'bpm': 9999, 'de': 50, 'a': 3}), const ComoAcompanar(bpm: 300));
    expect(c.cada(0.5), closeTo(60000 / 44, 0.001));
    final toma = '${datos.path}/t.wav';
    expect(TomaCon.leer(toma), isNull);
    File(TomaCon.rutaFondo(toma)).writeAsStringSync('x');
    TomaCon(toma: toma, nombre: 'Base.mp3', hz: 48000, cuadre: (p0: 100, p1: 0.5, musica: 48100, falta: true), retraso: 90, mia: 1.2, fondo: 0.4).guardar();
    final l = TomaCon.leer(toma)!;
    expect((l.nombre, l.retraso, l.mia, l.fondo, l.cuadre.falta), ('Base.mp3', 90, 1.2, 0.4, true));
    expect(l.sobra, const Duration(milliseconds: 2000 + 90 - 150));
    expect(l.mezcla, 'mezcla:$toma\n$toma.fondo\n100.0 0.5 48100.0 90 1.2 0.4');
    expect(l.sola, endsWith(' 90 1.0 0.0'));
    File('$toma.json').writeAsStringSync('{"nombre"');
    expect(TomaCon.leer(toma), isNull);
  });

  // Con el motor de verdad: un micrófono de mentira que oye lo que suena 120 ms más tarde.
  test('mide el retraso y cuadra', () async {
    final lib = DynamicLibrary.open(Platform.environment['SONIDO_LIB']!);
    final abrir = lib.lookupFunction<Int64 Function(Pointer<Utf8>, Int32), int Function(Pointer<Utf8>, int)>('atril_tocar_abrir');
    final sacar = lib.lookupFunction<Int32 Function(Pointer<Float>, Int32), int Function(Pointer<Float>, int)>('atril_tocar_sacar');
    final probar = lib.lookupFunction<Void Function(Pointer<Float>, Int32), void Function(Pointer<Float>, int)>('atril_grabar_probar');
    final g = MotorGrabar.nativo(), s = MotorTocar.nativo(), p = MotorPar.nativo(), toma = '${datos.path}/t.wav';
    const hz = 48000, trozo = 480, tarde = 12;
    final sale = calloc<Float>(trozo * 2), entra = calloc<Float>(trozo);
    Future<Cuadre> grabar(String que, int golpes, double cada, int centesimas) async {
      using((z) => expect(abrir(que.toNativeUtf8(allocator: z), 0), greaterThan(0)));
      s.como(const ComoTocar());
      g.abrir(1, hz, -2);
      g.empezar(toma, 16);
      await p.empezar(TomaCon.rutaFondo(toma), golpes: golpes, cada: cada, compas: 4);
      final cola = [for (var i = 0; i < tarde; i++) Float32List(trozo)], reloj = Stopwatch()..start();
      for (var k = 0; k < centesimas; k++) {
        final n = sacar(sale, trozo), x = Float32List(trozo);
        for (var i = 0; i < n; i++) {
          x[i] = sale[2 * i] * 0.8;
        }
        cola.add(x);
        entra.asTypedList(trozo).setAll(0, cola.removeAt(0));
        probar(entra, trozo);
        final falta = (k + 1) * 10 - reloj.elapsedMilliseconds;
        if (falta > 0) await Future<void>.delayed(Duration(milliseconds: falta));
      }
      final c = await p.parar(hz);
      await g.parar();
      g.cerrar();
      s.cerrar();
      return c!;
    }

    final c = await grabar('silencio:', 4, 400, 260);
    final ms = (await p.medir(toma, c, 4, 400))!;
    expect(ms, closeTo(120, 15));

    final x = Float64List(hz * 2);
    for (var i = 0; i < 6; i++) {
      for (var k = 0; k < 4000; k++) {
        x[(0.3 * i * hz).round() + 960 + k] = 0.5 * math.exp(-k / 800) * math.sin(2 * math.pi * (400 + 70 * i) * k / hz);
      }
    }
    File('${datos.path}/m.wav').writeAsBytesSync(wav(x, hz));
    final c2 = await grabar('${datos.path}/m.wav', 2, 300, 300);
    final t = TomaCon(toma: toma, nombre: 'm', hz: hz, cuadre: c2, retraso: ms);
    Future<double> principio(double mia, double fondo) async {
      t
        ..mia = mia
        ..fondo = fondo;
      final f = '${datos.path}/s.wav';
      await s.guardar(t.mezcla, f, const ComoTocar());
      final b = ByteData.sublistView(File(f).readAsBytesSync());
      for (var i = 44; i + 6 <= b.lengthInBytes; i += 6) {
        if (b.getInt16(i + 1, Endian.little).abs() > 1600) return (i - 44) / 6 * 1000 / hz;
      }
      return -1;
    }

    final uno = await principio(1, 0), otro = await principio(0, 1);
    expect(uno, greaterThan(100));
    expect((uno - otro).abs(), lessThan(15), reason: 'la toma empieza en $uno ms y la música en $otro');
    calloc
      ..free(sale)
      ..free(entra);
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
      final a = Ajustes()..grabaciones = const Ubicacion(Conmigo.usb2, 'Musica', carpeta: true);
      void cabe() {
        expect(malCortados(t), isEmpty);
        expect(escondido(t), 0);
      }

      await poner(t, Conmigo(), a, tam, datos: datos);
      await t.tap(find.text('Grabar'));
      await esperar(t);
      await elegir(t, 'Vals 3-1-2027.mp3');
      await foto(t, 'ac-$n-musica');
      cabe();
      for (final x in ['Entrada', 'Volúmenes']) {
        await t.tap(find.text(x));
        await esperar(t);
        await foto(t, 'ac-$n-${x == 'Entrada' ? 'entrada' : 'volumenes'}');
        cabe();
      }
      await t.tap(find.text('Cerrar'));
      await esperar(t);
      await foto(t, 'ac-$n-lista');
      cabe();
      await t.tap(find.byTooltip('Grabar').last);
      await medio(t, 10);
      await foto(t, 'ac-$n-grabando');
      cabe();
      par.dados = 4;
      await medio(t, 30);
      await t.tap(find.byTooltip('Parar'));
      await esperar(t);
      await foto(t, 'ac-$n-toma');
      cabe();
      await t.tap(find.byTooltip('Guardar'));
      await esperar(t);
      await foto(t, 'ac-$n-guardar');
    });
  }

  testWidgets('elegir, entrada, grabar, mezclar y guardar las dos', (t) async {
    final a = Ajustes()..grabaciones = const Ubicacion(Conmigo.usb2, 'Musica', carpeta: true), f = Conmigo();
    await poner(t, f, a, const Size(411, 914), datos: datos);
    await t.tap(find.text('Grabar'));
    await esperar(t);
    await elegir(t, 'Vals 3-1-2027.mp3');
    final id = f.hay.first.id;
    await t.tap(find.text('Entrada'));
    await esperar(t);
    await t.tap(find.widgetWithText(ChoiceChip, '2').first);
    await esperar(t);
    expect((a.acompanar(id)!.compases, a.acompanar(id)!.tiempos), (2, 4));
    await t.tap(find.text('Música'));
    await esperar(t);
    a.ponerComoTocar(id, const ComoTocar(velocidad: 0.5, semitonos: -2, a: Duration(seconds: 1), b: Duration(seconds: 9)));
    await t.tap(find.text('Un trozo'));
    await esperar(t);
    a.ponerAcompanar(id, a.acompanar(id)!.entre(const Duration(seconds: 10), const Duration(seconds: 40)));
    await t.tap(find.text('Volúmenes'));
    await esperar(t);
    // Oírse: el micrófono se abre otra vez, deprisa.
    a.oirme = 0.5;
    await t.tap(find.text('Probar nivel'));
    await esperar(t);
    expect((par.oigo, tocar.suena, tocar.c.velocidad, tocar.c.semitonos, tocar.c.repiteTrozo), (0.5, true, 0.5, -2, false));
    expect(m.graba, isFalse);
    await t.tap(find.text('Parar').last);
    await esperar(t);
    expect(tocar.ruta, isNull);
    // El retraso, con esa salida.
    await t.tap(find.text('Medir retraso'));
    await esperar(t);
    await t.tap(find.text('Medir'));
    await medio(t, 170);
    expect(a.retraso('cable +'), 187);
    expect(find.textContaining('187 milésimas'), findsWidgets);
    expect(datos.listSync(recursive: true).whereType<File>(), isEmpty);
    await t.tap(find.text('Cerrar'));
    await esperar(t);
    await t.tap(find.byTooltip('Grabar').last);
    await medio(t, 10);
    expect(par.entrada, (8, 1200.0, 4, const Duration(seconds: 40)));
    expect(tocar.va, const Duration(seconds: 10));
    expect(find.text('ENTRADA: 8'), findsOneWidget);
    par.dados = 6;
    await medio(t, 2);
    expect(find.text('ENTRADA: 2'), findsOneWidget);
    // En pausa se descuadraría.
    await t.tap(find.byTooltip('Pausa'));
    await medio(t, 2);
    expect(m.para, isFalse);
    par.dados = 8;
    await medio(t, 20);
    expect(find.text('GRABANDO'), findsOneWidget);
    // Se acaba la música: un poco después, se para solo.
    tocar.fin = true;
    await medio(t, 10);
    expect(m.graba, isTrue);
    await medio(t, 30);
    await esperar(t);
    expect((m.graba, par.suena), (false, false));
    expect(find.text('SIN GUARDAR'), findsOneWidget);
    // Se oyen las dos, y se mezclan mientras suenan.
    await t.tap(find.byTooltip('Escuchar'));
    await esperar(t);
    expect(tocar.ruta, allOf(startsWith('mezcla:'), endsWith(' 187 1.0 1.0')));
    final barras = t.widgetList<Barra>(find.byType(Barra)).toList();
    barras[1].alCambiar!(0.6);
    barras[2].alCambiar!(150);
    barras[2].alSoltar!(150);
    await esperar(t);
    expect(par.mezclado, (1.0, 0.6, 150));
    expect(a.retraso('cable +'), 150);
    // Si la aplicación se cierra, sigue estando todo.
    final g = Grabadora(datos)..recuperar();
    expect((g.con!.fondo, g.con!.retraso, g.con!.nombre), (0.6, 150, 'Vals 3-1-2027.mp3'));
    await t.tap(find.byTooltip('Guardar'));
    await esperar(t);
    await t.tap(find.text('Las dos'));
    await esperar(t);
    await t.enterText(find.byType(TextField), 'dúo');
    await t.runAsync(() async {
      await t.tap(find.widgetWithText(FilledButton, 'Guardar'));
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await t.pump(const Duration(milliseconds: 100));
      }
    });
    await esperar(t);
    expect(f.hay.map((e) => e.nombre), containsAll(['Dúo.mp3', 'Dúo (solo la toma).mp3']));
    expect(tocar.guardado!.$1, endsWith(' 150 1.0 0.0'));
    expect(datos.listSync(recursive: true).whereType<File>().where((x) => x.path.contains('grabaciones')), isEmpty);
  });

  testWidgets('sin auriculares avisa, si falla no deja nada y desde el reproductor', (t) async {
    final a = Ajustes()..grabaciones = const Ubicacion(Conmigo.usb2, 'Musica', carpeta: true);
    await poner(t, Conmigo(), a, const Size(411, 914), datos: datos);
    await t.tap(find.text('Grabar'));
    await esperar(t);
    await t.tap(find.text('Reproductor'));
    await esperar(t);
    await t.tap(find.byTooltip('Opciones de Vals 3-1-2027.mp3'));
    await esperar(t);
    await t.tap(find.text('Grabarme tocando con él…'));
    await esperar(t);
    expect(find.text('Vals 3-1-2027'), findsOneWidget);
    par.sale = const Salida(TipoSalida.altavoz);
    await t.tap(find.byTooltip('Grabar').last);
    await esperar(t);
    expect(find.text('No hay auriculares'), findsOneWidget);
    await foto(t, 'ac-sin-auriculares');
    await t.tap(find.text('Cancelar'));
    await esperar(t);
    expect(m.graba, isFalse);
    par.falla = true;
    await t.tap(find.byTooltip('Grabar').last);
    await esperar(t);
    await t.tap(find.text('Grabar así'));
    await esperar(t);
    expect(find.textContaining('No se puede grabar'), findsOneWidget);
    expect(m.graba, isFalse);
    expect(datos.listSync(recursive: true).whereType<File>(), isEmpty);
  });
}
