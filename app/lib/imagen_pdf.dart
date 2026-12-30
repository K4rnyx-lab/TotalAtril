// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'documento.dart';

/// [ppp]: puntos por pulgada, para dejarla a su tamaño; lo que pase de [hoja] (en puntos) se recorta. Con 0, en cambio, la imagen se
/// encaja en [hoja], o la hoja es como la imagen si está vacía. [cuartos]: los de vuelta hacia la derecha.
typedef Escaneo = ({int ppp, ui.Size hoja, int cuartos});

/// Un PDF con una imagen por hoja, para poder guardar encima las anotaciones. Los JPEG van tal cual, sin perder calidad.
///
/// Con [escaneos], lo escaneado a su tamaño de verdad y girado.
Future<void> imagenesAPdf(List<String> rutas, String salida, {List<Escaneo>? escaneos}) async {
  final f = await File(salida).open(mode: FileMode.write);
  try {
    var pos = 0;
    final sitios = <int>[0, 0]; // 1 y 2 se escriben al final
    Future<void> escribir(List<int> b) async {
      await f.writeFrom(b);
      pos += b.length;
    }

    Future<int> objeto(String dic, [Uint8List? datos]) async {
      sitios.add(pos);
      final n = sitios.length;
      if (datos == null) {
        await escribir(latin1.encode('$n 0 obj\n$dic\nendobj\n'));
      } else {
        await escribir(latin1.encode('$n 0 obj\n<<$dic/Length ${datos.length}>>\nstream\n'));
        await escribir(datos);
        await escribir(latin1.encode('\nendstream\nendobj\n'));
      }
      return n;
    }

    await escribir([...latin1.encode('%PDF-1.4\n%'), 226, 227, 207, 211, 10]);
    final hojas = <int>[];
    for (final (nr, r) in rutas.indexed) {
      final bytes = await File(r).readAsBytes();
      final j = Jpeg.leer(bytes);
      final int an, al, img;
      int giro;
      if (j != null && j.canales != 4) {
        (an, al, giro) = (j.ancho, j.alto, j.giro);
        img = await objeto(
            '/Type/XObject/Subtype/Image/Width $an/Height $al/BitsPerComponent 8/Filter/DCTDecode'
            '/ColorSpace/${j.canales == 1 ? 'DeviceGray' : 'DeviceRGB'}',
            bytes);
      } else {
        final i = await DocumentoImagenes.leer(r);
        (an, al, giro) = (i.width, i.height, 1);
        // Sobre blanco: una zona transparente no debe salir negra.
        final g = ui.PictureRecorder();
        ui.Canvas(g)
          ..drawColor(const ui.Color(0xffffffff), ui.BlendMode.src)
          ..drawImage(i, ui.Offset.zero, ui.Paint());
        final p = g.endRecording();
        final o = await p.toImage(an, al);
        final d = (await o.toByteData())!.buffer.asUint8List();
        for (final x in [i, o]) {
          x.dispose();
        }
        p.dispose();
        final rgb = Uint8List(an * al * 3);
        for (var k = 0, q = 0; k < d.length; k += 4) {
          rgb[q++] = d[k];
          rgb[q++] = d[k + 1];
          rgb[q++] = d[k + 2];
        }
        img = await objeto(
            '/Type/XObject/Subtype/Image/Width $an/Height $al/BitsPerComponent 8/ColorSpace/DeviceRGB/Filter/FlateDecode',
            Uint8List.fromList(zlib.encode(rgb)));
      }
      final (:ppp, :hoja, :cuartos) = escaneos?[nr] ?? (ppp: 0, hoja: ui.Size.zero, cuartos: 0);
      final cuarto = cuartos % 4;
      if (escaneos != null) giro = const [1, 6, 3, 8][cuarto];
      final encajar = ppp == 0 && !hoja.isEmpty;
      // La hoja, puesta como la imagen.
      final papel = (an > al) == (hoja.width > hoja.height) ? hoja : hoja.flipped;
      final tumbada = giro >= 5;
      final w0 = tumbada ? al : an, h0 = tumbada ? an : al;
      // El lado largo, como el de un A4.
      final e = encajar
          ? (papel.width / an < papel.height / al ? papel.width / an : papel.height / al)
          : ppp > 0 ? 72 / ppp : 842 / (w0 > h0 ? w0 : h0);
      String n(double v) => v.toStringAsFixed(3);
      final w = n(w0 * e), h = n(h0 * e);
      // La orientación con la que la guardó la cámara (EXIF).
      final m = switch (giro) {
        2 => '-$w 0 0 $h $w 0',
        3 => '-$w 0 0 -$h $w $h',
        4 => '$w 0 0 -$h 0 $h',
        5 => '0 -$h -$w 0 $w $h',
        6 => '0 -$h $w 0 0 $h',
        7 => '0 $h $w 0 0 0',
        8 => '0 $h -$w 0 $w 0',
        _ => '$w 0 0 $h 0 0',
      };
      var caja = '0 0 $w $h', sitio = '';
      if (encajar) {
        final pw = tumbada ? papel.height : papel.width, ph = tumbada ? papel.width : papel.height;
        caja = '0 0 ${n(pw)} ${n(ph)}';
        sitio = '1 0 0 1 ${n((pw - w0 * e) / 2)} ${n((ph - h0 * e) / 2)} cm ';
      } else if (ppp > 0) {
        // Lo que sobra está a la derecha y abajo de la hoja sin girar.
        final fw = w0 * e, fh = h0 * e, iw = an * e, ih = al * e;
        final cw = iw > hoja.width * 1.02 ? hoja.width : iw, ch = ih > hoja.height * 1.02 ? hoja.height : ih;
        final (x, y, x2, y2) = switch (cuarto) {
          0 => (0.0, fh - ch, cw, fh),
          1 => (fw - ch, fh - cw, fw, fh),
          2 => (fw - cw, 0.0, fw, ch),
          _ => (0.0, 0.0, ch, cw),
        };
        caja = '0 0 ${n(x2 - x)} ${n(y2 - y)}';
        sitio = '1 0 0 1 ${n(-x)} ${n(-y)} cm ';
      }
      final c = await objeto('', latin1.encode('q $sitio$m cm /I Do Q'));
      hojas.add(await objeto(
          '<</Type/Page/Parent 2 0 R/MediaBox[$caja]/Resources<</XObject<</I $img 0 R>>>>/Contents $c 0 R>>'));
    }
    sitios[0] = pos;
    await escribir(latin1.encode('1 0 obj\n<</Type/Catalog/Pages 2 0 R>>\nendobj\n'));
    sitios[1] = pos;
    await escribir(latin1.encode(
        '2 0 obj\n<</Type/Pages/Count ${hojas.length}/Kids[${hojas.map((h) => '$h 0 R').join(' ')}]>>\nendobj\n'));
    final x = pos;
    await escribir(latin1.encode('xref\n0 ${sitios.length + 1}\n0000000000 65535 f \n'
        '${sitios.map((s) => '${'$s'.padLeft(10, '0')} 00000 n \n').join()}'
        'trailer\n<</Size ${sitios.length + 1}/Root 1 0 R>>\nstartxref\n$x\n%%EOF\n'));
    await f.flush();
  } finally {
    await f.close();
  }
}

/// Lo que hace falta de un JPEG para meterlo en un PDF. null si no lo es o no se entiende.
class Jpeg {
  const Jpeg(this.ancho, this.alto, this.canales, this.giro);
  final int ancho, alto, canales;

  /// Orientación EXIF, de 1 (derecha) a 8.
  final int giro;

  static Jpeg? leer(Uint8List b) {
    if (b.length < 4 || b[0] != 0xff || b[1] != 0xd8) return null;
    final d = ByteData.sublistView(b);
    var giro = 1;
    try {
      for (var i = 2; i + 4 <= b.length;) {
        if (b[i] != 0xff) return null;
        final m = b[i + 1];
        if (m == 0xff) {
          i++;
          continue;
        }
        final n = d.getUint16(i + 2);
        if (m == 0xe1 && latin1.decode(b.sublist(i + 4, i + 8)) == 'Exif') giro = _giro(ByteData.sublistView(b, i + 10, i + 2 + n));
        if (m >= 0xc0 && m <= 0xcf && m != 0xc4 && m != 0xc8 && m != 0xcc) {
          return d.getUint8(i + 4) == 8 ? Jpeg(d.getUint16(i + 7), d.getUint16(i + 5), b[i + 9], giro) : null;
        }
        i += 2 + n;
      }
    } on RangeError {
      return null;
    }
    return null;
  }

  static int _giro(ByteData t) {
    try {
      final e = t.getUint16(0) == 0x4949 ? Endian.little : Endian.big;
      final ifd = t.getUint32(4, e);
      for (var k = 0; k < t.getUint16(ifd, e); k++) {
        final p = ifd + 2 + k * 12;
        if (t.getUint16(p, e) == 0x112) {
          final g = t.getUint16(p + 8, e);
          return g >= 1 && g <= 8 ? g : 1;
        }
      }
    } on RangeError {
      // Datos de la cámara dañados: se deja como está.
    }
    return 1;
  }
}
