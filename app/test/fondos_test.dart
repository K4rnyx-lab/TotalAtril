// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/fondos.dart';

import 'cabe.dart';
import 'colecciones_test.dart' show CarpetaConPdf;
import 'fuentes_de_prueba.dart';
import 'inicio_test.dart' show esperar, foto, hastaVer, poner, usb;

void main() {
  setUpAll(cargarFuentes);
  for (final (n, z) in const [('a55', Size(384, 780)), ('tumbado', Size(740, 340)), ('tableta', Size(1280, 752))]) {
    testWidgets('los fondos se eligen todos a la vista y se conservan: $n', (t) async {
      if (n != 'tableta') enNegrita(t);
      final a = Ajustes()
        ..anotarUbicacion(const Ubicacion(usb, 'Tarjeta o USB › Partituras', carpeta: true))
        ..anotar(Reciente(['$usb/document/v2'], 'Vals 2.pdf'));
      await poner(t, CarpetaConPdf(), a, z);
      await foto(t, 'fo-$n-inicio');
      await hastaVer(t, find.byTooltip('Inicio'));
      await abrirAjustes(t);
      await esperar(t);
      expect(malCortados(t, menos: {'Tarjeta'}), isEmpty);
      await hastaVer(t, find.byTooltip('Elegir el fondo'));
      await t.tap(find.byTooltip('Elegir el fondo'));
      await esperar(t);
      await foto(t, 'fo-$n-elegir');
      for (final f in Fondo.values) {
        expect(find.text(f.nombre).hitTestable(), findsWidgets, reason: f.nombre);
      }
      await t.tap(find.text('Noche estrellada').hitTestable());
      await esperar(t);
      expect(a.fondo, Fondo.noche);
      await t.tap(find.text('Hecho'));
      await esperar(t);
      await t.tap(find.text('Listo'));
      await esperar(t);
      for (final f in Fondo.values) {
        a.fondo = f;
        await esperar(t);
        if (n != 'tumbado') await foto(t, 'fo-$n-${f.name}');
        expect(t.takeException(), isNull, reason: f.nombre);
      }
      a.fondo = Fondo.mudejar;
      await t.tap(find.byTooltip('Buscar'));
      await esperar(t);
      await foto(t, 'fo-$n-buscar');
    });
  }
}
