// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'documento.dart';
import 'ipp.dart';

/// Las hojas dibujadas como las piden las impresoras que no entienden el PDF: PWG Raster (Mopria, IPP Everywhere) o URF (AirPrint).
/// Se dibuja a franjas, que una hoja entera a 600 puntos no cabe en la memoria de un móvil.
class ComoRaster {
  const ComoRaster(this.formato, this.ppp, this.papel, {this.color = true, this.doble = false, this.corto = false, this.detras = Detras.normal, this.medida = ''});
  final FormatoImpresion formato;
  final int ppp;

  /// La hoja, de pie y en puntos: justo la suya, que las hay que no perdonan un milímetro.
  final ui.Size papel;

  /// En color son tres bytes por punto; si no, uno.
  final bool color, doble, corto;
  final Detras detras;
  final String medida;
}

/// Escribe en [destino] todas las páginas de [d]. [gris] las quita el color aunque se manden en tres bytes.
Future<void> escribirRaster(Documento d, String destino, ComoRaster r, {bool gris = false, void Function(int pagina)? va, bool Function()? parar}) async {
  final f = await File(destino).open(mode: FileMode.write);
  try {
    final urf = r.formato == FormatoImpresion.urf, n = d.paginas;
    // La hoja de papel es la misma para todas, siempre de pie.
    final papel = r.papel;
    final w = (papel.width * r.ppp / 72).round(), h = (papel.height * r.ppp / 72).round();
    await f.writeFrom(urf ? [...'UNIRAST'.codeUnits, 0, 0, 0, n >> 8, n & 255] : 'RaS2'.codeUnits);
    // Por debajo de lo que un aparato modesto lleva bien: unos 8 MB por franja.
    final franja = math.max(16, math.min(h, 2000000 ~/ w));
    for (var p = 0; p < n; p++) {
      va?.call(p);
      final (cruz, abajo) = r.doble && p.isOdd ? vueltas(r.detras, corto: r.corto) : (false, false);
      await f.writeFrom(urf
          ? _cabeceraUrf(w, h, r, r.corto)
          : _cabeceraPwg(w, h, papel, r, n, r.corto, cruz, abajo));
      final t = d.tamano(p), girar = t.width > t.height;
      for (var y = 0; y < h; y += franja) {
        if (parar?.call() ?? false) throw ImpresionParada();
        final alto = math.min(franja, h - y);
        // El trozo de la hoja de pie que toca, antes de darle la vuelta.
        final y0 = abajo ? h - y - alto : y;
        final a = y0 / h, b = (y0 + alto) / h;
        // Tumbada, su lado izquierdo es el de arriba del papel.
        final ui.Image img = girar
            ? await d.dibujar(p, ui.Rect.fromLTRB(a * t.width, 0, b * t.width, t.height), alto, w)
            : await d.dibujar(p, ui.Rect.fromLTRB(0, a * t.height, t.width, b * t.height), w, alto);
        final ByteData? px;
        try {
          px = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        } finally {
          img.dispose();
        }
        await f.writeFrom(await _enOtroHilo(px!.buffer.asUint8List(), w, alto, girar, cruz, abajo, r.color, gris));
      }
    }
  } finally {
    await f.close();
  }
}

/// (a lo ancho, a lo alto): hacia dónde hay que darle la vuelta a la cara de detrás. [corto], si se pasa por el lado corto.
(bool, bool) vueltas(Detras d, {required bool corto}) => switch (d) {
      Detras.normal => (false, false),
      Detras.volteada => corto ? (true, false) : (false, true),
      Detras.girada => corto ? (false, false) : (true, true),
      Detras.aMano => corto ? (true, true) : (false, false),
    };

Future<Uint8List> _enOtroHilo(Uint8List px, int w, int h, bool girar, bool cruz, bool abajo, bool color, bool gris) =>
    Isolate.run(() => comprimir(px, w, h, girar: girar, cruz: cruz, abajo: abajo, color: color, gris: gris));

/// Una franja de w × h puntos, ya comprimida. Con [girar], [px] viene de lado (h × w).
Uint8List comprimir(Uint8List px, int w, int h, {bool girar = false, bool cruz = false, bool abajo = false, bool color = true, bool gris = false}) {
  final n = color ? 3 : 1, linea = Uint8List(w * n), anterior = Uint8List(w * n), b = BytesBuilder(copy: false);
  var iguales = 0;
  void soltar() {
    if (iguales == 0) return;
    b
      ..add([iguales - 1])
      ..add(_paquetes(anterior, n));
    iguales = 0;
  }

  for (var y = 0; y < h; y++) {
    final fy = abajo ? h - 1 - y : y;
    for (var x = 0; x < w; x++) {
      final fx = cruz ? w - 1 - x : x;
      final i = 4 * (girar ? (w - 1 - fx) * h + fy : fy * w + fx);
      final al = px[i + 3];
      // Lo transparente es papel.
      var r = px[i] + 255 - al, g = px[i + 1] + 255 - al, a = px[i + 2] + 255 - al;
      if (!color || gris) r = g = a = (r * 77 + g * 151 + a * 28) >> 8;
      if (color) {
        linea[x * 3] = r;
        linea[x * 3 + 1] = g;
        linea[x * 3 + 2] = a;
      } else {
        linea[x] = r;
      }
    }
    if (iguales > 0 && iguales < 256 && _igual(linea, anterior)) {
      iguales++;
    } else {
      soltar();
      anterior.setAll(0, linea);
      iguales = 1;
    }
  }
  soltar();
  return b.takeBytes();
}

bool _igual(Uint8List a, Uint8List b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// 0 a 127, el punto que sigue repetido de 1 a 128 veces; 129 a 255, de 128 a 2 puntos distintos.
Uint8List _paquetes(Uint8List l, int n) {
  final b = BytesBuilder(copy: false), w = l.length ~/ n;
  bool mismo(int i, int j) {
    for (var k = 0; k < n; k++) {
      if (l[i * n + k] != l[j * n + k]) return false;
    }
    return true;
  }

  for (var x = 0; x < w;) {
    var f = x + 1;
    if (f < w && !mismo(x, f)) {
      while (f < w && f - x < 128 && (f + 1 >= w || !mismo(f, f + 1))) {
        f++;
      }
    }
    if (f - x > 1) {
      b
        ..addByte(257 - (f - x))
        ..add(l.sublist(x * n, f * n));
    } else {
      while (f < w && f - x < 128 && mismo(x, f)) {
        f++;
      }
      b
        ..addByte(f - x - 1)
        ..add(l.sublist(x * n, (x + 1) * n));
    }
    x = f;
  }
  return b.takeBytes();
}

Uint8List _cabeceraPwg(int w, int h, ui.Size papel, ComoRaster r, int total, bool corto, bool cruz, bool abajo) {
  final c = ByteData(1796), n = r.color ? 3 : 1;
  void texto(int i, String s) {
    for (final (k, x) in s.codeUnits.take(63).indexed) {
      c.setUint8(i + k, x);
    }
  }

  texto(0, 'PwgRaster');
  c
    ..setUint32(272, r.doble ? 1 : 0)
    ..setUint32(276, r.ppp)
    ..setUint32(280, r.ppp)
    ..setUint32(340, 1)
    ..setUint32(352, papel.width.round())
    ..setUint32(356, papel.height.round())
    ..setUint32(368, r.doble && corto ? 1 : 0)
    ..setUint32(372, w)
    ..setUint32(376, h)
    ..setUint32(384, 8)
    ..setUint32(388, 8 * n)
    ..setUint32(392, w * n)
    ..setUint32(400, r.color ? 19 : 18)
    ..setUint32(420, n)
    ..setUint32(452, total)
    ..setInt32(456, cruz ? -1 : 1)
    ..setInt32(460, abajo ? -1 : 1)
    ..setUint32(480, 0xffffff);
  texto(1732, r.medida);
  return c.buffer.asUint8List();
}

Uint8List _cabeceraUrf(int w, int h, ComoRaster r, bool corto) {
  final c = ByteData(32)
    ..setUint8(0, r.color ? 24 : 8)
    ..setUint8(1, r.color ? 1 : 0)
    ..setUint8(2, !r.doble ? 1 : corto ? 2 : 3)
    ..setUint8(3, 4)
    ..setUint32(12, w)
    ..setUint32(16, h)
    ..setUint32(20, r.ppp);
  return c.buffer.asUint8List();
}
