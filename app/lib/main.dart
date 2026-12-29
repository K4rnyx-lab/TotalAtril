import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'abridor.dart';
import 'ajustes.dart';
import 'archivos.dart';
import 'dibujo.dart';
import 'inicio.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  pdfrxFlutterInitialize();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
        ['Fluent Emoji (iconos)'], await rootBundle.loadString('assets/emoji/LICENSE-fluentui-emoji'));
  });
  LicenseRegistry.addLicense(() async* {
    for (final (n, f) in const [
      ('Roboto y Roboto Condensed', 'Roboto-LICENSE'),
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
  final carpeta = await getApplicationSupportDirectory();
  final ajustes = await Ajustes.cargar(File('${carpeta.path}${Platform.pathSeparator}ajustes.json'));
  runApp(TotalAtril(
    abridor: Abridor(Archivos(), ajustes, Directory('${carpeta.path}${Platform.pathSeparator}recuperacion'), datos: carpeta),
  ));
}

ThemeData temaDe(Color semilla, Brightness brillo) => ThemeData(
      // Los sostenidos y bemoles, que no todos los aparatos tienen.
      fontFamilyFallback: const ['TA simbolos'],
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
          debugShowCheckedModeBanner: false,
          theme: temaDe(abridor.ajustes.semilla, Brightness.light),
          darkTheme: temaDe(abridor.ajustes.semilla, Brightness.dark),
          themeMode: abridor.ajustes.tema,
          builder: (_, w) => EstiloIconos(colores: abridor.ajustes.iconosColores, child: w!),
          home: inicio,
        ),
        child: Inicio(abridor: abridor),
      );
}
