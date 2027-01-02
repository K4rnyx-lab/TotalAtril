// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/efectos.dart';
import 'package:totalatril/grabacion.dart';
import 'package:totalatril/reproductor_ui.dart';
import 'package:totalatril/sonido.dart';
import 'package:totalatril/tocar.dart';

import 'cabe.dart';
import 'fuentes_de_prueba.dart';
import 'grabadora_test.dart' show Conmigo, MotorFalso;
import 'inicio_test.dart' show esperar, foto, poner;
import 'musica_test.dart' show SonidoFalso;

/// Suena de mentira: el tiempo pasa con [corre].
class TocarFalso extends MotorTocar {
  String? ruta;
  ComoTocar c = const ComoTocar();
  Duration va = Duration.zero;
  bool suena = false, fin = false, falla = false;
  int abiertos = 0, motor = 0;
  String? fuera;
  (String, ComoTocar)? guardado;
  static const dura = Duration(minutes: 4, seconds: 12);

  void _en(Duration va, bool fin, bool suena) {
    this.va = va;
    this.fin = fin;
    this.suena = suena;
  }

  void corre(Duration d) {
    if (!suena) return;
    va += d * c.velocidad;
    if (va >= dura) _en(dura, true, false);
  }

  @override
  Future<Duration> abrir(String ruta) async {
    if (falla) throw const FormatException('Este aparato no puede reproducir ese archivo.');
    this.ruta = ruta;
    abiertos++;
    _en(Duration.zero, false, false);
    return dura;
  }

  @override
  void como(ComoTocar c) => this.c = c;
  Efectos efecto = const Efectos();
  @override
  void efectos(Efectos e) => efecto = e;
  @override
  (int, int)? datos() => (44100, 2);
  @override
  Future<void> suenaFuera(String? titulo) async => fuera = titulo;
  @override
  void sonar(bool si) => _en(va, false, si);
  @override
  void ir(Duration a) => _en(a, false, suena);
  @override
  void cerrar() => ruta = null;
  @override
  EstadoTocar? estado() => ruta == null ? null : EstadoTocar(va: va, suena: suena, fin: fin, motor: motor);
  @override
  Future<List<double>> onda(String ruta, int n) async =>
      [for (var i = 0; i < n; i++) (0.5 + 0.28 * math.sin(i / 22) + 0.16 * math.sin(i / 7)) * (0.55 + 0.45 * math.Random(i * 7919).nextDouble())];
  @override
  Future<void> guardar(String ruta, String sale, ComoTocar c, {Efectos? efectos, void Function(double)? van, bool Function()? dejar}) async => guardado = (ruta, c);
}

void main() {
  late TocarFalso m;
  late Directory datos;
  setUpAll(() async {
    await cargarFuentes();
    if (Platform.environment['FUENTES'] != null) {
      await (FontLoader('TA mano')..addFont(Future.value(ByteData.sublistView(File('assets/fuentes/mano-B.ttf').readAsBytesSync())))).load();
    }
  });
  setUp(() {
    MotorTocar.actual = m = TocarFalso();
    MotorGrabar.actual = MotorFalso();
    Sonido.actual = SonidoFalso();
    datos = Directory.systemTemp.createTempSync('reproductor');
  });
  tearDown(() => datos.deleteSync(recursive: true));

  test('cómo se toca: límites, lo guardado y los textos', () {
    const c = ComoTocar();
    expect((c.deFabrica, c.con(semitonos: 40).semitonos, c.con(velocidad: 9).velocidad, c.con(velocidad: 0).velocidad, c.con(volumen: 7).volumen), (true, 12, 2.0, 0.25, 2.0));
    final d = c.con(semitonos: -2, velocidad: 0.75, volumen: 1.2).trozo(const Duration(seconds: 3), const Duration(seconds: 9));
    expect(ComoTocar.leer(d.json), d);
    expect((d.textoTono, c.con(semitonos: 1).textoTono, c.textoTono), ('−2 semitonos', '+1 semitono', 'Original'));
    // Una marca sola no se guarda, y lo estropeado no rompe nada.
    expect(ComoTocar.leer(c.trozo(const Duration(seconds: 1), null).json), c);
    expect(ComoTocar.leer({'t': 'x', 'v': double.nan, 'a': 5, 'b': 2}), c);
    final a = Ajustes()..ponerComoTocar('/m/a.mp3', d);
    expect(a.comoTocar('/m/a.mp3'), d);
    a.ponerComoTocar('/m/a.mp3', c);
    expect(a.comoTocar('/m/a.mp3').deFabrica, isTrue);
  });

  test('las marcas A y B: tres toques, sin cruzarse y sin trozos ridículos', () async {
    final o = Oidor();
    await o.tocar('x', '/x.mp3');
    await o.ir(const Duration(seconds: 80));
    o.marcar();
    expect((o.como.a, o.como.b), (const Duration(seconds: 80), null));
    o.marcar();
    expect(o.como.b, isNull);
    // Si se ha vuelto atrás, se ordenan solas.
    await o.ir(const Duration(seconds: 60));
    o.marcar();
    expect((o.como.a!.inSeconds, o.como.b!.inSeconds), (60, 80));
    o.moverMarca(true, const Duration(seconds: 200));
    expect(o.como.a, const Duration(milliseconds: 79500));
    o.moverMarca(false, const Duration(hours: 1));
    expect(o.como.b, TocarFalso.dura);
    o.marcar();
    expect(o.como.a, isNull);
    await o.callar();
    o.dispose();
  });

  Future<void> abrir(WidgetTester t, Ajustes a, Size z, {Conmigo? f}) async {
    await poner(t, f ?? Conmigo(), a, z, datos: datos);
    await t.tap(find.text('Grabar'));
    await esperar(t);
    await t.tap(find.text('Reproductor'));
    await esperar(t);
    await t.tap(find.text('Elegir la carpeta'));
    await esperar(t);
    await t.tap(find.text('Vals 3-1-2027'));
    await esperar(t);
  }

  // Suena mientras tanto: nunca se queda quieto, y no vale esperar a que acabe todo.
  Future<void> un(WidgetTester t, [int ms = 400]) async {
    for (var i = 0; i < ms ~/ 50; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  for (final x in AspectoReproductor.values) {
    for (final (n, tam, letra) in const [
      ('movil', Size(411, 850), 1.0),
      ('chico', Size(320, 568), 1.0),
      ('tumbado', Size(860, 387), 1.0),
      ('tumbadito', Size(568, 320), 1.0),
      ('grande', Size(360, 780), 1.6),
      ('tableta', Size(1280, 752), 1.0),
      ('tabletapie', Size(800, 1232), 1.0),
    ]) {
      testWidgets('todo cabe: ${x.name} $n', (t) async {
        t.platformDispatcher.textScaleFactorTestValue = letra;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final a = Ajustes()..aspectoReproductor = x;
        await abrir(t, a, tam);
        m.va = const Duration(seconds: 101);
        a.ponerComoTocar('no', const ComoTocar());
        await un(t);
        await foto(t, 'rep-${x.name}-$n-0');
        expect(malCortados(t), isEmpty);
        expect(escondido(t), 0);
        // Se cambia todo con los botones.
        for (final (b, v) in const [('Tono: menos', 2), ('Velocidad: menos', 5), ('Volumen: más', 4)]) {
          for (var i = 0; i < v; i++) {
            await t.tap(find.byTooltip(b));
            await t.pump(const Duration(milliseconds: 60));
          }
        }
        expect((m.c.semitonos, m.c.velocidad, m.c.volumen), (-2, 0.75, 1.2));
        await t.tap(find.byTooltip('Marcar dónde empieza el trozo'));
        await un(t);
        m.va = const Duration(seconds: 150);
        await un(t, 150);
        await t.tap(find.byTooltip('Marcar dónde acaba el trozo'));
        m.va = const Duration(seconds: 118);
        await un(t);
        expect((m.c.a!.inSeconds, m.c.b!.inSeconds), (101, 150));
        await foto(t, 'rep-${x.name}-$n');
        expect(malCortados(t), isEmpty);
        expect(escondido(t), 0);
        await t.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets('se recuerda por archivo, se arrastra y al acabar sigue como se diga', (t) async {
    final a = Ajustes()..recientes.add(Reciente(['/m/jota.pdf'], 'Jota.pdf')), f = Conmigo();
    await abrir(t, a, const Size(411, 850), f: f);
    expect((m.ruta, m.suena, m.abiertos), ('/copia/v.mp3', true, 1));
    // La rueda del tono, hacia arriba.
    final rueda = find.bySemanticsLabel('Tono');
    await t.drag(rueda, const Offset(0, -60));
    await un(t, 150);
    expect(m.c.semitonos, inInclusiveRange(3, 6));
    final id = f.hay.first.id;
    expect(a.comoTocar(id).semitonos, m.c.semitonos);
    // Dos toques: a lo normal.
    await t.tap(rueda);
    await t.pump(const Duration(milliseconds: 80));
    await t.tap(rueda);
    await un(t);
    expect(m.c.semitonos, 0);
    // Tocar en el dibujo va a ese punto.
    final onda = t.getRect(find.bySemanticsLabel('Por dónde va'));
    await t.tapAt(Offset(onda.left + onda.width * 0.75, onda.center.dy));
    await un(t, 150);
    expect(m.va.inSeconds, inInclusiveRange(187, 191));
    await t.tap(find.byTooltip('Velocidad: más'));
    await un(t, 100);
    await t.tap(find.byTooltip('Siguiente'));
    await un(t);
    expect((m.ruta, m.c.velocidad), ('/copia/e.wav', 1.0));
    await t.tap(find.byTooltip('Anterior'));
    await un(t);
    expect((m.ruta, m.c.velocidad), ('/copia/v.mp3', 1.05));
    // Al acabar se para; con «Repetir», otra vez el mismo; y luego, la lista.
    m.corre(const Duration(minutes: 9));
    await un(t);
    expect((m.suena, m.abiertos), (false, 3));
    await t.tap(find.byTooltip('Parar al acabar'));
    await t.tap(find.byTooltip('Escuchar'));
    await un(t);
    m.corre(const Duration(minutes: 9));
    await un(t);
    expect((m.suena, m.abiertos, m.ruta), (true, 4, '/copia/v.mp3'));
    await t.tap(find.byTooltip('Repetir este'));
    await un(t);
    m.corre(const Duration(minutes: 9));
    await un(t);
    expect((m.suena, m.ruta), (true, '/copia/e.wav'));
    // La lista, con lo cambiado de cada uno, y vuelta.
    await t.tap(find.byTooltip('Ver la lista'));
    await un(t);
    expect(find.textContaining('105 %'), findsOneWidget);
    await foto(t, 'rep-lista');
    await t.tap(find.byIcon(Icons.expand_less));
    await un(t);
    await t.tap(find.byTooltip('Más opciones'));
    await un(t);
    await foto(t, 'rep-mas');
    await t.tap(find.text('Reproducción'));
    await un(t);
    await t.tap(find.text('Ir a un momento…'));
    await un(t);
    await t.enterText(find.byType(TextField), '1:25');
    await t.tap(find.widgetWithText(FilledButton, 'Ir'));
    await un(t);
    expect(m.va.inSeconds, 85);
    await t.tap(find.byTooltip('Opciones'));
    await un(t);
    await foto(t, 'rep-opciones');
    await t.tap(find.text('Casete'));
    await un(t);
    expect(a.aspectoReproductor, AspectoReproductor.casete);
    await t.tap(find.text('Cerrar'));
    await un(t);
    // Se une a una partitura de las usadas.
    await t.tap(find.byTooltip('Más opciones'));
    await un(t);
    await t.tap(find.text('Archivo'));
    await un(t);
    await t.tap(find.text('Unir a una partitura…'));
    await un(t);
    await t.tap(find.text('Jota.pdf'));
    await un(t);
    expect(a.partituraDe(f.hay[1].id)!.nombre, 'Jota.pdf');
    await t.tap(find.byTooltip('Más opciones'));
    await un(t);
    expect(find.text('Con «Jota»…'), findsOneWidget);
    await t.tap(find.text('Cerrar'));
    await un(t);
    // En pausa, al salir se cierra.
    await t.tap(find.byTooltip('Pausa'));
    await t.tap(find.byTooltip('Inicio'));
    await un(t, 800);
    expect((m.ruta, m.fuera), (null, null));
  });

  for (final (n, z) in const [('movil', Size(411, 850)), ('chico', Size(320, 568)), ('tumbado', Size(860, 387)), ('tableta', Size(1280, 752))]) {
    testWidgets('sigue sonando en otra pantalla, con su barrita: $n', (t) async {
      final a = Ajustes(), f = Conmigo();
      await abrir(t, a, z, f: f);
      expect((m.suena, m.fuera), (true, 'Vals 3-1-2027.mp3'));
      final cierra = find.bySemanticsLabel('Dejar de escuchar'), vuelve = find.bySemanticsLabel(RegExp('^Volver al reproductor'));
      expect(cierra, findsNothing);
      await t.tap(find.byTooltip('Inicio'));
      await un(t, 800);
      m.va = const Duration(seconds: 101);
      await un(t, 200);
      expect((m.suena, cierra.evaluate().length), (true, 1));
      expect(malCortados(t), isEmpty);
      await foto(t, 'oir-$n');
      await t.tap(find.bySemanticsLabel('10 segundos atrás'));
      await un(t, 100);
      expect(m.va.inSeconds, 91);
      await t.tap(find.bySemanticsLabel('10 segundos adelante'));
      await un(t, 100);
      expect(m.va.inSeconds, 101);
      for (var i = 0; i < 2; i++) {
        await t.tap(find.bySemanticsLabel('Más lento'));
        await un(t, 100);
      }
      expect((find.text('90 %').evaluate().length, a.comoTocar(f.hay.first.id).velocidad), (1, 0.9));
      await foto(t, 'oir-lento-$n');
      await t.tap(find.bySemanticsLabel(RegExp('^Velocidad normal')));
      await un(t, 100);
      expect(a.comoTocar(f.hay.first.id).velocidad, 1);
      // Recogida, lo justo; y se recuerda.
      await t.tap(find.bySemanticsLabel('Menos mandos'));
      await un(t, 100);
      expect((a.oirEntera, find.bySemanticsLabel('Más lento').evaluate().length, find.bySemanticsLabel('Siguiente').evaluate().length), (false, 0, 1));
      expect(malCortados(t), isEmpty);
      await foto(t, 'oir-poco-$n');
      await t.tap(find.bySemanticsLabel('Más mandos'));
      await un(t, 100);
      await t.tap(find.bySemanticsLabel('Pausa'));
      await un(t, 100);
      expect((m.suena, m.fuera), (false, null));
      await t.tap(find.bySemanticsLabel('Seguir escuchando'));
      // Una llamada: lo pide el sistema.
      m.alPausar!();
      await un(t, 100);
      expect(m.suena, isFalse);
      await t.tap(find.bySemanticsLabel('Seguir escuchando'));
      await un(t, 100);
      // Al acabar, con la lista, sigue aunque no se vea el reproductor.
      a.alFinal = AlFinal.lista;
      m.corre(const Duration(minutes: 9));
      await esperar(t);
      expect((m.ruta, m.suena, m.fuera), ('/copia/e.wav', true, 'Ensayo (original).wav'));
      // Se vuelve sin que empiece otra vez.
      final veces = m.abiertos;
      await t.tap(vuelve);
      await un(t, 800);
      expect((m.abiertos, m.suena, cierra.evaluate().length), (veces, true, 0));
      expect(find.text('Ensayo (original)'), findsWidgets);
      await t.tap(find.byTooltip('Inicio'));
      await un(t, 800);
      await t.tap(cierra);
      await un(t);
      expect((m.ruta, cierra.evaluate().length), (null, 0));
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('guardar una copia así, y un archivo que no se entiende', (t) async {
    final f = Conmigo();
    await abrir(t, Ajustes(), const Size(1280, 752), f: f);
    for (var i = 0; i < 3; i++) {
      await t.tap(find.byTooltip('Tono: más'));
      await t.pump(const Duration(milliseconds: 60));
    }
    await t.tap(find.byTooltip('Más opciones'));
    await un(t);
    await t.tap(find.text('Guardar una copia así…'));
    await un(t);
    expect(find.textContaining('se queda como está'), findsOneWidget);
    await foto(t, 'rep-guardar');
    await t.runAsync(() async {
      await t.tap(find.widgetWithText(FilledButton, 'Guardar'));
      for (var i = 0; i < 14; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await t.pump(const Duration(milliseconds: 100));
      }
    });
    expect(m.guardado!.$2.semitonos, 3);
    expect(f.hay.last.nombre, 'Vals 3-1-2027, tono +3.mp3');
    await un(t, 3000);
    m.falla = true;
    await t.tap(find.text('Ensayo (original)'));
    await un(t);
    expect(find.textContaining('no puede reproducir'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  // Con el motor de verdad, si está: SONIDO_LIB y un audio en TOCAR.
  test('de verdad: dibuja y guarda con otro tono y otra velocidad', () async {
    final m = MotorTocar.nativo(), de = Platform.environment['TOCAR']!, sale = '${datos.path}/sale.wav';
    final o = await m.onda(de, 100);
    expect(o, hasLength(100));
    expect(o.reduce(math.max), greaterThan(0.1));
    await m.guardar(de, sale, const ComoTocar(semitonos: -2, velocidad: 0.75, a: Duration(seconds: 1), b: Duration(seconds: 7)));
    expect(MotorGrabar.nativo().dura(sale)!.inMilliseconds, closeTo(8000, 5));
    await m.guardar(de, '${datos.path}/igual.wav', const ComoTocar(b: null));
    await expectLater(m.guardar(de, sale, const ComoTocar(semitonos: 5), dejar: () => true), throwsA(isA<Dejado>()));
    await expectLater(m.guardar('$sale.no', sale, const ComoTocar()), throwsFormatException);
    expect(await m.onda('$sale.no', 10), isEmpty);
    // Aquí no hay altavoz: tiene que decirlo, no colgarse.
    await expectLater(m.abrir('$sale.no'), throwsFormatException);
  }, skip: Platform.environment['TOCAR'] == null);
}
