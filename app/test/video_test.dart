// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/archivos.dart';
import 'package:totalatril/efectos.dart';
import 'package:totalatril/grabacion.dart';
import 'package:totalatril/sonido.dart';
import 'package:totalatril/tocar.dart';
import 'package:totalatril/video.dart';

import 'cabe.dart';
import 'fuentes_de_prueba.dart';
import 'grabadora_test.dart' show Conmigo, MotorFalso;
import 'inicio_test.dart' show esperar, foto, poner;
import 'musica_test.dart' show SonidoFalso;
import 'reproductor_test.dart' show TocarFalso;

/// Un vídeo de mentira. [va] solo cambia si se le dice.
class VideoFalso extends MotorVideo {
  final dicho = <String>[];
  String? id;
  List<String> opciones = const [];
  Duration va = Duration.zero, desde = Duration.zero;
  bool anda = false, falla = false;
  double vol = 1;
  int audio = 1, texto = -1;
  static const dura = Duration(minutes: 42, seconds: 10);

  void acaba() {
    anda = false;
    alFin!();
  }

  @override
  bool get hay => true;
  @override
  Widget vista() => const DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xff3a5f7d), Color(0xffb0763d)])), child: SizedBox.expand());
  @override
  Future<void> abrir(String id, {required Duration desde, required double velocidad, required double volumen, required List<String> opciones, Efectos? efectos}) async {
    this.id = id;
    this.desde = va = desde;
    this.opciones = opciones;
    vol = volumen;
    anda = true;
    dicho.add('abrir');
    Future<void>.delayed(const Duration(milliseconds: 20), () => alCambiarPistas?.call());
  }

  @override
  Future<void> cerrar() async => id = null;
  @override
  Future<EstadoVideo?> estado() async => id == null ? null : EstadoVideo(va: va, dura: dura, suena: anda, error: falla);
  @override
  Future<PistasVideo?> pistas() async => PistasVideo(
        audio: const [(id: 1, nombre: 'Español'), (id: 2, nombre: '')],
        texto: const [(id: 5, nombre: 'Español para sordos')],
        audioVa: audio,
        textoVa: texto,
        ancho: 1920,
        alto: 1080,
        capitulos: const [Marcador(Duration.zero, ''), Marcador(Duration(minutes: 12), 'Andante')],
      );
  @override
  Future<void> suena(bool si) async => anda = si;
  @override
  Future<void> ir(Duration a) async => va = a;
  @override
  Future<void> velocidad(double v) async => dicho.add('velocidad $v');
  @override
  Future<void> volumen(double v) async => vol = v;
  @override
  Future<void> ecualizador(Efectos e) async => dicho.add('ecualizador ${e.ecualiza}');
  @override
  Future<void> pista(int id, {required bool texto}) async => texto ? this.texto = id : audio = id;
  @override
  Future<void> retraso(int ms, {required bool texto}) async => dicho.add('retraso $texto $ms');
  @override
  Future<void> proporcion(Proporcion p) async => dicho.add('forma ${p.manda}');
  @override
  Future<void> capitulo(int n) async => dicho.add('capítulo $n');
  @override
  Future<void> subtitulos(String ruta) async => dicho.add('subtítulos $ruta');
  @override
  Future<String> capturar() async => '/cache/captura.png';
  @override
  Future<bool> ventanita() async {
    alVentanita!(true);
    return true;
  }

  @override
  Future<void> brillo(double? v) async => dicho.add('brillo');
  @override
  Future<void> buscarTeles(bool si) async => si ? alTeles?.call(const ['Salón', 'Cocina'], -1) : null;
  @override
  Future<void> tele(int? cual) async => alTeles!(const ['Salón', 'Cocina'], cual ?? -1);

  @override
  Future<void> explorar(String? donde) async {
    Future<void>.delayed(const Duration(milliseconds: 20), () {
      if (donde == null) {
        alHallar?.call(null, (id: 'smb://pc/', nombre: 'PC del estudio', carpeta: true));
      } else {
        alHallar?.call(donde, (id: 'smb://pc/b.mkv', nombre: 'Brindis.mkv', carpeta: false));
        alHallar?.call(donde, (id: 'smb://pc/a.mp4', nombre: 'Aria.mp4', carpeta: false));
        alHallar?.call(donde, (id: 'smb://pc/x.zip', nombre: 'Cosas.zip', carpeta: false));
        alHallar?.call(donde, (id: 'smb://pc/f', nombre: 'Fotos', carpeta: true));
        // De la carpeta de antes, que llega tarde: no se mezcla.
        alHallar?.call(null, (id: 'smb://otro/', nombre: 'Otro', carpeta: true));
      }
      alAcabarRed?.call(donde);
    });
  }

  @override
  Future<void> dejarRed() async {}
  @override
  Future<void> clave(String? nombre, String clave) async => dicho.add('clave $nombre $clave');
}

class ConVideos extends Conmigo {
  ConVideos() {
    hay.addAll([
      for (final n in ['Concierto.mp4', 'Ensayo general.mkv']) Elemento('${Conmigo.usb2}/$n', n, tamano: 700000000, fecha: DateTime(2026, 12)),
    ]);
  }
  @override
  Future<List<Elemento>?> elegirArchivos({String? desde, bool imagenes = false}) async => const [Elemento('/x/letra.srt', 'letra.srt')];
}

void main() {
  late VideoFalso m;
  late TocarFalso audio;
  late Directory datos;
  setUpAll(cargarFuentes);
  setUp(() {
    MotorTocar.actual = audio = TocarFalso();
    MotorVideo.actual = m = VideoFalso();
    Sonido.actual = SonidoFalso();
    MotorGrabar.actual = MotorFalso();
    datos = Directory.systemTemp.createTempSync('video$pid');
  });
  tearDown(() => datos.deleteSync(recursive: true));

  Future<void> un(WidgetTester t, [int ms = 500]) async {
    for (var i = 0; i < ms ~/ 50; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> lista(WidgetTester t, Ajustes a, Size z, Conmigo f) async {
    await poner(t, f, a, z, datos: datos);
    for (final x in ['Grabar', 'Reproductor', 'Elegir la carpeta']) {
      await t.tap(find.text(x));
      await esperar(t);
    }
  }

  test('las direcciones que valen, y los discos no', () {
    for (final x in ['https://a.es/b.mp4', 'a.es/b.mp4', 'rtsp://10.0.0.2:554/x', 'smb://pc/v.mkv', ' http://radio.es:8000 ']) {
      expect(direccionVale(x), isNotNull, reason: x);
    }
    for (final x in ['', 'hola que tal', 'dvd:///dev/sr0', 'bluray://x', 'file:///etc/x', 'javascript://x/', 'https://']) {
      expect(direccionVale(x), isNull, reason: x);
    }
    expect((esVideo('A.MP4'), esVideo('a.iso'), esVideo('a.mp3')), (true, false, false));
    final a = Ajustes()
      ..direcciones = const ['https://a.es/x']
      ..tamanoTexto = TamanoTexto.grande;
    expect((a.direcciones.single, a.tamanoTexto), ('https://a.es/x', TamanoTexto.grande));
  });

  testWidgets('se ve, se para, sigue con el siguiente y se recuerda', (t) async {
    final a = Ajustes()..seguirAudio = true, f = ConVideos();
    await lista(t, a, const Size(411, 850), f);
    await foto(t, 'video-lista');
    // Con un audio sonando, se calla.
    await t.tap(find.text('Vals 3-1-2027'));
    await un(t);
    expect(audio.suena, isTrue);
    await t.tap(find.byTooltip('Ver la lista'));
    await un(t);
    await t.tap(find.text('Concierto'));
    await un(t);
    expect((audio.ruta, m.id, m.anda, audio.fuera), (null, '${Conmigo.usb2}/Concierto.mp4', true, 'Concierto.mp4'));
    await t.tap(find.byTooltip('10 segundos adelante'));
    await un(t, 100);
    expect(m.va.inSeconds, 10);
    m.va = const Duration(minutes: 5);
    await un(t);
    // Solos, los mandos se esconden; tocando, vuelven.
    await un(t, 6000);
    expect(find.byTooltip('Pausa'), findsNothing);
    await t.tapAt(const Offset(200, 300));
    await un(t);
    await t.tap(find.byTooltip('Pausa'));
    await un(t);
    expect((m.anda, audio.fuera), (false, null));
    await un(t, 6000);
    await t.tap(find.byTooltip('Seguir'));
    await un(t, 100);
    // Una llamada.
    audio.alPausar!();
    await un(t, 100);
    expect(m.anda, isFalse);
    await t.tap(find.byTooltip('Seguir'));
    await un(t, 100);
    // Un trozo que se repite, y se guarda.
    await t.tap(find.byTooltip('Marcar dónde empieza el trozo'));
    await un(t, 100);
    m.va = const Duration(minutes: 6);
    await un(t, 400);
    await t.tap(find.byTooltip('Marcar dónde acaba el trozo'));
    await un(t, 600);
    expect((m.va.inMinutes, a.comoTocar(m.id!).b!.inMinutes), (5, 6));
    await t.tap(find.byTooltip('Dejar de repetir el trozo'));
    await un(t, 100);
    await t.tap(find.byTooltip('Siguiente'));
    await un(t);
    expect(m.id, endsWith('general.mkv'));
    await t.tap(find.byTooltip('Anterior'));
    await un(t);
    expect((m.id, m.desde.inMinutes), ('${Conmigo.usb2}/Concierto.mp4', 5));
    a.alFinal = AlFinal.lista;
    m.acaba();
    await un(t);
    expect((m.id!.endsWith('general.mkv'), m.anda), (true, true));
    // En otra aplicación se para.
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await un(t, 100);
    for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await un(t, 100);
    expect(m.anda, isFalse);
    await t.tap(find.byTooltip('Volver'));
    await un(t, 800);
    expect((m.id, audio.fuera), (null, null));
  });

  testWidgets('todo lo de «Más», solo el sonido y los gestos', (t) async {
    final a = Ajustes(), f = ConVideos();
    await lista(t, a, const Size(411, 850), f);
    await t.tap(find.text('Concierto'));
    await un(t);
    m.va = const Duration(minutes: 3);
    await un(t);
    Future<void> mas([String? g]) async {
      if (find.byTooltip('Más opciones').evaluate().isEmpty) {
        await t.tapAt(const Offset(200, 300));
        await un(t);
      }
      await t.tap(find.byTooltip('Más opciones').last);
      await un(t);
      if (g != null) {
        await t.tap(find.text(g));
        await un(t);
      }
    }

    await mas('Sonido');
    await t.tap(find.text('Pista de sonido'));
    await un(t);
    await t.tap(find.text('Pista 2'));
    await un(t);
    await t.tap(find.bySemanticsLabel('Retraso del sonido: más'));
    await un(t);
    expect((m.audio, m.dicho.last, find.text('0,05 s después').evaluate().length), (2, 'retraso false 50', 1));
    // Los canales piden abrirlo de nuevo: en el mismo sitio y con su retraso.
    await t.tap(find.text('Canales'));
    await un(t);
    await t.tap(find.text('Cambiados'));
    await un(t);
    expect((m.opciones.single, m.desde.inMinutes, m.dicho.last, a.efectos.canales), ('--stereo-mode=2', 3, 'retraso false 50', Canales.cambiados));
    final abiertos = m.dicho.where((x) => x == 'abrir').length;
    await t.tap(find.text('Ecualizador…'));
    await un(t);
    await t.tap(find.text('Preparados'));
    await un(t);
    await t.tap(find.text('Pop'));
    await un(t);
    expect((m.dicho.last, m.dicho.where((x) => x == 'abrir').length), ('ecualizador true', abiertos));
    await t.tap(find.text('Cerrar').last);
    await un(t);
    await t.tap(find.text('Textos'));
    await un(t);
    await t.tap(find.text('Subtítulos'));
    await un(t);
    await t.tap(find.text('Español para sordos'));
    await un(t);
    await t.tap(find.text('Tamaño'));
    await un(t);
    await t.tap(find.text('Grandes'));
    await un(t);
    expect((m.texto, m.opciones.last, a.tamanoTexto), (5, '--sub-text-scale=140', TamanoTexto.grande));
    await t.tap(find.textContaining('Añadir un archivo'));
    await un(t);
    expect(m.dicho.last, 'subtítulos /copia/letra.srt');
    await mas('Ver');
    await t.tap(find.text('Capítulos…'));
    await un(t);
    await foto(t, 'video-capitulos');
    await t.tap(find.text('Andante'));
    expect(m.dicho.last, 'capítulo 1');
    await t.tap(find.text('Cerrar').last);
    await un(t);
    await t.tap(find.bySemanticsLabel('Velocidad: menos'));
    await un(t);
    expect((m.dicho.last, a.comoTocar(m.id!).velocidad), ('velocidad 0.95', 0.95));
    await t.tap(find.text('Imagen'));
    await un(t);
    await t.tap(find.text('Enviar a la tele…'));
    await un(t);
    await foto(t, 'video-tele');
    await t.tap(find.text('Salón'));
    await un(t);
    expect(find.text('Salón'), findsOneWidget);
    await t.tap(find.textContaining('Guardar una foto'));
    await un(t);
    expect(f.hay.last.nombre, 'Concierto 3.00.png');
    await un(t, 4000);
    // El dedo: a la derecha, volumen; a la izquierda, brillo. Dos toques a un lado, diez segundos.
    await t.dragFrom(const Offset(350, 500), const Offset(0, -200));
    await un(t, 100);
    expect(m.vol, greaterThan(1.1));
    await foto(t, 'video-volumen');
    await t.dragFrom(const Offset(60, 400), const Offset(0, -100));
    await un(t, 100);
    expect(m.dicho.last, 'brillo');
    final antes = m.va;
    await t.tapAt(const Offset(380, 400));
    await t.pump(const Duration(milliseconds: 80));
    await t.tapAt(const Offset(380, 400));
    await un(t, 400);
    expect(m.va - antes, const Duration(seconds: 10));
    // En su ventanita, sin nada encima.
    await mas('Imagen');
    await t.tap(find.textContaining('En una ventanita'));
    await un(t);
    expect(find.byTooltip('Volver'), findsNothing);
    MotorVideo.actual.alVentanita!(false);
    await un(t);
    await mas('Sonido');
    await t.tap(find.textContaining('Solo el sonido'));
    await un(t, 900);
    expect((m.id, audio.ruta, audio.suena), (null, '/copia/Concierto.mp4', true));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('la red de casa y las direcciones', (t) async {
    final a = Ajustes(), f = ConVideos();
    await lista(t, a, const Size(411, 850), f);
    await t.tap(find.byTooltip('Abrir de la red o de internet'));
    await un(t);
    await t.tap(find.text('PC del estudio'));
    await un(t);
    expect([for (final e in find.byType(ListTile).evaluate()) ((e.widget as ListTile).title! as Text).data], ['Fotos', 'Aria.mp4', 'Brindis.mkv', 'Cosas.zip']);
    await foto(t, 'video-red');
    // Atrás vuelve a la carpeta de antes, no cierra.
    await t.binding.handlePopRoute();
    await un(t);
    m.alPedirClave!('', 'ana');
    await un(t);
    await t.enterText(find.byType(TextField).last, 'secreto');
    await foto(t, 'video-clave');
    await t.tap(find.text('Entrar'));
    await un(t);
    expect(m.dicho.last, 'clave ana secreto');
    await t.tap(find.text('PC del estudio'));
    await un(t);
    await t.tap(find.text('Aria.mp4'));
    await un(t, 900);
    expect(m.id, 'smb://pc/a.mp4');
    await t.tap(find.byTooltip('Siguiente'));
    await un(t);
    expect(m.id, 'smb://pc/b.mkv');
    m.falla = true;
    await un(t);
    expect(find.textContaining('No se puede ver'), findsOneWidget);
    m.falla = false;
    await t.tap(find.text('Probar otra vez'));
    await un(t);
    expect(find.textContaining('No se puede ver'), findsNothing);
    await t.tap(find.byTooltip('Volver'));
    await un(t, 900);
    await t.tap(find.byTooltip('Abrir de la red o de internet'));
    await un(t);
    await t.enterText(find.byType(TextField), 'dvd://x');
    await t.tap(find.text('Abrir'));
    await un(t);
    expect(find.textContaining('no vale'), findsOneWidget);
    await un(t, 4000);
    await t.enterText(find.byType(TextField), 'https://ana:clave@a.es/v.mp4');
    await t.tap(find.text('Abrir'));
    await un(t, 900);
    // Las que llevan la contraseña dentro no se apuntan.
    expect((m.id, a.direcciones.length), ('https://ana:clave@a.es/v.mp4', 0));
    await t.tap(find.byTooltip('Volver'));
    await un(t, 900);
    await t.tap(find.byTooltip('Abrir de la red o de internet'));
    await un(t);
    await t.enterText(find.byType(TextField), 'a.es/v.mp4');
    await t.tap(find.text('Abrir'));
    await un(t, 900);
    expect((m.id, a.direcciones.single), ('https://a.es/v.mp4', 'https://a.es/v.mp4'));
    await t.tap(find.byTooltip('Volver'));
    await un(t, 900);
    await t.pumpWidget(const SizedBox());
  });

  for (final (n, z, letra) in const [
    ('movil', Size(411, 850), 1.0),
    ('chico', Size(320, 568), 1.0),
    ('tumbado', Size(860, 387), 1.0),
    ('tumbadito', Size(568, 320), 1.0),
    ('grande', Size(360, 780), 1.6),
    ('tableta', Size(1280, 752), 1.0),
  ]) {
    testWidgets('el vídeo y su «Más» caben: $n', (t) async {
      enNegrita(t);
      t.platformDispatcher.textScaleFactorTestValue = letra;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final a = Ajustes();
      await lista(t, a, z, ConVideos());
      final x = find.text('Concierto');
      await t.scrollUntilVisible(x, 60, scrollable: find.byType(Scrollable).last);
      await t.tap(x);
      await un(t);
      m.va = const Duration(minutes: 7, seconds: 3);
      await un(t);
      Future<void> mira(String que) async {
        await foto(t, 'video-$que-$n');
        expect(malCortados(t, menos: {'Concierto'}), isEmpty);
        expect(escondido(t), 0);
      }

      await mira('ver');
      await t.tap(find.byTooltip('Más opciones').last);
      await un(t);
      final alto = t.getSize(find.byType(Dialog)).height;
      for (final g in ['Imagen', 'Sonido', 'Textos', 'Ver']) {
        await t.tap(find.text(g));
        await un(t);
        await mira(g);
        expect(t.getSize(find.byType(Dialog)).height, alto);
      }
      await t.tap(find.text('Cerrar'));
      await un(t);
      await t.tap(find.byTooltip('Volver'));
      await un(t, 900);
      await t.tap(find.byTooltip('Abrir de la red o de internet'));
      await un(t, 900);
      await mira('red');
      await t.pumpWidget(const SizedBox());
    });
  }
}
