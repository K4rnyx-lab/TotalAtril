// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Inicio, recientes, carpetas y ajustes. Con PDFIUM_LIB también abre partituras; CAPTURAS=carpeta guarda imágenes.
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/abridor.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/ficha.dart';
import 'package:totalatril/archivos.dart';
import 'package:totalatril/main.dart';
import 'package:totalatril/vista.dart';
import 'package:totalatril/visor.dart';

import 'cabe.dart';
import 'retrato.dart';

final lib = Platform.environment['PDFIUM_LIB'];
final capturas = Platform.environment['CAPTURAS'];
const usb = 'content://com.android.externalstorage.documents/tree/1A2B-3C4D%3APartituras';

class Falsos extends Archivos {
  Falsos() : super.base();
  List<Elemento>? elegidos;
  final faltan = <String>{}, soltados = <String>[];
  final encendida = <bool>[];
  List<Elemento> llegan = [];
  void Function()? avisa;
  int drives = 0;

  @override
  Future<List<Elemento>> recibidos() async {
    final l = llegan;
    llegan = [];
    return l;
  }

  @override
  set alLlegar(void Function()? f) => avisa = f;
  @override
  Future<bool> tieneDrive() async => true;
  @override
  Future<bool> abrirDrive() async => ++drives > 0;

  @override
  bool get tieneUnidades => true;
  @override
  Future<List<Unidad>> unidades() async => const [
        Unidad('Memoria interna', principal: true, capacidad: 32000000000, libre: 9000000000),
        Unidad('Pendrive', uuid: '1A2B-3C4D', extraible: true, capacidad: 64000000000, libre: 41000000000),
      ];
  @override
  Future<List<Elemento>?> elegirArchivos({String? desde, bool imagenes = false}) async => elegidos;
  @override
  Future<Elemento?> elegirCarpeta({String? desde, Unidad? unidad, bool escribir = false}) async =>
      const Elemento(usb, 'Partituras', carpeta: true);
  @override
  Future<List<Elemento>> listar(String carpeta) async => carpeta == usb
      ? const [
          Elemento('$usb/document/v10', 'Vals 10.pdf', tamano: 200000),
          Elemento('$usb/document/v2', 'Vals 2.pdf', tamano: 90000),
          Elemento('$usb/document/n', 'notas.xls'),
          Elemento('$usb/document/c', 'Canción de cuna.pdf'),
          Elemento('$usb/document/s', 'Sonatas', carpeta: true),
        ]
      : const [Elemento('$usb/document/s1', 'Sonata.pdf')];
  @override
  Future<String> preparar(String id) async {
    if (faltan.contains(id)) throw PlatformException(code: 'x', message: 'No se encuentra.');
    return File('assets/ejemplo.pdf').absolute.path;
  }

  @override
  Future<void> borrar(String id) async => throw UnimplementedError();
  @override
  Future<String> crearCarpeta(String donde, String nombre) async => throw UnimplementedError();
  @override
  Future<Elemento> guardarEn(String ruta, String carpeta, String nombre) async => throw UnimplementedError();
  @override
  Future<void> sobrescribir(String ruta, String id) async => throw UnimplementedError();
  @override
  Future<Elemento?> elegirDestino(String nombre, {String? desde}) async => throw UnimplementedError();

  @override
  Future<Elemento> renombrar(String id, String nombre) async => throw UnimplementedError();
  @override
  Future<bool> existe(String id) async => !faltan.contains(id);
  @override
  Future<void> soltar(String id) async => soltados.add(id);
  @override
  Future<void> pantallaEncendida(bool si) async => encendida.add(si);
}

Future<void> esperar(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// Abrir un PDF de verdad lleva su tiempo.
Future<void> hastaVer(WidgetTester t, Finder f) async {
  for (var i = 0; i < 12 && f.evaluate().isEmpty; i++) {
    await esperar(t);
  }
  await esperar(t);
}

Future<void> foto(WidgetTester t, String n) async {
  if (capturas == null) return;
  await retratar(t, '$capturas/$n.png');
}

Future<void> poner(WidgetTester t, Falsos f, Ajustes a, Size s, {Directory? datos}) async {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(RepaintBoundary(key: const Key('foto'), child: TotalAtril(abridor: Abridor(f, a, Directory('${Directory.systemTemp.path}/atril-pruebas-nada-$pid'), datos: datos))));
  await esperar(t);
}

Ajustes conDatos() {
  final a = Ajustes();
  a.anotarUbicacion(const Ubicacion(usb, 'Tarjeta o USB › Partituras', carpeta: true));
  a.fijarUbicacion(a.ubicaciones.single);
  a.anotarUbicacion(const Ubicacion('content://com.google.android.apps.docs.storage/document/1', 'Google Drive', carpeta: false));
  a.anotar(Reciente(['$usb/document/perdida'], 'Nocturno perdido.pdf'));
  a.anotar(Reciente(['content://com.google.android.apps.docs.storage/document/1'], 'Estudio de violín n.º 3.pdf'));
  a.pagina(a.recientes.first, 2, 4);
  return a;
}

void main() {
  setUpAll(() async {
    if (lib != null) {
      Pdfrx.pdfiumModulePath = lib;
      await pdfrxInitialize();
    }
    // Letra de verdad en las capturas.
    final f = Platform.environment['FUENTES'];
    if (f != null) {
      for (final (n, a) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
        await (FontLoader(n)..addFont(Future.value(ByteData.sublistView(File('$f/$a').readAsBytesSync())))).load();
      }
    }
  });

  test('nombres, lugares y búsqueda', () {
    final l = ['Vals 10.pdf', 'vals 2.pdf', 'Álbum.pdf']..sort(compararNombres);
    expect(l, ['Álbum.pdf', 'vals 2.pdf', 'Vals 10.pdf']);
    expect(coincide('Canción de Cuna.pdf', 'cuna cancion'), isTrue);
    expect(coincide('Canción de Cuna.pdf', 'cuna vals'), isFalse);
    expect(lugarDe(usb), 'Tarjeta o USB › Partituras');
    expect(lugarDe('content://com.android.externalstorage.documents/document/primary%3AM%C3%BAsica%2FBach%2Fa.pdf'),
        'Memoria interna › Música › Bach');
    expect(lugarDe('$usb/document/1A2B-3C4D%3APartituras%2FBach%2Fa.pdf'), 'Tarjeta o USB › Partituras › Bach');
    expect(lugarDe(r'D:\Musica\a.pdf'), r'D:\Musica');
    expect(tamanoTexto(1536), '1,5 KB');
  });

  test('los ajustes se guardan, y uno dañado no impide abrir', () async {
    final d = Directory.systemTemp.createTempSync('atril');
    addTearDown(() => d.deleteSync(recursive: true));
    final f = File('${d.path}/ajustes.json');
    final a = await Ajustes.cargar(f);
    a
      ..tema = ThemeMode.dark
      ..ponerFicha('x', Ficha(favorita: true), nombre: 'X.pdf')
      ..color = 'caoba'
      ..anotar(Reciente(['x'], 'X.pdf'));
    a.pagina(a.recientes.first, 3, 9);
    a.anotarUbicacion(const Ubicacion('y', 'Y', carpeta: true));
    await a.guardar();
    final b = await Ajustes.cargar(f);
    expect((b.tema, b.color, b.recientes.single.pagina, b.ubicaciones.single.nombre), (ThemeMode.dark, 'caoba', 3, 'Y'));
    expect((b.tuyas.length, b.favoritas.single.nombre), (0, 'X.pdf'));
    // Las de una versión con una sola lista pasan a ser también las suyas.
    f.writeAsStringSync('{"ubicaciones": [{"id": "y", "nombre": "Y", "carpeta": true}, {"id": "z", "nombre": "Z", "carpeta": false}]}');
    final c = await Ajustes.cargar(f);
    expect((c.tuyas.single.id, c.ubicaciones.length, c.carpetas.length), ('y', 2, 1));
    f.writeAsStringSync('{"tema": 3, "recientes": [{"ids": []}, 5], "color": "x"');
    expect((await Ajustes.cargar(f)).recientes, isEmpty);
    f.writeAsStringSync('{"tema": 3, "recientes": [{"ids": []}, 5], "color": "x"}');
    expect((await Ajustes.cargar(f)).color, 'azul');
  });

  test('recientes: sin repetir, con su página y con un máximo', () {
    final a = Ajustes();
    for (var i = 0; i < 32; i++) {
      a.anotar(Reciente(['$i'], '$i'));
    }
    expect(a.recientes.length, Ajustes.maxRecientes);
    a.pagina(a.recientes[4], 5, 8);
    final r = a.recientes[4];
    final (q, fuera) = a.anotar(Reciente(r.ids, r.nombre));
    expect((a.recientes.length, a.recientes.first.pagina, fuera.length), (30, 5, 0));
    expect(q, a.recientes.first);
    // Dos pendrives con una carpeta del mismo nombre.
    a.anotarUbicacion(const Ubicacion('p1', 'USB › Música', carpeta: true));
    a.anotarUbicacion(const Ubicacion('p2', 'USB › Música', carpeta: true));
    a.anotarUbicacion(const Ubicacion('p2/document/z', 'USB › Música', carpeta: false));
    expect([for (final u in a.ubicaciones) u.id], containsAll(['p1', 'p2']));
    expect(a.usa('p2'), isTrue);
  });

  for (final (n, s) in const [
    ('tableta', Size(1280, 752)), ('tableta-vertical', Size(800, 1232)), //
    ('movil', Size(360, 780)), ('movil-horizontal', Size(780, 360)), //
  ]) {
    testWidgets('inicio cabe: $n', (t) async {
      final f = Falsos()..faltan.add('$usb/document/perdida');
      await poner(t, f, conDatos(), s);
      expect(find.textContaining('página 3 de 4'), findsOneWidget);
      expect(find.textContaining('No se encuentra'), findsOneWidget);
      await foto(t, 'inicio-$n');
      // Todo a la vista: la página no se desplaza, solo las listas.
      expect(t.state<ScrollableState>(find.byType(Scrollable).first).position.maxScrollExtent, 0);
      final movil = s.shortestSide < 560;
      for (final x in [
        ...movil ? ['Seguir', 'Partitura', 'Carpeta'] : ['Seguir tocando', 'Abrir partitura', 'Abrir carpeta'],
        'Escanear', 'Grabar', 'Buscar', 'Atril', movil ? 'Más' : 'Ayuda', s.width > 790 ? 'Metrónomo' : 'Kit musical', //
      ]) {
        expect(find.text(x).hitTestable(), findsOneWidget, reason: x);
      }
      await t.tap(find.byTooltip('Carpetas recientes'));
      await t.pump();
      // El nombre de la partitura en «Seguir tocando» es el único que puede no caber.
      expect(malCortados(t, menos: {'Página 3 de Estudio'}), isEmpty);
      await foto(t, 'inicio-r-$n');
      if (find.byTooltip('Tus sitios').evaluate().isNotEmpty) {
        await t.tap(find.byTooltip('Tus sitios'));
        await t.pump();
        await foto(t, 'inicio-u-$n');
      }
      if (find.text('Pendrive').hitTestable().evaluate().isEmpty) {
        await t.tap(find.textContaining('Tus carpetas'));
        await t.pumpAndSettle();
        await foto(t, 'inicio-p-$n');
        if (find.text('Pendrive').hitTestable().evaluate().isEmpty) await t.drag(find.text('Memoria interna'), const Offset(0, -60));
        await t.pumpAndSettle();
      }
      expect(find.text('Pendrive').hitTestable(), findsOneWidget);
      await abrirAjustes(t);
      await esperar(t);
      await t.tap(find.text('Oscuro'));
      await esperar(t);
      expect(Theme.of(t.element(find.text('Listo'))).brightness, Brightness.dark);
      await foto(t, 'tema-$n');
      await t.tap(find.text('Listo'));
      await esperar(t);
      await foto(t, 'oscuro-$n');
    });
  }

  testWidgets('quitar un reciente pide confirmación y suelta su permiso', (t) async {
    final f = Falsos();
    final a = conDatos();
    await poner(t, f, a, const Size(800, 1232));
    await t.tap(find.byTooltip('Quitar de la lista').at(1));
    await esperar(t);
    await t.tap(find.text('Cancelar'));
    await esperar(t);
    expect(a.recientes.length, 2);
    await t.tap(find.byTooltip('Quitar de la lista').at(1));
    await esperar(t);
    await t.tap(find.text('Quitar'));
    await esperar(t);
    expect(a.recientes.length, 1);
    expect(f.soltados, ['$usb/document/perdida']);
  });

  testWidgets('carpeta: orden, búsqueda, subcarpeta y volver', (t) async {
    await poner(t, Falsos(), Ajustes(), const Size(800, 1232));
    if (find.byTooltip('Tus sitios').evaluate().isNotEmpty) await t.tap(find.byTooltip('Tus sitios'));
    await t.pump();
    await t.tap(find.text('Pendrive'));
    await esperar(t);
    expect(find.text('notas.xls'), findsNothing);
    expect(t.getTopLeft(find.text('Sonatas')).dy, lessThan(t.getTopLeft(find.text('Vals 2.pdf')).dy));
    expect(t.getTopLeft(find.text('Vals 2.pdf')).dy, lessThan(t.getTopLeft(find.text('Vals 10.pdf')).dy));
    await foto(t, 'carpeta');
    await t.enterText(find.byType(TextField), 'cuna cancion');
    await t.pump();
    expect(find.text('Canción de cuna.pdf'), findsOneWidget);
    expect(find.text('Vals 2.pdf'), findsNothing);
    await t.tap(find.byTooltip('Quitar la búsqueda'));
    await t.pump();
    await t.tap(find.text('Sonatas'));
    await esperar(t);
    expect(find.text('Sonata.pdf'), findsOneWidget);
    await t.binding.handlePopRoute();
    await esperar(t);
    expect(find.text('Vals 2.pdf'), findsOneWidget);
    await t.binding.handlePopRoute();
    await esperar(t);
    expect(find.textContaining('Tus carpetas'), findsOneWidget);
    await t.tap(find.byTooltip('Carpetas recientes'));
    await esperar(t);
    expect(find.text('Tarjeta o USB › Partituras'), findsOneWidget);
    // La chincheta la fija; quitarla pide confirmación.
    await t.tap(find.byTooltip('Fijar en tus carpetas'));
    if (find.byTooltip('Tus sitios').evaluate().isNotEmpty) await t.tap(find.byTooltip('Tus sitios'));
    await esperar(t);
    expect(find.text('Tarjeta o USB › Partituras'), findsNWidgets(2));
    await t.tap(find.byTooltip('Quitar de tus carpetas'));
    await esperar(t);
    await t.tap(find.text('Quitar'));
    await esperar(t);
    expect(find.text('Tarjeta o USB › Partituras'), findsOneWidget);
  });

  for (final (n, z) in const [('movil', Size(360, 780)), ('tumbado', Size(780, 360)), ('tableta', Size(1280, 752))]) {
    testWidgets('Drive: se explica cómo llegar a Ordenadores: $n', (t) async {
      enNegrita(t);
      final f = Falsos();
      await poner(t, f, Ajustes(), z);
      if (find.byTooltip('Tus sitios').evaluate().isNotEmpty) await t.tap(find.byTooltip('Tus sitios'));
      await t.pumpAndSettle();
      final fila = find.text('Abrir de Google Drive…');
      if (fila.hitTestable().evaluate().isEmpty) await t.drag(find.textContaining('Tus carpetas'), const Offset(0, -500));
      await t.pumpAndSettle();
      await foto(t, 'drive-fila-$n');
      await t.tap(fila);
      await t.pumpAndSettle();
      expect(malCortados(t), isEmpty);
      await foto(t, 'drive-$n');
      await t.tap(find.text('Ir a Drive'));
      await t.pumpAndSettle();
      expect(f.drives, 1);
    });
  }

  testWidgets('lo que llega de otra aplicación se abre, al arrancar y después', skip: lib == null, (t) async {
    const id = 'content://es.k4rnyx.totalatril.recibidas/Vals.pdf';
    expect((esNube(id), lugarDe(id)), (false, 'Recibidas de otras aplicaciones'));
    final f = Falsos()..llegan = const [Elemento(id, 'Vals.pdf')], a = Ajustes();
    final de = Abridor(f, a, Directory('${Directory.systemTemp.path}/atril-pruebas-nada-$pid'));
    t.view.physicalSize = const Size(800, 1232);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(TotalAtril(abridor: de));
    de.recibirSiempre();
    await hastaVer(t, find.byTooltip('Anotar'));
    expect([a.recientes.single.ids.single, a.ubicaciones], [id, isEmpty]);
    // Con una ya abierta.
    f.llegan = const [Elemento('content://es.k4rnyx.totalatril.recibidas/Jota.docx', 'Jota.xls')];
    f.avisa!();
    await esperar(t);
    expect(find.textContaining('No se puede abrir «Jota.xls»'), findsOneWidget);
    await esperar(t);
    f.llegan = const [Elemento('content://es.k4rnyx.totalatril.recibidas/Jota.pdf', 'Jota.pdf')];
    f.avisa!();
    await esperar(t);
    await hastaVer(t, find.byTooltip('Anotar'));
    expect(a.recientes.first.nombre, 'Jota.pdf');
  });

  testWidgets('Seguir tocando: apagado sin recientes y, si no, la última en su página', skip: lib == null, (t) async {
    final f = Falsos()..elegidos = const [Elemento('content://com.dropbox.x/document/9', 'Mi vals.pdf')];
    final a = Ajustes();
    await poner(t, f, a, const Size(800, 1232));
    await t.tap(find.text('Seguir tocando'), warnIfMissed: false);
    await esperar(t);
    expect(find.byType(Visor), findsNothing);
    await t.tap(find.text('Abrir partitura'));
    await hastaVer(t, find.byType(Visor));
    await t.tapAt(const Offset(760, 600));
    await esperar(t);
    final p = t.state<VisorState>(find.byType(Visor)).pagina;
    expect(p, greaterThan(0));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await hastaVer(t, find.text('Seguir tocando'));
    expect(find.byTooltip('Página ${p + 1} de Mi vals'), findsOneWidget);
    await t.tap(find.text('Seguir tocando'));
    await hastaVer(t, find.byType(Visor));
    expect(t.state<VisorState>(find.byType(Visor)).pagina, p);
  });

  testWidgets('abrir, pasar página, volver y seguir por donde estaba', skip: lib == null, (t) async {
    final f = Falsos()..elegidos = const [Elemento('content://com.dropbox.x/document/9', 'Mi vals.pdf')];
    final a = Ajustes();
    await poner(t, f, a, const Size(800, 1232));
    await t.tap(find.text('Abrir partitura'));
    await hastaVer(t, find.byType(Visor));
    expect(find.byType(Visor), findsOneWidget);
    expect(f.encendida, [true]);
    await t.tapAt(const Offset(760, 600));
    await esperar(t);
    expect(t.state<VisorState>(find.byType(Visor)).pagina, 1);
    await t.tap(find.byTooltip('Ir a…'));
    await t.pump();
    await t.tap(find.byTooltip('Inicio (Esc)'));
    await esperar(t);
    expect(f.encendida, [true, false]);
    expect(find.textContaining('Dropbox · página 2 de 4'), findsOneWidget);
    // De fábrica se abre por la primera; en Ajustes se puede pedir por donde se dejó.
    await t.tap(find.text('Mi vals.pdf'));
    await hastaVer(t, find.byType(Visor));
    expect(t.state<VisorState>(find.byType(Visor)).pagina, 0);
    await t.tapAt(const Offset(760, 600));
    await esperar(t);
    await t.tap(find.byTooltip('Ir a…'));
    await t.pump();
    await t.tap(find.byTooltip('Inicio (Esc)'));
    await esperar(t);
    a.seguir = true;
    await t.tap(find.text('Mi vals.pdf'));
    await hastaVer(t, find.byType(Visor));
    expect(t.state<VisorState>(find.byType(Visor)).pagina, 1);
    // El ajuste elegido vuelve con esta partitura, y no con otra.
    await t.tap(find.byTooltip('Vista'));
    await t.pump();
    await t.tap(find.text('Ancho completo'));
    await t.tap(find.text('Márgenes'));
    await t.pump();
    await t.tap(find.text('Todo lo impreso'));
    await esperar(t);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    await t.tap(find.byTooltip('Ir a…'));
    await t.pump();
    await t.tap(find.byTooltip('Inicio (Esc)'));
    await esperar(t);
    await t.tap(find.text('Mi vals.pdf'));
    await hastaVer(t, find.byType(Visor));
    final v = t.state<VisorState>(find.byType(Visor));
    expect((v.modo, v.margenes), (ModoVista.ancho, Margenes.impreso));
    // Otra, desde el visor: un solo visor, y al volver se llega a Inicio.
    f.elegidos = const [Elemento('content://com.dropbox.x/document/10', 'Otra.pdf')];
    await t.tap(find.byTooltip('Abrir (Ctrl+O)'));
    for (var i = 0; i < 12 && a.recientes.first.nombre != 'Otra.pdf'; i++) {
      await esperar(t);
    }
    await esperar(t);
    expect(f.encendida.last, isTrue);
    expect(a.recientes.first.nombre, 'Otra.pdf');
    expect(t.state<VisorState>(find.byType(Visor)).pagina, 0);
    expect(t.state<VisorState>(find.byType(Visor)).modo, ModoVista.automatico);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await esperar(t);
    expect(find.text('Archivos recientes'), findsOneWidget);
    // Una que ya no está: aviso, y se sigue en Inicio.
    f.faltan.add('content://com.dropbox.x/document/9');
    await t.tap(find.text('Mi vals.pdf'));
    await esperar(t);
    expect(find.textContaining('No se ha podido abrir «Mi vals.pdf»'), findsOneWidget);
    expect(find.byType(Visor), findsNothing);
  });

  testWidgets('cada elemento tiene su menú, con el dedo y con el botón derecho', (t) async {
    final a = conDatos()..anotarUbicacion(const Ubicacion('$usb/x', 'Tarjeta o USB › Jotas', carpeta: true));
    a.fijarUbicacion(a.ubicaciones.firstWhere((u) => u.id == '$usb/x'));
    await poner(t, Falsos()..faltan.add('$usb/document/perdida'), a, const Size(1280, 800));
    await esperar(t);
    Future<void> cerrar() async {
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
    }

    await t.longPress(find.text('Estudio de violín n.º 3.pdf'));
    await t.pumpAndSettle();
    expect(find.text('Añadir a una colección…'), findsOneWidget);
    await cerrar();
    // Del que no se encuentra, solo se puede quitar.
    await t.tap(find.text('Nocturno perdido.pdf'), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    expect(find.text('Abrir'), findsNothing);
    await t.tap(find.text('Quitar de la lista…'));
    await t.pumpAndSettle();
    expect(find.text('¿Quitar de la lista?'), findsOneWidget);
    await cerrar();
    if (find.byTooltip('Tus sitios').evaluate().isNotEmpty) await t.tap(find.byTooltip('Tus sitios'));
    await t.pumpAndSettle();
    final primera = a.tuyas.first.id;
    await t.tap(find.text('Jotas'), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    await t.tap(find.text(primera == '$usb/x' ? 'Bajar' : 'Subir'));
    await t.pumpAndSettle();
    expect(a.tuyas.first.id, isNot(primera));
  });

  testWidgets('favoritas: se ponen, se guardan, cambian de nombre y se quitan', (t) async {
    final a = conDatos();
    await poner(t, Falsos(), a, const Size(384, 832));
    final alto = t.getSize(find.byType(Card).last).height;
    await t.longPress(find.text('Estudio de violín n.º 3.pdf'));
    await t.pumpAndSettle();
    await t.tap(find.text('Poner en favoritos'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Ver solo los favoritos').first);
    await t.pumpAndSettle();
    await foto(t, 'solo-favoritos');
    expect((find.text('Estudio de violín n.º 3.pdf').evaluate().length, find.text('Nocturno perdido.pdf').evaluate().length), (1, 0));
    // El cuadro mide lo mismo con una que con ninguna.
    expect(t.getSize(find.byType(Card).last).height, alto);
    final id = a.favoritas.single.ids.single;
    expect((a.ficha(id)!.favorita, a.usa(id)), (true, true));
    // Otra vez desde la ficha: no se repite.
    a.ponerFicha(id, Ficha(compositor: 'Bach', favorita: true), nombre: 'Otra vez.pdf');
    a.renombrado(id, Elemento(id, 'Estudio 3.pdf'));
    await t.pumpAndSettle();
    expect(a.favoritas.single.nombre, 'Estudio 3.pdf');
    await t.longPress(find.text('Estudio 3.pdf').last);
    await t.pumpAndSettle();
    expect(find.text('Quitar de la lista…'), findsNothing);
    await t.tap(find.text('Quitar de favoritos…'));
    await t.pumpAndSettle();
    await t.tap(find.text('Quitar'));
    await t.pumpAndSettle();
    expect((a.favoritas.length, a.ficha(id)!.compositor), (0, 'Bach'));
  });

  testWidgets('tus sitios: carpetas, unidades y nubes, cada una con su título, que se pliega', (t) async {
    final a = conDatos()..anotarUbicacion(const Ubicacion('content://com.google.android.apps.docs.storage/document/1', 'Google Drive', carpeta: false));
    for (final x in ['Jotas', 'Valses']) {
      a.fijarUbicacion(Ubicacion('$usb/$x', 'Tarjeta o USB › $x', carpeta: true));
    }
    for (var i = 0; i < 20; i++) {
      a.anotarUbicacion(Ubicacion('$usb/n$i', 'Tarjeta o USB › N$i', carpeta: true));
    }
    // Usar muchas carpetas no se lleva la nube.
    expect((a.ubicaciones.length, a.ubicaciones.last.nombre), (Ajustes.maxUbicaciones + 1, 'Google Drive'));
    await poner(t, Falsos(), a, const Size(800, 1232));
    expect(find.text('Jotas').hitTestable(), findsOneWidget);
    await foto(t, 'sitios');
    await t.tap(find.textContaining('Tus carpetas ('));
    await t.pumpAndSettle();
    expect((find.text('Jotas').evaluate().length, find.text('Pendrive').hitTestable().evaluate().length, a.plegados.single), (0, 1, 'carpetas'));
    await t.tap(find.textContaining('Unidades conectadas ('));
    await t.pumpAndSettle();
    expect((find.text('Pendrive').evaluate().length, find.text('Google Drive').hitTestable().evaluate().length), (0, 1));
    await foto(t, 'sitios-plegados');
    await t.tap(find.textContaining('Tus carpetas ('));
    await t.pumpAndSettle();
    final asa = find.byTooltip('Arrastra para cambiar el orden').first;
    await t.timedDrag(asa, const Offset(0, 60), const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect([for (final u in a.tuyas) u.nombre.split(' › ').last], ['Jotas', 'Partituras', 'Valses']);
    expect(malCortados(t, menos: {'Página 3 de Estudio'}), isEmpty);
  });

  testWidgets('audio en Inicio: las grabaciones, su estrella y su menú', (t) async {
    final a = conDatos()..grabaciones = const Ubicacion('$usb/audios', 'Audios', carpeta: true);
    await poner(t, _ConAudios(), a, const Size(800, 1232));
    await t.tap(find.byTooltip('Audio').last);
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('Vals nuevo')).dy, lessThan(t.getTopLeft(find.text('Jota')).dy));
    expect(find.text('Sonata'), findsNothing);
    await t.tap(find.byTooltip('Opciones de Jota'));
    await t.pumpAndSettle();
    await t.tap(find.text('Poner en favoritos'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Favorito'), findsOneWidget);
    await foto(t, 'audio-inicio');
    await t.tap(find.byTooltip('Ver solo los favoritos').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Jota.mp3'), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    expect(find.text('Vals nuevo'), findsNothing);
    expect((find.text('Escuchar').evaluate().length, find.text('Imprimir o guardar en PDF…').evaluate().length), (1, 0));
  });
}

class _ConAudios extends Falsos {
  @override
  Future<List<Elemento>> listar(String carpeta) async => carpeta == '$usb/audios'
      ? [
          Elemento('$usb/audios/1', 'Jota.mp3', tamano: 3000000, fecha: DateTime(2026, 12, 1)),
          Elemento('$usb/audios/2', 'Vals nuevo.flac', tamano: 9000000, fecha: DateTime(2026, 12, 29)),
          const Elemento('$usb/audios/3', 'Sonata.pdf'),
        ]
      : super.listar(carpeta);
}
