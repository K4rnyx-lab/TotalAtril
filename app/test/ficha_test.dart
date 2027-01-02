// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// La ficha de cada partitura: escribirla, ponerla a varias, ordenar y filtrar por ella. CAPTURAS, como en los demás.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:totalatril/ajustes.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/archivos.dart';
import 'package:totalatril/busqueda.dart';
import 'package:totalatril/coleccion.dart';
import 'package:totalatril/columnas.dart';
import 'package:totalatril/ficha.dart';
import 'package:totalatril/ficha_ui.dart';

import 'cabe.dart';
import 'colecciones_test.dart' show Carpeta, CarpetaConPdf, casilla, pestana;
import 'exportar_test.dart' show lib;
import 'fuentes_de_prueba.dart';
import 'inicio_test.dart' show esperar, foto, hastaVer, poner, usb;

class _Datos implements Datos {
  _Datos(this.a);
  final Ajustes a;
  @override
  Ficha? ficha(Hallado h) => a.ficha(h.e.id);
  @override
  String escrito(Hallado h) => '';
  @override
  String dentro(Hallado h) => '';
  @override
  bool conCopia(Hallado h) => false;
  @override
  bool enColeccion(Hallado h) => false;
}

void main() {
  setUpAll(() async {
    await cargarFuentes();
    if (lib != null) {
      Pdfrx.pdfiumModulePath = lib;
      await pdfrxInitialize();
    }
  });

  test('tonalidades y sus armaduras', () {
    int de(String s) => Tonalidad.leer(s)!.armadura;
    expect([for (final s in ['Do mayor', 'La menor', 'Re dórico', 'Mi frigio', 'Fa lidio', 'Sol mixolidio']) de(s)], everyElement(0));
    expect((de('Re mayor'), de('Si♭ mayor'), de('Fa♯ menor'), de('Do menor'), de('La♭ menor')), (2, -2, 3, -3, -7));
    expect(Tonalidad.leer('Re mayor')!.armaduraTexto, '2 sostenidos: Fa y Do');
    expect(Tonalidad.leer('Do menor')!.armaduraTexto, '3 bemoles: Si, Mi y La');
    expect(Tonalidad.leer('Fa mayor')!.armaduraTexto, '1 bemol: Si');
    expect([for (final s in ['', 'Re', 'Re mayorr', 'H mayor', 'La♯ mayor']) Tonalidad.leer(s)], everyElement(null));
  });

  test('duraciones', () {
    expect([for (final s in ['3:45', '3.45', "3'45\"", '4', '4 min', '45 s', '1:02:10', ' ', '0:07']) leerDuracion(s)],
        [225, 225, 225, 240, 240, 45, 3730, 0, 7]);
    expect([for (final s in ['3:75', 'x', '3:4:5:6', '9999', '-3']) leerDuracion(s)], everyElement(null));
    expect([for (final s in [0, 7, 225, 3730]) duracionTexto(s)], ['', '0:07', '3:45', '1:02:10']);
    expect([for (final s in [40, 2520, 3600, 3900, 3590]) duracionLarga(s)], ['40 s', '42 min', '1 h', '1 h 5 min', '1 h']);
  });

  test('se guarda, se ordena, se filtra y la copia anotada la comparte', () {
    final f = Ficha(compositor: 'Bach', tonalidad: const Tonalidad('Si♭', Modo.mayor), dificultad: 3, duracion: 225, favorita: true);
    expect(Ficha.leer(f.json).json, f.json);
    expect(f.resumen(), 'Bach · Si♭ mayor · Media · 3:45');
    expect(f.resumen({Columna.compositor}), 'Si♭ mayor · Media · 3:45');
    expect(Ficha.leer({'dificultad': 99, 'duracion': 'x', 'tonalidad': 'Zz'}).json, {'dificultad': 5});
    // Lo guardado por las versiones de antes.
    expect(Ficha.leer({'compositor': 'Bach', 'genero': 'Clásica'}).json, {'compositor': 'Bach', 'genero': 'Clásica'});
    expect([for (final d in [1, 2, 3]) Ficha(dificultad: d)].map((x) => x.vacia), everyElement(false));
    int c(Ficha? a, Ficha? b, {bool r = false}) => Ficha.comparar(a, b, Columna.duracion, alReves: r).sign;
    expect((c(Ficha(duracion: 600), Ficha(duracion: 90)), c(Ficha(duracion: 600), Ficha(duracion: 90), r: true)), (1, -1));
    expect((c(null, Ficha(duracion: 90)), c(null, Ficha(duracion: 90), r: true), c(null, Ficha())), (1, 1, 0));

    final a = Ajustes();
    for (final (i, x) in [f, Ficha(tonalidad: const Tonalidad('La', Modo.menor), dificultad: 1, duracion: 700), Ficha()].indexed) {
      a.ponerFicha('$i.pdf', x);
    }
    final todo = [for (var i = 0; i < 3; i++) Hallado(Elemento('$i.pdf', '$i.pdf'), '', '', const [])];
    List<String> ver(void Function(Filtros) x) {
      final g = Filtros();
      x(g);
      // Guardada y leída, lo mismo.
      expect(Filtros.leer(g.json).json, g.json);
      return [for (final h in filtrar(todo, g, _Datos(a))) h.nombre];
    }

    expect(ver((g) => g.tonalidad = const Tonalidad('La', Modo.menor)), ['1.pdf']);
    expect(ver((g) => g.dificultad = 3), ['0.pdf']);
    expect(ver((g) => g.dura = Dura.media), ['0.pdf']);
    expect(ver((g) => g.dura = Dura.mucho), ['1.pdf']);
    expect(ver((g) => g.dura = Dura.sin), ['2.pdf']);
    for (final x in ['si bemol', 'sib', 'Si♭ mayor', 'media bach']) {
      expect(ver((g) => g.texto = x), ['0.pdf'], reason: x);
    }
    final p = (Filtros()
      ..tonalidad = const Tonalidad('La', Modo.menor)
      ..dificultad = 2
      ..dura = Dura.poco)
        .puestos;
    expect([for (final x in p) x.$1], ['La menor', 'Dificultad: fácil', 'Duración: menos de 3 min']);

    a.ponerCopia(Reciente(['0.pdf'], '0.pdf'), const Copia('copia.pdf', 'copia.pdf', ''));
    expect(a.ficha('copia.pdf')?.compositor, 'Bach');
    a.ponerFicha('copia.pdf', Ficha(compositor: 'Haydn'));
    expect(a.ficha('0.pdf')?.compositor, 'Haydn');
    // En una columna nueva, quien ya había tocado las suyas no la ve de golpe.
    final d = Disposicion.leer('buscar', {'orden': ['lugar', 'fecha'], 'ocultas': <String>[]});
    expect(d.visibles.any((x) => x.deFicha), isFalse);
  });

  for (final (n, s) in const [('movil', Size(360, 780)), ('tumbado', Size(780, 360)), ('tableta', Size(800, 1232))]) {
    testWidgets('en la carpeta y en la colección: $n', (t) async {
      enNegrita(t);
      final a = Ajustes()..casillas = true..colecciones.add(Coleccion('Concierto', [for (final x in ['v2', 'v10']) Pieza(Reciente(['$usb/document/$x'], '$x.pdf'))]));
      await poner(t, Carpeta(), a, s);
      void entera(String que) {
        expect(malCortados(t), isEmpty, reason: que);
        // La lista de detrás sí se puede desplazar; la ventana, no.
        for (final e in find.descendant(of: find.byType(AlertDialog), matching: find.byType(Scrollable)).evaluate()) {
          final p = ((e as StatefulElement).state as ScrollableState).position;
          if (p.axis == Axis.vertical) expect(p.maxScrollExtent, lessThan(1), reason: que);
        }
      }

      await pestana(t, 'Tus sitios');
      await t.pump();
      await hastaVer(t, find.text('Pendrive'));
      await t.tap(find.text('Pendrive'));
      await esperar(t);
      await hastaVer(t, find.text('Vals 2.pdf'));
      await t.ensureVisible(find.byTooltip('Opciones de Vals 2.pdf'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Opciones de Vals 2.pdf'));
      await t.pumpAndSettle();
      await t.tap(find.text('Ficha…'));
      await t.pumpAndSettle();
      entera('ficha');
      await foto(t, 'fi_vacia_$n');
      Finder campo(String x) => find.widgetWithText(TextField, x);
      await t.enterText(campo('Autor'), 'tradicional');
      await t.enterText(campo('Duración'), '3:75');
      await t.tap(find.text('Tonalidad'));
      await t.pumpAndSettle();
      entera('tonalidad');
      await t.tap(find.text('Re'));
      await t.pump();
      await t.tap(find.text('Menor'));
      await t.pump();
      expect(find.text('1 bemol: Si'), findsOneWidget);
      await foto(t, 'fi_tono_$n');
      // La que no existe en ese modo se apaga y no se puede elegir.
      await t.tap(find.text('Do♭'));
      await t.pump();
      expect(find.text('Re menor'), findsOneWidget);
      await t.tap(find.text('Aceptar'));
      await t.pumpAndSettle();
      await t.tap(find.text('Dificultad'));
      await t.pumpAndSettle();
      await t.tap(find.text('Fácil'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Elegir estilo'));
      await t.pumpAndSettle();
      await foto(t, 'fi_estilos_$n');
      await t.tap(find.text('Vals').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Guardar'));
      await t.pumpAndSettle();
      expect(find.text('Minutos y segundos: 3:45'), findsOneWidget);
      await t.enterText(campo('Duración'), '3:45');
      await t.pumpAndSettle();
      await foto(t, 'fi_llena_$n');
      await t.tap(find.text('Guardar'));
      await t.pumpAndSettle();
      expect(a.ficha('$usb/document/v2')!.json,
          {'compositor': 'Tradicional', 'genero': 'Vals', 'tonalidad': 'Re menor', 'dificultad': 2, 'duracion': 225});

      // Varias a la vez: solo cambia lo que se toca.
      for (final x in ['Vals 2.pdf', 'Vals 10.pdf']) {
        await t.dragUntilVisible(find.text(x), find.byType(ListView).last, const Offset(0, -40));
        await t.ensureVisible(find.text(x));
        await t.pumpAndSettle();
        await t.tap(casilla(x));
        await t.pumpAndSettle();
      }
      await foto(t, 'fi_elegidas_$n');
      await t.tap(find.text('Ficha'));
      await t.pumpAndSettle();
      entera('varias');
      await foto(t, 'fi_varias_$n');
      await t.enterText(campo('Instrumento'), 'laúd');
      await t.tap(find.text('Guardar'));
      await t.pumpAndSettle();
      expect(a.ficha('$usb/document/v2')!.resumen(), 'Tradicional · Laúd · Vals · Re menor · Fácil · 3:45');
      expect(a.ficha('$usb/document/v10')!.json, {'instrumento': 'Laúd'});

      await t.tap(find.byTooltip('Columnas'));
      await t.pumpAndSettle();
      entera('columnas');
      await foto(t, 'fi_ventana_$n');
      await t.tap(find.text('Listo'));
      await t.pumpAndSettle();

      // Todas las columnas a la vista y ordenar por una de ellas.
      a.ponerColumnas('carpeta', Disposicion(Disposicion.normal('carpeta').orden, const {}));
      await t.pumpAndSettle();
      {
        await t.tap(find.byTooltip('Ordenar'));
        await t.pumpAndSettle();
        await foto(t, 'fi_ordenar_$n');
        await t.tap(find.text('Duración').last);
      }
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await foto(t, 'fi_columnas_$n');
      // La que no tiene duración, después, del derecho y del revés. Tumbado no se ven todas a la vez.
      if (n != 'tumbado') {
        double y(String x) => t.getTopLeft(find.text(x)).dy;
        expect(y('Vals 2.pdf') < y('Vals 10.pdf'), isTrue);
        a.ordenarPor(Columna.duracion);
        await t.pumpAndSettle();
        expect(y('Vals 2.pdf') < y('Vals 10.pdf'), isTrue);
        // Con unas cuantas, tabla.
        a.ponerColumnas('carpeta', Disposicion(Disposicion.normal('carpeta').orden, const {Columna.tamano, Columna.genero, Columna.dificultad, Columna.instrumento}));
        await t.pumpAndSettle();
        expect(find.byType(Titulos), n == 'movil' ? findsNothing : findsOneWidget);
        expect(malCortados(t), isEmpty);
        await foto(t, 'fi_tabla_$n');
      }

      // En la colección, la suma.
      // Primero se deja de elegir; después, se sale.
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.textContaining('elegidas'), findsNothing);
      await t.pageBack();
      await t.pumpAndSettle();
      await pestana(t, 'Colecciones');
      await t.pumpAndSettle();
      expect(find.text('2 partituras · 4 min · sin contar 1'), findsOneWidget);
      await t.tap(find.text('Concierto'));
      await t.pumpAndSettle();
      expect(find.text('Tradicional · Laúd · Vals · Re menor · Fácil'), findsOneWidget);
      expect(find.byTooltip('Cambiar la duración'), findsOneWidget);
      await foto(t, 'fi_coleccion_$n');
      await t.tap(find.byTooltip('Opciones de la pieza 1'));
      await t.pumpAndSettle();
      await t.tap(find.text('Ficha…'));
      await t.pumpAndSettle();
      await t.tap(find.text('Vaciar'));
      await t.pumpAndSettle();
      expect(find.text('¿Vaciar la ficha?'), findsOneWidget);
      await t.tap(find.text('Vaciar').last);
      await t.pumpAndSettle();
      expect(a.ficha('$usb/document/v2'), isNull);
      expect(find.byType(DialogoFicha), findsNothing);
    });
  }

  for (final (n, s) in const [('movil', Size(360, 780)), ('tumbado', Size(780, 360)), ('justa', Size(720, 1100)), ('tableta', Size(800, 1232)), ('ancha', Size(1232, 800))]) {
    testWidgets('desde la partitura abierta: $n', (t) async {
      enNegrita(t);
      final a = Ajustes();
      await poner(t, CarpetaConPdf(), a, s);
      await pestana(t, 'Tus sitios');
      await t.pump();
      await hastaVer(t, find.text('Pendrive'));
      await t.tap(find.text('Pendrive'));
      await esperar(t);
      await hastaVer(t, find.text('Canción de cuna.pdf'));
      await t.tap(find.text('Canción de cuna.pdf'));
      await hastaVer(t, find.byTooltip('Anotar'));
      await foto(t, 'fi_visor_$n');
      // Los botones, en una sola fila: el sitio es para la partitura.
      expect(t.getRect(find.byTooltip('Ir a…')).top, t.getRect(find.byTooltip(n == 'ancha' ? 'Ficha' : 'Más')).top);
      if (n == 'ancha') {
        await t.tap(find.byTooltip('Ficha'));
      } else {
        await t.tap(find.byTooltip('Más'));
        await esperar(t);
        await foto(t, 'fi_visor_menu_$n');
        await t.tap(find.text('Ficha…'));
      }
      await esperar(t);
      await t.enterText(find.widgetWithText(TextField, 'Autor'), 'brahms');
      await t.tap(find.text('Guardar'));
      await esperar(t);
      expect(a.ficha('$usb/document/c')!.compositor, 'Brahms');
      expect(t.takeException(), isNull);
      await t.pump(const Duration(seconds: 4));
    }, skip: lib == null);
  }
}
