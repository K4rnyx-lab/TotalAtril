// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Lo que va encima de la hoja no tapa la música: número, reloj y botón. Y la barra de páginas. PDFIUM_LIB y CAPTURAS, como en los demás.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/documento.dart';
import 'package:totalatril/encima.dart';
import 'package:totalatril/numero.dart';
import 'package:totalatril/vista.dart';
import 'package:totalatril/mandos.dart';
import 'package:totalatril/tiempos.dart';
import 'package:totalatril/visor.dart';

import 'fuentes_de_prueba.dart';
import 'visor_test.dart' show esperar, foto, lib;

/// [borde]: la franja de la cámara, a la izquierda o arriba.
Future<VisorState> abrir(WidgetTester t, Size s, Ajustes a, {double borde = 0, bool concierto = false}) async {
  const dpr = 2.0;
  final tumbado = s.width > s.height;
  t.view.physicalSize = s * dpr;
  t.view.devicePixelRatio = dpr;
  if (borde > 0) {
    final m = (tumbado ? s.height : s.width) / 2;
    t.view.padding = FakeViewPadding(left: tumbado ? borde * dpr : 0, top: tumbado ? 0 : borde * dpr);
    t.view.viewPadding = t.view.padding;
    t.view.displayFeatures = [
      ui.DisplayFeature(
          bounds: tumbado ? Rect.fromLTRB(0, (m - 14) * dpr, borde * dpr, (m + 14) * dpr) : Rect.fromLTRB((m - 14) * dpr, 0, (m + 14) * dpr, borde * dpr),
          type: ui.DisplayFeatureType.cutout,
          state: ui.DisplayFeatureState.unknown)
    ];
  }
  addTearDown(t.view.reset);
  final doc = (await t.runAsync(() => DocumentoPdf.deDatos('Ejemplo', File('assets/ejemplo.pdf').readAsBytesSync())))!;
  final c = ValueNotifier(concierto);
  addTearDown(c.dispose);
  await t.pumpWidget(RepaintBoundary(
      child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Visor(inicial: doc, ajustes: a, concierto: c, empezo: () => DateTime.now().subtract(const Duration(minutes: 12)), quedan: 1620))));
  await esperar(t);
  final v = t.state<VisorState>(find.byType(Visor));
  for (var i = 0; i < 20 && v.lienzo.imagen == null; i++) {
    await esperar(t);
  }
  return v;
}

void main() {
  test('la franja deja dos tramos a los lados de la cámara', () {
    final f = Franja.de(const Size(390, 800), const EdgeInsets.only(top: 32), const [Rect.fromLTRB(181, 0, 209, 32)])!;
    expect(f.acostada, isTrue);
    expect(f.tramos.first, const Rect.fromLTRB(24, -32, 175, 0));
    expect(f.tramos.last, const Rect.fromLTRB(215, -32, 366, 0));
    // En una esquina, lo que queda se parte en dos.
    final e = Franja.de(const Size(390, 800), const EdgeInsets.only(top: 32), const [Rect.fromLTRB(20, 0, 50, 32)])!;
    expect(e.tramos.first.width, greaterThan(100));
    expect(e.tramos.last.width, greaterThan(100));
    expect(Franja.de(const Size(390, 800), EdgeInsets.zero, const []), isNull);
  });

  test('el hueco más cercano, por su borde', () {
    const sitio = Rect.fromLTWH(340, 780, 50, 18);
    final r = huecoCerca(const Size(400, 800), sitio, (r) => r.right < 250)!;
    expect(r.top, sitio.top);
    expect(r.right, closeTo(250, 7));
    expect(huecoCerca(const Size(400, 800), sitio, (_) => false), isNull);
  });

  if (lib == null) return;
  setUpAll(() async {
    await cargarFuentes();
    Pdfrx.pdfiumModulePath = lib;
    await pdfrxInitialize();
  });

  for (final (n, s, borde) in const [
    ('movil', Size(393, 819), 32.0), ('movil-tumbado', Size(851, 393), 32.0), ('sin-franja', Size(800, 360), 0.0), ('tableta', Size(800, 1232), 0.0), //
  ]) {
    testWidgets('a pantalla completa nada tapa la música: $n', (t) async {
      final a = Ajustes()..verNumero = VerNumero.siempre;
      final v = await abrir(t, s, a, borde: borde);
      await t.tapAt(Offset(s.width / 2, s.height / 2));
      await esperar(t);
      expect(v.completa, isTrue);
      for (final sitio in const [5, 0, 2]) {
        a.estiloNumero = EstiloNumero(sitio: sitio);
        v.lienzo.avisar();
        await t.pump();
        await foto(t, 'enc-$n-$sitio');
        final r = t.getRect(find.byType(NumeroPagina));
        expect((Offset.zero & s).contains(r.center), isTrue);
        if (borde > 0) expect(s.width > s.height ? r.right <= borde : r.bottom <= borde, isTrue, reason: '$r');
      }
      // Dejarlo donde se ha dicho.
      a.estiloNumero = const EstiloNumero(apartar: false);
      v.lienzo.avisar();
      await t.pump();
      expect(t.getRect(find.byType(NumeroPagina)).bottomRight, within(distance: 12, from: s.bottomRight(Offset.zero)));
      await t.pump(const Duration(seconds: 3));
      await t.pump(const Duration(seconds: 1));
      await foto(t, 'enc-$n-tenue');
      // El botón sigue valiendo.
      await t.tap(borde > 0 ? find.byIcon(Icons.fullscreen_exit).first : find.byTooltip('Enseñar los menús'));
      await t.pump();
      expect(v.completa, isFalse);
      await t.pump(const Duration(seconds: 5));
    });

    testWidgets('el reloj del concierto: $n', (t) async {
      final a = Ajustes()
        ..verNumero = VerNumero.siempre
        ..concierto = const OpcionesConcierto(ensenar: false, reloj: RelojConcierto.todo);
      await abrir(t, s, a, borde: borde, concierto: true);
      await foto(t, 'enc-$n-reloj');
      final r = find.byType(RelojDeConcierto);
      expect(r, borde > 0 ? findsNWidgets(2) : findsOneWidget);
      if (borde > 0) {
        for (var i = 0; i < 2; i++) {
          final x = t.getRect(r.at(i));
          expect(s.width > s.height ? x.right <= borde : x.bottom <= borde, isTrue, reason: '$x');
          expect(x.overlaps(t.getRect(find.byType(NumeroPagina))), isFalse);
        }
      }
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('la barra de páginas sale con los menús, enseña el número al arrastrar y se esconde sola', (t) async {
    final v = await abrir(t, const Size(393, 819), Ajustes(), borde: 32);
    expect(find.byType(BarraPaginas), findsNothing);
    await t.tapAt(const Offset(196, 410));
    await esperar(t);
    await t.tapAt(const Offset(196, 410));
    await esperar(t);
    expect(find.byType(BarraPaginas), findsOneWidget);
    await foto(t, 'barra');
    final sl = t.getRect(find.byType(Slider));
    final g = await t.startGesture(Offset(sl.left + 24, sl.center.dy));
    await g.moveTo(Offset(sl.center.dx, sl.center.dy));
    await g.moveTo(Offset(sl.right - 24, sl.center.dy));
    await t.pump();
    final n = v.widget.inicial.paginas;
    expect(find.text('de $n'), findsOneWidget);
    expect(v.pagina, 0);
    await esperar(t);
    await foto(t, 'barra-arrastrando');
    await g.up();
    await esperar(t);
    expect(v.pagina, n - 1);
    await t.pump(const Duration(seconds: 5));
    await t.pump();
    expect(find.byType(BarraPaginas), findsNothing);
  });
}
