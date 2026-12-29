import 'dart:ui';

import 'figuras.dart';
import 'letra.dart';
import 'sellos.dart';

enum Herramienta { lapiz, marcador, figuras, sellos, texto, goma, seleccionar }

/// Cómo se pasa la hoja.
enum Paso {
  hoja('Hoja que se dobla'),
  deslizar('Deslizar'),
  sin('Sin animación');

  const Paso(this.nombre);
  final String nombre;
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

  /// Signos musicales: el elegido, el espacio del pentagrama en puntos, el color y los últimos usados.
  String sello = 'd1';
  double tamanoSello = 7;
  Color colorSello = const Color(0xffd32f2f);
  List<String> sellosUsados = [];
  void selloUsado(String s) => sellosUsados = [s, ...sellosUsados.where((x) => x != s)].take(7).toList();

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
        'sello': sello,
        'tamanoSello': tamanoSello,
        'colorSello': colorSello.toARGB32(),
        'sellosUsados': sellosUsados,
        'propios': [for (final c in propios) c.toARGB32()],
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
      ..sello = sellos.containsKey(j['sello']) ? j['sello'] as String : u.sello
      ..tamanoSello = num0('tamanoSello', u.tamanoSello, 3, 24)
      ..colorSello = color('colorSello', u.colorSello)
      ..sellosUsados = [if (j['sellosUsados'] case final List<dynamic> l) ...l.whereType<String>().where(sellos.containsKey).take(7)]
      ..propios = [if (j['propios'] case final List<dynamic> l) for (final x in l.whereType<int>().take(8)) Color(x)];
  }
}
