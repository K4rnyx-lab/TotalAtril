// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Carpeta con columnas y casillas, y colecciones. CAPTURAS=carpeta guarda imágenes.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/archivos.dart';
import 'package:totalatril/coleccion.dart';
import 'package:totalatril/visor.dart';

import 'inicio_test.dart' show Falsos, esperar, foto, hastaVer, lib, poner, usb;

class Carpeta extends Falsos {
  final enviados = <List<String>>[], vistas = <String>[];
  @override
  Future<String> preparar(String id) async => faltan.contains(id) ? throw const FormatException('No se encuentra.') : 'copia de $id';
  @override
  bool get puedeCompartir => true;
  @override
  Future<void> enviar(List<String> rutas) async => enviados.add(rutas);
  @override
  bool puedeVerCarpeta(String id) => id.startsWith(usb);
  @override
  Future<void> verCarpeta(String id) async => vistas.add(id);

  @override
  Future<List<Elemento>> listar(String carpeta) async => carpeta != usb
      ? [const Elemento('$usb/document/s1', 'Sonata.pdf', tamano: 500000)]
      : [
          Elemento('$usb/document/v10', 'Vals 10.pdf', tamano: 200000, fecha: DateTime(2024, 5, 3)),
          Elemento('$usb/document/v2', 'Vals 2.pdf', tamano: 90000, fecha: DateTime(2026, 1, 20)),
          Elemento('$usb/document/c', 'Canción de cuna.pdf', tamano: 1300000, fecha: DateTime(2025, 11, 9)),
          Elemento('$usb/document/f', 'Foto del himno.jpg', tamano: 3100000, fecha: DateTime(2023, 2, 1)),
          const Elemento('$usb/document/s', 'Sonatas', carpeta: true),
        ];
}

class CarpetaConPdf extends Carpeta {
  @override
  Future<String> preparar(String id) async => File('assets/ejemplo.pdf').absolute.path;

  (String, String, int)? exportado;
  Elemento? destino;
  @override
  Future<Elemento?> elegirDestino(String nombre, {String? desde}) async => destino ?? Elemento('$usb/document/$nombre', nombre);
  @override
  Future<void> sobrescribir(String ruta, String id) async => exportado = (ruta, id, File(ruta).lengthSync());
}

Finder casilla(String nombre) =>
    find.descendant(of: find.ancestor(of: find.text(nombre), matching: find.byType(InkWell)).first, matching: find.byType(Checkbox));

/// En pantallas estrechas, las listas de Inicio van en pestañas.
Future<void> pestana(WidgetTester t, String n) async {
  final f = find.byTooltip(n);
  await esperar(t);
  if (f.evaluate().isNotEmpty) await t.tap(f);
  await t.pump();
  // En el móvil, las unidades quedan debajo de las carpetas.
  bool falta() => n == 'Tus sitios' && find.text('Pendrive').hitTestable().evaluate().isEmpty;
  if (falta()) await t.tap(find.textContaining('Tus carpetas'));
  await t.pumpAndSettle();
  if (falta()) await t.drag(find.text('Memoria interna'), const Offset(0, -80));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    if (lib != null) {
      Pdfrx.pdfiumModulePath = lib;
      await pdfrxInitialize();
    }
    if (Platform.environment['FUENTES'] case final f?) {
      for (final (n, a) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
        await (FontLoader(n)..addFont(Future.value(ByteData.sublistView(File('$f/$a').readAsBytesSync())))).load();
      }
    }
  });

  testWidgets('exportar desde el menú', (t) async {
    final a = Ajustes()
      ..colecciones.add(Coleccion('Fin: ¿sí?', [
        for (final n in ['Uno', 'Dos']) Pieza(Reciente(['$usb/document/$n'], '$n.pdf')),
      ]));
    final f = CarpetaConPdf();
    await poner(t, f, a, const Size(360, 780));
    await pestana(t, 'Colecciones');
    await t.pump();
    await t.tap(find.text('Fin: ¿sí?'));
    await esperar(t);
    Future<void> exportar() async {
      await t.tap(find.byTooltip('Más opciones'));
      await esperar(t);
      await t.tap(find.text('Exportar a un PDF…'));
      await esperar(t);
    }

    await exportar();
    await foto(t, 'c-exportar');
    await t.tap(find.text('Exportar'));
    await hastaVer(t, find.textContaining('Guardada como'));
    final (ruta, id, bytes) = f.exportado!;
    expect(id, '$usb/document/Fin- ¿sí-.pdf');
    expect(bytes, greaterThan(20000));
    await esperar(t);
    expect(File(ruta).existsSync(), isFalse); // no deja restos
    // El aviso se va solo. Y nunca encima de una partitura de la colección.
    await t.pumpAndSettle(const Duration(seconds: 7));
    expect(find.text('Abrir'), findsNothing);
    f
      ..exportado = null
      ..destino = const Elemento('$usb/document/Uno', 'Uno.pdf');
    await exportar();
    await t.tap(find.text('Exportar'));
    await hastaVer(t, find.textContaining('es una de las partituras'));
    expect(f.exportado, isNull);
    // Si falta una, se dice cuál antes de empezar.
    await t.pumpAndSettle(const Duration(seconds: 5));
    f.faltan.add('$usb/document/Dos');
    await exportar();
    expect(find.textContaining('No se encuentra «Dos.pdf»'), findsOneWidget);
  }, skip: lib == null);

  List<String> orden(WidgetTester t) {
    final l = [
      for (final n in ['Vals 10.pdf', 'Vals 2.pdf', 'Canción de cuna.pdf', 'Foto del himno.jpg', 'Sonatas'])
        if (find.text(n).evaluate().isNotEmpty) (t.getTopLeft(find.text(n)).dy, n.split('.').first),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final x in l) x.$2];
  }

  for (final (s, nombre) in const [(Size(800, 1232), 'tableta'), (Size(360, 780), 'movil')]) {
    testWidgets('ordenar por columnas y elegir con casillas: $nombre', (t) async {
      final a = Ajustes()..casillas = true;
      await poner(t, Carpeta(), a, s);
      await pestana(t, 'Tus sitios');
      await t.pump();
      await hastaVer(t, find.text('Pendrive'));
    await t.tap(find.text('Pendrive'));
      await esperar(t);
      await hastaVer(t, find.text('Sonatas'));
      expect(orden(t), ['Sonatas', 'Canción de cuna', 'Foto del himno', 'Vals 2', 'Vals 10']);
      await t.tap(find.text('Fecha'));
      await t.pump();
      expect(orden(t), ['Sonatas', 'Foto del himno', 'Vals 10', 'Canción de cuna', 'Vals 2']);
      await t.tap(find.text('Fecha'));
      await t.pump();
      expect(orden(t), ['Sonatas', 'Vals 2', 'Canción de cuna', 'Vals 10', 'Foto del himno']);
      await t.tap(find.text('Tamaño'));
      await t.pump();
      expect(orden(t), ['Sonatas', 'Vals 2', 'Vals 10', 'Canción de cuna', 'Foto del himno']);
      await t.tap(find.text('PDF').first);
      await t.pump();
      expect(orden(t), ['Sonatas', 'Vals 2', 'Vals 10', 'Canción de cuna']);
      await t.tap(find.byTooltip('Elegir todas'));
      await t.pump();
      expect(find.textContaining('3 elegidas'), findsOneWidget);
      await t.tap(casilla('Vals 10.pdf'));
      await t.pump();
      expect(find.textContaining('2 elegidas'), findsOneWidget);
      // Lo elegido se conserva al entrar en otra carpeta.
      await t.tap(find.text('Sonatas'));
      await esperar(t);
      await t.longPress(find.text('Sonata.pdf'));
      await t.pump();
      expect(find.textContaining('3 elegidas'), findsOneWidget);
      await t.binding.handlePopRoute();
      await esperar(t);
      await foto(t, 'c-carpeta-$nombre');
      expect(t.takeException(), isNull);
      await t.tap(find.text('Añadir a una colección'));
      await esperar(t);
      await t.enterText(find.byType(TextField).last, 'Concierto de Navidad');
      await t.pump();
      await t.tap(find.text('Crear'));
      await esperar(t);
      final c = a.colecciones.single;
      expect(c.piezas.map((p) => p.partitura.nombre), ['Vals 2.pdf', 'Canción de cuna.pdf', 'Sonata.pdf']);
      expect(c.piezas.last.partitura.sub, ['Sonatas']);
      expect(find.textContaining('Añadidas 3 partituras a «Concierto de Navidad»'), findsOneWidget);
      expect(find.textContaining('elegidas'), findsNothing);
      await t.binding.handlePopRoute();
      await esperar(t);
      await foto(t, 'c-inicio-$nombre');
    });
  }

  testWidgets('elegir como en Keep: dejando pulsado uno, y los demás de un toque', (t) async {
    final a = Ajustes();
    await poner(t, Carpeta(), a, const Size(384, 832));
    await pestana(t, 'Tus sitios');
    await t.pump();
    await hastaVer(t, find.text('Pendrive'));
    await t.tap(find.text('Pendrive'));
    await esperar(t);
    await hastaVer(t, find.text('Sonatas'));
    expect(find.byType(Checkbox), findsNothing);
    final sitio = t.getTopLeft(find.text('Vals 10.pdf'));
    await t.longPress(find.text('Vals 10.pdf'));
    await t.pump();
    await t.tap(find.text('Vals 2.pdf'));
    await t.pump();
    expect(find.textContaining('2 elegidas'), findsOneWidget);
    expect(t.getTopLeft(find.text('Vals 10.pdf')), sitio); // nada se mueve
    await foto(t, 'c-keep');
    await t.tap(find.text('Vals 2.pdf'));
    await t.pump();
    expect(find.textContaining('1 elegida'), findsOneWidget);
    // Atrás deja de elegir, sin salir.
    await t.binding.handlePopRoute();
    await esperar(t);
    expect((find.byType(Checkbox).evaluate().length, find.text('Vals 2.pdf').evaluate().length), (0, 1));
    await t.tap(find.byTooltip('Poner las casillas'));
    await t.pump();
    expect((find.byType(Checkbox).evaluate().length, a.casillas), (5, true));
    await foto(t, 'c-casillas');
    expect(t.takeException(), isNull);
  });

  testWidgets('en Inicio: opciones de la colección y confirmar al salir', (t) async {
    final a = Ajustes()..colecciones.addAll([Coleccion('Ensayo'), Coleccion('Boda')]);
    await poner(t, Carpeta(), a, const Size(384, 832));
    await pestana(t, 'Colecciones');
    await t.pumpAndSettle();
    await t.longPress(find.text('Ensayo'));
    await t.pumpAndSettle();
    await foto(t, 'c-opciones');
    await t.tap(find.text('Cambiar el nombre…'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Concierto');
    await t.pump();
    await t.tap(find.text('Aceptar'));
    await t.pumpAndSettle();
    expect([for (final c in a.colecciones) c.nombre], ['Concierto', 'Boda']);
    await t.tap(find.byTooltip('Opciones de Boda'));
    await t.pumpAndSettle();
    await t.tap(find.text('Eliminar…'));
    await t.pumpAndSettle();
    await t.tap(find.text('Eliminar'));
    await t.pumpAndSettle();
    expect([for (final c in a.colecciones) c.nombre], ['Concierto']);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('¿Salir de TotalAtril?'), findsOneWidget);
    expect(find.text('No hay cambios sin guardar.'), findsOneWidget);
    await foto(t, 'c-salir');
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('colección: repetir, nota, mover, quitar y tocar seguida', skip: lib == null, (t) async {
    final a = Ajustes()..casillas = true
      ..anotarUbicacion(const Ubicacion(usb, 'Tarjeta o USB › Partituras', carpeta: true))
      ..colecciones.add(Coleccion('Ensayo', [
        for (final (i, n) in ['Uno.pdf', 'Dos.pdf', 'Tres.pdf'].indexed) Pieza(Reciente(['$usb/document/$i'], n)),
      ]));
    final f = CarpetaConPdf();
    await poner(t, f, a, const Size(800, 1232));
    await t.tap(find.text('Ensayo'));
    await esperar(t);
    final c = a.colecciones.single;
    List<String> nombres() => [for (final p in c.piezas) p.partitura.nombre.split('.').first];
    await t.tap(find.byTooltip('Opciones de la pieza 1'));
    await esperar(t);
    await t.tap(find.text('Repetir esta pieza'));
    await esperar(t);
    expect(nombres(), ['Uno', 'Uno', 'Dos', 'Tres']);
    // La repetida, al final, como bis.
    final asa = find.byIcon(Icons.drag_handle);
    final g = await t.startGesture(t.getCenter(asa.at(1)));
    for (var i = 0; i < 12; i++) {
      await g.moveBy(const Offset(0, 14));
      await t.pump(const Duration(milliseconds: 30));
    }
    await g.up();
    await esperar(t);
    expect(nombres(), ['Uno', 'Dos', 'Tres', 'Uno']);
    await t.tap(find.byTooltip('Opciones de la pieza 4'));
    await esperar(t);
    await t.tap(find.text('Poner una nota'));
    await esperar(t);
    await t.enterText(find.byType(TextField), 'Bis');
    await t.pump();
    await t.tap(find.text('Aceptar'));
    await esperar(t);
    expect(c.piezas.last.nota, 'Bis');
    // Añadir de una carpeta conocida: allí un toque elige.
    await t.tap(find.byTooltip('Añadir partituras'));
    await esperar(t);
    await t.tap(find.text('Tarjeta o USB › Partituras').last);
    await esperar(t);
    await t.tap(find.text('Vals 2.pdf'));
    await t.pump();
    await foto(t, 'c-anadir');
    await t.tap(find.text('Añadir'));
    await esperar(t);
    expect(nombres(), ['Uno', 'Dos', 'Tres', 'Uno', 'Vals 2']);
    await foto(t, 'c-coleccion');
    // Quitar pregunta antes.
    await t.tap(casilla('Dos.pdf'));
    await t.tap(casilla('Tres.pdf'));
    await t.pump();
    await t.tap(find.text('Quitar'));
    await esperar(t);
    await t.tap(find.text('Quitar').last);
    await esperar(t);
    expect(nombres(), ['Uno', 'Uno', 'Vals 2']);
    // Seguida: tras la última página, la pieza siguiente; hacia atrás, el final de la anterior.
    await t.tap(find.text('Tocar desde el principio'));
    await hastaVer(t, find.byType(Visor));
    VisorState v() => t.state<VisorState>(find.byType(Visor).last);
    expect(v().widget.titulo, '1 de 3. Uno.pdf');
    await foto(t, 'c-tocar');
    for (var i = 0; i < 4; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await esperar(t);
    }
    for (var i = 0; i < 8 && v().widget.titulo != '2 de 3. Uno.pdf · Bis'; i++) {
      await esperar(t);
    }
    expect((v().widget.titulo, v().pagina), ('2 de 3. Uno.pdf · Bis', 0));
    await t.sendKeyEvent(LogicalKeyboardKey.pageUp);
    for (var i = 0; i < 8 && v().widget.titulo != '1 de 3. Uno.pdf'; i++) {
      await esperar(t);
    }
    await esperar(t);
    expect((v().widget.titulo, v().pagina), ('1 de 3. Uno.pdf', 3));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await esperar(t);
    expect(find.text('Tocar desde el principio'), findsOneWidget);
    // Eliminar la lista no toca los archivos.
    await t.tap(find.byTooltip('Más opciones'));
    await esperar(t);
    await t.tap(find.text('Eliminar la colección'));
    await esperar(t);
    await t.tap(find.text('Eliminar'));
    await esperar(t);
    expect(a.colecciones, isEmpty);
    expect(find.text('Colecciones'), findsOneWidget);
  });

  testWidgets('compartir una o varias, con o sin anotaciones, y mostrar la ubicación', (t) async {
    final f = Carpeta(), a = Ajustes()..casillas = true;
    a.ponerCopia(Reciente(['$usb/document/v2'], 'Vals 2.pdf'), const Copia('$usb/document/ano', 'Vals 2 2026-12-29.pdf', '2026-12-29'));
    await poner(t, f, a, const Size(360, 780));
    await pestana(t, 'Tus sitios');
    await t.pump();
    await hastaVer(t, find.text('Pendrive'));
    await t.tap(find.text('Pendrive'));
    await esperar(t);
    Future<void> opcion(String n, String x) async {
      await t.tap(find.byTooltip('Opciones de $n'));
      await esperar(t);
      if (x == 'Compartir…') await foto(t, 'c-menu');
      await t.tap(find.text(x));
      await esperar(t);
    }

    await opcion('Vals 10.pdf', 'Compartir…');
    expect(f.enviados, [['copia de $usb/document/v10']]);
    // Con copia anotada se pregunta cuál.
    await opcion('Vals 2.pdf', 'Compartir…');
    expect(f.enviados.length, 1);
    await t.tap(find.text('La copia anotada'));
    await esperar(t);
    expect(f.enviados.last, ['copia de $usb/document/ano']);
    // Varias; cancelar no envía nada.
    await t.tap(casilla('Vals 2.pdf'));
    await t.tap(casilla('Foto del himno.jpg'));
    await t.pump();
    await foto(t, 'c-varias');
    await t.tap(find.text('Compartir'));
    await esperar(t);
    await t.tap(find.text('Cancelar'));
    await esperar(t);
    expect(f.enviados.length, 2);
    await t.tap(find.text('Compartir'));
    await esperar(t);
    await t.tap(find.text('Los originales'));
    await esperar(t);
    expect(f.enviados.last, ['copia de $usb/document/v2', 'copia de $usb/document/f']);
    await opcion('Vals 2.pdf', 'Mostrar ubicación');
    await foto(t, 'c-ubicacion');
    expect(find.text('Copia anotada'), findsOneWidget);
    await t.tap(find.text('Abrir la carpeta').first);
    await esperar(t);
    expect(f.vistas, ['$usb/document/v2']);
    // Si no se puede preparar, se dice y no se envía.
    f.faltan.add('$usb/document/v10');
    await opcion('Vals 10.pdf', 'Compartir…');
    expect(f.enviados.length, 3);
    expect(find.textContaining('No se ha podido compartir'), findsOneWidget);
  });

  testWidgets('con la letra del sistema muy grande no se desborda', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final a = Ajustes()..casillas = true..colecciones.add(Coleccion('Concierto de primavera', [Pieza(Reciente(['x/1'], 'Kyrie.pdf'))]));
    await poner(t, Carpeta(), a, const Size(360, 780));
    await pestana(t, 'Colecciones');
    await t.pump();
    await t.tap(find.text('Concierto de primavera'));
    await esperar(t);
    await t.tap(find.byTooltip('Opciones de la pieza 1'));
    await esperar(t);
    expect(t.takeException(), isNull);
    await t.binding.handlePopRoute();
    await esperar(t);
    await t.binding.handlePopRoute();
    await esperar(t);
    await pestana(t, 'Tus sitios');
    await t.pump();
    await hastaVer(t, find.text('Pendrive'));
    await t.tap(find.text('Pendrive'));
    await esperar(t);
    await t.tap(casilla('Vals 2.pdf'));
    await t.pump();
    await foto(t, 'c-grande');
    await t.scrollUntilVisible(find.byTooltip('Opciones de Vals 2.pdf'), 80, scrollable: find.byType(Scrollable).last);
    await t.pump();
    await t.tap(find.byTooltip('Opciones de Vals 2.pdf'));
    await esperar(t);
    expect(t.takeException(), isNull);
  });

  testWidgets('se guardan y se vuelven a leer', (t) async {
    await t.runAsync(() async {
      final d = Directory.systemTemp.createTempSync('atril');
      addTearDown(() => d.deleteSync(recursive: true));
      final f = File('${d.path}/ajustes.json');
      final a = await Ajustes.cargar(f)
        ..colecciones.add(Coleccion('Misa', [Pieza(Reciente(['x/1'], 'Kyrie.pdf', sub: ['Misas']), nota: 'En re')]))
        ..ordenarPor(Columna.fecha)
        ..ordenarPor(Columna.fecha)
        ..papel = Papel.noche
        ..seguir = true;
      await a.guardar();
      final b = await Ajustes.cargar(f);
      expect(b.colecciones.single.json, a.colecciones.single.json);
      expect((b.orden, b.alReves, b.papel, b.seguir), (Columna.fecha, true, Papel.noche, true));
      // El permiso de lo que está en una colección no se devuelve.
      expect(b.usa('x/1'), isTrue);
    });
  });
}
