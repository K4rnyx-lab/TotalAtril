// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Cambiar el nombre de un archivo y numerar los de una colección.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:totalatril/abridor.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/archivos.dart';
import 'package:totalatril/busqueda.dart';
import 'package:totalatril/coleccion.dart';
import 'package:totalatril/renombrar.dart';
import 'package:totalatril/vista.dart';

import 'cabe.dart';
import 'colecciones_test.dart' show Carpeta;
import 'fuentes_de_prueba.dart';
import 'inicio_test.dart' show esperar, foto, hastaVer, poner, usb;

const _suelto = 'content://com.android.externalstorage.documents/document/1A2B-3C4D%3APartituras%2F';
String enUsb(String n) => '$usb/document/${Uri.encodeComponent('1A2B-3C4D:Partituras/$n')}';

/// Como el pendrive de verdad: la dirección lleva el nombre.
class Renombra extends Carpeta {
  final nombres = ['Vals 10.pdf', 'Vals 2.pdf', 'canción de cuna.pdf'];
  @override
  Future<List<Elemento>> listar(String carpeta) async => [for (final n in nombres) Elemento(enUsb(n), n, tamano: 5, fecha: DateTime(2026))];
  @override
  Future<Elemento> renombrar(String id, String nombre) async {
    final a = Uri.parse(id).pathSegments.last.split('/').last, i = nombres.indexOf(a);
    if (i < 0) throw const FormatException('No se encuentra.');
    if (nombres.contains(nombre)) throw FormatException('Ya hay un archivo «$nombre» en esa carpeta.');
    nombres[i] = nombre;
    return Elemento(enUsb(nombre), nombre);
  }
}

List<Cambio> h2(Coleccion c, Ajustes a) => desnumerar(c, original: (x) => a.nombreOriginal(x.ids.first));

const _antes = ComoNumerar(cifras: Numeracion.cuatro, letra: true, espacios: Espacios.igual, sencillo: false);
const _dos = ComoNumerar(mayusculas: Mayusculas.igual, espacios: Espacios.igual, sencillo: false);

void main() {
  setUpAll(cargarFuentes);

  test('mayúsculas, números y nombres que valen', () {
    expect(Mayusculas.palabras.poner('nombre de archivo (en re) BWV 12 ángel'), 'Nombre De Archivo (En Re) BWV 12 Ángel');
    expect(Mayusculas.primera.poner('vals de la ola'), 'Vals de la ola');
    for (final (a, b) in const [
      ('0003A - Vals', 'Vals'), ('03. Vals', 'Vals'), ('001 - Vals', 'Vals'), ('1812 - Obertura', '1812 - Obertura'),
      ('2 guitarras', '2 guitarras'), ('Vals 2', 'Vals 2'), ('12', '12'), ('4B_Jota', 'Jota'), //
    ]) {
      expect(sinNumero(a), b, reason: a);
    }
    expect(nombreValido('  A/B: "x"?  . '), 'A-B- -x--');
    expect(partir('Op. 12 n.º 3.pdf'), ('Op. 12 n.º 3', '.pdf'));
    expect(partir('Sin nada'), ('Sin nada', ''));
  });

  test('numerar: orden, repetidas y varias fotos', () {
    Pieza p(String n, [List<String>? ids]) => Pieza(Reciente(ids ?? [n], n));
    final c = Coleccion('C', [p('02 - jota.pdf'), p('vals de ana.pdf'), p('02 - jota.pdf'), p('foto y 1 más', ['a', 'b']), p('himno.JPG')]);
    expect([for (final x in numerar(c, _antes)) x.despues], ['0001A - Jota.pdf', '0002A - Vals De Ana.pdf', 'foto y 1 más', '0004A - Himno.JPG']);
    expect(numerar(c, _dos.con(quitar: false)).first.despues, '01 - 02 - jota.pdf');
    // Lo de fábrica: desde 01, con espacios y sin tildes, ñ ni signos.
    expect([for (final x in numerar(c, const ComoNumerar())) x.despues], ['01 - Jota.pdf', '02 - Vals De Ana.pdf', 'foto y 1 más', '04 - Himno.JPG']);
  });

  test('nombres con espacios', () {
    const c = ComoNumerar();
    for (final (a, b) in const [
      ('jota de la ñoña (en re) - n.º 2', '01 - Jota De La Nona En Re - N 2'), ('vals_de-ana', '01 - Vals De Ana'),
      ('Vals-en-re - compases 1-2', '01 - Vals En Re - Compases 1-2'), ('01-Vals-De-Ana', '01 - Vals De Ana'), //
    ]) {
      expect(c.nombre('01', a), b, reason: a);
      expect(c.nombre('01', b), b);
    }
  });

  test('nombres sencillos', () {
    const c = ComoNumerar(espacios: Espacios.guion);
    for (final (a, b) in const [
      ('jota de la ñoña (en re) - n.º 2', '01-Jota-De-La-Nona-En-Re-N-2'), ("l'aplec d'en pere", '01-Laplec-Den-Pere'),
      ('Canción', '01-Cancion'), ('Cancio\u0301n', '01-Cancion'), ('03_Pingüino & Çedilla', '01-Pinguino-Cedilla'), //
    ]) {
      expect(c.nombre('01', a), b, reason: a);
      expect(c.nombre('01', b), b); // numerar otra vez no lo cambia
    }
    expect(c.con(espacios: Espacios.bajo).nombre('01', 'vals de ana'), '01_Vals_De_Ana');
    expect(c.con(espacios: Espacios.juntas).nombre('01', 'vals de ana - en re'), '01-ValsDeAna-EnRe');
    expect(c.con(espacios: Espacios.igual, sencillo: false).nombre('01', 'canción (en re)'), '01 - Canción (En Re)');
    expect(ComoNumerar.leer(_antes.json).json, _antes.json);
  });

  test('otra versión: el mismo número con su letra', () {
    Pieza p(String n, [bool v = false]) => Pieza(Reciente([n], n), version: v);
    final l = [p('a.pdf'), p('b.pdf'), p('b en re.pdf', true), p('letra de b.docx', true), p('c.pdf')];
    expect([for (final x in numerar(Coleccion('C', l), const ComoNumerar())) x.despues],
        ['01 - A.pdf', '02A - B.pdf', '02B - B En Re.pdf', '02C - Letra De B.docx', '03 - C.pdf']);
    expect(Pieza.leer(l[2].json)!.version, isTrue);
    final muchas = Coleccion('M', [for (var i = 0; i < 100; i++) p('$i x.pdf')]);
    expect(numerar(muchas, const ComoNumerar()).first.despues, startsWith('001 - '));
  });

  test('la letra se elige en cada una', () {
    Pieza p(String n, {bool v = false, String? l}) => Pieza(Reciente([n], n), version: v, letra: l);
    List<String> n(List<Pieza> l) => [for (final (a, b) in puestos(l)) '$a$b'];
    expect(n([p('a', l: 'A'), p('b'), p('c', v: true, l: 'D'), p('d', v: true), p('e')]), ['1A', '2A', '2D', '2E', '3']);
    expect(n([p('a', l: ''), p('b', v: true), p('c', v: true), p('d')]), ['1', '1A', '1B', '2']);
    expect(Pieza.leer(p('a', l: '').json)!.letra, '');
    expect(Pieza.leer(p('a', l: 'C').json)!.letra, 'C');
    expect(Pieza.leer({...p('a').json, 'letra': 'x9'})!.letra, isNull);
    // Quitar el número, sin tocar lo demás.
    final c = Coleccion('C', [p('02B - Vals de Ana.pdf'), p('jota.pdf')]);
    expect([for (final x in desnumerar(c)) x.despues], ['Vals de Ana.pdf', 'jota.pdf']);
  });

  test('la otra dirección del mismo archivo', () {
    final a = enUsb('a.pdf'), b = enUsb('ñ (1).pdf');
    expect(trasRenombrar(a, a, b), b);
    expect(trasRenombrar('${_suelto}a.pdf', a, b), b);
    final otra = a.replaceFirst('%3APartituras/', '%3A/');
    expect(trasRenombrar(otra, a, b), b.replaceFirst('%3APartituras/', '%3A/'));
    expect(claveArchivo(trasRenombrar(otra, a, b)), claveArchivo(b));
  });

  group('en el disco', () {
    late Directory d;
    late Ajustes a;
    late Directory ajustesEn;
    late Abridor ab;
    setUp(() {
      d = Directory.systemTemp.createTempSync('ren');
      ajustesEn = Directory.systemTemp.createTempSync('rena');
      a = Ajustes(File('${ajustesEn.path}/a.json'));
      ab = Abridor(ArchivosDisco(), a, d);
    });
    tearDown(() {
      d.deleteSync(recursive: true);
      ajustesEn.deleteSync(recursive: true);
    });
    String r(String n) => '${d.path}/$n';
    void crear(String n) => File(r(n)).writeAsStringSync('dentro de $n');
    List<String> hay() => [for (final f in d.listSync()) f.path.split('/').last]..sort();

    test('no pisa a otro y todo lo apuntado va detrás', () async {
      crear('a.pdf');
      crear('b.pdf');
      final x = Reciente([r('a.pdf')], 'a.pdf');
      a.anotar(x);
      a.colecciones.add(Coleccion('C', [Pieza(Reciente([r('a.pdf')], 'a.pdf'))]));
      a.ponerCopia(x, Copia(r('a 2026-12-01.pdf'), 'a 2026-12-01.pdf', '2026-12-01'));
      a.ponerVista(x, const VistaPartitura());
      a.ponerEscrito(x.ids, 'ojo');
      await expectLater(ab.archivos.renombrar(r('a.pdf'), 'b.pdf'), throwsFormatException);
      final e = await ab.archivos.renombrar(r('a.pdf'), 'Vals.pdf');
      a.renombrado(r('a.pdf'), e);
      expect(File(r('Vals.pdf')).readAsStringSync(), 'dentro de a.pdf');
      for (final y in [a.recientes.single, a.colecciones.single.piezas.single.partitura]) {
        expect((y.nombre, y.ids.single, y.clave), ('Vals.pdf', r('Vals.pdf'), r('Vals.pdf')));
        expect(a.copiaDe(y)?.dia, '2026-12-01');
      }
      expect((a.escrito(r('Vals.pdf')), a.escrito(r('a.pdf')), a.tieneCopia(r('Vals.pdf'))), ('ojo', '', true));
    });

    test('numerar, cambiar el orden y volver atrás', () async {
      for (final n in ['vals.pdf', 'jota.pdf', 'himno.pdf']) {
        crear(n);
      }
      final c = Coleccion('C', [for (final n in ['vals.pdf', 'jota.pdf', 'himno.pdf']) Pieza(Reciente([r(n)], n))]);
      a.colecciones.add(c);
      List<Cambio> l() => [for (final x in numerar(c, _antes)) if (x.cambia) x];
      final (_, f) = await cambiarNombres(ab, l());
      expect(f, isNull);
      expect(hay(), ['0001A - Vals.pdf', '0002A - Jota.pdf', '0003A - Himno.pdf']);
      // Aunque se le cambie más veces y se cierre la aplicación, se sabe cómo se llamaba.
      expect((await cambiarNombres(ab, [for (final x in numerar(c, _dos)) if (x.cambia) x])).$2, isNull);
      await a.guardar();
      final b = await Ajustes.cargar(File('${ajustesEn.path}/a.json'));
      String? antes(Reciente x) => b.nombreOriginal(x.ids.first);
      expect([for (final x in desnumerar(c, original: antes)) x.despues], ['vals.pdf', 'jota.pdf', 'himno.pdf']);
      expect((await cambiarNombres(ab, h2(c, a))).$2, isNull);
      expect(hay(), ['himno.pdf', 'jota.pdf', 'vals.pdf']);
      expect(a.nombreOriginal(c.piezas.first.partitura.ids.first), isNull);
      expect((await cambiarNombres(ab, [for (final x in numerar(c, _antes)) if (x.cambia) x])).$2, isNull);
      expect(l(), isEmpty);
      expect((await cambiarNombres(ab, h2(c, a))).$2, isNull);
      expect(hay(), ['himno.pdf', 'jota.pdf', 'vals.pdf']);
      expect(File(r('jota.pdf')).readAsStringSync(), 'dentro de jota.pdf');
    });

    test('dos que se cambian el nombre, y un fallo a medias', () async {
      crear('01 - Vals.pdf');
      crear('02 - Vals.pdf');
      final c = Coleccion('C', [for (final n in ['02 - Vals.pdf', '01 - Vals.pdf']) Pieza(Reciente([r(n)], n))]);
      a.colecciones.add(c);
      final (h, f) = await cambiarNombres(ab, numerar(c, _dos));
      expect((h.length, f), (2, null));
      expect(File(r('01 - Vals.pdf')).readAsStringSync(), 'dentro de 02 - Vals.pdf');
      expect([for (final p in c.piezas) p.partitura.nombre], ['01 - Vals.pdf', '02 - Vals.pdf']);
      expect((await cambiarNombres(ab, h)).$2, isNull);
      expect(File(r('01 - Vals.pdf')).readAsStringSync(), 'dentro de 01 - Vals.pdf');
      // El segundo sitio está ocupado por uno de fuera de la colección.
      crear('002 - Vals.pdf');
      final (h2, f2) = await cambiarNombres(ab, numerar(c, _dos.con(cifras: Numeracion.tres)));
      expect(h2, hasLength(1));
      expect(f2, isA<FormatException>());
      expect(hay(), ['001 - Vals.pdf', '002 - Vals.pdf', '01 - Vals.pdf']);
      expect(c.piezas.last.partitura.ids.single, r('01 - Vals.pdf'));
    });
  });

  for (final (n, z) in const [('movil', Size(384, 832)), ('tumbado', Size(832, 384)), ('tableta', Size(800, 1280))]) {
    testWidgets('en pantalla: $n', (t) async {
      enNegrita(t);
      final f = Renombra(), a = Ajustes();
      a.anotarUbicacion(const Ubicacion(usb, 'Pendrive › Partituras', carpeta: true));
      a.colecciones.add(Coleccion('Concierto', [for (final x in f.nombres) Pieza(Reciente([enUsb(x)], x))]));
      await poner(t, f, a, z);
      Future<void> tocar(Finder x) async {
        await t.tap(x, warnIfMissed: false);
        await t.pumpAndSettle();
        await esperar(t);
        expect(malCortados(t), isEmpty);
      }

      if (find.byTooltip('Colecciones').evaluate().isNotEmpty) await tocar(find.byTooltip('Colecciones'));
      await tocar(find.text('Concierto'));
      await foto(t, 'rn_${n}_coleccion');
      await tocar(find.text('Numerar los archivos'));
      await foto(t, 'rn_$n');
      expect(find.text('03 - Cancion De Cuna.pdf'), findsOneWidget);
      await tocar(find.byTooltip('Su número y su letra').at(1));
      await foto(t, 'rn_${n}_letra');
      await tocar(find.text('Con la B: 02B'));
      expect(find.text('02B - Vals 2.pdf'), findsOneWidget);
      await foto(t, 'rn_${n}_letra2');
      await tocar(find.byTooltip('Su número y su letra').at(1));
      await tocar(find.text('La letra que le toque'));
      await tocar(find.text('Nombre original'));
      expect(find.text('Ya tienen el nombre original'), findsOneWidget);
      await tocar(find.text('Numerar'));
      await tocar(find.text('Cambiar 3 nombres'));
      await tocar(find.text('Cambiar'));
      await hastaVer(t, find.text('Deshacer'));
      expect(f.nombres, ['01 - Vals 10.pdf', '02 - Vals 2.pdf', '03 - Cancion De Cuna.pdf']);
      await foto(t, 'rn_${n}_hecho');
      await tocar(find.text('Deshacer'));
      expect(f.nombres, ['Vals 10.pdf', 'Vals 2.pdf', 'canción de cuna.pdf']);
      expect(a.colecciones.single.piezas.last.partitura.ids.single, enUsb('canción de cuna.pdf'));
      // Uno suelto.
      await tocar(find.byTooltip('Opciones de la pieza 3'));
      await foto(t, 'rn_${n}_menu');
      await tocar(find.textContaining('Cambiar el nombre del archivo'));
      await t.enterText(find.byType(TextField), 'nana de ana');
      await tocar(find.text('Cada Palabra'));
      await foto(t, 'rn_${n}_uno');
      await tocar(find.text('Cambiar'));
      expect(f.nombres.last, 'Nana De Ana.pdf');
      expect(find.text('Nana De Ana.pdf'), findsWidgets);
      await tocar(find.byTooltip('Opciones de la pieza 3'));
      await tocar(find.textContaining('Cambiar el nombre del archivo'));
      await foto(t, 'rn_${n}_original');
      await tocar(find.text('El nombre original'));
      await tocar(find.text('Cambiar'));
      expect(f.nombres.last, 'canción de cuna.pdf');
      await tocar(find.text('Deshacer'));
      expect(f.nombres.last, 'Nana De Ana.pdf');
      await t.pump(const Duration(seconds: 12));
      await t.pumpAndSettle();
    });
  }
}
