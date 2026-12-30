// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'limpiar.dart' show Puntos;

/// Un JPEG normal, en grises de verdad (un tercio de lo que ocupa en color) o en color sin rebajar. [ppp] va apuntado dentro.
Uint8List aJpeg(Puntos p, {int calidad = 90, int ppp = 300}) {
  final out = BytesBuilder(copy: false), n = p.canales, w = p.ancho, h = p.alto;
  void marca(int m, List<int> d) => out.add([0xff, m, (d.length + 2) >> 8, (d.length + 2) & 255, ...d]);
  out.add(const [0xff, 0xd8]);
  marca(0xe0, [...latin1.encode('JFIF'), 0, 1, 1, 1, ppp >> 8, ppp & 255, ppp >> 8, ppp & 255, 0, 0]);
  final escala = calidad < 50 ? 5000 ~/ calidad : 200 - calidad * 2;
  final tablas = <Float64List>[];
  for (var t = 0; t < (n == 1 ? 1 : 2); t++) {
    final q = <int>[for (final v in t == 0 ? _claro : _tono) ((v * escala + 50) ~/ 100).clamp(1, 255).toInt()];
    marca(0xdb, [t, for (final z in _zigzag) q[z]]);
    tablas.add(Float64List.fromList([for (var i = 0; i < 64; i++) 1 / (q[i] * _aan[i >> 3] * _aan[i & 7] * 8)]));
  }
  marca(0xc0, [8, h >> 8, h & 255, w >> 8, w & 255, n, for (var c = 0; c < n; c++) ...[c + 1, 0x11, c == 0 ? 0 : 1]]);
  final codigos = <(Uint16List, Uint8List)>[];
  for (final (id, l, v) in [(0, _dcL, _dcV), (0x10, _acL, _acV), if (n == 3) (1, _dcL2, _dcV), if (n == 3) (0x11, _acL2, _acV2)]) {
    marca(0xc4, [id, ...l, ...v]);
    final cod = Uint16List(256), lar = Uint8List(256);
    for (var b = 0, k = 0, x = 0; b < 16; b++, x <<= 1) {
      for (var i = 0; i < l[b]; i++, k++) {
        cod[v[k]] = x++;
        lar[v[k]] = b + 1;
      }
    }
    codigos.add((cod, lar));
  }
  marca(0xda, [n, for (var c = 0; c < n; c++) ...[c + 1, c == 0 ? 0 : 0x11], 0, 63, 0]);

  var trozo = Uint8List(1 << 16), k = 0, bits = 0, hay = 0;
  void echar(int v, int largo) {
    bits = (bits << largo) | (v & ((1 << largo) - 1));
    hay += largo;
    while (hay >= 8) {
      final b = (bits >> (hay - 8)) & 255;
      if (k + 2 > trozo.length) {
        out.add(Uint8List.sublistView(trozo, 0, k));
        trozo = Uint8List(1 << 16);
        k = 0;
      }
      trozo[k++] = b;
      if (b == 255) trozo[k++] = 0;
      hay -= 8;
    }
    bits &= (1 << hay) - 1;
  }

  final bloque = Float64List(64), enteros = Int32List(64), dc = Int32List(3), d = p.datos;
  for (var by = 0; by < h; by += 8) {
    for (var bx = 0; bx < w; bx += 8) {
      for (var c = 0; c < n; c++) {
        for (var y = 0, o = 0; y < 8; y++) {
          final int fila = math.min(h - 1, by + y) * w;
          for (var x = 0; x < 8; x++) {
            final int columna = math.min(w - 1, bx + x), i = (fila + columna) * n;
            bloque[o++] = n == 1
                ? d[i] - 128.0
                : switch (c) {
                    0 => 0.299 * d[i] + 0.587 * d[i + 1] + 0.114 * d[i + 2] - 128,
                    1 => -0.168736 * d[i] - 0.331264 * d[i + 1] + 0.5 * d[i + 2],
                    _ => 0.5 * d[i] - 0.418688 * d[i + 1] - 0.081312 * d[i + 2],
                  };
          }
        }
        _dct(bloque);
        final q = tablas[c == 0 ? 0 : 1];
        var ultimo = 0;
        for (var i = 0; i < 64; i++) {
          final z = _zigzag[i];
          final v = enteros[i] = (bloque[z] * q[z]).round();
          if (v != 0) ultimo = i;
        }
        final (dcC, dcN) = codigos[c == 0 ? 0 : 2];
        final (acC, acN) = codigos[c == 0 ? 1 : 3];
        void valor(int v, int b) => echar(v < 0 ? v - 1 : v, b);
        final dif = enteros[0] - dc[c], b = dif.abs().bitLength;
        dc[c] = enteros[0];
        echar(dcC[b], dcN[b]);
        if (b > 0) valor(dif, b);
        var ceros = 0;
        for (var i = 1; i <= ultimo; i++) {
          final v = enteros[i];
          if (v == 0) {
            ceros++;
            continue;
          }
          for (; ceros > 15; ceros -= 16) {
            echar(acC[0xf0], acN[0xf0]);
          }
          final b = v.abs().bitLength, s = ceros << 4 | b;
          echar(acC[s], acN[s]);
          valor(v, b);
          ceros = 0;
        }
        if (ultimo < 63) echar(acC[0], acN[0]);
      }
    }
  }
  if (hay > 0) echar(0x7f, 8 - hay);
  out
    ..add(Uint8List.sublistView(trozo, 0, k))
    ..add(const [0xff, 0xd9]);
  return out.takeBytes();
}

/// Un PNG, sin perder nada.
Uint8List aPng(Puntos p, {int ppp = 300}) {
  final fila = p.ancho * p.canales, crudo = Uint8List((fila + 1) * p.alto);
  for (var y = 0; y < p.alto; y++) {
    final o = y * (fila + 1), i = y * fila;
    if (y == 0) {
      crudo.setRange(1, 1 + fila, p.datos);
    } else {
      crudo[o] = 2; // la diferencia con la de encima
      for (var x = 0; x < fila; x++) {
        crudo[o + 1 + x] = p.datos[i + x] - p.datos[i + x - fila];
      }
    }
  }
  final out = BytesBuilder(copy: false)..add(const [137, 80, 78, 71, 13, 10, 26, 10]);
  List<int> n4(int v) => [v >> 24 & 255, v >> 16 & 255, v >> 8 & 255, v & 255];
  void trozo(String t, List<int> d) {
    final x = Uint8List.fromList([...latin1.encode(t), ...d]);
    var c = 0xffffffff;
    for (final b in x) {
      c = _crc[(c ^ b) & 255] ^ (c >> 8);
    }
    out
      ..add(n4(d.length))
      ..add(x)
      ..add(n4(c ^ 0xffffffff));
  }

  final m = (ppp / 0.0254).round();
  trozo('IHDR', [...n4(p.ancho), ...n4(p.alto), 8, p.canales == 1 ? 0 : 2, 0, 0, 0]);
  trozo('pHYs', [...n4(m), ...n4(m), 1]);
  trozo('IDAT', zlib.encode(crudo));
  trozo('IEND', const []);
  return out.takeBytes();
}

final _crc = List.generate(256, (n) {
  for (var k = 0; k < 8; k++) {
    n = n.isOdd ? 0xedb88320 ^ (n >> 1) : n >> 1;
  }
  return n;
});

/// La transformada de Arai, Agui y Nakajima: la escala que falta va en las tablas.
void _dct(Float64List d) {
  for (final (paso, salto) in const [(1, 8), (8, 1)]) {
    for (var j = 0; j < 8; j++) {
      final o = j * salto;
      double v(int i) => d[o + i * paso];
      final t0 = v(0) + v(7), t7 = v(0) - v(7), t1 = v(1) + v(6), t6 = v(1) - v(6), t2 = v(2) + v(5), t5 = v(2) - v(5), t3 = v(3) + v(4), t4 = v(3) - v(4);
      final a = t0 + t3, b = t0 - t3, c = t1 + t2, e = (t1 - t2 + b) * 0.707106781;
      d[o] = a + c;
      d[o + 4 * paso] = a - c;
      d[o + 2 * paso] = b + e;
      d[o + 6 * paso] = b - e;
      final f = t4 + t5, g = t5 + t6, h = t6 + t7, z5 = (f - h) * 0.382683433, z2 = 0.541196100 * f + z5, z4 = 1.306562965 * h + z5, z3 = g * 0.707106781;
      final z11 = t7 + z3, z13 = t7 - z3;
      d[o + 5 * paso] = z13 + z2;
      d[o + 3 * paso] = z13 - z2;
      d[o + paso] = z11 + z4;
      d[o + 7 * paso] = z11 - z4;
    }
  }
}

const _aan = [1.0, 1.387039845, 1.306562965, 1.175875602, 1.0, 0.785694958, 0.541196100, 0.275899379];
const _zigzag = [
  0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5, 12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21, 28, //
  35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51, 58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63,
];
const _claro = [
  16, 11, 10, 16, 24, 40, 51, 61, 12, 12, 14, 19, 26, 58, 60, 55, 14, 13, 16, 24, 40, 57, 69, 56, 14, 17, 22, 29, 51, 87, 80, 62, //
  18, 22, 37, 56, 68, 109, 103, 77, 24, 35, 55, 64, 81, 104, 113, 92, 49, 64, 78, 87, 103, 121, 120, 101, 72, 92, 95, 98, 112, 100, 103, 99,
];
const _tono = [
  17, 18, 24, 47, 99, 99, 99, 99, 18, 21, 26, 66, 99, 99, 99, 99, 24, 26, 56, 99, 99, 99, 99, 99, 47, 66, 99, 99, 99, 99, 99, 99, //
  99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99,
];

// Las tablas de Huffman de la norma: largos y valores.
const _dcL = [0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0], _dcL2 = [0, 3, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0];
const _dcV = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11];
const _acL = [0, 2, 1, 3, 3, 2, 4, 3, 5, 5, 4, 4, 0, 0, 1, 125], _acL2 = [0, 2, 1, 2, 4, 4, 3, 4, 7, 5, 4, 4, 0, 1, 2, 119];
const _acV = [
  1, 2, 3, 0, 4, 17, 5, 18, 33, 49, 65, 6, 19, 81, 97, 7, 34, 113, 20, 50, 129, 145, 161, 8, 35, 66, 177, //
  193, 21, 82, 209, 240, 36, 51, 98, 114, 130, 9, 10, 22, 23, 24, 25, 26, 37, 38, 39, 40, 41, 42, 52, 53, 54, 55, //
  56, 57, 58, 67, 68, 69, 70, 71, 72, 73, 74, 83, 84, 85, 86, 87, 88, 89, 90, 99, 100, 101, 102, 103, 104, 105, 106, //
  115, 116, 117, 118, 119, 120, 121, 122, 131, 132, 133, 134, 135, 136, 137, 138, 146, 147, 148, 149, 150, 151, 152, 153, 154, 162, 163, //
  164, 165, 166, 167, 168, 169, 170, 178, 179, 180, 181, 182, 183, 184, 185, 186, 194, 195, 196, 197, 198, 199, 200, 201, 202, 210, 211, //
  212, 213, 214, 215, 216, 217, 218, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 241, 242, 243, 244, 245, 246, 247, 248, 249, 250, //
];
const _acV2 = [
  0, 1, 2, 3, 17, 4, 5, 33, 49, 6, 18, 65, 81, 7, 97, 113, 19, 34, 50, 129, 8, 20, 66, 145, 161, 177, 193, //
  9, 35, 51, 82, 240, 21, 98, 114, 209, 10, 22, 36, 52, 225, 37, 241, 23, 24, 25, 26, 38, 39, 40, 41, 42, 53, 54, //
  55, 56, 57, 58, 67, 68, 69, 70, 71, 72, 73, 74, 83, 84, 85, 86, 87, 88, 89, 90, 99, 100, 101, 102, 103, 104, 105, //
  106, 115, 116, 117, 118, 119, 120, 121, 122, 130, 131, 132, 133, 134, 135, 136, 137, 138, 146, 147, 148, 149, 150, 151, 152, 153, 154, //
  162, 163, 164, 165, 166, 167, 168, 169, 170, 178, 179, 180, 181, 182, 183, 184, 185, 186, 194, 195, 196, 197, 198, 199, 200, 201, 202, //
  210, 211, 212, 213, 214, 215, 216, 217, 218, 226, 227, 228, 229, 230, 231, 232, 233, 234, 242, 243, 244, 245, 246, 247, 248, 249, 250, //
];
