// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:typed_data';

/// Lo que hace falta de una fuente TrueType para medir un texto y meterlo en un PDF.
class Ttf {
  Ttf(this.datos) : _d = ByteData.sublistView(datos) {
    for (var i = 0; i < _d.getUint16(4); i++) {
      final p = 12 + i * 16;
      _tablas[String.fromCharCodes(datos.sublist(p, p + 4))] = _d.getUint32(p + 8);
    }
    _unidad = _d.getUint16(_tablas['head']! + 18);
    final h = _tablas['hhea']!;
    sube = _d.getInt16(h + 4) / _unidad;
    baja = -_d.getInt16(h + 6) / _unidad;
    hueco = _d.getInt16(h + 8) / _unidad;
    _anchos = _d.getUint16(h + 34);
    caja = [for (var i = 0; i < 4; i++) (_d.getInt16(_tablas['head']! + 36 + i * 2) * 1000 / _unidad).round()];
    final c = _tablas['cmap']!;
    for (var i = 0; i < _d.getUint16(c + 2); i++) {
      final p = c + _d.getUint32(c + 4 + i * 8 + 4);
      if (_d.getUint16(p) == 4) _leerMapa(p);
    }
  }

  final Uint8List datos;
  final ByteData _d;
  final _tablas = <String, int>{};
  final _mapa = <int, int>{};
  late final int _unidad, _anchos;

  /// Por punto de tamaño: por encima y por debajo de la línea base, y lo que se deja entre renglones.
  late final double sube, baja, hueco;

  /// En milésimas.
  late final List<int> caja;

  void _leerMapa(int p) {
    final n = _d.getUint16(p + 6) ~/ 2;
    for (var i = 0; i < n; i++) {
      final fin = _d.getUint16(p + 14 + i * 2), ini = _d.getUint16(p + 16 + n * 2 + i * 2);
      final delta = _d.getUint16(p + 16 + n * 4 + i * 2), sitio = p + 16 + n * 6 + i * 2, salto = _d.getUint16(sitio);
      for (var c = ini; c <= fin && c < 0xffff; c++) {
        var g = salto == 0 ? c : _d.getUint16(sitio + salto + (c - ini) * 2);
        if (g != 0 || salto == 0) g = (g + delta) & 0xffff;
        if (g != 0) _mapa[c] = g;
      }
    }
  }

  /// 0 si no la tiene.
  int letra(int c) => _mapa[c] ?? 0;

  double ancho(int g) => _d.getUint16(_tablas['hmtx']! + (g < _anchos ? g : _anchos - 1) * 4) / _unidad;
}
