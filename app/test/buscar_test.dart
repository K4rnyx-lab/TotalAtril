// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// El buscador: cómo se escribe, los filtros, los repetidos y la pantalla.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:totalatril/abridor.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/archivos.dart';
import 'package:totalatril/buscar.dart';
import 'package:totalatril/busqueda.dart';
import 'package:totalatril/indice.dart';
import 'package:totalatril/main.dart';
import 'package:pdfrx/pdfrx.dart';

import 'fuentes_de_prueba.dart';
import 'inicio_test.dart' show Falsos, esperar, foto, hastaVer, lib, usb;

String doc(String x) => '$usb/document/1A2B-3C4D%3APartituras%2F${Uri.encodeComponent(x)}';
final dia = DateTime(2026, 5, 10, 12);
Elemento f(String ruta, int tamano, [DateTime? fecha]) =>
    Elemento(doc(ruta), ruta.split('/').last, tamano: tamano, fecha: fecha ?? dia);
Elemento c(String ruta) => Elemento(doc(ruta), ruta.split('/').last, carpeta: true);

/// Un pendrive con carpetas de verdad.
class Arbol extends Falsos {
  bool puesto = true;
  final arbol = <String, List<Elemento>>{
    usb: [
      c('Beethoven'),
      c('Pasodobles'),
      c('Copias'),
      f('Sonata en Do para piano.pdf', 300000),
      f('Vals 10.pdf', 210000),
      f('Vals 2.pdf', 200000),
      f('leeme.rtf', 900),
    ],
    doc('Beethoven'): [
      f('Beethoven/Claro de luna.pdf', 420000),
      f('Beethoven/Claro de luna - Anotada 2026-12-28.pdf', 450000, DateTime(2026, 12, 28)),
      f('Beethoven/Sonatina en Sol.jpg', 2400000),
    ],
    doc('Pasodobles'): [f('Pasodobles/España cañí.pdf', 150000), f('Pasodobles/Suspiros de España.pdf', 160000), c('Pasodobles/Laúd')],
    doc('Pasodobles/Laúd'): [f('Pasodobles/Laúd/Mazurca de las sombrillas.png', 90000)],
    doc('Copias'): [f('Copias/Vals 2 (1).pdf', 200000, dia.add(const Duration(seconds: 1))), f('Copias/Vals 2.pdf', 205000)],
  };
  @override
  Future<List<Elemento>> listar(String carpeta) async => puesto ? arbol[carpeta]! : throw Exception('no está');
}

Ajustes ajustes() => Ajustes()..anotarUbicacion(const Ubicacion(usb, 'Tarjeta o USB › Partituras', carpeta: true));

void main() {
  setUpAll(() async {
    await cargarFuentes();
    if (lib != null) {
      Pdfrx.pdfiumModulePath = lib;
      await pdfrxInitialize();
    }
  });

  test('cómo se escribe', () {
    bool v(String q, String n, {bool ext = false}) {
      final x = sinAcentos(n), k = Consulta(q, extensiones: ext);
      return k.vale(x, [x]);
    }

    for (final (q, n, si) in [
      ('', 'lo que sea.pdf', true),
      ('CANCION cuna', 'Canción de cuna.pdf', true),
      ('cuna canción', 'Canción de cuna.pdf', true),
      ('"cuna cancion"', 'Canción de cuna.pdf', false),
      ('"claro de luna"', 'Claro de luna.pdf', true),
      ('"claro de lu', 'Claro de luna.pdf', true), // a medio escribir
      ('sonata -piano', 'Sonata para piano.pdf', false),
      ('sonata -piano', 'Sonata para laúd.pdf', true),
      ('sonata -"para piano"', 'Sonata piano.pdf', true),
      ('vals O mazurca', 'Mazurca.pdf', true),
      ('vals OR mazurca', 'Polca.pdf', false),
      ('vals O', 'Vals.pdf', true),
      ('bach vals O mazurca', 'Mazurca.pdf', false),
      ('mari*', 'La Marina.pdf', true),
      ('mari*', 'Amarillo.pdf', false),
      ('*.pdf', 'Vals.PDF', true),
      ('*.pdf', 'Vals.jpg', false),
      ('vals *.jp?g *.png', 'Vals.png', true),
      ('vals *.jp?g *.png', 'Vals.jpeg', true),
      ('vals -*.png', 'Vals.png', false),
      ('vals*.pdf', 'Vals 2.pdf', true),
      ('vals*.pdf', 'Un vals.pdf', false),
      ('n.º 3', 'Estudio n.º 3.pdf', true),
      ('-', 'x.pdf', true),
    ]) {
      expect(v(q, n), si, reason: '«$q» en «$n»');
    }
    for (final (q, n, si) in [('pdf', 'a.pdf', true), ('.pdf, png', 'a.png', true), ('-png', 'a.png', false), ('jp*', 'a.pdf', false), ('"mi foto*.jpg"', 'Mi foto 2.jpg', true)]) {
      expect(v(q, n, ext: true), si, reason: 'extensión «$q» en «$n»');
    }
  });

  test('las opciones se guardan y se leen iguales', () {
    final x = Filtros()
      ..texto = 'vals'
      ..clases = {Clase.pdf}
      ..campos = {Campo.dentro}
      ..lugares = {usb}
      ..dentroDe = ['Laúd']
      ..cuando = Cuando.entre
      ..desde = dia
      ..minimo = 100
      ..duplicados = true
      ..criterios = {Criterio.contenido};
    final y = Filtros.leer(jsonDecode(jsonEncode(x.json)));
    expect(jsonEncode(y.json), jsonEncode(x.json));
    expect(y.puestos.length, 7);
    for (final (_, quitar) in y.puestos) {
      quitar();
    }
    expect(y.puestos, isEmpty);
    expect(jsonEncode(Filtros.leer('roto').json), jsonEncode(Filtros().json));
  });

  test('recorre las carpetas, filtra y encuentra repetidos', () async {
    final a = ajustes(), arbol = Arbol();
    final d = Directory.systemTemp.createTempSync('indice');
    addTearDown(() => d.deleteSync(recursive: true));
    final i = Indice(arbol, a, d);
    await i.actualizar();
    expect(i.cuantos(usb), 11);
    List<String> ver(void Function(Filtros) f, {String t = ''}) {
      final x = Filtros()..texto = t;
      f(x);
      return [for (final h in filtrar(i.todo, x, i, ahora: DateTime(2026, 12, 29))) h.e.nombre]..sort(compararNombres);
    }

    expect(ver((_) {}, t: 'pasodobles'), ['España cañí.pdf', 'Laúd', 'Mazurca de las sombrillas.png', 'Pasodobles', 'Suspiros de España.pdf']);
    expect(ver((f) => f.campos = {Campo.nombre}, t: 'pasodobles'), ['Pasodobles']);
    expect(ver((f) => f.clases = {Clase.imagen}), ['Mazurca de las sombrillas.png', 'Sonatina en Sol.jpg']);
    expect(ver((f) => f.dentroDe = ['Pasodobles', 'Laúd']), ['Mazurca de las sombrillas.png']);
    expect(ver((f) => f.anotadas = Anotadas.copias), ['Claro de luna - Anotada 2026-12-28.pdf']);
    expect(ver((f) => f.cuando = Cuando.semana), ['Claro de luna - Anotada 2026-12-28.pdf']);
    expect(ver((f) => f.minimo = 1024), ['Sonatina en Sol.jpg']);
    expect(ver((f) => f.extensiones = 'png'), ['Mazurca de las sombrillas.png']);
    // Con el principio basta, pero al quitar hay que ponerla entera.
    expect(ver((f) => f.extensiones = 'pn'), ['Mazurca de las sombrillas.png']);
    expect(ver((f) => f.extensiones = '-pn'), contains('Mazurca de las sombrillas.png'));

    // La ficha y lo escrito encima también se buscan, se llegue por donde se llegue.
    final claro = doc('Beethoven/Claro de luna.pdf');
    a.ponerFicha(claro, Ficha(otros: 'Moonlight', compositor: 'Beethoven', favorita: true));
    a.ponerCopia(Reciente([claro], 'Claro de luna.pdf'), Copia(doc('Beethoven/Claro de luna - Anotada 2026-12-28.pdf'), 'x', '2026-12-28'));
    a.ponerEscrito([claro], 'Aquí más despacio');
    // La copia anotada comparte la ficha del original.
    const conCopia = ['Claro de luna - Anotada 2026-12-28.pdf', 'Claro de luna.pdf'];
    expect(ver((_) {}, t: 'moonlight'), conCopia);
    expect(ver((_) {}, t: 'mas DESPACIO'), ['Claro de luna.pdf']);
    expect(ver((f) => f.favoritas = true), conCopia);
    expect(ver((f) => f.compositor = 'beethoven'), conCopia);
    expect(ver((f) => f.anotadas = Anotadas.con).length, 2);

    Future<List<List<String>>> rep(Set<Criterio> c) async => [
          for (final g in await repetidos(filtrar(i.todo, Filtros(), i), c, (l) async => [l]))
            [for (final h in g) h.e.nombre]..sort(compararNombres),
        ];
    // «Vals 2 (1)» es el mismo archivo con 1 s de diferencia; el otro «Vals 2» tiene otro tamaño.
    expect(await rep(Filtros().criterios), [['Vals 2 (1).pdf', 'Vals 2.pdf']]);
    expect((await rep({Criterio.nombre})).single.length, 3);
    final g = (await repetidos(filtrar(i.todo, Filtros(), i), Filtros().criterios, (l) async => [l])).single;
    expect(aConservar(g, i).$1.e.nombre, 'Vals 2.pdf');

    // Sin el pendrive sale lo de la última vez.
    arbol.puesto = false;
    final j = Indice(arbol, a, d);
    await j.actualizar();
    expect(j.falta(usb), isTrue);
    expect(j.cuantos(usb), 11);
    expect(jsonEncode([for (final h in j.todo) [h.e.id, h.lugar, h.sub]]), jsonEncode([for (final h in i.todo) [h.e.id, h.lugar, h.sub]]));
  });

  test('en disco: compara por dentro y lee el texto de los PDF', () async {
    final d = Directory.systemTemp.createTempSync('buscar');
    addTearDown(() => d.deleteSync(recursive: true));
    final x = Directory('${d.path}/x')..createSync();
    File('${d.path}/a.jpg').writeAsBytesSync(List.filled(300000, 1));
    File('${x.path}/b.jpg').writeAsBytesSync(List.filled(300000, 1));
    File('${x.path}/c.jpg').writeAsBytesSync([...List.filled(299999, 1), 2]);
    File('assets/ejemplo.pdf').copySync('${x.path}/ejemplo.pdf');
    File('${x.path}/roto.pdf').writeAsStringSync('%PDF-1.4 nada');
    final i = Indice(ArchivosDisco(), Ajustes()..anotarUbicacion(Ubicacion(d.path, 'x', carpeta: true)));
    await i.actualizar();
    final g = await repetidos([...i.todo], {Criterio.contenido}, i.iguales);
    expect([for (final h in g.single) h.e.nombre]..sort(), ['a.jpg', 'b.jpg']);
    if (lib == null) return;
    await i.leerDentro([...i.todo]);
    final e = i.todo.firstWhere((h) => h.e.nombre == 'ejemplo.pdf');
    expect(i.leido(e), isTrue);
    expect(i.dentro(e).length, greaterThan(10));
    expect(i.haciendo, isNull);
    final palabra = RegExp(r'[a-z]{5,}').firstMatch(i.dentro(e))![0]!;
    expect(filtrar(i.todo, Filtros()..texto = palabra..campos = {Campo.dentro}, i).single.e.nombre, 'ejemplo.pdf');
  });

  test('con 30.000 archivos va deprisa', () {
    final l = [for (var n = 0; n < 30000; n++) Hallado(Elemento('$usb/document/$n', 'Sonatina número $n en Sol.pdf', tamano: n), usb, 'Memoria › Música', const [])];
    final i = Indice(Falsos(), ajustes());
    filtrar(l, Filtros()..texto = 'sonatina', i); // la primera vez prepara los nombres
    final r = Stopwatch()..start();
    final s = filtrar(l, Filtros()..texto = 'sol 2999', i)..sort((a, b) => a.orden.compareTo(b.orden));
    expect(s.length, 13); // 2999, 12999, 22999 y del 29990 al 29999
    expect(r.elapsedMilliseconds, lessThan(1500));
  });

  testWidgets('tumbado y con el teclado se ve lo encontrado; al girar no se pierde lo escrito', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(860, 411);
    addTearDown(t.view.reset);
    final a = ajustes(), nada = Directory('${Directory.systemTemp.path}/atril-pruebas-nada-$pid');
    await t.pumpWidget(RepaintBoundary(key: const Key('foto'), child: TotalAtril(abridor: Abridor(Arbol(), a, nada))));
    await esperar(t);
    await t.tap(find.text('Buscar'));
    await esperar(t);
    final casilla = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Nombre, autor…');
    // Con tan poco alto, las opciones no van al lado: quitarían sitio.
    expect(find.text('Qué enseñar'), findsNothing);
    t.view.viewInsets = const FakeViewPadding(bottom: 245);
    await t.enterText(casilla, 'vals');
    await esperar(t);
    await foto(t, 'b-rendija');
    final r = t.getRect(find.textContaining('Vals 2', findRichText: true).first);
    expect(r.top < 411 - 245, isTrue, reason: '$r');
    expect(find.byType(AppBar), findsNothing);
    final campo = t.state<EditableTextState>(find.descendant(of: casilla, matching: find.byType(EditableText)));
    t.view.viewInsets = FakeViewPadding.zero;
    t.view.physicalSize = const Size(411, 860);
    await esperar(t);
    expect(t.state<EditableTextState>(find.descendant(of: casilla, matching: find.byType(EditableText))), same(campo));
    expect(campo.textEditingValue.text, 'vals');
  });

  final caja = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Nombre, autor…');
  for (final (n, s) in const [('movil', Size(360, 740)), ('tableta', Size(1280, 800)), ('tumbado', Size(740, 360))]) {
    testWidgets('la pantalla en $n', (t) async {
      t.view.physicalSize = s;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final a = ajustes(), nada = Directory('${Directory.systemTemp.path}/atril-pruebas-nada-$pid');
      await t.pumpWidget(RepaintBoundary(key: const Key('foto'), child: TotalAtril(abridor: Abridor(Arbol(), a, nada))));
      await esperar(t);
      await t.ensureVisible(find.text('Buscar'));
      await foto(t, 'b0-$n');
      await t.tap(find.text('Buscar'));
      await esperar(t);
      await hastaVer(t, find.text('11'));
      expect(find.text('11'), findsWidgets);
      await foto(t, 'b1-$n');
      await t.enterText(caja, 'vals');
      await esperar(t);
      expect(find.textContaining('Vals 10.pdf', findRichText: true), findsOneWidget);
      await t.pump(const Duration(seconds: 4));
      expect(a.historial, ['vals']);
      await foto(t, 'b2-$n');

      final panel = s.width >= 840;
      if (!panel) {
        await t.tap(find.byTooltip('Opciones').evaluate().isEmpty ? find.text('Opciones') : find.byTooltip('Opciones'));
        await esperar(t);
      }
      if (find.widgetWithText(FilterChip, 'Nombre').hitTestable().evaluate().isNotEmpty) {
        // Al marcar y desmarcar, nada cambia de tamaño ni de sitio.
        List<Rect> sitios() => [for (final e in find.byType(FilterChip).evaluate()) t.getRect(find.byWidget(e.widget))];
        final antes = sitios();
        await t.tap(find.widgetWithText(FilterChip, 'Nombre').hitTestable());
        await esperar(t);
        expect(sitios(), antes);
        await t.tap(find.widgetWithText(FilterChip, 'Nombre').hitTestable());
        await esperar(t);
      }
      await foto(t, 'b3-$n');
      final chip = find.widgetWithText(FilterChip, 'Solo duplicados');
      await t.scrollUntilVisible(chip, 120, scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first);
      await t.ensureVisible(chip);
      await t.pump();
      await t.tap(chip);
      await esperar(t);
      if (!panel) {
        await t.tap(find.textContaining('Ver 1 grupo'));
        await esperar(t);
      }
      expect(find.textContaining('Yo conservaría esta'), findsOneWidget);
      await foto(t, 'b4-$n');

      // Una ficha, y buscar por ella.
      await t.tap(find.text('Limpiar todo').first);
      await esperar(t);
      if (find.byType(PantallaBuscar).evaluate().isEmpty) fail('se ha salido');
      await t.enterText(caja, 'cañi');
      await esperar(t);
      await t.tap(find.byTooltip('Opciones de España cañí.pdf'));
      await esperar(t);
      await t.tap(find.text('Ficha…'));
      await esperar(t);
      await t.enterText(find.widgetWithText(TextField, 'Autor'), 'Pascual Marquina');
      await foto(t, 'b5-$n');
      await t.ensureVisible(find.text('Favorita'));
      await t.tap(find.text('Favorita'));
      await t.tap(find.widgetWithText(FilledButton, 'Guardar'));
      await esperar(t);
      await t.enterText(caja, 'marquina');
      await esperar(t);
      expect(find.textContaining('España cañí.pdf', findRichText: true), findsOneWidget);
      await foto(t, 'b6-$n');
      await t.pump(const Duration(seconds: 4));
    });
  }
}
