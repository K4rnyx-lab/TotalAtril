// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Guardado completo con archivos y PDFium de verdad (PDFIUM_LIB).
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/abridor.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/archivos.dart';
import 'package:totalatril/documento.dart';
import 'package:totalatril/imagen_pdf.dart';
import 'package:totalatril/main.dart';
import 'package:totalatril/recuperacion.dart';
import 'package:totalatril/sesion.dart';
import 'package:totalatril/trazos.dart';
import 'package:totalatril/visor.dart';

import 'cabe.dart';

final lib = Platform.environment['PDFIUM_LIB'];

/// Foto de 48×32 con una esquina roja y la contraria azul, girada por la cámara de varias formas.
const fotos = {
  1: '/9j/4AAQSkZJRgABAQAAAQABAAD/4QAiRXhpZgAATU0AKgAAAAgAAQESAAMAAAABAAEAAAAAAAD/2wBDAAYEBQYFBAYGBQYHBwYIChAKCgkJChQODwwQFxQYGBcUFhYaHSUfGhsjHBYWICwgIyYnKSopGR8tMC0oMCUoKSj/2wBDAQcHBwoIChMKChMoGhYaKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCj/wAARCAAgADADAREAAhEBAxEB/8QAFwABAQEBAAAAAAAAAAAAAAAAAAgJB//EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAXAQEBAQEAAAAAAAAAAAAAAAAABwYF/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8A5Yyq/AL8apAQAAEBsqvwC/GqQEAAAAAABmavzlANMkBdUAABmavzlAP/2Q==',
  3: '/9j/4AAQSkZJRgABAQAAAQABAAD/4QAiRXhpZgAATU0AKgAAAAgAAQESAAMAAAABAAMAAAAAAAD/2wBDAAYEBQYFBAYGBQYHBwYIChAKCgkJChQODwwQFxQYGBcUFhYaHSUfGhsjHBYWICwgIyYnKSopGR8tMC0oMCUoKSj/2wBDAQcHBwoIChMKChMoGhYaKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCj/wAARCAAgADADAREAAhEBAxEB/8QAFwABAQEBAAAAAAAAAAAAAAAAAAgJB//EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAXAQEBAQEAAAAAAAAAAAAAAAAABwYF/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8A5Yyq/AL8apAQAAEBsqvwC/GqQEAAAAAABmavzlANMkBdUAABmavzlAP/2Q==',
  6: '/9j/4AAQSkZJRgABAQAAAQABAAD/4QAiRXhpZgAATU0AKgAAAAgAAQESAAMAAAABAAYAAAAAAAD/2wBDAAYEBQYFBAYGBQYHBwYIChAKCgkJChQODwwQFxQYGBcUFhYaHSUfGhsjHBYWICwgIyYnKSopGR8tMC0oMCUoKSj/2wBDAQcHBwoIChMKChMoGhYaKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCj/wAARCAAgADADAREAAhEBAxEB/8QAFwABAQEBAAAAAAAAAAAAAAAAAAgJB//EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAXAQEBAQEAAAAAAAAAAAAAAAAABwYF/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8A5Yyq/AL8apAQAAEBsqvwC/GqQEAAAAAABmavzlANMkBdUAABmavzlAP/2Q==',
  8: '/9j/4AAQSkZJRgABAQAAAQABAAD/4QAiRXhpZgAATU0AKgAAAAgAAQESAAMAAAABAAgAAAAAAAD/2wBDAAYEBQYFBAYGBQYHBwYIChAKCgkJChQODwwQFxQYGBcUFhYaHSUfGhsjHBYWICwgIyYnKSopGR8tMC0oMCUoKSj/2wBDAQcHBwoIChMKChMoGhYaKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCj/wAARCAAgADADAREAAhEBAxEB/8QAFwABAQEBAAAAAAAAAAAAAAAAAAgJB//EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAXAQEBAQEAAAAAAAAAAAAAAAAABwYF/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8A5Yyq/AL8apAQAAEBsqvwC/GqQEAAAAAABmavzlANMkBdUAABmavzlAP/2Q==',
  5: '/9j/4AAQSkZJRgABAQAAAQABAAD/4QAiRXhpZgAATU0AKgAAAAgAAQESAAMAAAABAAUAAAAAAAD/2wBDAAYEBQYFBAYGBQYHBwYIChAKCgkJChQODwwQFxQYGBcUFhYaHSUfGhsjHBYWICwgIyYnKSopGR8tMC0oMCUoKSj/2wBDAQcHBwoIChMKChMoGhYaKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCj/wAARCAAgADADAREAAhEBAxEB/8QAFwABAQEBAAAAAAAAAAAAAAAAAAgJB//EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAXAQEBAQEAAAAAAAAAAAAAAAAABwYF/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8A5Yyq/AL8apAQAAEBsqvwC/GqQEAAAAAABmavzlANMkBdUAABmavzlAP/2Q==',
};

Trazo raya([int pagina = 0, double y = 50]) => Trazo(pagina: pagina, color: const Color(0xffd32f2f), grosor: 2)
  ..anadir(Offset(100, y), 0.5)
  ..anadir(Offset(200, y), 0.5);

class Disco extends ArchivosDisco {
  List<Elemento>? elegidos;
  Elemento? destino, carpeta;
  @override
  Future<List<Elemento>?> elegirArchivos({String? desde, bool imagenes = false}) async => elegidos;
  @override
  Future<Elemento?> elegirDestino(String nombre, {String? desde}) async => destino;
  @override
  Future<Elemento?> elegirCarpeta({String? desde, Unidad? unidad, bool escribir = false}) async => carpeta;
}

class DeAndroid extends Disco {
  DeAndroid(this.local);
  final String local;
  final creadas = <String>[];
  @override
  Future<String> preparar(String id) async => local;
  @override
  Future<String> crearCarpeta(String donde, String nombre) async {
    creadas.add(nombre);
    return '$donde%2F${Uri.encodeComponent(nombre)}';
  }
}

Future<void> foto(WidgetTester t, String nombre) async {
  final c = Platform.environment['CAPTURAS'];
  if (c == null) return;
  await t.runAsync(() async {
    final l = t.binding.renderViews.first.debugLayer! as OffsetLayer;
    final i = await l.toImage(Offset.zero & t.view.physicalSize);
    File('$c/$nombre.png').writeAsBytesSync((await i.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
  });
}

void main() {
  test('nombres con fecha', () {
    expect(nombreObra('Vals.pdf'), 'Vals');
    expect(nombreObra('Vals 2026-12-28.pdf'), 'Vals');
    expect(nombreObra('Vals 2026-12-28 (2).pdf'), 'Vals');
    expect(nombreObra('hoja 1.jpg y 3 más'), 'hoja 1');
    expect((diaDe('Vals 2026-12-28 (2).pdf'), diaDe('Vals.pdf')), ('2026-12-28', ''));
    expect(mismoArchivo('content://a/document/p%3Ax.pdf', 'content://a/tree/p%3A/document/p%3Ax.pdf'), isTrue);
    expect(mismoArchivo('content://a/document/p%3Ax.pdf', 'content://a/document/p%3Ay.pdf'), isFalse);
  });
  if (lib == null) return;

  late Directory d;
  late Directory recuperacion;
  late Ajustes a;
  late Disco archivos;
  final hoy = diaTexto(DateTime.now());
  setUpAll(() async {
    Pdfrx.pdfiumModulePath = lib;
    await pdfrxInitialize();
    if (Platform.environment['FUENTES'] case final f?) {
      for (final (n, a) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
        await (FontLoader(n)..addFont(Future.value(ByteData.sublistView(File('$f/$a').readAsBytesSync())))).load();
      }
    }
  });
  setUp(() {
    d = Directory.systemTemp.createTempSync('atril');
    recuperacion = Directory('${d.path}/recuperacion');
    Directory('${d.path}/Partituras/Bach').createSync(recursive: true);
    File('assets/ejemplo.pdf').copySync('${d.path}/Partituras/Bach/Vals.pdf');
    a = Ajustes();
    archivos = Disco();
  });
  tearDown(() => d.deleteSync(recursive: true));
  Reciente vals() => Reciente(['${d.path}/Partituras/Bach/Vals.pdf'], 'Vals.pdf', sub: const ['Bach']);
  Future<Sesion> abrir(Reciente r, {Copia? copia, Pendiente? p}) =>
      Sesion.abrir(archivos, a, r, recuperacion, copia: copia, pendiente: p);
  List<String> hay(String c) => [for (final f in Directory(c).listSync()) f.path.split('/').last]..sort();

  testWidgets('la copia de cada día, y los originales intactos', (t) => t.runAsync(() async {
        final original = File('${d.path}/Partituras/Bach/Vals.pdf').readAsBytesSync();
        final s = await abrir(vals());
        expect((s.necesitaCarpeta, s.nombreCarpetaPropuesta, s.nombreAlGuardar), (true, 'Partituras anotadas', 'Vals $hoy.pdf'));
        s.anotaciones.poner(raya());
        await expectLater(s.guardar(), throwsFormatException);
        expect(s.anotaciones.sinGuardar, isTrue);
        expect(await s.crearCarpetaAlLado(), isTrue);
        final c = await s.guardar();
        final carpeta = '${d.path}/Partituras anotadas/Bach';
        expect(c.id, '$carpeta/Vals $hoy.pdf');
        expect((s.anotaciones.sinGuardar, s.necesitaCarpeta), (false, false));
        // El mismo día: la misma copia.
        s.anotaciones.poner(raya(1));
        await s.guardar();
        expect(hay(carpeta), ['Vals $hoy.pdf']);
        s.cerrar();
        // Seguir otro día con la de ayer: una nueva, y la de ayer se queda.
        File(c.id).renameSync('$carpeta/Vals 2026-01-02.pdf');
        final ayer = Copia('$carpeta/Vals 2026-01-02.pdf', 'Vals 2026-01-02.pdf', '2026-01-02');
        final s2 = await abrir(vals(), copia: ayer);
        expect(s2.anotaciones.todos.length, 2);
        s2.anotaciones.quitar([s2.anotaciones.todos.first]);
        await s2.guardar();
        s2.cerrar();
        expect(hay(carpeta), ['Vals 2026-01-02.pdf', 'Vals $hoy.pdf']);
        // Empezar otra vez desde el original no pisa la copia de hoy.
        final s3 = await abrir(vals());
        expect(s3.anotaciones.todos, isEmpty);
        s3.anotaciones.poner(raya(2));
        expect((await s3.guardar()).nombre, 'Vals $hoy (2).pdf');
        s3.cerrar();
        // Abrir directamente una copia de hoy: se sigue en ella.
        final s4 = await abrir(Reciente(['$carpeta/Vals $hoy.pdf'], 'Vals $hoy.pdf'));
        expect(s4.anotaciones.todos.single.pagina, 1);
        s4.anotaciones.poner(raya(3));
        expect((await s4.guardar()).id, '$carpeta/Vals $hoy.pdf');
        s4.cerrar();
        expect(hay(carpeta).length, 3);
        expect(File('${d.path}/Partituras/Bach/Vals.pdf').readAsBytesSync(), original);
        expect(hay('${d.path}/Partituras/Bach'), ['Vals.pdf']);
      }));

  testWidgets('Android: la carpeta dentro de la elegida, o la elegida si ya es la de anotadas', (t) => t.runAsync(() async {
        final s = await abrir(vals());
        s.cerrar();
        const raiz = 'content://com.android.externalstorage.documents/tree/primary%3A';
        final r = Reciente(['${raiz}Musica/document/primary%3AMusica%2FPartituras%2FVals.pdf'], 'Vals.pdf');
        final x = DeAndroid('${d.path}/Vals.pdf');
        File('assets/ejemplo.pdf').copySync(x.local);
        final s2 = await Sesion.abrir(x, a, r, recuperacion);
        expect(s2.nombreCarpetaPropuesta, 'Partituras anotadas');
        expect(await s2.crearCarpetaAlLado(), isFalse);
        x.carpeta = const Elemento('${raiz}Musica', 'Musica', carpeta: true);
        expect(await s2.crearCarpetaAlLado(), isTrue);
        expect(x.creadas, ['Partituras anotadas']);
        x.carpeta = const Elemento('${raiz}Partituras%20anotadas', 'Partituras anotadas', carpeta: true);
        expect(await s2.crearCarpetaAlLado(), isTrue);
        expect((x.creadas.length, a.anotadas!.id), (1, x.carpeta!.id));
        // Desde Ajustes: la que ya es de anotadas no pregunta; en otra se puede crear dentro, usar tal cual o cancelar.
        final dichas = <String>[];
        Future<bool> elegir(bool? r) => elegirCarpetaAnotadas(x, a, (n) async {
              dichas.add(n);
              return r;
            });
        expect(await elegir(null), isTrue);
        expect(dichas, isEmpty);
        x.carpeta = const Elemento('${raiz}Partituras', 'Partituras', carpeta: true);
        expect((await elegir(null), a.anotadas!.id), (false, '${raiz}Partituras%20anotadas'));
        expect((await elegir(false), a.anotadas!.id, x.creadas.length), (true, x.carpeta!.id, 1));
        expect((await elegir(true), x.creadas.length), (true, 2));
        expect(a.anotadas!.nombre, endsWith('Partituras › Partituras anotadas'));
        expect(dichas, ['Partituras', 'Partituras', 'Partituras']);
        s2.cerrar();
      }));

  testWidgets('guardar como: otro sitio sí, el original no', (t) => t.runAsync(() async {
        final s = await abrir(vals());
        s.anotaciones.poner(raya());
        expect(await s.guardarComo(), isNull);
        archivos.destino = Elemento(s.reciente.ids.first, 'Vals.pdf');
        await expectLater(s.guardarComo(), throwsFormatException);
        archivos.destino = Elemento('${d.path}/Concierto.pdf', 'Concierto.pdf');
        expect((await s.guardarComo())!.nombre, 'Concierto.pdf');
        s.anotaciones.poner(raya(1));
        expect((await s.guardar()).id, '${d.path}/Concierto.pdf');
        s.cerrar();
        final s2 = await abrir(vals(), copia: a.copiaDe(vals()));
        expect(s2.anotaciones.todos.length, 2);
        s2.cerrar();
      }));

  testWidgets('recuperar tras un cierre inesperado', (t) => t.runAsync(() async {
        final s = await abrir(vals());
        await s.crearCarpetaAlLado();
        final uno = raya(), dos = raya(1), tres = raya(2);
        s.anotaciones
          ..poner(uno)
          ..poner(dos);
        await s.guardar();
        s.anotaciones
          ..quitar([uno])
          ..poner(tres)
          ..deshacer()
          ..rehacer();
        await Future<void>.delayed(const Duration(milliseconds: 200));
        // Se corta aquí, y la última línea queda a medias.
        final f = recuperacion.listSync().single as File;
        f.writeAsStringSync('{"+":[{"i":"x', mode: FileMode.append);
        final p = (await Recuperacion.pendientes(recuperacion)).single;
        expect((p.reciente.nombre, p.reciente.sub.single, p.copia!.nombre), ('Vals.pdf', 'Bach', 'Vals $hoy.pdf'));
        final r = await abrir(p.reciente, copia: p.copia, p: p);
        expect({for (final x in r.anotaciones.todos) x.id}, {dos.id, tres.id});
        expect(r.anotaciones.sinGuardar, isTrue);
        await r.guardar();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(await Recuperacion.pendientes(recuperacion), isEmpty);
        r.cerrar();
        s.documento.cerrar();
      }));

  testWidgets('fotos: giradas como las hizo la cámara, y anotadas en un PDF', (t) => t.runAsync(() async {
        Future<(Color, Color)> esquinas(Documento doc, int n) async {
          final z = doc.tamano(n);
          Future<Color> px(double x, double y) async {
            final i = await doc.dibujar(n, Rect.fromCenter(center: Offset(z.width * x, z.height * y), width: 1, height: 1), 1, 1);
            final b = (await i.toByteData(format: ui.ImageByteFormat.rawRgba))!;
            return Color.fromARGB(255, b.getUint8(0) > 128 ? 255 : 0, b.getUint8(1) > 128 ? 255 : 0, b.getUint8(2) > 128 ? 255 : 0);
          }

          return (await px(0.1, 0.1), await px(0.9, 0.9));
        }

        final rutas = <String>[];
        for (final MapEntry(:key, :value) in fotos.entries) {
          final r = '${d.path}/foto$key.jpg';
          File(r).writeAsBytesSync(base64Decode(value));
          rutas.add(r);
        }
        // Un PNG transparente: fondo blanco.
        final g = ui.PictureRecorder();
        Canvas(g).drawRect(const Rect.fromLTWH(0, 0, 10, 10), Paint()..color = const Color(0xffff0000));
        final png = await (await g.endRecording().toImage(40, 40)).toByteData(format: ui.ImageByteFormat.png);
        rutas.add('${d.path}/z.png');
        File(rutas.last).writeAsBytesSync(png!.buffer.asUint8List());
        await imagenesAPdf(rutas, '${d.path}/f.pdf');
        final i = await Documento.abrir(rutas), p = await Documento.abrir(['${d.path}/f.pdf']);
        expect(p.paginas, rutas.length);
        for (var n = 0; n < rutas.length; n++) {
          expect(p.tamano(n).aspectRatio, closeTo(i.tamano(n).aspectRatio, 0.01), reason: rutas[n]);
          if (n < rutas.length - 1) expect(await esquinas(p, n), await esquinas(i, n), reason: rutas[n]);
        }
        expect((await esquinas(p, rutas.length - 1)).$2, const Color(0xffffffff));
        i.cerrar();
        p.cerrar();
        // Anotar la foto: los trazos van en píxeles y llegan a su sitio en el PDF.
        a.anotadas = Ubicacion(d.path, d.path, carpeta: true);
        final r = Reciente([rutas.first], 'foto1.jpg');
        final s = await abrir(r);
        s.anotaciones.poner(Trazo(pagina: 0, color: const Color(0xff000000), grosor: 2)
          ..anadir(const Offset(24, 4), 0.5)
          ..anadir(const Offset(24, 28), 0.5));
        final c = await s.guardar();
        expect(c.nombre, 'foto1 $hoy.pdf');
        s.cerrar();
        final s2 = await abrir(r, copia: c);
        final x = s2.anotaciones.todos.single, z = s2.documento.tamano(0);
        expect(x.puntos.first.dx / z.width, closeTo(0.5, 0.001));
        expect(x.puntos.last.dy / z.height, closeTo(28 / 32, 0.001));
        s2.cerrar();
      }));

  Future<void> hasta(WidgetTester t, bool Function() f) async {
    for (var i = 0; i < 80 && !f(); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 60));
    }
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(f(), isTrue);
  }

  bool ve(String s) => find.text(s).evaluate().isNotEmpty;

  Future<void> escribir(WidgetTester t, double y) async {
    final g = await t.createGesture(kind: PointerDeviceKind.stylus);
    await g.down(Offset(200, y));
    for (var i = 1; i < 8; i++) {
      await g.moveTo(Offset(200 + i * 20, y), timeStamp: Duration(milliseconds: i * 16));
    }
    await g.up(timeStamp: const Duration(milliseconds: 200));
    await t.pump();
  }

  testWidgets('recorrido entero en pantalla', (t) async {
    t.view.physicalSize = const Size(800, 1232);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    archivos.elegidos = [Elemento(vals().ids.first, 'Vals.pdf')];
    await t.pumpWidget(TotalAtril(abridor: Abridor(archivos, a, recuperacion)));
    await hasta(t, () => ve('Abrir partitura'));
    await t.tap(find.text('Abrir partitura'));
    await hasta(t, () => find.byType(Visor).evaluate().isNotEmpty);
    // La primera vez ofrece crear la carpeta.
    await t.tap(find.byTooltip('Anotar'));
    await hasta(t, () => ve('¿Dónde guardo las partituras anotadas?'));
    await foto(t, 'g1-carpeta');
    await t.tap(find.text('Al lado de los originales'));
    final carpeta = '${d.path}/Partituras/Bach anotadas';
    await hasta(t, () => Directory(carpeta).existsSync() && !ve('Más tarde'));
    await escribir(t, 700);
    // Salir pregunta; cancelar se queda.
    await t.tap(find.byTooltip('Ir a…'));
    await t.pump();
    await t.tap(find.byTooltip('Inicio (Esc)'));
    await hasta(t, () => ve('¿Guardar las anotaciones?'));
    expect(find.textContaining('Vals $hoy.pdf'), findsOneWidget);
    await foto(t, 'g2-salir');
    await t.tap(find.text('Cancelar'));
    await hasta(t, () => !ve('¿Guardar las anotaciones?'));
    await t.tap(find.byTooltip('Guardar (Ctrl+S)'));
    await hasta(t, () => File('$carpeta/Vals $hoy.pdf').existsSync() && !ve('Guardando…'));
    await foto(t, 'g3-visor');
    // Un cambio más, y salir sin guardarlo.
    await escribir(t, 800);
    await t.tap(find.byTooltip('Ir a…'));
    await t.pump();
    await t.tap(find.byTooltip('Inicio (Esc)'));
    await hasta(t, () => ve('No guardar'));
    await t.tap(find.text('No guardar'));
    await hasta(t, () => ve('Archivos recientes') && find.byType(Visor).evaluate().isEmpty);
    // Al volver ofrece la anotada, solo con lo guardado.
    await t.tap(find.text('Vals.pdf'));
    await hasta(t, () => ve('Tiene una copia anotada'));
    await foto(t, 'g4-seguir');
    await t.tap(find.text('Seguir con la anotada'));
    await hasta(t, () => find.byType(Visor).evaluate().isNotEmpty);
    expect(t.state<VisorState>(find.byType(Visor)).anotaciones.todos.length, 1);
    // Sin cambios se sale sin preguntar.
    Future<void> salir() async {
      await t.tap(find.byTooltip('Ir a…'));
    await t.pump();
    await t.tap(find.byTooltip('Inicio (Esc)'));
      await hasta(t, () => find.byType(Visor).evaluate().isEmpty);
    }

    int trazos() => t.state<VisorState>(find.byType(Visor)).anotaciones.todos.length;
    await salir();
    expect(a.abrirAnotada, isNull);
    // Marcar la casilla y cancelar no recuerda nada.
    await t.tap(find.text('Vals.pdf'));
    await hasta(t, () => ve('Tiene una copia anotada'));
    await t.tap(find.text('No volver a preguntar'));
    await t.pump();
    await t.tap(find.text('Cancelar'));
    await hasta(t, () => !ve('Tiene una copia anotada'));
    expect(a.abrirAnotada, isNull);
    // Marcarla y elegir el original: la siguiente vez se abre solo.
    await t.tap(find.text('Vals.pdf'));
    await hasta(t, () => ve('Tiene una copia anotada'));
    await t.tap(find.text('No volver a preguntar'));
    await t.pump();
    await t.tap(find.text('Abrir el original'));
    await hasta(t, () => find.byType(Visor).evaluate().isNotEmpty);
    expect((a.abrirAnotada, trazos()), (false, 0));
    await salir();
    await t.tap(find.text('Vals.pdf'));
    await hasta(t, () => find.byType(Visor).evaluate().isNotEmpty);
    expect(trazos(), 0);
    await salir();
    // Se cambia en Ajustes.
    Future<void> ajuste(String s) async {
      await abrirAjustes(t);
      await hasta(t, () => ve('El original'));
      await t.tap(find.text(s));
      await t.pump();
      await t.tap(find.text('Listo'));
      await hasta(t, () => !ve('Listo'));
    }

    await ajuste('La anotada');
    await t.tap(find.text('Vals.pdf'));
    await hasta(t, () => find.byType(Visor).evaluate().isNotEmpty);
    expect(trazos(), 1);
    await salir();
    await ajuste('Preguntar');
    expect(a.abrirAnotada, isNull);
    expect(recuperacion.existsSync() ? recuperacion.listSync() : const [], isEmpty);
    expect(a.ubicaciones.map((u) => u.nombre), contains('Bach anotadas'));
  });

  testWidgets('al abrir la app ofrece lo que quedó sin guardar', (t) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      final s = await abrir(vals());
      s.anotaciones.poner(raya());
      await Future<void>.delayed(const Duration(milliseconds: 200));
      s.documento.cerrar();
    });
    await t.pumpWidget(TotalAtril(abridor: Abridor(archivos, a, recuperacion)));
    await hasta(t, () => ve('Hay anotaciones sin guardar'));
    await foto(t, 'g5-recuperar');
    await t.tap(find.text('Recuperar'));
    await hasta(t, () => find.byType(Visor).evaluate().isNotEmpty);
    final v = t.state<VisorState>(find.byType(Visor));
    expect((v.anotaciones.todos.length, v.anotaciones.sinGuardar), (1, true));
  });
}
