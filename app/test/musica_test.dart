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
import 'package:totalatril/metronomo.dart';
import 'package:totalatril/sonido.dart';
import 'package:totalatril/visor.dart';

import 'inicio_test.dart' show Falsos, esperar, foto, hastaVer, lib, poner;

class SonidoFalso extends Sonido {
  bool metro = false, suena = false, oye = false, permiso = true, falla = false;
  double bpm = 0, hz = 0, tono = 440, pico = 0.1;
  List<int> acentos = [];
  int partes = 0, van = 0;
  (int, int, int)? ahora;

  @override
  void metronomo({required bool si, required double bpm, required List<int> acentos, int partes = 1, int timbre = 0, double volumen = 1}) {
    if (si && falla) throw const FormatException('Sin altavoz.');
    metro = si;
    this.bpm = bpm;
    this.acentos = acentos;
    this.partes = partes;
  }

  @override
  (int, int, int)? golpe() => ahora;
  @override
  void nota({required bool si, required double hz, int timbre = 1, double volumen = 0.6}) {
    suena = si;
    this.hz = hz;
  }

  @override
  Future<int?> escuchar() async {
    oye = permiso;
    return permiso ? 44100 : null;
  }

  @override
  void noEscuchar() => oye = false;
  @override
  (int, Float32List) oido(int n) {
    if (n == 1) van += 4410;
    return (van, Float32List.fromList([for (var i = 0; i < n; i++) pico * math.sin(2 * math.pi * tono * i / 44100)]));
  }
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

  for (final (tam, n) in const [(Size(800, 1232), 'tableta'), (Size(360, 780), 'movil'), (Size(780, 360), 'tumbado')]) {
    testWidgets('las cuatro herramientas: $n', (t) async {
      final a = Ajustes();
      await poner(t, Falsos(), a, tam);
      await t.ensureVisible(find.text('Para tocar'));
      await t.pump();
      await t.tap(find.text('Para tocar'));
      await esperar(t);
      Future<void> tocar(Finder f) async {
        await t.ensureVisible(f);
        await t.pump();
        await t.tap(f);
        await t.pump(const Duration(milliseconds: 100));
      }

      /// De una lista desplegada, aunque haya que bajar.
      Future<void> enLista(Finder f) async {
        final lista = find.byType(Scrollable).last;
        for (var i = 0; i < 12 && f.hitTestable().evaluate().isEmpty; i++) {
          await t.drag(lista, Offset(0, i < 6 ? -90 : 90), warnIfMissed: false);
          await t.pump(const Duration(milliseconds: 100));
        }
        await t.tap(f.last);
      }

      // Metrónomo
      await foto(t, 'm-metronomo-$n');
      await tocar(find.text('Empezar'));
      expect((s.metro, s.bpm, s.acentos.join()), (true, 100.0, '3121'));
      s.ahora = (1, 2, 0);
      await t.pump(const Duration(milliseconds: 50));
      await tocar(find.byTooltip('Más rápido'));
      expect(s.bpm, 101);
      await tocar(find.byKey(const ValueKey('tiempo 0')));
      expect(s.acentos, [2, 1, 2, 1]);
      await tocar(find.text('4/4'));
      await esperar(t);
      await enLista(find.text('6/8'));
      await esperar(t);
      expect((s.acentos.join(), s.partes), ('31', 3));
      await tocar(find.text('Andantino'));
      await esperar(t);
      await enLista(find.text('Allegro'));
      await esperar(t);
      expect(s.bpm, 132);
      expect(a.musica.pulso.bpm, 132);
      await foto(t, 'm-metronomo2-$n');
      await tocar(find.text('Parar'));
      expect(s.metro, isFalse);

      // Afinador
      s.tono = 445;
      await t.tap(find.byIcon(Icons.speed));
      await esperar(t);
      expect(s.oye, isTrue);
      await t.pump(const Duration(milliseconds: 600));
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
      await tocar(find.text('Estrobo'));
      await esperar(t);
      await foto(t, 'm-estrobo-$n');
      expect(a.musica.vista, VistaAfinador.estrobo);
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
      await tocar(find.text(IndiceAcustico.francoBelga.nombre));
      await t.pump();
      expect(find.textContaining('La 3', findRichText: true), findsWidgets);
      await tocar(find.text(Transpositor.enDo.nombre));
      await esperar(t);
      await enLista(find.text(Transpositor.enSib.nombre));
      await esperar(t);
      expect(find.textContaining('se lee Si (B)'), findsOneWidget);
      // El laúd viene puesto, con la primera al aire en el La de 440.
      expect(find.text('1ª La 3'), findsOneWidget); // La 3 en el índice franco-belga
      await tocar(find.text('Pantalla completa'));
      await esperar(t);
      expect(s.oye, isTrue);
      expect(find.byType(NavigationBar), findsNothing);
      await foto(t, 'm-entera-$n');
      await t.tap(find.byTooltip('Cambiar de vista'));
      await esperar(t);
      expect(a.musica.vista, VistaAfinador.barras);
      await foto(t, 'm-entera2-$n');
      a.musica.vista = VistaAfinador.aguja;
      await t.binding.handlePopRoute();
      await esperar(t);
      expect(find.text('Pantalla completa'), findsOneWidget);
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
      await tocar(find.text('Pantalla completa'));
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
      await t.tap(find.byIcon(Icons.piano));
      await esperar(t);
      expect(s.oye, isFalse);
      await tocar(find.byKey(const ValueKey('tecla 9')));
      expect((s.suena, s.hz), (true, 445.0));
      await tocar(find.byTooltip('Octava más grave'));
      expect(s.hz, 222.5);
      await tocar(find.byKey(const ValueKey('tecla 1')));
      expect(s.hz, closeTo(NotaMusical(49).hz(445), 0.001));
      await foto(t, 'm-notas-$n');
      await tocar(find.byTooltip('La más alto'));
      expect(s.hz, closeTo(NotaMusical(49).hz(446), 0.001));
      await tocar(find.text('1ª Mi 4'));
      expect(s.hz, closeTo(NotaMusical(76).hz(446), 0.001));
      await tocar(find.text('Callar'));
      expect(s.suena, isFalse);
      await tocar(find.byKey(const ValueKey('tecla 0')));

      // Decibelios: al cambiar de herramienta se calla la nota
      s
        ..tono = 1000
        ..pico = 2500 / 32768 * math.sqrt2;
      await t.tap(find.byIcon(Icons.graphic_eq));
      await esperar(t);
      expect(s.suena, isFalse);
      await esperar(t);
      expect(find.bySemanticsLabel(RegExp('90 dB')), findsOneWidget);
      await foto(t, 'm-sonometro-$n');
      await t.tap(find.byTooltip('Ver sencillo'));
      await esperar(t);
      expect(find.textContaining('90 dB(A)', findRichText: true), findsOneWidget);
      await foto(t, 'm-decibelios-$n');
      await tocar(find.text('Empezar de nuevo'));
      await t.binding.handlePopRoute();
      await esperar(t);
      expect(s.oye, isFalse);
    });
  }

  testWidgets('sin permiso o sin altavoz se dice', (t) async {
    s
      ..permiso = false
      ..falla = true;
    await poner(t, Falsos(), Ajustes(), const Size(360, 780));
    await t.ensureVisible(find.text('Para tocar'));
    await t.pump();
    await t.tap(find.text('Para tocar'));
    await esperar(t);
    await t.tap(find.text('Empezar'));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('No se oye el metrónomo'), findsOneWidget);
    expect(find.text('Empezar'), findsOneWidget);
    await t.tap(find.byIcon(Icons.speed));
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
    s.ahora = (3, 1, 0);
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
    await t.tap(find.byTooltip('Inicio (Esc)'));
    await esperar(t);
    expect(s.metro, isFalse);
    await abrir('Marcha.pdf');
    await t.tap(find.byTooltip('Metrónomo'));
    await t.pump();
    expect(find.text('100'), findsOneWidget);
    await t.tapAt(const Offset(400, 1100));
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
