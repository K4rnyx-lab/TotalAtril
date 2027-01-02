// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:ui';

import 'figuras.dart';
import 'letra.dart';
import 'sellos.dart';

enum Herramienta { lapiz, marcador, figuras, sellos, texto, goma, seleccionar }

/// Cómo se pasa la hoja.
enum Paso {
  hoja('Se dobla'),
  deslizar('Se desliza'),
  sin('Sin animación');

  const Paso(this.nombre);
  final String nombre;
}

/// Lo que tarda en pasar la hoja, en milésimas.
enum Rapidez {
  lenta('Lenta', 480),
  normal('Normal', 350),
  rapida('Rápida', 240);

  const Rapidez(this.nombre, this.ms);
  final String nombre;
  final int ms;
}

const coloresEscritura = [
  Color(0xff000000), Color(0xff616161), Color(0xffffffff), Color(0xffd32f2f), Color(0xff880e4f), Color(0xffe91e63), //
  Color(0xffef6c00), Color(0xfff9a825), Color(0xff6d4c41), Color(0xff2e7d32), Color(0xff7cb342), Color(0xff00897b),
  Color(0xff1565c0), Color(0xff039be5), Color(0xff283593), Color(0xff7b1fa2),
];

/// Los fosforitos. Se guardan sin transparencia; al subrayar llevan [fosforito].
const coloresMarcador = [
  Color(0xffffeb3b), Color(0xffb2ff33), Color(0xff69f0ae), Color(0xff40e0ff), Color(0xff82b1ff), Color(0xffff80ab), //
  Color(0xffff8a80), Color(0xffffb74d), Color(0xffd18cff), Color(0xffbdbdbd),
];

Color fosforito(Color c) => c.withAlpha(0x99);

/// Un lápiz o un fosforito ya preparado.
class Preparado {
  const Preparado(this.color, this.grosor);
  final Color color;
  final double grosor;
  List<num> get json => [color.toARGB32(), grosor];

  static List<Preparado> leer(Object? j, List<Preparado> deFabrica) => [
        for (final (i, d) in deFabrica.indexed)
          switch (j is List && i < j.length ? j[i] : null) {
            [final int c, final num g] => Preparado(Color(c), g.toDouble().clamp(0.4, 40)),
            _ => d,
          },
      ];
}

/// Color, grosor y demás de cada herramienta. Se recuerda de una vez para otra.
class Utiles {
  Color lapiz = const Color(0xffd32f2f), marcador = const Color(0xffffeb3b);
  Color figura = const Color(0xffd32f2f), letra = const Color(0xff1565c0);
  double grosorLapiz = 1.6, grosorMarcador = 12, grosorFigura = 1.6, tamano = 14;

  /// El fosforito sale recto aunque tiemble la mano.
  bool recto = false;
  Forma forma = Forma.elipse;

  /// 0 sin relleno, 1 suave, 2 entero.
  int relleno = 0;

  /// Círculos y cuadrados perfectos.
  bool proporcion = false;
  String fuente = 'normal';
  bool negrita = false, cursiva = false;
  Paso paso = Paso.hoja;
  Rapidez rapidez = Rapidez.normal;

  /// Las hojas pasan de abajo arriba en lugar de lado, según esté la pantalla.
  bool haciaArribaVertical = false, haciaArribaHorizontal = false;

  /// El recuadro alrededor de figuras, signos y textos.
  bool marco = false, marcoOval = false;
  Color colorMarco = const Color(0xff1565c0);
  double grosorMarco = 1.2;

  /// Signos musicales: el elegido, el espacio del pentagrama en puntos, el color y los últimos usados.
  String sello = 'd1';
  double tamanoSello = 9;
  Color colorSello = const Color(0xffd32f2f);
  List<String> sellosUsados = [];
  void selloUsado(String s) => sellosUsados = [s, ...sellosUsados.where((x) => x != s)].take(7).toList();

  /// La goma quita el trazo entero, o solo por donde pasa.
  bool gomaFina = false;

  /// Se marca una zona y se borra lo que hay dentro. Manda sobre [gomaFina].
  bool gomaZona = false;
  double tamanoGoma = 12;

  static const _lapices = [
    Preparado(Color(0xffd32f2f), 1.6), Preparado(Color(0xff1565c0), 1.6), Preparado(Color(0xff000000), 1.2), Preparado(Color(0xff2e7d32), 3), //
  ];
  static const _marcadores = [
    Preparado(Color(0xffffeb3b), 12), Preparado(Color(0xff69f0ae), 12), Preparado(Color(0xffff80ab), 12), Preparado(Color(0xff40e0ff), 20), //
  ];
  List<Preparado> lapices = _lapices, marcadores = _marcadores;

  /// Ya se ha dicho que manteniendo pulsada una herramienta salen sus opciones.
  bool avisado = false;

  /// Los últimos colores hechos a medida.
  List<Color> propios = [];

  static Color? conRelleno(Color c, int relleno) => switch (relleno) { 0 => null, 1 => c.withAlpha(0x40), _ => c };

  void anadirPropio(Color c) => propios = [c, ...propios.where((x) => x != c)].take(8).toList();

  Map<String, Object?> get json => {
        'lapiz': lapiz.toARGB32(),
        'marcador': marcador.toARGB32(),
        'figura': figura.toARGB32(),
        'letra': letra.toARGB32(),
        'grosorLapiz': grosorLapiz,
        'grosorMarcador': grosorMarcador,
        'grosorFigura': grosorFigura,
        'tamano': tamano,
        'recto': recto,
        'forma': forma.name,
        'relleno': relleno,
        'proporcion': proporcion,
        'fuente': fuente,
        'negrita': negrita,
        'cursiva': cursiva,
        'paso': paso.name,
        'rapidez': rapidez.name,
        'haciaArribaVertical': haciaArribaVertical,
        'haciaArribaHorizontal': haciaArribaHorizontal,
        'marco': marco,
        'marcoOval': marcoOval,
        'colorMarco': colorMarco.toARGB32(),
        'grosorMarco': grosorMarco,
        'sello': sello,
        'tamanoSello': tamanoSello,
        'colorSello': colorSello.toARGB32(),
        'sellosUsados': sellosUsados,
        'propios': [for (final c in propios) c.toARGB32()],
        'gomaFina': gomaFina,
        'gomaZona': gomaZona,
        'tamanoGoma': tamanoGoma,
        'lapices': [for (final p in lapices) p.json],
        'marcadores': [for (final p in marcadores) p.json],
        'avisado': avisado,
      };

  /// Lo que no se entienda se queda como viene de fábrica.
  static Utiles leer(Object? j) {
    final u = Utiles();
    if (j is! Map) return u;
    Color color(String k, Color d) => j[k] is int ? Color(j[k] as int) : d;
    double num0(String k, double d, double min, double max) =>
        j[k] is num ? (j[k] as num).toDouble().clamp(min, max) : d;
    bool si(String k) => j[k] == true;
    return u
      ..lapiz = color('lapiz', u.lapiz)
      ..marcador = color('marcador', u.marcador)
      ..figura = color('figura', u.figura)
      ..letra = color('letra', u.letra)
      ..grosorLapiz = num0('grosorLapiz', u.grosorLapiz, 0.4, 12)
      ..grosorMarcador = num0('grosorMarcador', u.grosorMarcador, 4, 40)
      ..grosorFigura = num0('grosorFigura', u.grosorFigura, 0.4, 12)
      ..tamano = num0('tamano', u.tamano, 6, 72)
      ..recto = si('recto')
      ..forma = Forma.dibujables.asNameMap()[j['forma']] ?? u.forma
      ..relleno = num0('relleno', 0, 0, 2).round()
      ..proporcion = si('proporcion')
      ..fuente = fuentes.any((f) => f.$1 == j['fuente']) ? j['fuente'] as String : u.fuente
      ..negrita = si('negrita')
      ..cursiva = si('cursiva')
      ..paso = Paso.values.asNameMap()[j['paso']] ?? u.paso
      ..rapidez = Rapidez.values.asNameMap()[j['rapidez']] ?? u.rapidez
      ..haciaArribaVertical = si('haciaArribaVertical')
      ..haciaArribaHorizontal = si('haciaArribaHorizontal')
      ..sello = sellos.containsKey(j['sello']) ? j['sello'] as String : u.sello
      ..tamanoSello = num0('tamanoSello', u.tamanoSello, 3, 24)
      ..colorSello = color('colorSello', u.colorSello)
      ..marco = si('marco')
      ..marcoOval = si('marcoOval')
      ..colorMarco = color('colorMarco', u.colorMarco)
      ..grosorMarco = num0('grosorMarco', u.grosorMarco, 0.4, 6)
      ..gomaFina = si('gomaFina')
      ..gomaZona = si('gomaZona')
      ..tamanoGoma = num0('tamanoGoma', u.tamanoGoma, 4, 60)
      ..lapices = Preparado.leer(j['lapices'], _lapices)
      ..marcadores = Preparado.leer(j['marcadores'], _marcadores)
      ..avisado = si('avisado')
      ..sellosUsados = [if (j['sellosUsados'] case final List<dynamic> l) ...l.whereType<String>().where(sellos.containsKey).take(7)]
      ..propios = [if (j['propios'] case final List<dynamic> l) for (final x in l.whereType<int>().take(8)) Color(x)];
  }
}
