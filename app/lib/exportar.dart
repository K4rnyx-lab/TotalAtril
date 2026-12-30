// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

import 'abridor.dart';
import 'ajustes.dart';
import 'archivos.dart';
import 'coleccion.dart';
import 'documento.dart';
import 'imagen_pdf.dart';
import 'letra.dart';
import 'letras.dart';
import 'notas_pdf.dart';
import 'renombrar.dart' show sinNumero;
import 'sesion.dart';
import 'trazos.dart';

/// Toda una colección en un PDF, con un índice delante que lleva a cada pieza. [copias]: las anotadas que hay que usar en
/// lugar de los originales. Lo anotado se puede seguir cambiando. Devuelve la ruta, dentro de [tmp].
Future<String> exportarColeccion(Archivos archivos, Coleccion c, Map<Reciente, Copia> copias, Directory tmp,
    {bool conIndice = true, bool conNotas = true}) async {
  String ruta(String n) => '${tmp.path}${Platform.pathSeparator}$n';
  final hechas = <String, _Hecha>{};
  final piezas = <(Pieza, _Hecha)>[];
  for (final p in c.piezas) {
    final r = p.partitura, copia = copias[r];
    try {
      piezas.add((p, hechas[copia?.id ?? r.clave] ??= await () async {
        final n = hechas.length;
        final rutas = [for (final id in copia != null ? [copia.id] : r.ids) await archivos.preparar(id)];
        var pdf = rutas.first;
        if (rutas.length > 1 || !await Documento.parecePdf(pdf)) {
          pdf = ruta('imagenes$n.pdf');
          if (rutas.length > 1 || await abrirLetra(rutas.first, hojas: pdf) == null) await imagenesAPdf(rutas, pdf);
        }
        await prepararPdfium(pdf);
        final limpio = ruta('limpio$n.pdf');
        final trazos = await leerNotas(pdf, limpio);
        if (trazos != null) pdf = limpio;
        final d = await Documento.abrir([pdf]);
        try {
          return _Hecha(pdf, conNotas ? trazos ?? const [] : const [], [for (var i = 0; i < d.paginas; i++) d.tamano(i)]);
        } finally {
          d.cerrar();
        }
      }()));
    } catch (e) {
      throw FormatException('«${r.nombre}»: ${motivo(e)}');
    }
  }

  // El índice: tantas hojas como haga falta, y cada pieza con la página en la que empieza.
  const hoja = Size(595, 842), margen = 56.0, primera = 120.0, paso = 26.0;
  final caben = ((hoja.height - primera - margen) / paso).floor();
  final indices = conIndice ? (piezas.length / caben).ceil() : 0;
  final empieza = <int>[];
  var total = indices;
  for (final (_, h) in piezas) {
    empieza.add(total);
    total += h.tamanos.length;
  }
  String titulo(int i) {
    final (p, _) = piezas[i];
    return '${i + 1}. ${sinNumero(nombreObra(p.partitura.nombre))}${p.nota.isEmpty ? '' : ' (${p.nota})'}';
  }

  double alto(int i) => primera + (i % caben) * paso;
  final textos = <(int, List<Renglon>, double)>[];
  void escribir(int pagina, String s, double x, double y, double tamano, {bool negrita = false, bool derecha = false}) {
    // Una línea: lo que no quepa acaba en puntos suspensivos.
    final ancho = hoja.width - margen - x - (derecha ? 0 : 44);
    Trazo caja(String s, [double w = 5000]) =>
        Trazo(pagina: 0, color: const Color(0xff000000), grosor: tamano, texto: s, ancho: w, negrita: negrita)
          ..anadir(Offset.zero, 0.5);
    double mide(String s) {
      final p = TextPainter(text: TextSpan(text: s, style: estiloDe(caja(s))), textDirection: TextDirection.ltr)..layout();
      final w = p.width;
      p.dispose();
      return w;
    }

    var t = s;
    if (mide(t) > ancho) {
      var letras = t.characters.toList();
      while (letras.isNotEmpty && mide('${letras.join()}…') > ancho) {
        letras = letras.sublist(0, letras.length - 1);
      }
      t = '${letras.join().trimRight()}…';
    }
    final desde = derecha ? hoja.width - margen - mide(t) : x;
    textos.add((pagina, [for (final (a, f, dx, dy) in renglones(caja(t))) (a, f, desde + dx, y + dy)], tamano));
  }

  final base = ruta('base.pdf');
  await File(base).writeAsBytes(_indice(
    hojas: indices,
    hoja: hoja,
    // Las marcas de página que enseñan los demás programas.
    marcas: [for (var i = 0; i < piezas.length; i++) (titulo(i), empieza[i])],
    enlaces: [
      if (conIndice)
        for (var i = 0; i < piezas.length; i++)
          (i ~/ caben, Rect.fromLTRB(margen - 6, alto(i) - 5, hoja.width - margen + 6, alto(i) + paso - 5), empieza[i]),
    ],
  ));
  for (var h = 0; h < indices; h++) {
    escribir(h, c.nombre, margen, 56, 24, negrita: true);
  }
  if (conIndice) {
    for (var i = 0; i < piezas.length; i++) {
      escribir(i ~/ caben, titulo(i), margen, alto(i), 13);
      escribir(i ~/ caben, '${empieza[i] + 1}', margen, alto(i), 13, derecha: true);
    }
  }
  final junto = ruta('junto.pdf');
  await prepararPdfium(piezas.first.$2.pdf);
  await unirPdf(base, [for (final (_, h) in piezas) h.pdf], junto, textos, hojasVacias: indices == 0 ? 1 : 0);

  final trazos = <Trazo>[
    for (final (i, (_, h)) in piezas.indexed)
      for (final t in h.trazos) t.enPagina(t.pagina + empieza[i], empieza[i], h.tamanos.length),
  ];
  if (trazos.isEmpty) return junto;
  final d = await Documento.abrir([junto]);
  final tamanos = [for (var i = 0; i < d.paginas; i++) d.tamano(i)];
  d.cerrar();
  final sale = ruta('anotado.pdf');
  await escribirNotas(junto, sale, trazos, tamanos);
  return sale;
}

class _Hecha {
  _Hecha(this.pdf, this.trazos, this.tamanos);
  final String pdf;
  final List<Trazo> trazos;
  final List<Size> tamanos;
}

/// Un PDF con las hojas del índice en blanco, sus enlaces y las marcas. Los destinos van por número de página: las demás
/// se añaden después. Sin hojas de índice lleva una en blanco, que se quita al unir.
List<int> _indice(
    {required int hojas,
    required Size hoja,
    required List<(String, int)> marcas,
    required List<(int, Rect, int)> enlaces}) {
  String texto(String s) =>
      '<FEFF${[for (final u in s.codeUnits) u.toRadixString(16).padLeft(4, '0')].join().toUpperCase()}>';
  final n = hojas == 0 ? 1 : hojas, m = marcas.length;
  // 1 catálogo · 2 hojas · 3 marcas · 4… las hojas · luego cada marca.
  final o = <String>[
    '<</Type/Catalog/Pages 2 0 R/Outlines 3 0 R/PageMode/UseOutlines>>',
    '<</Type/Pages/Count $n/Kids[${[for (var i = 0; i < n; i++) '${4 + i} 0 R'].join(' ')}]>>',
    '<</Type/Outlines/First ${4 + n} 0 R/Last ${3 + n + m} 0 R/Count $m>>',
    for (var i = 0; i < n; i++)
      '<</Type/Page/Parent 2 0 R/MediaBox[0 0 ${hoja.width} ${hoja.height}]/Resources<<>>/Annots[${[
        for (final (h, r, a) in enlaces)
          if (h == i)
            '<</Type/Annot/Subtype/Link/Border[0 0 0]/Rect[${r.left} ${hoja.height - r.bottom} ${r.right} ${hoja.height - r.top}]/Dest[$a/Fit]>>',
      ].join()}]>>',
    for (final (i, (t, p)) in marcas.indexed)
      '<</Title ${texto(t)}/Parent 3 0 R/Dest[$p/Fit]${i > 0 ? '/Prev ${3 + n + i} 0 R' : ''}${i < m - 1 ? '/Next ${5 + n + i} 0 R' : ''}>>',
  ];
  final s = StringBuffer('%PDF-1.5\n');
  final pos = <int>[];
  for (final (i, x) in o.indexed) {
    pos.add(s.length);
    s.write('${i + 1} 0 obj\n$x\nendobj\n');
  }
  final x = s.length;
  s.write('xref\n0 ${o.length + 1}\n0000000000 65535 f \n${[for (final p in pos) '${'$p'.padLeft(10, '0')} 00000 n \n'].join()}'
      'trailer\n<</Size ${o.length + 1}/Root 1 0 R>>\nstartxref\n$x\n%%EOF\n');
  return latin1.encode(s.toString());
}
