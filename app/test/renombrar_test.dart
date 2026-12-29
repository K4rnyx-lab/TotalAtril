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
    expect([for (final x in numerar(c, Numeracion.letra, Mayusculas.palabras)) x.despues],
        ['0001A - Jota.pdf', '0002A - Vals De Ana.pdf', 'foto y 1 más', '0004A - Himno.JPG']);
    expect(numerar(c, Numeracion.dos, Mayusculas.igual, quitar: false).first.despues, '01 - 02 - jota.pdf');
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
    late Abridor ab;
    setUp(() {
      d = Directory.systemTemp.createTempSync('ren');
      a = Ajustes();
      ab = Abridor(ArchivosDisco(), a, d);
    });
    tearDown(() => d.deleteSync(recursive: true));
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
      List<Cambio> l() => [for (final x in numerar(c, Numeracion.letra, Mayusculas.palabras)) if (x.cambia) x];
      final (h, f) = await cambiarNombres(ab, l());
      expect(f, isNull);
      expect(hay(), ['0001A - Vals.pdf', '0002A - Jota.pdf', '0003A - Himno.pdf']);
      expect(l(), isEmpty);
      expect((await cambiarNombres(ab, h)).$2, isNull);
      expect(hay(), ['himno.pdf', 'jota.pdf', 'vals.pdf']);
      expect(File(r('jota.pdf')).readAsStringSync(), 'dentro de jota.pdf');
    });

    test('dos que se cambian el nombre, y un fallo a medias', () async {
      crear('01 - Vals.pdf');
      crear('02 - Vals.pdf');
      final c = Coleccion('C', [for (final n in ['02 - Vals.pdf', '01 - Vals.pdf']) Pieza(Reciente([r(n)], n))]);
      a.colecciones.add(c);
      final (h, f) = await cambiarNombres(ab, numerar(c, Numeracion.dos, Mayusculas.igual));
      expect((h.length, f), (2, null));
      expect(File(r('01 - Vals.pdf')).readAsStringSync(), 'dentro de 02 - Vals.pdf');
      expect([for (final p in c.piezas) p.partitura.nombre], ['01 - Vals.pdf', '02 - Vals.pdf']);
      expect((await cambiarNombres(ab, h)).$2, isNull);
      expect(File(r('01 - Vals.pdf')).readAsStringSync(), 'dentro de 01 - Vals.pdf');
      // El segundo sitio está ocupado por uno de fuera de la colección.
      crear('002 - Vals.pdf');
      final (h2, f2) = await cambiarNombres(ab, numerar(c, Numeracion.tres, Mayusculas.igual));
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
      expect(find.text('0003A - Canción De Cuna.pdf'), findsOneWidget);
      await tocar(find.text('Cambiar 3 nombres'));
      await tocar(find.text('Cambiar'));
      await hastaVer(t, find.text('Deshacer'));
      expect(f.nombres, ['0001A - Vals 10.pdf', '0002A - Vals 2.pdf', '0003A - Canción De Cuna.pdf']);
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
      await t.pump(const Duration(seconds: 12));
      await t.pumpAndSettle();
    });
  }
}
