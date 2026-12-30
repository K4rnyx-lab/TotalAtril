// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

/// Un punto son 1/72 de pulgada.
const puntosPorMm = 72 / 25.4;

/// Los papeles que se ofrecen, en milímetros. La impresora dice luego cuáles tiene, y si se elige otro se vuelve a componer.
enum TipoPapel {
  original('Como el original', 0, 0, ''),
  a4('A4', 210, 297, 'iso_a4_210x297mm'),
  a3('A3', 297, 420, 'iso_a3_297x420mm'),
  a5('A5', 148, 210, 'iso_a5_148x210mm'),
  a6('A6', 105, 148, 'iso_a6_105x148mm'),
  b5('B5', 182, 257, 'jis_b5_182x257mm'),
  carta('Carta', 215.9, 279.4, 'na_letter_8.5x11in'),
  legal('Legal', 215.9, 355.6, 'na_legal_8.5x14in'),
  folio('Folio', 215.9, 330.2, 'na_foolscap_8.5x13in');

  const TipoPapel(this.nombre, this.ancho, this.alto, this.medida);
  final String nombre;

  /// Como lo llaman las impresoras de red.
  final String medida;
  final double ancho, alto;
  Size get puntos => Size(ancho * puntosPorMm, alto * puntosPorMm);
}

enum Tamano {
  ajustar('Ajustar a la hoja', 'Lo más grande que quepa entero'),
  real('Tamaño real', 'Al 100 %, como es la hoja original'),
  reducir('Real, si cabe', 'Al 100 %, y solo se reduce si se sale'),
  medida('A medida', 'El tanto por ciento que elijas');

  const Tamano(this.nombre, this.ayuda);
  final String nombre, ayuda;
}

enum Sentido {
  auto('Automática'),
  vertical('Vertical'),
  horizontal('Horizontal');

  const Sentido(this.nombre);
  final String nombre;
}

enum PorCara {
  una('Una página', ''),
  dos('Dos páginas', 'Una al lado de la otra'),
  cuadernillo('Cuadernillo', 'Para doblar por la mitad y leer como un libro');

  const PorCara(this.nombre, this.ayuda);
  final String nombre, ayuda;
}

enum Caras {
  una('Una cara', ''),
  automatica('Dos caras, automática', 'Se pasa como un libro, de pie o tumbada'),
  largo('Dos caras, borde largo', 'La impresora la gira por el lado largo'),
  corto('Dos caras, borde corto', 'La impresora la gira por el lado corto'),
  mano('Dos caras, a mano', 'Te aviso de cuándo darle la vuelta');

  const Caras(this.nombre, this.ayuda);
  final String nombre, ayuda;

  /// Lo hace la impresora.
  bool get sola => this == automatica || this == largo || this == corto;

  /// Por qué lado gira: una hoja tumbada se pasa como un libro por el corto.
  bool porElCorto(Size hoja) => this == corto || this == automatica && hoja.width > hoja.height;
}

/// Cómo se imprime. Es lo último que se eligió, sea cual sea la partitura.
class Impresion {
  const Impresion({
    this.papel = TipoPapel.a4,
    this.papelPdf = TipoPapel.original,
    this.tamano = Tamano.ajustar,
    this.ciento = 100,
    this.sentido = Sentido.auto,
    this.porCara = PorCara.una,
    this.caras = Caras.una,
    this.color = true,
    this.notas = true,
    this.aPdf = false,
  });
  final TipoPapel papel, papelPdf;
  final Tamano tamano;
  final int ciento;
  final Sentido sentido;
  final PorCara porCara;
  final Caras caras;
  final bool color, notas, aPdf;

  static const menor = 25, mayor = 400;

  TipoPapel get elPapel => aPdf ? papelPdf : papel;

  Impresion con({TipoPapel? papel, Tamano? tamano, int? ciento, Sentido? sentido, PorCara? porCara, Caras? caras, bool? color, bool? notas, bool? aPdf}) {
    final pdf = aPdf ?? this.aPdf;
    return Impresion(
      papel: pdf ? this.papel : papel ?? this.papel,
      papelPdf: pdf ? papel ?? papelPdf : papelPdf,
      tamano: tamano ?? this.tamano,
      ciento: (ciento ?? this.ciento).clamp(menor, mayor),
      sentido: sentido ?? this.sentido,
      porCara: porCara ?? this.porCara,
      caras: caras ?? this.caras,
      color: color ?? this.color,
      notas: notas ?? this.notas,
      aPdf: pdf,
    );
  }

  static Impresion leer(Object? j) {
    if (j is! Map) return const Impresion();
    T de<T extends Enum>(List<T> l, String k, T si) => l.asNameMap()[j[k]] ?? si;
    final papel = de(TipoPapel.values, 'papel', TipoPapel.a4);
    return Impresion(
      papel: papel == TipoPapel.original ? TipoPapel.a4 : papel,
      papelPdf: de(TipoPapel.values, 'papelPdf', TipoPapel.original),
      tamano: de(Tamano.values, 'tamano', Tamano.ajustar),
      ciento: j['ciento'] is int ? (j['ciento'] as int).clamp(menor, mayor) : 100,
      sentido: de(Sentido.values, 'sentido', Sentido.auto),
      porCara: de(PorCara.values, 'porCara', PorCara.una),
      caras: de(Caras.values, 'caras', Caras.una),
      color: j['color'] != false,
      notas: j['notas'] != false,
      aPdf: j['aPdf'] == true,
    );
  }

  Map<String, Object?> get json => {
        'papel': papel.name,
        'papelPdf': papelPdf.name,
        'tamano': tamano.name,
        'ciento': ciento,
        'sentido': sentido.name,
        'porCara': porCara.name,
        'caras': caras.name,
        'color': color,
        'notas': notas,
        'aPdf': aPdf,
      };
}

/// Una página puesta en la hoja: su esquina de arriba a la izquierda va a [sitio], a [escala] y, si [girada], un cuarto de
/// vuelta a la derecha.
class Puesta {
  const Puesta(this.pagina, this.sitio, this.escala, {this.girada = false});
  final int pagina;

  /// Donde queda, ya girada.
  final Rect sitio;
  final double escala;
  final bool girada;
}

/// Una cara de una hoja. Sin puestas, en blanco.
class Cara {
  const Cara(this.hoja, this.puestas);
  final Size hoja;
  final List<Puesta> puestas;
}

/// Lo que una láser no llega a imprimir en el borde del papel.
const bordeImpresora = 4.5 * puntosPorMm;

/// Reparte [paginas] en caras. [tamanos]: el de cada página del documento, en puntos. [foto]: no tienen un tamaño real.
/// [papel]: el que ha dicho la impresora, si no es el elegido; ya viene de pie o tumbado.
List<Cara> repartir(List<Size> tamanos, List<int> paginas, Impresion o, {bool foto = false, Size? papel}) {
  if (paginas.isEmpty) return const [];
  bool tumbada(Size s) => s.width > s.height * 1.02;
  final doble = o.porCara != PorCara.una;
  final borde = o.aPdf ? 0.0 : bordeImpresora;

  if (papel == null && o.elPapel == TipoPapel.original && !doble) {
    return [
      for (final p in paginas)
        () {
          var s = tamanos[p], k = 1.0;
          // Las de una foto se miden en píxeles: como mucho, un A4.
          if (foto) {
            k = math.min(TipoPapel.a4.puntos.longestSide / s.longestSide, TipoPapel.a4.puntos.shortestSide / s.shortestSide);
            s = s * k;
          }
          return Cara(s, [Puesta(p, Offset.zero & s, k)]);
        }(),
    ];
  }

  var hoja = papel ?? (o.elPapel == TipoPapel.original ? tamanos[paginas.first] : o.elPapel.puntos);
  if (papel == null && o.elPapel == TipoPapel.original && foto) hoja = TipoPapel.a4.puntos;
  // Como la mayoría de las páginas. Con dos por cara, al revés.
  final tumbadas = paginas.where((p) => tumbada(tamanos[p])).length * 2 > paginas.length;
  if (papel == null) {
    final horizontal = switch (o.sentido) {
      Sentido.auto => doble ? !tumbadas : tumbadas,
      Sentido.vertical => false,
      Sentido.horizontal => true,
    };
    final (a, b) = (hoja.shortestSide, hoja.longestSide);
    hoja = horizontal ? Size(b, a) : Size(a, b);
  }

  Puesta poner(int p, Rect en) {
    final s = tamanos[p];
    // Solo si no se ha pedido un sentido: entonces manda lo pedido.
    final girar = !doble && o.sentido == Sentido.auto && s.width != s.height && tumbada(s) != tumbada(en.size);
    final (w, h) = girar ? (s.height, s.width) : (s.width, s.height);
    final cabe = math.min(en.width / w, en.height / h);
    final k = doble || foto && o.tamano != Tamano.medida
        ? cabe
        : switch (o.tamano) {
            Tamano.ajustar => cabe,
            Tamano.real => 1.0,
            Tamano.reducir => math.min(1.0, cabe),
            // El 100 % de una foto es lo que cabe.
            Tamano.medida => (foto ? cabe : 1.0) * o.ciento / 100,
          };
    return Puesta(p, Rect.fromCenter(center: en.center, width: w * k, height: h * k), k, girada: girar);
  }

  final util = Rect.fromLTRB(borde, borde, hoja.width - borde, hoja.height - borde);
  if (!doble) return [for (final p in paginas) Cara(hoja, [poner(p, util)])];

  // Las dos mitades. En una hoja de pie, una encima de otra.
  final (una, otra) = hoja.width >= hoja.height
      ? (
          Rect.fromLTRB(borde, borde, hoja.width / 2 - 4, hoja.height - borde),
          Rect.fromLTRB(hoja.width / 2 + 4, borde, hoja.width - borde, hoja.height - borde)
        )
      : (
          Rect.fromLTRB(borde, borde, hoja.width - borde, hoja.height / 2 - 4),
          Rect.fromLTRB(borde, hoja.height / 2 + 4, hoja.width - borde, hoja.height - borde)
        );
  Cara cara(int? a, int? b) => Cara(hoja, [if (a != null) poner(a, una), if (b != null) poner(b, otra)]);
  if (o.porCara == PorCara.dos) {
    return [for (var i = 0; i < paginas.length; i += 2) cara(paginas[i], i + 1 < paginas.length ? paginas[i + 1] : null)];
  }
  // Cuadernillo: de cuatro en cuatro; lo que falte va en blanco al final.
  final n = (paginas.length / 4).ceil() * 4;
  int? la(int i) => i < paginas.length ? paginas[i] : null;
  return [
    for (var h = 0; h < n ~/ 4; h++) ...[cara(la(n - 1 - 2 * h), la(2 * h)), cara(la(2 * h + 1), la(n - 2 - 2 * h))],
  ];
}

/// Las dos tandas para imprimir por las dos caras a mano: los frentes y los dorsos. [alReves]: la segunda empieza por la última
/// hoja, para las impresoras que las dejan en ese orden.
(List<Cara> frentes, List<Cara> dorsos) aMano(List<Cara> caras, {bool alReves = false}) {
  final f = [for (var i = 0; i < caras.length; i += 2) caras[i]];
  var d = [for (var i = 1; i < caras.length; i += 2) caras[i]];
  if (alReves) {
    // La última hoja no tiene dorso: pasa en blanco, para que las demás casen.
    if (d.length < f.length) d.add(Cara(caras.last.hoja, const []));
    d = d.reversed.toList();
  }
  return (f, d);
}

/// «1-3, 5, 8-» en páginas contadas desde cero. Se repiten y se desordenan si se escriben así.
List<int> leerPaginas(String s, int total) {
  final l = <int>[];
  final junto = s.toLowerCase().replaceAll(' y ', ',').replaceAll(RegExp(r'\s*[-–]\s*'), '-');
  for (final x in junto.split(RegExp(r'[,;\s]+')).where((x) => x.isNotEmpty)) {
    final m = RegExp(r'^(\d*)([-–]?)(\d*)$').firstMatch(x);
    if (m == null || m[1]!.isEmpty && m[3]!.isEmpty) throw FormatException('No entiendo «$x». Escríbelo así: 1-3, 5');
    final a = int.tryParse(m[1]!) ?? 1, b = m[2]!.isEmpty ? a : int.tryParse(m[3]!) ?? total;
    if (a < 1 || b < 1 || a > total || b > total) throw FormatException(total == 1 ? 'Solo hay una página.' : 'Hay páginas de la 1 a la $total.');
    for (var i = a; a <= b ? i <= b : i >= b; a <= b ? i++ : i--) {
      l.add(i - 1);
    }
  }
  if (l.isEmpty) throw const FormatException('Escribe qué páginas, así: 1-3, 5');
  return l;
}
