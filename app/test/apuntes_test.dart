// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Las notas escritas: guardar, buscar, listas, etiquetas, papelera, su partitura e Inicio.
import 'dart:io';
import 'dart:ui' show ImageByteFormat, PictureRecorder;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/apuntes.dart';
import 'package:totalatril/apuntes_ui.dart';
import 'package:totalatril/archivos.dart';
import 'package:totalatril/fotos_nota.dart';
import 'package:totalatril/documento.dart';
import 'package:totalatril/imprimir.dart';
import 'package:totalatril/nota_pdf.dart';
import 'package:totalatril/tinta.dart';
import 'package:totalatril/trazos.dart';
import 'package:totalatril/visor.dart';

import 'cabe.dart';
import 'colecciones_test.dart' show CarpetaConPdf;
import 'fuentes_de_prueba.dart';
import 'inicio_test.dart' show capturas, esperar, foto, hastaVer, lib, poner, usb;

class _Comparte extends CarpetaConPdf {
  final textos = <String>[], mandados = <String>[];
  @override
  Future<void> enviar(List<String> rutas) async => mandados.addAll(rutas);
  @override
  bool get puedeFoto => true;
  @override
  Future<bool> foto(String ruta) async {
    File(ruta).writeAsBytesSync(File(_foto).readAsBytesSync());
    return true;
  }

  @override
  bool get puedeCompartir => true;
  @override
  Future<void> enviarTexto(String texto, String titulo) async => textos.add('$titulo|$texto');
}

/// Cualquier imagen de la app sirve de foto.
final _foto = Directory('assets').listSync(recursive: true).whereType<File>().map((f) => f.path).firstWhere((x) => x.endsWith('.png') || x.endsWith('.jpg') || x.endsWith('.webp'));

Ajustes _datos() {
  final a = Ajustes()
    ..anotar(Reciente(['$usb/document/v10'], 'Vals 10.pdf'))
    ..anotar(Reciente(['$usb/document/v2'], 'Vals 2.pdf'));
  final d = DateTime.now();
  for (final (i, x) in [
    Apunte(titulo: 'Concierto de Navidad', lista: [Punto('Afinar la bandurria'), Punto('Púas de repuesto', true), Punto('Atril plegable y pinzas'), Punto('Llegar media hora antes')], color: ColorNota.amarillo, fijado: true, etiquetas: ['Conciertos']),
    Apunte(titulo: 'Digitación del trío', texto: 'Empezar en quinta posición y bajar a primera en el compás 24. Trémolo solo en la repetición.', color: ColorNota.azul, partitura: Reciente(['$usb/document/v2'], 'Vals 2.pdf'), etiquetas: ['Estudio']),
    Apunte(titulo: 'Comprar', lista: [Punto('Cuerdas de laúd'), Punto('Cañas')], color: ColorNota.verde),
    Apunte(texto: 'Preguntar por la partitura de la jota vieja.'),
    Apunte(titulo: 'Ensayo del martes', texto: 'Repasar entradas.\nCuidado con el calderón.', color: ColorNota.rosa, etiquetas: ['Rondalla', 'Conciertos']),
    Apunte(titulo: 'Repertorio antiguo', texto: 'Lo que ya no se toca.', archivado: true),
  ].indexed) {
    x.cambiado = d.subtract(Duration(minutes: i));
    a.apuntes.todos.add(x);
  }
  return a;
}

/// El botón de la barra y la pestaña de Inicio se llaman igual. De pie en el móvil, la barra va abajo; en lo demás, a la izquierda.
Finder _notas(WidgetTester t, {required bool barra}) {
  final f = find.byTooltip('Notas'), z = t.view.physicalSize / t.view.devicePixelRatio;
  double orden(Element e) {
    final c = t.getCenter(find.byElementPredicate((x) => x == e));
    return z.width < 600 ? -c.dy : c.dx;
  }

  final l = f.evaluate().toList()..sort((x, y) => orden(x).compareTo(orden(y)));
  return find.byElementPredicate((x) => x == (barra ? l.first : l.last));
}

Future<void> _opcion(WidgetTester t, String x) async {
  await t.tap(find.text(x).last);
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    if (lib != null) {
      Pdfrx.pdfiumModulePath = lib;
      await pdfrxInitialize();
    }
    await cargarFuentes();
  });

  test('se guardan y se leen; un archivo dañado se aparta', () async {
    final dir = await Directory.systemTemp.createTemp('notas');
    addTearDown(() => dir.delete(recursive: true));
    final f = File('${dir.path}/ajustes.json');
    final a = await Ajustes.cargar(f);
    final x = Apunte(titulo: 'Uno', lista: [Punto('a'), Punto('b', true)], color: ColorNota.rojo, fijado: true, etiquetas: ['E'], partitura: Reciente(['$usb/document/v2'], 'Vals 2.pdf'));
    a.apuntes.cambiar(x);
    a.apuntes.cambiar(Apunte(texto: 'Dos', tirado: DateTime(2027, 1, 2)));
    a.apuntes.orden = OrdenNotas.titulo;
    await a.apuntes.guardar();
    final b = (await Ajustes.cargar(f)).apuntes;
    expect([for (final n in b.todos) n.json], [for (final n in a.apuntes.todos) n.json]);
    expect(b.orden, OrdenNotas.titulo);
    expect(b.en(SitioNotas.notas).single.hechos, 1);
    expect(b.en(SitioNotas.papelera).single.nombre, 'Dos');

    final n = File('${dir.path}/notas.json')..writeAsStringSync('{"notas": [{"id"');
    final c = (await Ajustes.cargar(f)).apuntes;
    expect(c.todos, isEmpty);
    expect(dir.listSync().where((e) => e.path.endsWith('.roto')), hasLength(1));
    await c.guardar();
    expect(n.readAsStringSync(), contains('"notas":[]'));
  });

  test('buscar, filtrar, ordenar, convertir y seguir a la partitura', () {
    final a = _datos(), n = a.apuntes;
    expect(n.en(SitioNotas.notas).first.titulo, 'Concierto de Navidad');
    expect(n.en(SitioNotas.notas, busca: 'puas').single.titulo, 'Concierto de Navidad');
    expect(n.en(SitioNotas.notas, busca: 'vals').single.titulo, 'Digitación del trío');
    expect(n.en(SitioNotas.notas, etiquetas: {'Conciertos'}), hasLength(2));
    expect(n.en(SitioNotas.notas, listas: true), hasLength(2));
    expect(n.en(SitioNotas.notas, color: ColorNota.verde).single.titulo, 'Comprar');
    expect(n.en(SitioNotas.archivo).single.titulo, 'Repertorio antiguo');
    expect(n.etiquetas, ['Conciertos', 'Estudio', 'Rondalla']);
    n.orden = OrdenNotas.titulo;
    expect([for (final x in n.en(SitioNotas.notas)) x.nombre].skip(1).first, 'Comprar');

    final x = n.todos[1], r = a.recientes.first;
    expect(n.cuantasDe(r), 1);
    a.renombrado('$usb/document/v2', const Elemento('$usb/document/v2b', 'Vals De Ana.pdf'));
    expect(x.partitura!.nombre, 'Vals De Ana.pdf');
    expect(n.cuantasDe(a.recientes.first), 1);
    expect(a.usa('$usb/document/v2b'), isTrue);

    final y = Apunte(texto: 'uno\n\ndos');
    y.aLista();
    expect([for (final p in y.lista!) p.texto], ['uno', 'dos']);
    y.aTexto();
    expect(y.texto, 'uno\ndos');
    expect(n.todos.first.entero, contains('☑ Púas de repuesto'));
  });

  for (final (n, s) in const [
    ('tableta', Size(1280, 752)), ('tabletapie', Size(800, 1232)), ('movil', Size(384, 832)), ('tumbado', Size(860, 387)), ('chico', Size(320, 568)), //
  ]) {
    testWidgets('las notas caben: $n', (t) async {
      enNegrita(t);
      final a = _datos();
      await poner(t, _Comparte(), a, s);
      // La de la barra y la de Inicio.
      expect(find.byTooltip('Notas'), findsAtLeastNWidgets(2));
      await t.tap(_notas(t, barra: false));
      await t.pumpAndSettle();
      await foto(t, 'no-$n-inicio');
      // En Inicio cada nota es una línea.
      expect(malCortados(t, menos: {'Tarjeta', 'Preguntar'}), isEmpty);
      expect(find.text('Digitación del trío'), findsOneWidget);

      await t.tap(_notas(t, barra: true));
      await t.pumpAndSettle();
      expect(find.byType(PantallaApuntes), findsOneWidget);
      await foto(t, 'no-$n-todas');
      expect(malCortados(t), isEmpty);
      await t.tap(find.byTooltip('Ver solo…'));
      await t.pumpAndSettle();
      expect(malCortados(t), isEmpty);
      await _opcion(t, 'Solo listas');
      expect(find.text('Digitación del trío'), findsNothing);
      expect(find.text('Concierto de Navidad'), findsOneWidget);
      await t.longPress(find.text('Concierto de Navidad'));
      await t.pumpAndSettle();
      await foto(t, 'no-$n-menu');
      expect(malCortados(t), isEmpty);
      await _opcion(t, 'Abrir');
      await foto(t, 'no-$n-lista');
      expect(malCortados(t), isEmpty);
      await t.tap(find.byTooltip('Color'));
      await t.pumpAndSettle();
      await foto(t, 'no-$n-color');
      expect(malCortados(t), isEmpty);
      await t.tap(find.byTooltip('Morado'));
      await t.pumpAndSettle();
      expect(a.apuntes.todos.first.color, ColorNota.morado);
      await t.tap(find.byTooltip('Etiquetas'));
      await t.pumpAndSettle();
      expect(malCortados(t), isEmpty);
      await t.tap(find.text('Listo'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Unir a una partitura'));
      await t.pumpAndSettle();
      await foto(t, 'no-$n-unir');
      expect(malCortados(t), isEmpty);
      await _opcion(t, 'Vals 10.pdf');
      expect(a.apuntes.todos.first.partitura!.nombre, 'Vals 10.pdf');
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('una nota nueva se guarda sola; vacía, no se queda', (t) async {
    final a = Ajustes();
    await poner(t, _Comparte(), a, const Size(384, 832));
    await t.tap(_notas(t, barra: true));
    await t.pumpAndSettle();
    await t.tap(find.text('Nota'));
    await t.pumpAndSettle();
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(a.apuntes.todos, isEmpty);

    await t.tap(find.text('Lista'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Elemento'), 'Cuerdas');
    await t.testTextInput.receiveAction(TextInputAction.next);
    await t.pumpAndSettle();
    expect(a.apuntes.todos.single.lista, hasLength(2));
    // Varias líneas pegadas: una para cada una.
    await t.enterText(find.widgetWithText(TextField, 'Elemento').last, 'Púas\nCañas\n');
    await t.pumpAndSettle();
    expect([for (final p in a.apuntes.todos.single.lista!) p.texto], ['Cuerdas', 'Púas', 'Cañas', '']);
    await t.tap(find.byType(Checkbox).first);
    await t.pumpAndSettle();
    expect(find.text('Hechos (1)'), findsOneWidget);
    // Quitar pregunta, si hay algo escrito.
    await t.tap(find.byTooltip('Quitar de la lista').at(1));
    await t.pumpAndSettle();
    expect(find.text('¿Quitar de la lista?'), findsOneWidget);
    await t.tap(find.text('Quitar'));
    await t.pumpAndSettle();
    expect([for (final p in a.apuntes.todos.single.lista!) p.texto], ['Cuerdas', 'Púas', '']);
    await t.tap(find.byTooltip('Convertir en texto'));
    await t.pumpAndSettle();
    expect(a.apuntes.todos.single.texto, 'Cuerdas\nPúas\n');
    await t.enterText(find.widgetWithText(TextField, 'Título'), 'Comprar');
    await t.tap(find.byTooltip('Etiquetas'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Etiqueta nueva'), 'tienda');
    await t.tap(find.text('Listo'));
    await t.pumpAndSettle();
    expect(a.apuntes.todos.single.etiquetas, ['Tienda']);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.text('Comprar'), findsOneWidget);
  });

  testWidgets('a la papelera pregunta, y de ahí se recupera o se elimina', (t) async {
    final a = _datos(), n = a.apuntes, ar = _Comparte();
    await poner(t, ar, a, const Size(1280, 752));
    await t.tap(_notas(t, barra: true));
    await t.pumpAndSettle();
    Future<void> menu(String x, String que) async {
      await t.tap(find.byTooltip('Opciones de $x'));
      await t.pumpAndSettle();
      await _opcion(t, que);
    }

    await menu('Comprar', 'Compartir…');
    expect(find.text('Las fotos'), findsNothing);
    await _opcion(t, 'Solo el texto');
    expect(ar.textos.single, startsWith('Comprar|Comprar'));
    await menu('Comprar', 'Archivar');
    expect(find.text('Comprar'), findsNothing);
    await t.tap(find.text('Archivo'));
    await t.pumpAndSettle();
    await menu('Comprar', 'Sacar del archivo');
    await t.tap(find.text('Notas').last);
    await t.pumpAndSettle();
    await menu('Comprar', 'Llevar a la papelera…');
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect(n.en(SitioNotas.papelera), isEmpty);
    await menu('Comprar', 'Llevar a la papelera…');
    await t.tap(find.text('Llevar'));
    await t.pumpAndSettle();
    await t.tap(find.text('Papelera'));
    await t.pumpAndSettle();
    await foto(t, 'no-papelera');
    await menu('Comprar', 'Recuperar');
    expect(n.en(SitioNotas.papelera), isEmpty);
    n.cambiar(n.todos[2], () => n.todos[2].tirado = DateTime.now());
    await t.pumpAndSettle();
    await t.tap(find.text('Vaciar…'));
    await t.pumpAndSettle();
    await t.tap(find.text('Eliminar'));
    await t.pumpAndSettle();
    expect(n.todos.any((x) => x.titulo == 'Comprar'), isFalse);
    expect(n.todos, hasLength(5));
  });

  testWidgets('desde el atril, las de esa partitura, y se vuelve a ella', (t) async {
    final a = _datos();
    await poner(t, _Comparte(), a, const Size(1280, 752));
    await t.tap(find.text('Vals 2.pdf').first);
    await hastaVer(t, find.byType(Visor));
    await t.tap(find.byTooltip('Notas de esta partitura (1)'));
    await esperar(t);
    expect(find.text('Digitación del trío'), findsOneWidget);
    expect(find.text('Comprar'), findsNothing);
    await foto(t, 'no-de-partitura');
    await t.tap(find.text('Nota'));
    await esperar(t);
    await t.enterText(find.widgetWithText(TextField, 'Título'), 'Más lento');
    expect(a.apuntes.todos.last.partitura!.nombre, 'Vals 2.pdf');
    await t.tap(find.byType(BackButton));
    await esperar(t);
    // El sello de la partitura vuelve a la que está abierta, sin abrirla otra vez.
    await t.tap(find.text('Vals 2').first);
    await esperar(t);
    expect(find.byType(PantallaApuntes), findsNothing);
    expect(find.byType(Visor), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await esperar(t);
  }, skip: lib == null);

  testWidgets('escribir a mano: lápiz, goma, deshacer, papel y mano apoyada', (t) async {
    final a = Ajustes(), n = a.apuntes;
    await poner(t, _Comparte(), a, const Size(1280, 752));
    await t.tap(_notas(t, barra: true));
    await t.pumpAndSettle();
    await t.tap(find.text('A mano'));
    await t.pumpAndSettle();
    final hoja = find.byType(PantallaTinta);
    Future<void> raya(Offset de, Offset d, [PointerDeviceKind k = PointerDeviceKind.stylus]) async {
      final g = await t.startGesture(de, kind: k);
      for (var i = 1; i <= 10; i++) {
        await g.moveTo(de + d * (i / 10));
      }
      await g.up();
      await t.pumpAndSettle();
    }

    await raya(const Offset(300, 200), const Offset(200, 40), PointerDeviceKind.touch);
    expect(n.todos.single.tinta, hasLength(1), reason: 'sin lápiz, el dedo escribe');
    await raya(const Offset(300, 260), const Offset(200, 40));
    expect(n.todos.single.tinta, hasLength(2));
    await raya(const Offset(300, 320), const Offset(200, -90), PointerDeviceKind.touch);
    expect(n.todos.single.tinta, hasLength(2), reason: 'con lápiz, el dedo mueve la hoja');
    await t.tap(find.byTooltip('Deshacer'));
    await t.pumpAndSettle();
    expect(n.todos.single.tinta, hasLength(1));
    await t.tap(find.byTooltip('Rehacer'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Fosforito'));
    await t.pumpAndSettle();
    await raya(const Offset(300, 400), const Offset(200, 0));
    expect(n.todos.single.tinta.last.marcador, isTrue);
    await t.tap(find.byTooltip('Goma'));
    await t.pumpAndSettle();
    await raya(const Offset(400, 380), const Offset(0, 40));
    expect(n.todos.single.tinta, hasLength(2));
    await t.tap(find.byTooltip('Goma'));
    await t.pumpAndSettle();
    await _opcion(t, 'Borrar todo…');
    await t.tap(find.text('Borrar'));
    await t.pumpAndSettle();
    expect(n.todos.single.tinta, isEmpty);
    await t.tap(find.byTooltip('Deshacer'));
    await t.pumpAndSettle();
    await t.tap(find.text('Papel'));
    await t.pumpAndSettle();
    expect(malCortados(t), isEmpty);
    await _opcion(t, 'Pentagramas (5 líneas)');
    // Con algo escrito, avisa.
    await t.tap(find.text('Cambiar'));
    await t.pumpAndSettle();
    expect(n.todos.single.papel.tipo, PapelNota.pauta5);
    Future<void> papel(String x) async {
      await t.tap(find.text('Papel'));
      await t.pumpAndSettle();
      await _opcion(t, x);
      await t.tap(find.text('Cambiar'));
      await t.pumpAndSettle();
    }

    await papel('DIN A4 tumbada');
    await t.tap(find.byTooltip('Lápiz'));
    await t.pumpAndSettle();
    await raya(const Offset(1000, 300), const Offset(230, 30));
    expect(n.todos.single.tinta.last.limites.right, greaterThan(600));
    await foto(t, 'no-mano-tumbada');
    await papel('DIN A4 de pie');
    expect(n.todos.single.tinta.every((x) => x.limites.right <= 600), isTrue);
    expect(n.pluma.papel.tipo, PapelNota.pauta5);
    await foto(t, 'no-mano-tableta');
    // De la hoja a la nota, y al volver no hay otra hoja debajo.
    await t.tap(find.byTooltip('Título, texto y opciones'));
    await t.pumpAndSettle();
    expect(hoja, findsNothing);
    expect(find.byType(VistaTinta), findsOneWidget);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.text('Nota a mano'), findsNothing); // en la tarjeta se ve lo escrito
    expect(find.byType(VistaTinta), findsOneWidget);
    // Lo escrito se guarda y se lee igual.
    final x = n.todos.single;
    expect(Apunte.leer(x.json)!.json, x.json);
    await t.runAsync(() async {
      final d = await Directory.systemTemp.createTemp('tinta'), r = await imagenTinta(x, d);
      expect(File(r).lengthSync(), greaterThan(1000));
      expect(r, endsWith('Nota a mano.png'));
      await d.delete(recursive: true);
    });
  });

  testWidgets('en DIN A4: una nota entera a PDF, imprimir y compartir', (t) async {
    final a = Ajustes(), n = a.apuntes, ar = _Comparte();
    Trazo raya(double y, {bool marcador = false, bool presion = false}) {
      final x = Trazo(pagina: 0, color: marcador ? const Color(0x99ffeb3b) : const Color(0xff1565c0), grosor: marcador ? 14 : 2.4, marcador: marcador);
      for (var i = 0; i <= 40; i++) {
        x.anadir(Offset(60 + i * 10, y + (i % 8 - 4) * 4), presion ? i / 40 : 0.5);
      }
      return x;
    }

    final x = Apunte(
        titulo: 'Vals de Ana: ideas',
        lista: [Punto('Púas de repuesto', true), Punto('Llegar media hora antes y colocar los atriles según el dibujo que nos dio el director del centro')],
        tinta: [raya(100), raya(60, presion: true), raya(100, marcador: true), raya(1100)],
        papel: const PapelMano(PapelNota.pauta5));
    n.cambiar(x);
    await t.runAsync(() async {
      final f = await n.fotoNueva();
      await File(_foto).copy(n.rutaFoto(f));
      x.fotos.add(f);
      final d = await Directory.systemTemp.createTemp('np');
      Future<Documento> abrir(Apunte y) async => Documento.abrir([await notaAPdf(y, n, d)]);
      final todo = await abrir(x);
      // Una hoja con el texto y la foto, y las dos a mano.
      expect(todo.paginas, 3);
      for (var i = 0; i < 3; i++) {
        expect(todo.tamano(i).width, closeTo(595.3, 0.5));
        expect(todo.tamano(i).height, closeTo(841.9, 0.5));
      }
      if (capturas != null) await File(await notaAPdf(x, n, d)).copy('$capturas/no-nota.pdf');
      todo.cerrar();
      for (final tipo in PapelNota.values) {
        for (final tumbada in [false, true]) {
          for (final z in TamanoPauta.values) {
            final p = PapelMano(tipo, z, tumbada), l = lineasPapel(p);
            for (final (o, q) in l) {
              expect(o.dy >= 0 && q.dy <= p.alto && q.dx <= p.ancho, isTrue);
            }
            if (tipo.lineas > 0) expect(l.length >= tipo.lineas * 2, isTrue, reason: '$tipo $z $tumbada');
          }
          final h = await abrir(Apunte(tinta: [raya(300)], papel: PapelMano(tipo, TamanoPauta.grande, tumbada)));
          expect(h.paginas, 1);
          expect(h.tamano(0).width > h.tamano(0).height, tumbada);
          h.cerrar();
        }
      }
      await d.delete(recursive: true);
    });
    await poner(t, ar, a, const Size(384, 832));
    await t.tap(_notas(t, barra: true));
    await esperar(t);
    Future<void> menu(String que) async {
      await t.tap(find.byTooltip('Opciones de ${x.nombre}'));
      await t.pumpAndSettle();
      await _opcion(t, que);
    }

    await menu('Compartir…');
    await foto(t, 'no-compartir');
    await t.tap(find.text('En PDF, en hojas DIN A4'));
    for (var i = 0; i < 12 && ar.mandados.isEmpty; i++) {
      await esperar(t);
    }
    expect(ar.mandados.single, endsWith('Vals de Ana ideas.pdf'));
    await menu('Imprimir o guardar en PDF…');
    await hastaVer(t, find.byType(PantallaImprimir));
    await esperar(t);
    await esperar(t);
    await foto(t, 'no-imprimir');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await esperar(t);
    n.borrar([x]);
    await esperar(t);
  }, skip: lib == null);

  testWidgets('las fotos se guardan con la nota; quitarlas pregunta', (t) async {
    final a = Ajustes(), n = a.apuntes, ar = _Comparte();
    await poner(t, ar, a, const Size(1280, 752));
    await t.tap(_notas(t, barra: true));
    await t.pumpAndSettle();
    await t.tap(find.text('Foto'));
    await t.pumpAndSettle();
    await t.tap(find.text('Hacer una foto'));
    await esperar(t);
    await t.pumpAndSettle();
    final x = n.todos.single;
    expect(x.fotos, hasLength(1));
    expect(find.byType(FotoNota), findsOneWidget);
    ar.elegidos = const [Elemento('$usb/document/f1', 'a.jpg'), Elemento('$usb/document/f2', 'b.jpg')];
    await t.tap(find.byTooltip('Añadir una foto'));
    await t.pumpAndSettle();
    await t.tap(find.text('Elegir de la galería'));
    await esperar(t);
    expect(x.fotos, hasLength(3));
    expect(x.fotos.every((f) => File(n.rutaFoto(f)).existsSync()), isTrue);
    expect(Apunte.leer(x.json)!.fotos, x.fotos);
    final f = n.rutaFoto(x.fotos.first), copia = x.copia();
    await t.tap(find.byType(FotoNota).first);
    await esperar(t);
    expect(find.text('1 de 3'), findsOneWidget);
    await t.tap(find.byTooltip('Compartir la foto'));
    expect(ar.mandados, [f]);
    await t.tap(find.byTooltip('Quitar la foto'));
    await t.pumpAndSettle();
    await t.tap(find.text('Quitar'));
    await esperar(t);
    expect(x.fotos, hasLength(2));
    expect(File(f).existsSync(), isFalse);
    // La copia de una nota comparte la foto: no se borra mientras quede una.
    copia.fotos.removeAt(0);
    n.cambiar(copia);
    n.borrar([x]);
    await esperar(t);
    expect(File(n.rutaFoto(copia.fotos.first)).existsSync(), isTrue);
    final quedan = [for (final y in copia.fotos) n.rutaFoto(y)];
    n.borrar([copia]);
    await esperar(t);
    expect(quedan.any((y) => File(y).existsSync()), isFalse);
  });

  testWidgets('las fotos se colocan delante o detrás de lo escrito, también en el PDF', (t) async {
    final a = Ajustes(), n = a.apuntes;
    final x = Apunte(texto: 'Texto de la nota\n' * 20, tinta: [
      Trazo(pagina: 0, color: const Color(0xff1565c0), grosor: 30)
        ..anadir(const Offset(100, 200), 0.5)
        ..anadir(const Offset(500, 200), 0.5),
    ]);
    n.cambiar(x);
    await t.runAsync(() async {
      final roja = await n.fotoNueva();
      final g = PictureRecorder();
      Canvas(g).drawColor(const Color(0xffff0000), BlendMode.src);
      final i = await g.endRecording().toImage(300, 200);
      File(n.rutaFoto(roja)).writeAsBytesSync((await i.toByteData(format: ImageByteFormat.png))!.buffer.asUint8List());
      x.fotos.add(roja);
      final d = await Directory.systemTemp.createTemp('np');
      // Encima de la raya a mano: tapa si va delante, y se ve la raya si va detrás.
      for (final (delante, azul) in [(true, false), (false, true)]) {
        x.puestas[roja] = FotoPuesta(true, 0, const Rect.fromLTWH(0.3, 0.1, 0.4, 0.4 * 2 / 3 * 210 / 297), delante);
        final doc = await Documento.abrir([await notaAPdf(x, n, d)]);
        expect(doc.paginas, 2);
        final z = doc.tamano(1), m = await doc.dibujar(1, Offset.zero & z, 600, (600 * z.height / z.width).round()), b = (await m.toByteData())!;
        int en(int px, int py, int k) => b.getUint8((py * m.width + px) * 4 + k);
        expect((en(300, 200, 0) < 128, en(300, 200, 2) > 128), (azul, azul));
        expect((en(300, 110, 0), en(300, 110, 1)), (255, 0), reason: 'la foto');
        expect((en(120, 110, 0), en(120, 110, 1)), (255, 255), reason: 'el papel');
        doc.cerrar();
      }
      final y = Apunte.leer(x.json)!.puestas[roja]!;
      expect((y.mano, y.hoja, y.delante, (y.en.left - 0.3).abs() < 0.001), (true, 0, false, true));
      // Una hoja que ya no está: cae en la última.
      x.puestas[roja] = const FotoPuesta(false, 9, Rect.fromLTWH(0, 0, 0.5, 0.5), true);
      final doc = await Documento.abrir([await notaAPdf(x, n, d)]);
      expect(doc.paginas, 2);
      doc.cerrar();
      await d.delete(recursive: true);
    });
    n.borrar([x]);
    await esperar(t);
  }, skip: lib == null);

  for (final (nn, s) in const [('movil', Size(384, 832)), ('chico', Size(320, 568)), ('tumbado', Size(860, 387)), ('tabletapie', Size(800, 1232))]) {
    testWidgets('colocar las fotos con el dedo: $nn', (t) async {
      enNegrita(t);
      final a = _datos(), n = a.apuntes;
      final x = n.todos[1];
      late String f;
      await t.runAsync(() async {
        f = await n.fotoNueva();
        await File(_foto).copy(n.rutaFoto(f));
      });
      x.fotos.add(f);
      await poner(t, _Comparte(), a, s);
      await t.tap(_notas(t, barra: true));
      await esperar(t);
      if (s.height < 400) await t.drag(find.text('Afinar la bandurria'), const Offset(0, -190));
      await t.pumpAndSettle();
      await t.tap(find.text(x.titulo).last);
      await esperar(t);
      expect(malCortados(t), isEmpty);
      await foto(t, 'no-$nn-confoto');
      await t.tap(find.text('Colocar en la hoja'));
      await hastaVer(t, find.text('Hoja 1 de 1'));
      await esperar(t);
      await t.tap(find.byTooltip('Foto 1'));
      await t.pumpAndSettle();
      expect(malCortados(t), isEmpty);
      await t.tap(find.text('Detrás'));
      for (var i = 0; i < 10 && x.puestas.isEmpty; i++) {
        await esperar(t);
      }
      await esperar(t);
      await esperar(t);
      final p = x.puestas[f]!;
      expect((p.mano, p.delante), (false, false));
      // Se arrastra, y por la esquina cambia de tamaño sin deformarse.
      final hoja = find.byWidgetPredicate((w) => w is CustomPaint && '${w.painter.runtimeType}' == '_PintorHoja');
      final z = t.getRect(hoja), alto = [z.height - 16, (z.width - 24) * 297 / 210].reduce((a, b) => a < b ? a : b), sitio = Rect.fromCenter(center: z.center, width: alto * 210 / 297, height: alto);
      Offset donde(Offset q) => sitio.topLeft + Offset(q.dx * sitio.width, q.dy * sitio.height);
      await t.dragFrom(donde(p.en.center), Offset(0, sitio.height * 0.2), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      final q = x.puestas[f]!;
      expect(q.en.top, greaterThan(p.en.top + 0.1));
      await t.dragFrom(donde(q.en.bottomRight), Offset(-sitio.width * 0.15, -sitio.height * 0.1), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      final r = x.puestas[f]!;
      expect(r.en.width, lessThan(q.en.width - 0.03));
      expect(r.en.width / r.en.height, closeTo(q.en.width / q.en.height, 0.001));
      expect((r.en.topLeft - q.en.topLeft).distance, lessThan(0.001));
      await foto(t, 'no-$nn-colocar');
      expect(malCortados(t), isEmpty);
      await t.tap(find.byTooltip('Deshacer'));
      await t.pumpAndSettle();
      expect(x.puestas[f]!.en, q.en);
      await t.tap(find.text('Después del texto'));
      await esperar(t);
      expect(x.puestas, isEmpty);
      await t.pumpWidget(const SizedBox());
      await esperar(t);
      n.borrar([x]);
      await esperar(t);
    }, skip: lib == null);
  }

  for (final (nn, s) in const [('movil', Size(384, 832)), ('chico', Size(320, 568)), ('tumbado', Size(860, 387)), ('tabletapie', Size(800, 1232))]) {
    testWidgets('a mano, con foto y con rayas, caben: $nn', (t) async {
      enNegrita(t);
      final a = _datos(), n = a.apuntes;
      final x = n.todos[3]..rayado = true;
      late String f;
      await t.runAsync(() async {
        f = await n.fotoNueva();
        await File(_foto).copy(n.rutaFoto(f));
      });
      x.fotos.add(f);
      await poner(t, _Comparte(), a, s);
      await t.tap(_notas(t, barra: true));
      await esperar(t);
      await foto(t, 'no-$nn-fotos');
      expect(malCortados(t), isEmpty);
      final m = find.text('A mano');
      await t.tap(m.evaluate().isEmpty ? find.byTooltip('A mano') : m);
      await t.pumpAndSettle();
      await foto(t, 'no-$nn-mano');
      expect(malCortados(t), isEmpty);
      await t.tap(find.text('Papel'));
      await t.pumpAndSettle();
      await foto(t, 'no-$nn-papel');
      expect(malCortados(t), isEmpty);
      await _opcion(t, 'Tablatura (6 líneas)');
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text(x.texto));
      await t.pumpAndSettle();
      await t.tap(find.text(x.texto));
      await esperar(t);
      await foto(t, 'no-$nn-rayas');
      expect(malCortados(t), isEmpty);
      expect(t.takeException(), isNull);
      n.borrar([x]);
      await esperar(t);
    });
  }
}
