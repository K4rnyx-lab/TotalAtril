// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'abridor.dart';
import 'ajustes.dart';
import 'barras.dart';
import 'archivos.dart';
import 'dibujo.dart';
import 'fondos.dart';
import 'grabadora_ui.dart';
import 'inicio.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // En Android 5 y 6, el sistema tiene otro PDFium con el mismo nombre.
  if (await Archivos().pdfium() case final r?) Pdfrx.pdfiumModulePath = r;
  pdfrxFlutterInitialize();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
        ['Fluent Emoji (iconos)'], await rootBundle.loadString('assets/emoji/LICENSE-fluentui-emoji'));
  });
  LicenseRegistry.addLicense(() async* {
    for (final (n, f) in const [
      ('Roboto y Roboto Condensed', 'Roboto-LICENSE'),
      ('Carlito', 'Carlito-OFL'),
      ('Arimo', 'Arimo-OFL'),
      ('Tinos', 'Tinos-OFL'),
      ('Comic Neue', 'ComicNeue-OFL'),
      ('Courier Prime', 'CourierPrime-OFL'),
      ('Caveat', 'Caveat-OFL'),
      ('DejaVu Sans', 'DejaVu-LICENSE'),
      ('Bravura', 'Bravura-OFL'),
    ]) {
      yield LicenseEntryWithLineBreaks(['$n (fuente)'], await rootBundle.loadString('assets/fuentes/$f.txt'));
    }
  });
  LicenseRegistry.addLicense(() async* {
    for (final (n, f) in const [('TotalAtril', 'totalatril'), ('LAME 3.100 (MP3)', 'lame'), ('libFLAC 1.5.0', 'flac'), ('Opus 1.5.2', 'opus'), ('libogg 1.3.5', 'ogg'), ('Rubber Band 4.0.0 (tono y velocidad)', 'rubberband'), ('TinySoundFont y stb_vorbis (MIDI)', 'tinysoundfont'), ('FluidR3 y FluidR3 Mono (sonidos de los MIDI)', 'fluidr3mono'), ('MuseScore General (sonidos de los MIDI, si se descargan)', 'musescoregeneral'), ('libVLC 3.7.8 (vídeos y red)', 'libvlc')]) {
      yield LicenseEntryWithLineBreaks([n], await rootBundle.loadString('assets/licencias/$f.txt'));
    }
  });
  await arrancar(await getApplicationSupportDirectory());
}

/// También después de recuperar una copia de seguridad: todo empieza de nuevo.
Future<Abridor> arrancar(Directory carpeta) async {
  final ajustes = await Ajustes.cargar(File('${carpeta.path}${Platform.pathSeparator}ajustes.json'));
  final a = Abridor(Archivos(), ajustes, Directory('${carpeta.path}${Platform.pathSeparator}recuperacion'), datos: carpeta)
    ..volverAEmpezar = () => arrancar(carpeta);
  runApp(TotalAtril(key: UniqueKey(), abridor: a));
  a.recibirSiempre();
  unawaited(a.sincro.empezar());
  return a;
}

ThemeData temaDe(Color semilla, Brightness brillo) => ThemeData(
      // Los sostenidos y bemoles, que no todos los aparatos tienen.
      fontFamilyFallback: const ['TA simbolos'],
      // Marcados o sin marcar, los botones ocupan lo mismo: la ✓ de Flutter los ensancha y empuja a los demás.
      chipTheme: const ChipThemeData(showCheckmark: false),
      colorScheme: ColorScheme.fromSeed(
        seedColor: semilla,
        brightness: brillo,
        dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
      ),
    );

class TotalAtril extends StatelessWidget {
  const TotalAtril({super.key, required this.abridor});
  final Abridor abridor;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: abridor.ajustes,
        builder: (context, inicio) => MaterialApp(
          title: 'TotalAtril',
          navigatorKey: abridor.navegador,
          debugShowCheckedModeBanner: false,
          theme: temaDe(abridor.ajustes.semilla, Brightness.light),
          darkTheme: temaDe(abridor.ajustes.semilla, Brightness.dark),
          themeMode: abridor.ajustes.tema,
          builder: (_, w) {
            ponerBarras(abridor.ajustes.barras);
            return EstiloIconos(colores: abridor.ajustes.iconosColores, child: FondoElegido(fondo: abridor.ajustes.fondo, child: Stack(children: [Positioned.fill(child: w!), Positioned.fill(child: Material(type: MaterialType.transparency, child: Stack(children: [Positioned.fill(child: PastillaGrabar(abridor)), Positioned.fill(child: PastillaOir(abridor))])))])));
          },
          home: inicio,
        ),
        child: Inicio(abridor: abridor),
      );
}
