// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:typed_data';

/// Los textos de dentro de un documento de Word antiguo (.doc, de 1997 a 2003). Solo las letras: ni tamaños ni colores.
String leerDoc(Uint8List b) {
  try {
    final c = _Compuesto(b);
    if (c.tiene('EncryptedPackage')) throw const FormatException('El documento tiene contraseña. Ábrelo en Word y guárdalo sin ella.');
    final w = c.leer('WordDocument');
    if (w == null) throw const FormatException('No es un documento de Word.');
    final d = ByteData.sublistView(w);
    final version = d.getUint16(2, Endian.little), marcas = d.getUint16(10, Endian.little);
    if (version < 0xc1) throw const FormatException('Es de un Word muy antiguo. Ábrelo en Word y guárdalo como .docx.');
    if (marcas & 0x100 != 0) throw const FormatException('El documento tiene contraseña. Ábrelo en Word y guárdalo sin ella.');
    final t = c.leer(marcas & 0x200 != 0 ? '1Table' : '0Table');
    if (t == null) throw const FormatException('El documento está dañado o incompleto.');
    final cuantos = d.getInt32(0x4c, Endian.little); // las letras del texto principal
    final e = ByteData.sublistView(t);
    var p = d.getInt32(0x1a2, Endian.little);
    final fin = p + d.getInt32(0x1a6, Endian.little);
    final s = StringBuffer();
    while (p < fin) {
      if (e.getUint8(p) == 1) {
        p += 3 + e.getInt16(p + 1, Endian.little);
        continue;
      }
      // La tabla de trozos: dónde está cada parte del texto, en una letra por byte o por dos.
      final n = (e.getInt32(p + 1, Endian.little) - 4) ~/ 12, cp = p + 5;
      for (var i = 0; i < n; i++) {
        final desde = e.getInt32(cp + i * 4, Endian.little);
        final hasta = e.getInt32(cp + i * 4 + 4, Endian.little).clamp(0, cuantos);
        final fc = e.getUint32(cp + (n + 1) * 4 + i * 8 + 2, Endian.little);
        if (hasta <= desde) continue;
        if (fc & 0x40000000 != 0) {
          final q = (fc & 0x3fffffff) ~/ 2;
          s.write(de1252(Uint8List.sublistView(w, q, q + hasta - desde)));
        } else {
          for (var k = 0; k < hasta - desde; k++) {
            s.writeCharCode(d.getUint16(fc + k * 2, Endian.little));
          }
        }
      }
      break;
    }
    return _limpio(s.toString());
  } on RangeError {
    throw const FormatException('El documento está dañado o incompleto.');
  }
}

/// Quita las órdenes de los campos y deja los saltos como en un texto.
String _limpio(String s) {
  final b = StringBuffer(), campos = <bool>[]; // de cada campo abierto, si ya va por el resultado
  for (final c in s.runes) {
    switch (c) {
      case 0x13:
        campos.add(false);
      case 0x14:
        if (campos.isNotEmpty) campos.last = true;
      case 0x15:
        if (campos.isNotEmpty) campos.removeLast();
      case _ when campos.contains(false):
        break;
      case 0x0d || 0x0b:
        b.write('\n');
      case 0x07:
        b.write('\t');
      case 0x0c || 0x0e:
        b.write('\f');
      case 0x09:
        b.write('\t');
      case 0x1e:
        b.write('-');
      case _ when c < 0x20:
        break;
      default:
        b.writeCharCode(c);
    }
  }
  return b.toString();
}

const _altas = [
  0x20ac, 0x81, 0x201a, 0x192, 0x201e, 0x2026, 0x2020, 0x2021, 0x2c6, 0x2030, 0x160, 0x2039, 0x152, 0x8d, 0x17d, 0x8f, //
  0x90, 0x2018, 0x2019, 0x201c, 0x201d, 0x2022, 0x2013, 0x2014, 0x2dc, 0x2122, 0x161, 0x203a, 0x153, 0x9d, 0x17e, 0x178,
];

/// Las letras de Windows en Europa occidental.
String de1252(List<int> b) => String.fromCharCodes([for (final x in b) x >= 0x80 && x < 0xa0 ? _altas[x - 0x80] : x]);

/// El archivo compuesto en el que van los .doc: por dentro es como un disco pequeño.
class _Compuesto {
  _Compuesto(this._b) : _d = ByteData.sublistView(_b) {
    _sector = 1 << _d.getUint16(30, Endian.little);
    _chico = 1 << _d.getUint16(32, Endian.little);
    final l = <int>[for (var i = 0; i < 109; i++) _d.getInt32(76 + i * 4, Endian.little)];
    for (var s = _d.getInt32(68, Endian.little), n = 0; s >= 0 && n < 10000; n++) {
      final p = _sitio(s);
      for (var i = 0; i < _sector ~/ 4 - 1; i++) {
        l.add(_d.getInt32(p + i * 4, Endian.little));
      }
      s = _d.getInt32(p + _sector - 4, Endian.little);
    }
    for (final s in l.where((s) => s >= 0)) {
      for (var i = 0; i < _sector ~/ 4; i++) {
        _sigue.add(_d.getInt32(_sitio(s) + i * 4, Endian.little));
      }
    }
    final m = ByteData.sublistView(_cadena(_d.getInt32(60, Endian.little)));
    _sigueChico = [for (var i = 0; i + 4 <= m.lengthInBytes; i += 4) m.getInt32(i, Endian.little)];
    final dir = _cadena(_d.getInt32(48, Endian.little)), e = ByteData.sublistView(dir);
    for (var p = 0; p + 128 <= dir.length; p += 128) {
      final n = e.getUint16(p + 64, Endian.little), tipo = dir[p + 66];
      if (tipo != 2 && tipo != 5 || n < 2 || n > 64) continue;
      final nombre = String.fromCharCodes([for (var i = 0; i < n - 2; i += 2) e.getUint16(p + i, Endian.little)]);
      final x = (e.getInt32(p + 116, Endian.little), e.getUint32(p + 120, Endian.little));
      tipo == 5 ? _raiz = x : _sitios.putIfAbsent(nombre, () => x);
    }
    _chicos = _cadena(_raiz.$1);
  }

  final Uint8List _b;
  final ByteData _d;
  late final int _sector, _chico;
  final _sigue = <int>[], _sitios = <String, (int, int)>{};
  late final List<int> _sigueChico;
  late final Uint8List _chicos;
  (int, int) _raiz = (-2, 0);

  int _sitio(int s) => (s + 1) * _sector;

  Uint8List _cadena(int s) {
    final b = BytesBuilder(copy: false);
    for (var n = 0; s >= 0 && s < _sigue.length && n <= _sigue.length; n++) {
      final p = _sitio(s);
      if (p >= _b.length) break;
      b.add(Uint8List.sublistView(_b, p, (p + _sector).clamp(0, _b.length)));
      s = _sigue[s];
    }
    return b.takeBytes();
  }

  bool tiene(String n) => _sitios.containsKey(n);

  Uint8List? leer(String n) {
    final x = _sitios[n];
    if (x == null) return null;
    var (s, largo) = x;
    // Los pequeños van aparte, en trozos más chicos.
    if (largo >= _d.getUint32(56, Endian.little)) return Uint8List.sublistView(_cadena(s), 0, largo);
    final b = BytesBuilder();
    for (var n = 0; s >= 0 && s < _sigueChico.length && n <= _sigueChico.length; n++) {
      b.add(Uint8List.sublistView(_chicos, s * _chico, (s + 1) * _chico));
      s = _sigueChico[s];
    }
    return Uint8List.sublistView(b.takeBytes(), 0, largo);
  }
}
