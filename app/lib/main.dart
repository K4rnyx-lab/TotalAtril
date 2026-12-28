import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'abridor.dart';
import 'ajustes.dart';
import 'archivos.dart';
import 'inicio.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  pdfrxFlutterInitialize();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
        ['Fluent Emoji (iconos)'], await rootBundle.loadString('assets/emoji/LICENSE-fluentui-emoji'));
  });
  final carpeta = await getApplicationSupportDirectory();
  final ajustes = await Ajustes.cargar(File('${carpeta.path}${Platform.pathSeparator}ajustes.json'));
  runApp(TotalAtril(
    abridor: Abridor(Archivos(), ajustes, Directory('${carpeta.path}${Platform.pathSeparator}recuperacion')),
  ));
}

ThemeData temaDe(Color semilla, Brightness brillo) => ThemeData(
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
          home: inicio,
        ),
        child: Inicio(abridor: abridor),
      );
}
