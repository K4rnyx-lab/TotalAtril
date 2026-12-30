// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;

import 'acordes.dart';
import 'doc.dart';
import 'docx.dart';
import 'escrito.dart';
import 'imagen_pdf.dart';
import 'maqueta.dart';
import 'versos.dart';

/// Las letras de canciones en Word o en texto. Para anotarlas se hace con ellas un PDF; el original no se toca.

/// null si no es una letra: un PDF, una imagen u otra cosa. Se mira por dentro: en Android el nombre puede venir sin extensión.
Escrito? leerLetra(Uint8List b) {
  bool empieza(List<int> l) => b.length >= l.length && [for (var i = 0; i < l.length; i++) b[i] == l[i]].every((x) => x);
  if (empieza(const [0x50, 0x4b, 3, 4])) {
    final z = Zip(b);
    if (z.tiene('content.xml')) throw const FormatException('Es de LibreOffice (.odt). Ábrelo allí y guárdalo como .docx o PDF.');
    if (!z.tiene('_rels/.rels') || !z.tiene('word/document.xml') && z.tiene('xl/workbook.xml')) {
      throw const FormatException('No es un documento de Word ni una partitura.');
    }
    return leerDocx(b);
  }
  if (empieza(const [0xd0, 0xcf, 0x11, 0xe0])) return escritoDeTexto(leerDoc(b));
  if (empieza(const [0x7b, 0x5c, 0x72, 0x74, 0x66])) {
    throw const FormatException('Es un texto con formato (.rtf). Ábrelo en Word y guárdalo como .docx o PDF.');
  }
  final s = _descifrar(b);
  return s == null ? null : escritoDeTexto(s);
}

/// null si no es texto.
String? _descifrar(Uint8List b) {
  if (b.isEmpty) return null;
  String de16(int desde, Endian e) {
    final d = ByteData.sublistView(b);
    return String.fromCharCodes([for (var i = desde; i + 1 < b.length; i += 2) d.getUint16(i, e)]);
  }

  if (b.length > 1 && b[0] == 0xff && b[1] == 0xfe) return de16(2, Endian.little);
  if (b.length > 1 && b[0] == 0xfe && b[1] == 0xff) return de16(2, Endian.big);
  final m = Uint8List.sublistView(b, 0, math.min(b.length, 4096));
  final ceros = m.where((x) => x == 0).length;
  if (ceros > m.length * 0.3 && ceros < m.length * 0.6 && b.length.isEven) return de16(0, m[1] == 0 ? Endian.little : Endian.big);
  // Las órdenes que no son saltos ni tabuladores no están en un texto.
  if (m.any((x) => x < 9 || x > 13 && x < 32 && x != 27)) return null;
  try {
    return utf8.decode(b).replaceFirst('\ufeff', '');
  } on FormatException {
    return de1252(b);
  }
}

final _corchete = RegExp(r'\[([^\]\s]{1,12})\]');
final _orden = RegExp(r'^\s*\{\s*([a-zA-Z_]+)\s*(?::\s*(.*?))?\s*\}\s*$');

/// Un texto suelto, con los acordes encima si los lleva. También ChordPro, que los lleva entre corchetes: «[LAm]Baja la luna».
Escrito escritoDeTexto(String s) {
  var l = s.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n').map(_sinTabuladores).toList();
  while (l.isNotEmpty && l.last.trim().isEmpty) {
    l.removeLast();
  }
  final titulos = <int, double>{}; // por renglón, los que van más grandes
  final dentro = _corchete.allMatches(s).where((m) => esAcorde(m[1]!)).length;
  if (dentro >= 2 || l.any((x) => _orden.hasMatch(x))) l = _chordPro(l, titulos);

  // Con los acordes o las columnas puestos a base de espacios, todas las letras tienen que ser igual de anchas.
  final alineado = l.indexed.any((x) => esLineaDeAcordes(x.$2) && RegExp(r'^\s|\S\s{2,}\S').hasMatch(x.$2)) ||
      l.where((x) => RegExp(r'\S\s{3,}\S').hasMatch(x)).length > l.length * 0.15;
  final fuente = alineado ? 'maquina' : 'calibri', seccion = Seccion(izquierda: 56.7, derecha: 56.7, arriba: 56.7, abajo: 56.7);
  var tamano = 12.0;
  if (alineado) {
    final largo = [for (final (i, x) in l.indexed) if (!titulos.containsKey(i)) x.length].fold(1, math.max);
    tamano = ((seccion.ancho - 2 * seccion.izquierda) / largo / 0.601).clamp(7, 12).toDouble();
  }
  seccion.bloques = [
    for (final (i, x) in l.indexed)
      () {
        final e = Estilo(fuente: titulos[i] != null ? 'calibri' : fuente, tamano: titulos[i] ?? tamano, negrita: titulos[i] != null || esLineaDeAcordes(x));
        final partes = x.split('\f');
        return Parrafo([
          for (final (k, y) in partes.indexed) ...[
            if (k > 0) const Salto(TipoSalto.pagina),
            if (y.isNotEmpty) Texto(y, e),
          ],
        ], base: e, formato: Formato(despues: titulos[i] != null ? 6 : 0));
      }(),
  ];
  return Escrito([seccion]);
}

String _sinTabuladores(String s) {
  if (!s.contains('\t')) return s.trimRight();
  final b = StringBuffer();
  var n = 0;
  for (final c in s.split('')) {
    if (c == '\t') {
      final k = 8 - n % 8;
      b.write(' ' * k);
      n += k;
    } else {
      b.write(c);
      n++;
    }
  }
  return b.toString().trimRight();
}

List<String> _chordPro(List<String> l, Map<int, double> titulos) {
  final r = <String>[];
  for (final x in l) {
    if (x.startsWith('#')) continue;
    if (_orden.firstMatch(x) case final m?) {
      final v = m[2] ?? '';
      switch (m[1]!.toLowerCase()) {
        case 'title' || 't':
          titulos[r.length] = 20;
          r.add(v);
        case 'subtitle' || 'st' || 'artist' || 'composer' || 'lyricist':
          titulos[r.length] = 13;
          r.add(v);
        case 'comment' || 'c' || 'ci' || 'comment_italic' || 'cb' || 'key' || 'capo' || 'tempo':
          final n = switch (m[1]!.toLowerCase()) { 'key' => 'Tono: ', 'capo' => 'Cejilla: ', 'tempo' => 'Tempo: ', _ => '' };
          r.add('$n$v');
        case 'start_of_chorus' || 'soc':
          r.add(v.isEmpty ? 'Estribillo' : v);
        case 'new_page' || 'np':
          r.add('\f');
      }
      continue;
    }
    if (!_corchete.hasMatch(x)) {
      r.add(x);
      continue;
    }
    final arriba = StringBuffer(), abajo = StringBuffer();
    var p = 0;
    for (final m in _corchete.allMatches(x)) {
      abajo.write(x.substring(p, m.start));
      p = m.end;
      // Dos acordes seguidos no se pisan: la letra espera.
      while (arriba.isNotEmpty && abajo.length <= arriba.length) {
        abajo.write(' ');
      }
      arriba.write(' ' * (abajo.length - arriba.length));
      arriba.write(m[1]!);
    }
    abajo.write(x.substring(p));
    r.add(arriba.toString());
    if (abajo.toString().trim().isNotEmpty) r.add(abajo.toString().trimRight());
  }
  return r;
}

/// Si [ruta] es una letra, sus versos; y si se pide, deja en [hojas] un PDF con ella. null si es otra cosa.
Future<List<Verso>?> abrirLetra(String ruta, {String? hojas}) async {
  final e = await Isolate.run(() => leerLetra(File(ruta).readAsBytesSync()));
  if (e == null) return null;
  final fuentes = <String, Uint8List>{};
  for (final n in {...e.fuentes, 'simbolos-R'}) {
    final d = await rootBundle.load('assets/fuentes/$n.ttf');
    fuentes[n] = d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes);
  }
  if (hojas == null) return Isolate.run(() => escritoAVersos(e, fuentes));
  final imagenes = <String, ImagenLista>{};
  for (final MapEntry(:key, :value) in e.imagenes.entries) {
    try {
      imagenes[key] = await imagenParaPdf(value);
    } catch (_) {
      // Un dibujo que no se puede leer (los .wmf de Word antiguo) no impide ver la letra.
    }
  }
  return Isolate.run(() {
    File(hojas).writeAsBytesSync(escritoAPdf(e, fuentes, imagenes));
    return escritoAVersos(e, fuentes);
  });
}

/// Solo lo escrito, para buscar. Vacío si no es una letra.
Future<String> textoDeLetra(String ruta) => Isolate.run(() {
      try {
        return leerLetra(File(ruta).readAsBytesSync())?.texto ?? '';
      } on FormatException {
        return ''; // con contraseña o de otro programa
      }
    });

Future<ImagenLista> imagenParaPdf(Uint8List b) async {
  final j = Jpeg.leer(b);
  if (j != null && j.canales != 4 && j.giro == 1) return (ancho: j.ancho, alto: j.alto, jpeg: true, gris: j.canales == 1, datos: b);
  final c = await ui.instantiateImageCodecWithSize(await ui.ImmutableBuffer.fromUint8List(b), getTargetSize: (w, h) {
    final e = math.min(1.0, 2400 / math.max(w, h));
    return ui.TargetImageSize(width: math.max(1, (w * e).round()), height: math.max(1, (h * e).round()));
  });
  final i = (await c.getNextFrame()).image;
  c.dispose();
  final an = i.width, al = i.height;
  // Con lo transparente sin mezclar: aquí se pone sobre blanco.
  final d = (await i.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();
  i.dispose();
  final datos = await Isolate.run(() {
    final rgb = Uint8List(an * al * 3);
    for (var k = 0, q = 0; k < d.length; k += 4) {
      final a = d[k + 3];
      for (var z = 0; z < 3; z++) {
        rgb[q++] = (d[k + z] * a + 255 * (255 - a)) ~/ 255;
      }
    }
    return Uint8List.fromList(zlib.encode(rgb));
  });
  return (ancho: an, alto: al, jpeg: false, gris: false, datos: datos);
}
