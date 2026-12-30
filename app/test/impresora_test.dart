// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// La impresora de la red: el idioma, las hojas dibujadas y la pantalla, contra una de mentira (con PDFIUM_LIB).

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/documento.dart';
import 'package:totalatril/hojas.dart';
import 'package:totalatril/imprimir.dart';
import 'package:totalatril/ipp.dart';
import 'package:totalatril/notas_pdf.dart';
import 'package:totalatril/raster.dart';

import 'cabe.dart';
import 'fuentes_de_prueba.dart';
import 'imprimir_test.dart' show Falsa, lib, pdf;
import 'inicio_test.dart' show foto;

const _u = '11111111-2222-3333-4444-555555555555';

/// Entiende lo justo de IPP. Los trabajos se quedan en [trabajos].
class DeMentira {
  late HttpServer s;
  String uuid = _u, formato = 'image/pwg-raster', detras = 'rotated';
  List<String> avisos = ['none'];
  int copias = 99, estado = 9, cifrada = 0, cancelados = 0, trabajo = 5;
  bool doble = true;
  final trabajos = <(Map<String, List<Valor>>, Map<String, List<Valor>>, Uint8List)>[];

  Future<void> abrir() async {
    s = await HttpServer.bind('127.0.0.1', 0);
    s.listen((q) async {
      final d = await q.fold(BytesBuilder(), (b, x) => b..add(x)).then((b) => b.takeBytes());
      if (cifrada > 0) {
        cifrada--;
        q.response.statusCode = 426;
        return q.response.close();
      }
      final r = _contestar(d);
      q.response.headers.contentType = ContentType('application', 'ipp');
      q.response.add(r);
      await q.response.close();
    });
  }

  Impresora get ficha => Impresora('Marca Láser Color 3000', Uri.parse('http://127.0.0.1:${s.port}/ipp/print'), uuid);

  Uint8List _contestar(Uint8List d) {
    // Se lee como una respuesta: la cabecera es igual. El documento va detrás del 3 que cierra.
    final (_, l) = leerIpp(d);
    final que = d[3];
    const k = 0x44, n = 0x21, t = 0x41;
    Grupo g(int c, Map<String, List<Valor>> m) => Grupo(c, m);
    Uint8List dar(int estado, [List<Grupo> l = const []]) => escribirIpp(estado, 1, [
          g(1, {
            'attributes-charset': [(0x47, 'utf-8')],
            'attributes-natural-language': [(0x48, 'es')]
          }),
          ...l
        ]);
    switch (que) {
      case 0x0b:
        return dar(0, [
          g(4, {
            'printer-make-and-model': [(t, 'Marca Láser Color 3000')],
            'printer-uuid': [(0x45, 'urn:uuid:$uuid')],
            'printer-state': [(0x23, 3)],
            'printer-state-reasons': [for (final a in avisos) (k, a)],
            'document-format-supported': [(0x49, 'application/octet-stream'), (0x49, formato)],
            'sides-supported': [(k, 'one-sided'), if (doble) ...[(k, 'two-sided-long-edge'), (k, 'two-sided-short-edge')]],
            'color-supported': [(0x22, true)],
            'print-color-mode-supported': [(k, 'color'), (k, 'monochrome')],
            'media-supported': [(k, 'iso_a4_210x297mm'), (k, 'iso_a5_148x210mm')],
            'copies-supported': [(n, copias)],
            'pwg-raster-document-resolution-supported': [(0x32, (100, 100))],
            'pwg-raster-document-type-supported': [(k, 'srgb_8'), (k, 'sgray_8')],
            'pwg-raster-document-sheet-back': [(k, detras)],
            'urf-supported': [(k, 'W8'), (k, 'SRGB24'), (k, 'RS100'), (k, 'DM1')],
          })
        ]);
      case 0x02:
        // Todo lo de antes del documento, escrito otra vez, dice dónde empieza.
        final inicio = escribirIpp(2, 1, l).length;
        trabajos.add((l.first.datos, l.last.datos, d.sublist(inicio)));
        return dar(0, [
          g(2, {
            'job-id': [(n, 7)],
            'job-state': [(0x23, 3)]
          })
        ]);
      case 0x08:
        cancelados++;
        trabajo = 7;
        return dar(0);
      case 0x09:
        final e = trabajo;
        if (avisos.first == 'none') trabajo = estado;
        return dar(0, [
          g(2, {'job-state': [(0x23, e)]})
        ]);
    }
    return dar(0x0501);
  }
}

class _Busca extends BuscadorImpresoras {
  _Busca(this.i);
  final List<Impresora> i;
  @override
  Future<void> buscar({String? direccion, Duration espera = Duration.zero}) async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    if (!cerrado) encontrados.value = i;
  }
}

/// (ancho, alto, bytes por punto, puntos) de cada página.
List<(int, int, int, Uint8List)> leerRaster(Uint8List d) {
  final v = ByteData.sublistView(d), urf = d[0] == 0x55, l = <(int, int, int, Uint8List)>[];
  var i = urf ? 12 : 4;
  while (i < d.length) {
    final int w, h, n;
    if (urf) {
      (w, h, n) = (v.getUint32(i + 12), v.getUint32(i + 16), d[i] ~/ 8);
      i += 32;
    } else {
      (w, h, n) = (v.getUint32(i + 372), v.getUint32(i + 376), v.getUint32(i + 388) ~/ 8);
      i += 1796;
    }
    final px = Uint8List(w * h * n);
    var y = 0;
    while (y < h) {
      final veces = d[i++] + 1, a = y * w * n;
      var x = 0;
      while (x < w * n) {
        final c = d[i++], k = c < 128 ? c + 1 : 257 - c;
        for (var j = 0; j < k; j++) {
          for (var b = 0; b < n; b++) {
            px[a + x++] = d[i + b];
          }
          if (c > 128) i += n;
        }
        if (c < 128) i += n;
      }
      expect(x, w * n);
      for (var j = 1; j < veces; j++) {
        px.setRange(a + j * w * n, a + (j + 1) * w * n, px, a);
      }
      y += veces;
    }
    expect(y, h);
    l.add((w, h, n, px));
  }
  return l;
}

void main() {
  late DeMentira i;
  setUp(() async {
    HttpOverrides.global = null;
    i = DeMentira();
    await i.abrir();
  });
  tearDown(() => i.s.close(force: true));

  test('el idioma, ida y vuelta', () {
    final b = escribirIpp(0x0b, 9, [
      Grupo(1, {
        'a': [(0x44, 'uno'), (0x44, 'dos')],
        'b': [(0x21, -3)],
        'c': [(0x22, true)],
        'd': [(0x32, (300, 600))],
        'e': [(0x42, 'Peñón')],
      }),
      Grupo(2)
    ]);
    final (r, l) = leerIpp(b);
    expect((r, l.length, l.first.uno<int>('b'), l.first.uno<bool>('c')), (0x0b, 2, -3, true));
    expect(l.first.de<String>('a'), ['uno', 'dos']);
    expect((l.first.uno<(int, int)>('d'), l.first.uno<String>('e')), ((300, 600), 'Peñón'));
    // Cortada por cualquier sitio, un fallo de los que se esperan.
    for (var n = 0; n < b.length; n++) {
      expect(() => leerIpp(b.sublist(0, n)), throwsA(anyOf(isFormatException, isRangeError)), reason: '$n');
    }
  });

  test('lo que cuenta y los avisos', () {
    SabeImprimir s(Map<String, List<Valor>> m) => SabeImprimir(Grupo(4, m));
    final a = s({
      'document-format-supported': [(0x49, 'image/urf')],
      'urf-supported': [(0x44, 'RS300-600-1200'), (0x44, 'DM2'), (0x44, 'SRGB24')],
      'printer-state-reasons': [(0x44, 'media-empty-error'), (0x44, 'toner-low-report')],
      'copies-supported': [(0x33, (1, 50))],
    });
    expect((a.formato, a.ppp, a.detras, a.puedeGris, a.puedeRgb, a.copias, a.atascada), (FormatoImpresion.urf, 600, Detras.volteada, false, true, 50, true));
    expect(a.avisos, ['No tiene papel', 'Le queda poco tóner']);
    expect(s({}).formato, isNull);
    expect(s({}).conPapel('iso_a3_297x420mm'), isTrue);
  });

  test('la encuentra en otra dirección, y no se confunde con otra', () async {
    final vieja = Impresora('La de siempre', Uri.parse('http://127.0.0.1:9/ipp/print'), _u);
    final r = await encontrar(vieja, buscador: () => _Busca([i.ficha]));
    expect((r!.$1.nombre, r.$1.url), ('La de siempre', i.ficha.url));
    i.uuid = 'otra';
    expect(await encontrar(Impresora('La de siempre', i.ficha.url, _u), buscador: () => _Busca([])), isNull);
    expect(Impresora.leer(r.$1.json)!.json, r.$1.json);
    expect(Impresora.leer({'nombre': 'x', 'url': 'nada'}), isNull);
  });

  if (lib == null) return;
  late Directory d;
  setUpAll(() async {
    Pdfrx.pdfiumModulePath = lib;
    await pdfrxInitialize();
    await cargarFuentes();
  });
  setUp(() => d = Directory.systemTemp.createTempSync('atril'));
  tearDown(() => d.deleteSync(recursive: true));

  // La hoja tiene roja la esquina de arriba a la izquierda, verde la de la derecha y azul la de abajo a la izquierda.
  for (final (tumbada, esperado) in const [(false, 'RVA '), (true, 'AR V')]) {
    test('las hojas dibujadas: tumbada $tumbada', () async {
      // Tumbada, su izquierda va arriba.
      final p = File('${d.path}/a.pdf')..writeAsStringSync(tumbada ? pdf(giro: 90) : pdf());
      final doc = await Documento.abrir([p.path]);
      for (final f in [FormatoImpresion.pwg, FormatoImpresion.urf]) {
        await escribirRaster(doc, '${d.path}/r', ComoRaster(f, 72, const Size(200, 300)));
        final (w, h, n, px) = leerRaster(File('${d.path}/r').readAsBytesSync()).single;
        expect((w, h, n), (200, 300, 3));
        String color(int x, int y) => switch ((px[(y * w + x) * 3], px[(y * w + x) * 3 + 1], px[(y * w + x) * 3 + 2])) {
              (> 200, < 60, < 60) => 'R',
              (< 60, > 200, < 60) => 'V',
              (< 60, < 60, > 200) => 'A',
              _ => ' ',
            };
        final e = [color(10, 10), color(190, 10), color(10, 290), color(190, 290)].join();
        expect(e, esperado, reason: '$f');
      }
      doc.cerrar();
    });
  }

  test('por qué borde gira', () async {
    const pie = Size(200, 300), tumbada = Size(300, 200);
    expect([for (final c in Caras.values) (c.sola, c.porElCorto(pie), c.porElCorto(tumbada))],
        [(false, false, false), (true, false, true), (true, false, false), (true, true, true), (false, false, false)]);
    final p = File('${d.path}/a.pdf')..writeAsStringSync(pdf(giro: 90));
    // Dos iguales: la de detrás, según lo pida cada impresora.
    await componerHojas(p.path, '${d.path}/b.pdf', repartir([tumbada], [0, 0], const Impresion(aPdf: true)));
    final doc = await Documento.abrir(['${d.path}/b.pdf']);
    for (final (detras, corto, igual) in const [
      (Detras.girada, true, true),
      (Detras.girada, false, false),
      (Detras.aMano, true, false),
      (Detras.aMano, false, true),
      (Detras.normal, true, true),
      (Detras.volteada, true, false),
    ]) {
      await escribirRaster(doc, '${d.path}/r', ComoRaster(FormatoImpresion.pwg, 72, pie, doble: true, corto: corto, detras: detras));
      final b = File('${d.path}/r').readAsBytesSync(), l = leerRaster(b);
      expect(ByteData.sublistView(b).getUint32(4 + 368), corto ? 1 : 0);
      expect(listEquals(l[0].$4, l[1].$4), igual, reason: '$detras $corto');
      final n = l[0].$4.length ~/ 3, g = [for (var k = n - 1; k >= 0; k--) ...l[1].$4.sublist(k * 3, k * 3 + 3)];
      expect(listEquals(l[0].$4, g), !igual && detras != Detras.volteada, reason: 'girada $detras $corto');
    }
    doc.cerrar();
  });

  test('una franja con la vuelta dada', () {
    // Dos por dos: 1 2 / 3 4
    final px = Uint8List.fromList([for (final v in [1, 2, 3, 4]) ...[v, v, v, 255]]);
    List<int> l(Uint8List b) => [b[2], b[3], b[6], b[7]];
    expect(l(comprimir(px, 2, 2, color: false)), [1, 2, 3, 4]);
    expect(l(comprimir(px, 2, 2, color: false, cruz: true)), [2, 1, 4, 3]);
    expect(l(comprimir(px, 2, 2, color: false, abajo: true)), [3, 4, 1, 2]);
    // Tumbada: su izquierda (1, 3) arriba, con el 3 a la izquierda.
    expect(l(comprimir(px, 2, 2, color: false, girar: true)), [3, 1, 4, 2]);
    // Seguidos, distintos y largos.
    final r = Uint8List.fromList([for (var x = 0; x < 700; x++) ...[for (var k = 0; k < 3; k++) x < 300 ? 9 : x % 251, 255]]);
    final c = comprimir(r, 700, 1, color: false);
    final salen = <int>[];
    for (var j = 1; j < c.length;) {
      final n = c[j++];
      if (n < 128) {
        salen.addAll(List.filled(n + 1, c[j++]));
      } else {
        salen.addAll(c.sublist(j, j += 257 - n));
      }
    }
    expect(salen, [for (var x = 0; x < 700; x++) x < 300 ? 9 : x % 251]);
  });

  Future<void> pasa(WidgetTester t, [int n = 8]) async {
    for (var k = 0; k < n; k++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  Future<(Falsa, Ajustes)> abrir(WidgetTester t, Size z, List<Impresora> hay, {Ajustes? con}) async {
    enNegrita(t);
    t.view.physicalSize = z;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final f = Falsa(d), a = con ?? Ajustes(), ejemplo = File('assets/ejemplo.pdf').absolute.path;
    await t.pumpWidget(RepaintBoundary(
        key: const Key('foto'),
        child: MaterialApp(
            theme: ThemeData(colorSchemeSeed: const Color(0xff0057b8)),
            home: PantallaImprimir(que: ParaImprimir('Estudio de ejemplo', (_) async => ejemplo), archivos: f, ajustes: a, buscador: () => _Busca(hay)))));
    await pasa(t, 12);
    return (f, a);
  }

  for (final (n, z) in const [('movil', Size(384, 832)), ('tumbado', Size(832, 384)), ('tableta', Size(800, 1280)), ('tableta_tumbada', Size(1280, 800))]) {
    testWidgets('sola y derecha a la impresora: $n', (t) async {
      final (f, a) = await abrir(t, z, [i.ficha]);
      expect(find.text('Lista para imprimir'), findsOneWidget);
      expect(a.impresora!.uuid, _u);
      expect(malCortados(t, menos: {'Marca'}), isEmpty);
      expect(escondido(t), 0);
      await foto(t, 'ir_$n');
      // Las opciones de «Copias» y los diálogos.
      await t.tap(find.byTooltip('Copias'));
      await t.pumpAndSettle();
      await t.tap(find.text('3').last);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Impresora'));
      await t.pumpAndSettle();
      expect(malCortados(t, menos: {'Marca'}), isEmpty);
      await foto(t, 'ir_${n}_cual');
      await t.tap(find.textContaining('Conectar una'));
      await pasa(t);
      expect(malCortados(t, menos: {'Marca'}), isEmpty);
      await foto(t, 'ir_${n}_conectar');
      await t.tap(find.text('Cerrar'));
      await t.pumpAndSettle();
      // Mientras le falta papel se dice, y luego acaba.
      i.avisos = ['media-empty-error'];
      await t.tap(find.textContaining('Imprimir 4'));
      await pasa(t, 30);
      expect(find.textContaining('No tiene papel'), findsWidgets);
      expect(malCortados(t, menos: {'Marca'}), isEmpty);
      await foto(t, 'ir_${n}_papel');
      i.avisos = ['none'];
      await pasa(t, 75);
      expect(find.textContaining('Impreso en'), findsOneWidget);
      final (o, j, doc) = i.trabajos.single;
      expect(o['job-name']!.single.$2, 'Estudio de ejemplo');
      expect((j['copies']!.single.$2, j['media']!.single.$2, j['sides']!.single.$2), (3, 'iso_a4_210x297mm', 'one-sided'));
      expect(leerRaster(doc).map((p) => (p.$1, p.$2, p.$3)).toSet(), {(827, 1169, 3)});
      expect(leerRaster(doc).length, 4);
      expect(f.trabajos, isEmpty);
    });
  }

  const movil = Size(384, 832);
  testWidgets('en gris, por las dos caras, sin saber copias y con el PDF tal cual', (t) async {
    i
      ..formato = 'application/pdf'
      ..copias = 1;
    final a = Ajustes()..impresion = const Impresion(caras: Caras.automatica, color: false);
    await abrir(t, movil, [i.ficha], con: a);
    await t.tap(find.byTooltip('Copias'));
    await t.pumpAndSettle();
    await t.tap(find.text('2').last);
    await t.pumpAndSettle();
    await t.tap(find.textContaining('Imprimir 2'));
    await pasa(t, 100);
    expect(i.trabajos.length, 2);
    final (o, j, doc) = i.trabajos.last;
    expect((o['document-format']!.single.$2, j['sides']!.single.$2, j['print-color-mode']!.single.$2, j['copies']), ('application/pdf', 'two-sided-long-edge', 'monochrome', null));
    expect(String.fromCharCodes(doc.take(5)), '%PDF-');
  });

  testWidgets('lo que no puede, se dice; y se puede parar', (t) async {
    i.doble = false;
    final a = Ajustes()..impresion = const Impresion(caras: Caras.automatica);
    await abrir(t, movil, [i.ficha], con: a);
    await t.tap(find.textContaining('Imprimir 2'));
    await pasa(t, 20);
    expect(find.textContaining('no imprime sola por las dos caras'), findsOneWidget);
    i.doble = true;
    i.avisos = ['media-jam'];
    await t.tap(find.textContaining('Imprimir 2'));
    for (var k = 0; k < 40 && find.textContaining(': esperando').evaluate().isEmpty; k++) {
      await pasa(t, 4);
    }
    await foto(t, 'ir_parar');
    await t.tap(find.text('Parar'));
    await pasa(t, 60);
    expect(i.cancelados, 1);
    expect(find.textContaining('Se ha parado'), findsOneWidget);
  });

  testWidgets('sin ninguna, la ventana de Android; apagada, se dice', (t) async {
    final (f, a) = await abrir(t, movil, []);
    expect(find.text('Ninguna todavía'), findsOneWidget);
    await foto(t, 'ir_ninguna');
    await t.tap(find.textContaining('Imprimir 4'));
    await pasa(t, 14);
    expect(f.trabajos.length, 1);
    await t.pumpWidget(const SizedBox());
    a.impresora = Impresora('Apagada', Uri.parse('http://127.0.0.1:9/ipp/print'));
    final (g, _) = await abrir(t, movil, [], con: a);
    expect(find.textContaining('No contesta'), findsOneWidget);
    await t.tap(find.textContaining('Imprimir 4'));
    await pasa(t, 14);
    expect(find.textContaining('Apagada no contesta'), findsOneWidget);
    expect(g.trabajos, isEmpty);
  });

  testWidgets('con dos, se elige', (t) async {
    final (_, a) = await abrir(t, movil, [i.ficha, Impresora('Otra', Uri.parse('http://127.0.0.2:9/ipp/print'))]);
    expect(find.text('Elige una'), findsOneWidget);
    expect(a.impresora, isNull);
    await t.tap(find.byTooltip('Impresora'));
    await t.pumpAndSettle();
    await t.tap(find.text('Marca Láser Color 3000'));
    await pasa(t);
    expect(find.text('Lista para imprimir'), findsOneWidget);
    await t.tap(find.byTooltip('Impresora'));
    await t.pumpAndSettle();
    await t.tap(find.text('La ventana de Android'));
    await pasa(t);
    expect(a.imprimeSistema, isTrue);
  });
}
