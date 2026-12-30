// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Las páginas en otro orden: repeticiones y saltos sin tocar la pantalla de más.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/orden.dart';
import 'package:totalatril/utiles.dart';
import 'package:totalatril/visor.dart';

import 'cabe.dart';
import 'colecciones_test.dart' show CarpetaConPdf;
import 'fuentes_de_prueba.dart';
import 'inicio_test.dart' show esperar, foto, hastaVer, lib, poner, usb;

void main() {
  setUpAll(() async {
    await cargarFuentes();
    if (lib != null) {
      Pdfrx.pdfiumModulePath = lib;
      await pdfrxInitialize();
    }
  });

  test('el puesto más cercano, hacia delante', () {
    const o = [0, 1, 0, 1, 2];
    expect([puestoDe(o, 0, 1), puestoDe(o, 0, 0), puestoDe(o, 1, 4), puestoDe(o, 7, 0)], [2, 0, 3, -1]);
    expect(leerOrden([0, 'a', -1, 3]), [0, 3]);
    expect(leerOrden('x'), isEmpty);
    final a = Ajustes(), r = Reciente(['$usb/document/x'], 'X.pdf');
    a.ponerOrden(r, o);
    expect(a.ordenDe(r), o);
    a.ponerOrden(r, const []);
    expect(a.ordenDe(r), isEmpty);
  });

  if (lib == null) return;
  for (final (n, s) in const [('movil', Size(384, 832)), ('tumbado', Size(860, 387)), ('tableta', Size(1280, 752))]) {
    testWidgets('se elige y se pasa en ese orden: $n', (t) async {
      enNegrita(t);
      final a = Ajustes()..utiles.paso = Paso.sin;
      final r = Reciente(['$usb/document/x'], 'Jota.pdf');
      a.anotar(r);
      await poner(t, CarpetaConPdf(), a, s);
      Future<VisorState> abre() async {
        await hastaVer(t, find.text('Jota.pdf'));
        await t.tap(find.text('Jota.pdf'));
        await hastaVer(t, find.byType(Visor));
        await esperar(t);
        return t.state<VisorState>(find.byType(Visor));
      }

      Future<void> repeticiones() async {
        final b = find.byTooltip('Repeticiones: orden de las páginas');
        if (b.evaluate().isEmpty) {
          await t.tap(find.byTooltip('Más').last);
          await esperar(t);
          await t.tap(find.text('Repeticiones: orden de las páginas…'));
        } else {
          await t.tap(b);
        }
        await esperar(t);
      }

      var v = await abre();
      await repeticiones();
      for (final p in [1, 2, 2, 1, 3]) {
        await t.tap(find.byTooltip('Añadir la página $p'));
        await t.pump();
      }
      await foto(t, 'or-$n');
      expect(malCortados(t), isEmpty);
      expect(t.takeException(), isNull);
      await t.tap(find.text('Aceptar'));
      await esperar(t);
      await t.pump(const Duration(seconds: 5));
      expect(a.ordenDe(r), [0, 1, 1, 0, 2]);

      final medias = v.enMitades;
      expect(medias, s.width > s.height);
      Future<List<(int, int)>> recorre(LogicalKeyboardKey k, int veces) async {
        final l = [(v.pagina, v.mitad)];
        for (var i = 0; i < veces; i++) {
          await t.sendKeyEvent(k);
          await esperar(t);
          l.add((v.pagina, v.mitad));
        }
        return l;
      }

      final ida = medias
          ? [(0, 1), (0, 2), (1, 1), (1, 2), (1, 1), (1, 2), (0, 1), (0, 2), (2, 1), (2, 2)]
          // Entera, repetir la misma página no cambia nada.
          : [(0, 0), (1, 0), (0, 0), (2, 0)];
      expect(await recorre(LogicalKeyboardKey.pageDown, ida.length), [...ida, ida.last]);
      expect(await recorre(LogicalKeyboardKey.pageUp, ida.length), [...ida.reversed, ida.first]);

      // Se conserva al volver a abrirla.
      await t.runAsync(v.salir);
      await esperar(t);
      v = await abre();
      expect((v.pagina, v.puesto, v.orden.length), (0, 0, 5));
      await repeticiones();
      await t.tap(find.text('Quitar'));
      await esperar(t);
      await t.tap(find.text('Quitar').last);
      await esperar(t);
      await t.pump(const Duration(seconds: 5));
      expect(a.ordenDe(r), isEmpty);
      await recorre(LogicalKeyboardKey.pageDown, medias ? 4 : 2);
      expect(v.pagina, 2);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });
  }
}
