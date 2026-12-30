// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:math' as math;
import 'dart:ui';

import 'analisis.dart';

/// Cuánto de la hoja se ve de una vez.
enum ModoVista {
  automatico('Automático'),
  hojaEntera('Hoja entera'),
  mediaHoja('Media hoja'),
  ancho('Ancho completo');

  const ModoVista(this.nombre);
  final String nombre;
}

/// Qué hacen dos toques seguidos en el centro de la hoja.
enum DosToques {
  ancho('A lo ancho y vuelta'),
  completa('Pantalla completa'),
  nada('Nada');

  const DosToques(this.nombre);
  final String nombre;
}

/// Cuándo pone la aplicación el número de la página.
enum VerNumero {
  siFalta('Si no se ve'),
  siempre('Siempre'),
  nunca('Nunca');

  const VerNumero(this.nombre);
  final String nombre;
}

/// Hasta dónde se quitan los márgenes.
enum Margenes {
  musica('Pentagramas o letra'),
  impreso('Todo lo impreso'),
  lados('Solo los lados'),
  hoja('Sin quitar'),
  area('Elegir área…');

  const Margenes(this.nombre);
  final String nombre;
}

/// Qué se hace con una página a medias, como la última, que solo lleva un par de pentagramas.
enum Cortas {
  igual('Como las demás'),
  ampliar('Ampliadas');

  const Cortas(this.nombre);
  final String nombre;
}

/// El ajuste de una partitura. Se recuerda para la próxima vez.
class VistaPartitura {
  const VistaPartitura({this.modo = ModoVista.automatico, this.margenes = Margenes.musica, this.llenar = 0, this.llenarMitad, this.areas = const {}, this.letra = const VistaLetra()});
  final ModoVista modo;
  final Margenes margenes;

  /// Cuánto se estira la hoja entera y, aparte, las mitades. null: lo normal (véase [encajar]).
  final double llenar;
  final double? llenarMitad;

  /// Lo que se ha marcado con el dedo, en fracciones de la página: por página o, con [todas], para las demás.
  final Map<int, Rect> areas;
  static const todas = -1;

  /// Solo cuenta en las de Word o texto.
  final VistaLetra letra;

  static VistaPartitura leer(Object? j) => j is! Map
      ? const VistaPartitura()
      : VistaPartitura(
          modo: ModoVista.values.asNameMap()[j['modo']] ?? ModoVista.automatico,
          margenes: Margenes.values.asNameMap()[j['margenes']] ?? Margenes.musica,
          llenar: j['llenar'] is num ? (j['llenar'] as num).toDouble().clamp(0, 1) : 0,
          llenarMitad: j['llenarMitad'] is num ? (j['llenarMitad'] as num).toDouble().clamp(0, 1) : null,
          areas: leerAreas(j['areas']),
          letra: VistaLetra.leer(j['letra']),
        );
  static Map<int, Rect> leerAreas(Object? j) => {
        if (j is Map)
          for (final x in j.entries)
            if ((int.tryParse('${x.key}'), x.value) case (final int p, [final num a, final num b, final num c, final num d])
                when a >= 0 && b >= 0 && c <= 1 && d <= 1 && c > a && d > b)
              p: Rect.fromLTRB(a.toDouble(), b.toDouble(), c.toDouble(), d.toDouble()),
      };
  Map<String, Object?> get json => {'modo': modo.name, 'margenes': margenes.name, 'llenar': llenar, 'llenarMitad': ?llenarMitad, if (areas.isNotEmpty) 'areas': {for (final x in areas.entries) '${x.key}': [x.value.left, x.value.top, x.value.right, x.value.bottom]}, if (!letra.normal) 'letra': letra.json};
}

/// Cómo se ve una letra de Word o de texto.
class VistaLetra {
  const VistaLetra({this.enHoja = false, this.tamano = 0, this.tono = 0, this.conAcordes = true, this.ritmo = 14});

  /// Las hojas tal como salen de Word, en lugar de la letra a lo ancho.
  final bool enHoja;

  /// 0: automático.
  final double tamano;

  /// Semitonos que se suben o bajan los acordes.
  final int tono, ritmo;
  final bool conAcordes;

  bool get normal => !enHoja && tamano == 0 && tono == 0 && conAcordes && ritmo == 14;

  VistaLetra con({bool? enHoja, double? tamano, int? tono, bool? conAcordes, int? ritmo}) => VistaLetra(
      enHoja: enHoja ?? this.enHoja,
      tamano: tamano ?? this.tamano,
      tono: tono ?? this.tono,
      conAcordes: conAcordes ?? this.conAcordes,
      ritmo: ritmo ?? this.ritmo);

  static VistaLetra leer(Object? j) => j is! Map
      ? const VistaLetra()
      : VistaLetra(
          enHoja: j['enHoja'] == true,
          tamano: switch (j['tamano']) { final num n when n > 0 => n.toDouble().clamp(12, 80), _ => 0 },
          tono: switch (j['tono']) { final int n => n.clamp(-11, 11), _ => 0 },
          conAcordes: j['conAcordes'] != false,
          ritmo: switch (j['ritmo']) { final int n => n.clamp(4, 60), _ => 14 });
  Map<String, Object?> get json => {'enHoja': enHoja, 'tamano': tamano, 'tono': tono, 'conAcordes': conAcordes, 'ritmo': ritmo};
}

/// Trozo de una página que se ve en pantalla y dónde se coloca. [origen] va en puntos de la página y [destino], en
/// píxeles lógicos de la pantalla sin zoom.
class Encaje {
  const Encaje(this.origen, this.destino, [this.llenar = 0]);
  final Rect origen, destino;

  /// Lo que se ha estirado, de 0 a 1.
  final double llenar;

  double get ex => destino.width / origen.width;
  double get ey => destino.height / origen.height;

  Offset aPagina(Offset p) =>
      Offset(origen.left + (p.dx - destino.left) / ex, origen.top + (p.dy - destino.top) / ey);
  Offset aBase(Offset p) =>
      Offset(destino.left + (p.dx - origen.left) * ex, destino.top + (p.dy - origen.top) * ey);
}

/// Calcula qué se ve. [mitad]: 0 la hoja entera, 1 la mitad de arriba, 2 la de abajo.
/// [llenar]: 0 sin deformar, 1 llena la pantalla. null: lo normal, que es llenarla mientras la música no salga más de
/// un [estirarHasta] más ancha o más alta. [ancho]: a lo ancho, y el resto se ve bajando.
/// [conNumero]: si el número de página impreso cuenta para los márgenes.
/// [anotado]: lo escrito en la página, que no puede quedarse fuera. [area]: la zona marcada, que manda sobre todo lo demás.
const estirarHasta = 0.6;
Encaje encajar({
  required Size pagina,
  required Analisis analisis,
  Margenes margenes = Margenes.musica,
  required int mitad,
  required double? llenar,
  required Size pantalla,
  bool ancho = false,
  Rect? anotado,
  Rect? area,
  bool conNumero = true,
  Cortas cortas = Cortas.igual,
}) {
  if (!conNumero) analisis = analisis.sinNumero ?? analisis;
  final marcada = margenes == Margenes.area ? area : null;
  final r = switch (margenes) {
    Margenes.area => area ?? analisis.musica,
    Margenes.musica => analisis.musica,
    Margenes.impreso => analisis.tinta,
    Margenes.lados => Rect.fromLTRB(analisis.musica.left, 0, analisis.musica.right, 1),
    Margenes.hoja => const Rect.fromLTWH(0, 0, 1, 1),
  };
  var hoja = Rect.fromLTRB(
      r.left * pagina.width, r.top * pagina.height, r.right * pagina.width, r.bottom * pagina.height);
  if (anotado != null && marcada == null) {
    // Un poco que asome no cambia el ajuste.
    final a = anotado.intersect(Offset.zero & pagina), m = pagina.width * 0.01;
    if (a.width >= 0 && a.height >= 0) {
      hoja = Rect.fromLTRB(a.left < hoja.left - m ? a.left : hoja.left, a.top < hoja.top - m ? a.top : hoja.top,
          a.right > hoja.right + m ? a.right : hoja.right, a.bottom > hoja.bottom + m ? a.bottom : hoja.bottom);
    }
  }
  // A medias: lo escrito arriba y el papel en blanco debajo, del mismo tamaño que en una página llena.
  final corta = marcada == null && cortas == Cortas.igual && hoja.bottom < pagina.height * 0.62 && hoja.height < pagina.height * 0.55;
  if (corta && mitad == 0) {
    hoja = Rect.fromLTRB(hoja.left, hoja.top, hoja.right, math.max(hoja.bottom, pagina.height - math.min(hoja.top, pagina.height * 0.08)));
  }
  if (ancho) {
    final e = pantalla.width / hoja.width, alto = hoja.height * e;
    return Encaje(hoja, Rect.fromLTWH(0, math.max(0, (pantalla.height - alto) / 2), pantalla.width, alto));
  }
  final corte = (marcada == null ? analisis.corte : corteDe(marcada, analisis)) * pagina.height;
  final origen = switch (mitad) {
    1 => Rect.fromLTRB(hoja.left, hoja.top, hoja.right, corte),
    2 => Rect.fromLTRB(hoja.left, corte, hoja.right, hoja.bottom),
    _ => hoja,
  };
  // Las dos mitades llevan la misma escala, para que la música no cambie de tamaño al pasar.
  final altoMayor = mitad == 0
      ? hoja.height
      : corta
          ? math.max(origen.height, (pagina.height - hoja.top * 2) / 2)
          : math.max(corte - hoja.top, hoja.bottom - corte);
  final e = math.min(pantalla.width / hoja.width, pantalla.height / altoMayor);
  // Lo que falta por llenar en cada sentido. En uno de los dos no falta nada.
  final falta = math.max(pantalla.width / hoja.width, pantalla.height / altoMayor) / e - 1;
  final l = llenar ?? (falta <= estirarHasta ? 1.0 : estirarHasta / falta);
  final ex = e + (pantalla.width / hoja.width - e) * l;
  final ey = e + (pantalla.height / (corta ? altoMayor : origen.height) - e) * l;
  final tam = Size(origen.width * ex, origen.height * ey);
  return Encaje(
      origen, Offset((pantalla.width - tam.width) / 2, corta && mitad > 0 ? 0 : (pantalla.height - tam.height) / 2) & tam, l);
}

/// Por dónde partir en dos la zona marcada: el blanco entre pentagramas más cercano a su mitad.
double corteDe(Rect area, Analisis a) {
  final medio = area.center.dy;
  return [for (final h in [a.corte, ...a.huecos]) if ((h - medio).abs() <= area.height * 0.25) h]
          .fold<double?>(null, (m, h) => m == null || (h - medio).abs() < (m - medio).abs() ? h : m) ??
      medio;
}

/// Zoom sobre la vista: pantalla = desplazamiento + zoom × base.
class Zoom {
  double z = 1;
  Offset d = Offset.zero;

  static const minimo = 0.5, maximo = 8.0;

  void ajustar() {
    z = 1;
    d = Offset.zero;
  }

  bool get ajustado => (z - 1).abs() < 0.01;

  Offset aBase(Offset p) => (p - d) / z;

  /// Amplía dejando quieto el punto [foco] de la pantalla.
  void ampliar(double factor, Offset foco, Rect contenido, Size pantalla, {double de = minimo, double a = maximo}) {
    // Si ya estaba fuera de los topes, no da un salto.
    final double nuevo = (z * factor).clamp(math.min(de, z), math.max(a, z));
    d = foco - (foco - d) * (nuevo / z);
    z = nuevo;
    limitar(contenido, pantalla);
  }

  void mover(Offset delta, Rect contenido, Size pantalla) {
    d += delta;
    limitar(contenido, pantalla);
  }

  /// Si la hoja cabe, se queda centrada; si no, no se puede sacar de la pantalla.
  void limitar(Rect c, Size pantalla) {
    double eje(double d, double ini, double largo, double total) {
      if (largo * z <= total) return (total - largo * z) / 2 - ini * z;
      return d.clamp(total - (ini + largo) * z, -ini * z);
    }

    d = Offset(eje(d.dx, c.left, c.width, pantalla.width), eje(d.dy, c.top, c.height, pantalla.height));
  }
}
