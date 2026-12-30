// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Metrónomo, afinador, notas y decibelios, con un sonido de mentira.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/afinacion.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/esfera.dart';
import 'package:totalatril/grabacion.dart' show Microfono;
import 'package:totalatril/musica.dart' show EntradaViva;
import 'package:totalatril/metronomo.dart';
import 'package:totalatril/sonido.dart';
import 'package:totalatril/visor.dart';

import 'inicio_test.dart' show Falsos, esperar, foto, hastaVer, lib, poner;

class SonidoFalso extends Sonido {
  bool metro = false, suena = false, oye = false, permiso = true, falla = false;
  double bpm = 0, hz = 0, tono = 440, pico = 0.1;
  List<int> acentos = [];
  int partes = 0, van = 0;
  (int, int, int, int)? ahora;
  (int, int, int) estudiado = (0, 0, 0);
  List<int> vibrado = [];
  bool vibrador = true;

  @override
  void metronomo({required bool si, required double bpm, required List<int> acentos, int partes = 1, int timbre = 0, double volumen = 1}) {
    if (si && falla) throw const FormatException('Sin altavoz.');
    metro = si;
    this.bpm = bpm;
    this.acentos = acentos;
    this.partes = partes;
  }

  @override
  (int, int, int, int)? golpe() => ahora;
  @override
  void estudio({required int entrada, required int suenan, required int callan}) => estudiado = (entrada, suenan, callan);
  @override
  Future<bool> vibrar(int fuerza) async {
    if (vibrador) vibrado.add(fuerza);
    return vibrador;
  }
  @override
  void nota({required bool si, required double hz, int timbre = 1, double volumen = 0.6}) {
    suena = si;
    this.hz = hz;
  }

  @override
  Future<List<Microfono>> microfonos() async => hay;
  List<Microfono> hay = const [];
  int por = -1;
  bool manda = true;
  @override
  Future<int?> escuchar([int microfono = -1]) async {
    por = microfono;
    manda = true;
    oye = permiso;
    return permiso ? 44100 : null;
  }

  @override
  void noEscuchar() => oye = false;
  @override
  (int, Float32List) oido(int n) {
    if (n == 1 && manda) van += 4410;
    return (van, Float32List.fromList([for (var i = 0; i < n; i++) pico * math.sin(2 * math.pi * tono * i / 44100)]));
  }
}

/// Con el botón grande: en pantallas pequeñas hay uno para las cuatro.
Future<void> aMusica(WidgetTester t) async {
  final f = find.byTooltip('Kit musical');
  await t.tap(f.evaluate().isEmpty ? find.byTooltip('Metrónomo') : f);
}

void main() {
  setUpAll(() async {
    if (lib != null) {
      Pdfrx.pdfiumModulePath = lib;
      await pdfrxInitialize();
    }
    if (Platform.environment['FUENTES'] case final f?) {
      for (final (n, a) in [
        ('Roboto', '$f/Roboto-Regular.ttf'),
        ('MaterialIcons', '$f/MaterialIcons-Regular.otf'),
        ('TA simbolos', 'assets/fuentes/simbolos-R.ttf'),
        ('TA normal', 'assets/fuentes/normal-R.ttf'),
        ('TA clasica', 'assets/fuentes/clasica-BI.ttf'),
      ]) {
        await (FontLoader(n)..addFont(Future.value(ByteData.sublistView(File(a).readAsBytesSync())))).load();
      }
    }
  });

  late SonidoFalso s;
  setUp(() => Sonido.actual = s = SonidoFalso());

  test('nombres de tempo, compases y toques', () {
    expect([for (final b in [20, 50, 84, 110, 132, 184, 300]) nombreTempo(b)],
        ['Grave', 'Largo', 'Andante', 'Moderato', 'Allegro', 'Presto', 'Prestissimo']);
    for (final (n, de, pone) in tempos) {
      expect(nombreTempo(pone), n);
      expect(nombreTempo(de), n);
    }
    // De 4/4 a 6/8 el pulso pasa a ser la negra con puntillo, en tres.
    final p = const Pulso().enCompas(compases.firstWhere((c) => c.nombre == '6/8'));
    expect((p.acentos.length, p.partes, p.datos.figura), (2, 3, 'negra con puntillo'));
    expect(p.enCompas(compases[2]).partes, 1);
    final t = Toques();
    expect(t.tocar(0), isNull);
    expect(t.tocar(500), 120);
    expect(t.tocar(1010), 119);
    expect(t.tocar(9000), isNull); // tras una pausa, de nuevo
    expect(t.tocar(10000), 60);
  });

  test('se guarda lo elegido, y lo dañado no estorba', () async {
    final d = Directory.systemTemp.createTempSync('atril-musica'), f = File('${d.path}/ajustes.json');
    final a = Ajustes(f);
    a.musica
      ..la = 442
      ..indice = IndiceAcustico.francoBelga
      ..instrumento = 'Violín'
      ..transpositor = Transpositor.enSib;
    a.ponerPulso('x/1', const Pulso(bpm: 72, compas: '3/4', acentos: [3, 0, 1], partes: 2));
    await a.guardar();
    final b = await Ajustes.cargar(f);
    expect((b.musica.la, b.musica.indice, b.musica.instrumento, b.musica.transpositor),
        (442, IndiceAcustico.francoBelga, 'Violín', Transpositor.enSib));
    final p = b.pulsoDe(Reciente(['x/1'], 'x'));
    expect((p.bpm, p.compas, p.partes, p.acentos.join()), (72, '3/4', 2, '301'));
    expect(b.pulsoDe(Reciente(['x/2'], 'x')).bpm, 100);
    expect(Pulso.leer({'bpm': 9999, 'compas': '4/4', 'acentos': [1]})!.bpm, 300);
    expect(Pulso.leer({'bpm': 90, 'compas': '4/4', 'acentos': [1]})!.acentos.length, 4);
    expect(Pulso.leer({'compas': 'x'}), isNull);
    d.deleteSync(recursive: true);
  });

  testWidgets('guarda: entrada, compases callados y vibración', (t) async {
    final a = Ajustes(), s = SonidoFalso();
    Sonido.actual = s;
    await poner(t, Falsos(), a, const Size(411, 870));
    await aMusica(t);
    await esperar(t);
    await t.tap(find.byTooltip('Opciones'));
    await esperar(t);
    await t.tap(find.text('1 compás'));
    await t.tap(find.text('Suena 1, calla 1'));
    s.vibrador = false;
    await t.tap(find.text('Vibrar'));
    await esperar(t);
    expect(find.text('Este aparato no tiene vibrador.'), findsOneWidget);
    expect(a.musica.estudio.vibrar, isFalse);
    s.vibrador = true;
    await t.tap(find.text('Vibrar'));
    await esperar(t);
    await foto(t, 'm-estudio');
    expect(AjustesMusica.leer(a.musica.json).estudio.json, {'entrada': 1, 'suenan': 1, 'callan': 1, 'vibrar': true, 'luces': 'primero', 'color': 0});
    await t.tap(find.text('Cerrar'));
    await esperar(t);
    s.vibrado.clear();
    await t.tap(find.text('Empezar'));
    await t.pump(const Duration(milliseconds: 50));
    expect(s.estudiado, (1, 1, 1));
    expect(find.text('Entrada'), findsOneWidget);
    var n = 0;
    for (final (tramo, dice) in [(1, 'Entrada'), (0, null), (2, 'Sigue tú'), (0, null)]) {
      for (var i = 0; i < 4; i++) {
        s.ahora = (n++, i, 0, tramo);
        await t.pump(const Duration(milliseconds: 30));
        await t.pump(const Duration(milliseconds: 30));
      }
      if (tramo == 2) await foto(t, 'm-callado');
      expect(find.text('Entrada').evaluate().length, dice == 'Entrada' ? 1 : 0);
      expect(find.text('Sigue tú').evaluate().length, dice == 'Sigue tú' ? 1 : 0);
    }
    expect(s.vibrado, [3, 1, 2, 1, 3, 1, 2, 1, 3, 1, 2, 1]); // en el callado, nada
    await t.tap(find.text('Parar'));
    await t.pump(const Duration(seconds: 2));
  });

  for (final (tam, n) in const [(Size(800, 1232), 'tableta'), (Size(360, 780), 'movil'), (Size(780, 360), 'tumbado')]) {
    testWidgets('las cuatro herramientas: $n', (t) async {
      final a = Ajustes();
      await poner(t, Falsos(), a, tam);
      await aMusica(t);
      await esperar(t);
      Future<void> tocar(Finder f) async {
        await t.ensureVisible(f);
        await t.pump();
        await t.tap(f);
        await t.pump(const Duration(milliseconds: 100));
      }

      /// Nada se desplaza: todo está a la vista.
      void quieta() {
        final altas = find.byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical);
        expect(altas, findsNothing);
      }

      // Metrónomo
      await foto(t, 'm-metronomo-$n');
      quieta();
      await tocar(find.text('Empezar'));
      expect((s.metro, s.bpm, s.acentos.join()), (true, 100.0, '3121'));
      s.ahora = (1, 2, 0, 0);
      await t.pump(const Duration(milliseconds: 50));
      await tocar(find.byTooltip('Más rápido'));
      expect(s.bpm, 101);
      await tocar(find.byKey(const ValueKey('tiempo 0')));
      expect(s.acentos, [2, 1, 2, 1]);
      await tocar(find.text('4/4'));
      await esperar(t);
      await t.tap(find.text('6/8'));
      await esperar(t);
      expect((s.acentos.join(), s.partes), ('31', 3));
      await tocar(find.text('Andantino'));
      await esperar(t);
      await foto(t, 'm-tempos-$n');
      await t.tap(find.textContaining('Allegro '));
      await esperar(t);
      expect(s.bpm, 132);
      expect(a.musica.pulso.bpm, 132);
      // A mano, con el teclado
      await tocar(find.text('132'));
      await esperar(t);
      await t.enterText(find.byType(TextField), '400');
      await t.pump();
      expect(find.text('De 20 a 300'), findsOneWidget);
      await foto(t, 'm-bpm-$n');
      await t.enterText(find.byType(TextField), '87');
      await t.pump();
      await t.tap(find.text('Poner'));
      await esperar(t);
      expect((s.bpm, find.text('BPM').evaluate().isNotEmpty), (87.0, true));
      await tocar(find.byTooltip('Cinco más'));
      expect(s.bpm, 92);
      await foto(t, 'm-metronomo2-$n');
      await tocar(find.text('Luces'));
      await tocar(find.text('Destello'));
      s.ahora = (2, 0, 0, 0);
      await t.pump(const Duration(milliseconds: 20));
      await t.pump(const Duration(milliseconds: 20));
      await foto(t, 'm-metroluces-$n');
      // Sube solo: 5 más cada 4 compases
      await tocar(find.text('Subir solo'));
      await esperar(t);
      await foto(t, 'm-subir-$n');
      await t.tap(find.text('Activar'));
      await esperar(t);
      expect(find.text('Hasta 112'), findsOneWidget);
      for (var i = 0; i < 17; i++) {
        s.ahora = (10 + i, 0, 0, 0);
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(s.bpm, 112);
      expect(find.text('Subir solo'), findsOneWidget);
      await t.tap(find.byTooltip('Pantalla completa'));
      await esperar(t);
      quieta();
      await foto(t, 'm-metroentera-$n');
      await t.tap(find.byTooltip('Cambiar de vista'));
      await esperar(t);
      expect(a.musica.vistaMetronomo, VistaMetronomo.pendulo);
      await foto(t, 'm-metroentera2-$n');
      await t.tap(find.byTooltip('Salir de pantalla completa'));
      await esperar(t);
      await tocar(find.text('Parar'));
      expect(s.metro, isFalse);

      // Afinador
      s.tono = 445;
      s.pico = 0;
      await t.tap(find.byTooltip('Afinador'));
      await esperar(t);
      expect(s.oye, isTrue);
      quieta();
      final antes = t.getRect(find.byTooltip('La más alto'));
      s.pico = 0.1;
      await esperar(t);
      await t.pump(const Duration(milliseconds: 600));
      expect(t.getRect(find.byTooltip('La más alto')), antes); // al sonar algo no se mueve nada
      expect(find.textContaining('Está alta'), findsOneWidget);
      expect(find.text('+19,6 cents'), findsOneWidget);
      expect(find.text('A4'), findsOneWidget);
      await foto(t, 'm-afinador-$n');
      s.tono = 440 * 1.0046; // 8 cents
      await esperar(t);
      await t.pump(const Duration(milliseconds: 600));
      await tocar(find.text('Luces'));
      await esperar(t);
      await foto(t, 'm-luces-$n');
      s.tono = 440.1;
      await esperar(t);
      await esperar(t);
      expect(find.text('Afinada'), findsOneWidget);
      await foto(t, 'm-luces2-$n');
      await tocar(find.text('Aguja'));
      await esperar(t);
      await foto(t, 'm-aguja2-$n');
      s.tono = 445;
      await esperar(t);
      await esperar(t);
      await tocar(find.text('Usar lo que suena'));
      expect(a.musica.la, closeTo(445, 0.1));
      await esperar(t);
      expect(find.textContaining('Afinada'), findsOneWidget);
      await tocar(find.byTooltip('Opciones'));
      await esperar(t);
      await t.tap(find.text(IndiceAcustico.francoBelga.nombre));
      await t.pump();
      await t.tap(find.text(Transpositor.enSib.nombre));
      await esperar(t);
      await foto(t, 'm-opciones-$n');
      await t.tap(find.text('Cerrar'));
      await esperar(t);
      expect(find.textContaining('La 3', findRichText: true), findsWidgets);
      expect(find.textContaining('se lee Si (B)'), findsOneWidget);
      // El laúd viene puesto, con la primera al aire en el La de 440.
      expect(find.text('1ª La 3'), findsOneWidget); // La 3 en el índice franco-belga
      await tocar(find.byTooltip('Pantalla completa'));
      await esperar(t);
      expect(s.oye, isTrue);
      expect(find.byTooltip('Decibelios'), findsNothing); // sin los botones de los apartados
      await foto(t, 'm-entera-$n');
      await t.tap(find.byTooltip('Cambiar de vista'));
      await esperar(t);
      expect(a.musica.vista, VistaAfinador.barras);
      await foto(t, 'm-entera2-$n');
      a.musica.vista = VistaAfinador.aguja;
      await t.binding.handlePopRoute();
      await esperar(t);
      expect(find.byTooltip('Pantalla completa'), findsOneWidget);
      expect(s.oye, isTrue);
      // Tocar una cuerda la hace sonar, y mientras no se escucha.
      await tocar(find.text('2ª Mi 3'));
      await esperar(t);
      expect((s.suena, s.oye), (true, false));
      expect(s.hz, closeTo(NotaMusical(64).hz(445), 0.01));
      expect(find.textContaining('iguálala de oído'), findsOneWidget);
      await foto(t, 'm-oido-$n');
      await tocar(find.text('Escuchar'));
      await esperar(t);
      expect((s.suena, s.oye, a.musica.vista), (false, true, VistaAfinador.aguja));
      // Vuelve a sonar la misma, y a pantalla completa hay el mismo botón.
      await tocar(find.byTooltip('Pantalla completa'));
      await esperar(t);
      await t.tap(find.text('Sonar'));
      await esperar(t);
      expect((s.suena, s.oye), (true, false));
      expect(s.hz, closeTo(NotaMusical(64).hz(445), 0.01));
      await foto(t, 'm-sonar-$n');
      await t.tap(find.text('Escuchar'));
      await esperar(t);
      expect((s.suena, s.oye), (false, true));
      await t.binding.handlePopRoute();
      await esperar(t);

      // Un instrumento propio, tocándolo.
      Future<void> elegir(String busca, String nombre) async {
        await tocar(find.byIcon(Icons.expand_more).last);
        await esperar(t);
        await t.enterText(find.widgetWithText(TextField, 'Buscar: gaita, ukelele…'), busca);
        await esperar(t);
        await foto(t, 'm-elegir-$n');
        await t.tap(find.text(nombre).last);
        await esperar(t);
      }

      await elegir('gaita de boto', 'Gaita de boto aragonesa en Do');
      expect(find.text('Bordoneta Do 3'), findsOneWidget);
      await tocar(find.byIcon(Icons.expand_more).last);
      await esperar(t);
      await t.tap(find.text('Crear otro'));
      await esperar(t);
      expect(s.oye, isTrue);
      await t.enterText(find.widgetWithText(TextField, 'Nombre'), 'Mi gaita');
      await tocar(find.text('Viento'));
      s.tono = 445 * 0.5 * 1.0116; // un La 20 cents alto
      await esperar(t);
      await esperar(t);
      await tocar(find.text('Guardar la altura exacta'));
      await tocar(find.text('Añadir bordón o nota pedal'));
      await tocar(find.text('Añadir bordón o nota pedal'));
      await tocar(find.text('Añadir bordón o nota pedal'));
      await esperar(t);
      await foto(t, 'm-crear-$n');
      await tocar(find.byTooltip('Oírla').first);
      expect((s.suena, s.oye), (true, false));
      await tocar(find.byTooltip('Callar'));
      await esperar(t);
      await t.tap(find.widgetWithText(FilledButton, 'Guardar'));
      await esperar(t);
      expect(a.musica.instrumento, 'Mi gaita');
      expect([for (final x in a.musica.actual!.notas) x.nombre], ['Bordón', 'Bordón 2', 'Bordón 3']);
      expect(a.musica.actual!.notas.first.midi, 57);
      expect(a.musica.actual!.notas.first.cents, closeTo(20, 0.5));
      expect(s.oye, isTrue);
      await esperar(t);
      expect(find.text('Afinada, como la guardaste'), findsOneWidget);
      s.tono = 445;
      await elegir('violin', 'Violín');
      await esperar(t);
      expect(find.text('4ª Sol 2'), findsOneWidget); // en el índice franco-belga
      await foto(t, 'm-afinador2-$n');

      // Notas
      await t.tap(find.byTooltip('De oído: una nota para afinar o cantar'));
      await esperar(t);
      expect(s.oye, isFalse);
      quieta();
      await tocar(find.byKey(const ValueKey('tecla 9')).first);
      expect((s.suena, s.hz), (true, 445.0));
      await tocar(find.byTooltip('Octava más grave'));
      expect(s.hz, 222.5);
      await tocar(find.byKey(const ValueKey('tecla 1')).first);
      expect(s.hz, closeTo(NotaMusical(49).hz(445), 0.001));
      await foto(t, 'm-notas-$n');
      await tocar(find.byTooltip('La más alto'));
      expect(s.hz, closeTo(NotaMusical(49).hz(446), 0.001));
      await tocar(find.text('1ª Mi 4'));
      expect(s.hz, closeTo(NotaMusical(76).hz(446), 0.001));
      await t.tap(find.byTooltip('Pantalla completa'));
      await esperar(t);
      expect(s.suena, isTrue);
      await foto(t, 'm-notasentera-$n');
      if (tam.width < tam.height && tam.width < 620) {
        // De pie: de lado, con las teclas anchas, o dos octavas.
        final tecla = find.byKey(const ValueKey('tecla 0'));
        expect(t.getSize(tecla).width, greaterThan(64));
        await t.tap(find.byTooltip('Cambiar de vista'));
        await esperar(t);
        expect(tecla, findsNWidgets(2));
        await foto(t, 'm-notasentera2-$n');
      }
      await t.tap(find.byTooltip('Salir de pantalla completa'));
      await esperar(t);
      await tocar(find.text('Callar'));
      expect(s.suena, isFalse);
      await tocar(find.byKey(const ValueKey('tecla 0')).first);

      // Decibelios: al cambiar de herramienta se calla la nota
      s
        ..tono = 1000
        ..pico = 2500 / 32768 * math.sqrt2;
      await t.tap(find.byTooltip('Decibelios'));
      await esperar(t);
      expect(s.suena, isFalse);
      await esperar(t);
      expect(find.bySemanticsLabel(RegExp('90 dB')), findsOneWidget);
      await foto(t, 'm-sonometro-$n');
      quieta();
      for (final v in ['Luces', 'Digital', 'Gráfica']) {
        await tocar(find.text(v));
        await t.pump(const Duration(milliseconds: 300));
        await foto(t, 'm-db$v-$n');
      }
      // La corrección mueve lo ya medido, sin borrarlo.
      await tocar(find.byTooltip('Opciones'));
      await esperar(t);
      await t.tap(find.byType(Slider));
      a.musica.correcciones[''] = 5;
      a.musicaCambiada();
      await esperar(t);
      await t.tap(find.text('Cerrar'));
      await esperar(t);
      expect(find.bySemanticsLabel(RegExp('95 dB')), findsOneWidget);
      a.musica.vistaDb = VistaDb.aguja;
      await t.tap(find.byTooltip('Pantalla completa'));
      await esperar(t);
      quieta();
      await foto(t, 'm-dbentera-$n');
      await t.tap(find.byTooltip('Salir de pantalla completa'));
      await esperar(t);
      await tocar(find.text('Empezar de nuevo'));
      await t.binding.handlePopRoute();
      await esperar(t);
      expect(s.oye, isFalse);
    });
  }

  // Un móvil pequeño, y uno normal con la letra grande: si algo no cupiera, la prueba falla sola.
  for (final (tam, letra) in const [(Size(320, 568), 1.0), (Size(568, 320), 1.0), (Size(360, 780), 1.6), (Size(1366, 768), 1.0)]) {
    testWidgets('todo cabe: ${tam.width.round()}×${tam.height.round()}, letra $letra', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = letra;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final a = Ajustes();
      await poner(t, Falsos(), a, tam);
      await aMusica(t);
      await esperar(t);
      final n = '${tam.width.round()}-$letra';
      for (final (i, u) in ['Metrónomo', 'Afinador', 'De oído: una nota para afinar o cantar', 'Decibelios'].indexed) {
        await t.tap(find.byTooltip(u));
        await esperar(t);
        await foto(t, 'c$i-$n');
        expect(find.byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical), findsNothing);
        await t.tap(find.byTooltip('Pantalla completa'));
        await esperar(t);
        await foto(t, 'c$i-e-$n');
        await t.tap(find.byTooltip('Salir de pantalla completa'));
        await esperar(t);
      }
    });
  }

  test('entrada: lo de cada micrófono se guarda, y lo de antes se conserva', () {
    final m = AjustesMusica.leer({'correccionDb': 4, 'entradaDb': 3});
    expect([m.correcciones, m.entradaDb, m.entradaAfinador], [{'': 4.0}, null, null]);
    m
      ..entradaAfinador = 'USB: Pinza'
      ..subidas['USB: Pinza'] = 90
      ..correcciones['USB: Zoom'] = -3;
    final n = AjustesMusica.leer(m.json);
    expect([n.entradaAfinador, n.subidas, n.correcciones], ['USB: Pinza', {'USB: Pinza': 40.0}, {'': 4.0, 'USB: Zoom': -3.0}]);
  });

  testWidgets('entrada: se elige, se enchufa y se desenchufa', (t) async {
    final a = Ajustes();
    s.hay = const [Microfono(7, 'El de este aparato'), Microfono(9, 'USB: Pinza')];
    await poner(t, Falsos(), a, const Size(411, 870));
    await aMusica(t);
    await esperar(t);
    await t.tap(find.byTooltip('Afinador'));
    await esperar(t);
    expect((s.oye, s.por), (true, -1));
    await t.tap(find.byTooltip('Micrófono, pinza o pastilla'));
    await esperar(t);
    s.pico = 0.002;
    await t.tap(find.text('USB: Pinza'));
    await esperar(t);
    expect((s.oye, s.por, EntradaViva.usando.value), (true, 9, 'USB: Pinza'));
    double nivel() => t.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value!;
    await t.pump(const Duration(milliseconds: 100));
    final bajo = nivel();
    await t.tap(find.byType(Slider)); // al medio: 20 dB
    await t.pump(const Duration(milliseconds: 100));
    expect(a.musica.subidas, {'USB: Pinza': 20.0});
    expect(nivel() - bajo, closeTo(20 / 60, 0.02));
    await foto(t, 'm-entrada');
    // Se quita: se sigue con el que haya, y al volver, otra vez con ella aunque su número sea otro.
    s
      ..hay = const [Microfono(7, 'El de este aparato')]
      ..manda = false;
    await t.pump(const Duration(milliseconds: 1600));
    await esperar(t);
    expect((s.oye, s.por, EntradaViva.usando.value), (true, -1, ''));
    expect(find.text('USB: Pinza (sin enchufar)'), findsOneWidget);
    s.hay = const [Microfono(7, 'El de este aparato'), Microfono(12, 'USB: Pinza')];
    await t.pump(const Duration(milliseconds: 1600));
    await esperar(t);
    expect(s.por, 12);
    // Sin aviso de Android, pero sin mandar nada: se vuelve a abrir solo.
    s.manda = false;
    await t.pump(const Duration(milliseconds: 1000));
    expect(s.manda, isFalse);
    for (var i = 0; i < 25; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(s.manda, isTrue);
    await t.tap(find.text('Cerrar'));
    await esperar(t);
    // Los decibelios tienen el suyo.
    await t.tap(find.byTooltip('Decibelios'));
    await esperar(t);
    expect(s.por, -1);
    await t.tap(find.byTooltip('Micrófono, pinza o pastilla'));
    await esperar(t);
    await t.tap(find.text('USB: Pinza'));
    await esperar(t);
    await foto(t, 'm-entradadb');
    await t.tap(find.text('Cerrar'));
    await esperar(t);
    expect(s.por, 12);
    expect(find.textContaining('no son decibelios reales'), findsOneWidget);
    expect((a.musica.entradaAfinador, a.musica.entradaDb), ('USB: Pinza', 'USB: Pinza'));
  });

  for (final (tam, letra) in const [(Size(320, 568), 1.0), (Size(360, 780), 1.6), (Size(568, 320), 1.0), (Size(1280, 752), 1.0)]) {
    testWidgets('entrada: cabe en ${tam.width.round()}×${tam.height.round()}, letra $letra', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = letra;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final a = Ajustes()..musica.entradaAfinador = 'USB: Tarjeta de sonido que no está';
      s.hay = const [Microfono(7, 'El de este aparato'), Microfono(8, 'Toma de auriculares'), Microfono(9, 'USB: Pinza')];
      await poner(t, Falsos(), a, tam);
      await aMusica(t);
      await esperar(t);
      for (final u in ['Afinador', 'Decibelios']) {
        await t.tap(find.byTooltip(u));
        await esperar(t);
        await t.tap(find.byTooltip('Micrófono, pinza o pastilla'));
        await esperar(t);
        await foto(t, 'm-entrada-$u-${tam.width.round()}');
        expect(find.byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical), findsNothing);
        await t.tap(find.text('Cerrar'));
        await esperar(t);
      }
    });
  }

  testWidgets('sin permiso o sin altavoz se dice', (t) async {
    s
      ..permiso = false
      ..falla = true;
    await poner(t, Falsos(), Ajustes(), const Size(360, 780));
    await aMusica(t);
    await esperar(t);
    await t.tap(find.text('Empezar'));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('No se oye el metrónomo'), findsOneWidget);
    expect(find.text('Empezar'), findsOneWidget);
    await t.tap(find.byTooltip('Afinador'));
    await esperar(t);
    expect(find.textContaining('hace falta permiso'), findsOneWidget);
    await foto(t, 'm-permiso');
    s.permiso = true;
    await t.tap(find.text('Permitir el micrófono'));
    await esperar(t);
    expect(s.oye, isTrue);
    expect(find.text('La 4', findRichText: true), findsWidgets);
  });

  testWidgets('desde la partitura: cada una guarda su tempo y se calla al salir', (t) async {
    final f = Falsos(), a = Ajustes()..anotar(Reciente(['x/1'], 'Vals.pdf'))..anotar(Reciente(['x/2'], 'Marcha.pdf'));
    await poner(t, f, a, const Size(800, 1232));
    Future<void> abrir(String n) async {
      await t.tap(find.text(n));
      await hastaVer(t, find.byType(Visor));
      await esperar(t);
    }

    await abrir('Vals.pdf');
    await t.tap(find.byTooltip('Metrónomo'));
    await t.pump();
    await t.tap(find.byTooltip('Más rápido'));
    await t.tap(find.text('Empezar'));
    await t.pump(const Duration(milliseconds: 100));
    await foto(t, 'm-visor-panel');
    // Fuera del menú se ve la pastilla.
    await t.tapAt(const Offset(400, 1100));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byTooltip('Parar el metrónomo'), findsOneWidget);
    s.ahora = (3, 1, 0, 0);
    await t.pump(const Duration(milliseconds: 50));
    await t.pump(const Duration(milliseconds: 50));
    await foto(t, 'm-visor');
    expect((s.metro, s.bpm), (true, 101.0));
    await t.sendKeyEvent(LogicalKeyboardKey.keyM);
    await t.pump();
    expect(s.metro, isFalse);
    await t.sendKeyEvent(LogicalKeyboardKey.keyM);
    await t.pump();
    expect(s.metro, isTrue);
    await t.tap(find.byTooltip('Ir a…'));
    await t.pump();
    await t.tap(find.byTooltip('Inicio (Esc)'));
    await esperar(t);
    expect(s.metro, isFalse);
    await abrir('Marcha.pdf');
    await t.tap(find.byTooltip('Metrónomo'));
    await t.pump();
    expect(find.text('100'), findsOneWidget);
    await t.tapAt(const Offset(400, 1100));
    await t.pump();
    await t.tap(find.byTooltip('Ir a…'));
    await t.pump();
    await t.tap(find.byTooltip('Inicio (Esc)'));
    await esperar(t);
    await abrir('Vals.pdf');
    await t.tap(find.byTooltip('Metrónomo'));
    await t.pump();
    expect(find.text('101'), findsOneWidget);
    expect(a.musica.pulso.bpm, 100);
  }, skip: lib == null);
}
