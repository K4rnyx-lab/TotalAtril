// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

// El título, el autor y demás que lleva escrito un audio: ID3 en los MP3 y WAV, y los comentarios de los FLAC, OGG y Opus.

/// Lo que dice el archivo, con su nombre en castellano y en este orden. Vacío si no lleva nada o no se entiende.
Future<Map<String, String>> datosDentro(String ruta) async {
  final f = await File(ruta).open();
  try {
    final largo = await f.length();
    final b = await f.read(math.min(largo, 1 << 20));
    final r = leerDatos(b);
    if (r.isEmpty && largo > 128) {
      await f.setPosition(largo - 128);
      return _ordenar(_id3Viejo(await f.read(128)));
    }
    return r;
  } finally {
    await f.close();
  }
}

Map<String, String> leerDatos(Uint8List b) {
  try {
    if (_es(b, 0, 'ID3')) return _ordenar(_id3(b));
    if (_es(b, 0, 'fLaC')) return _ordenar(_flac(b));
    if (_es(b, 0, 'OggS')) return _ordenar(_ogg(b));
  } on RangeError {
    // A medias o estropeado: no se dice nada.
  }
  return const {};
}

const _nombres = {
  'TIT2': 'Título', 'TT2': 'Título', 'TITLE': 'Título', //
  'TPE1': 'Intérprete', 'TP1': 'Intérprete', 'ARTIST': 'Intérprete',
  'TCOM': 'Compositor', 'TCM': 'Compositor', 'COMPOSER': 'Compositor',
  'TALB': 'Disco', 'TAL': 'Disco', 'ALBUM': 'Disco',
  'TRCK': 'Pista', 'TRK': 'Pista', 'TRACKNUMBER': 'Pista',
  'TDRC': 'Año', 'TYER': 'Año', 'TYE': 'Año', 'DATE': 'Año',
  'TCON': 'Estilo', 'TCO': 'Estilo', 'GENRE': 'Estilo',
};

Map<String, String> _ordenar(Map<String, String> m) => {
      for (final n in _nombres.values.toSet())
        for (final MapEntry(:key, :value) in _nombres.entries)
          if (value == n && (m[key]?.trim().isNotEmpty ?? false)) n: m[key]!.trim(),
    };

bool _es(Uint8List b, int en, String s) => b.length >= en + s.length && String.fromCharCodes(b, en, en + s.length) == s;

Map<String, String> _id3(Uint8List b) {
  int siete(int i) => b[i] << 21 | b[i + 1] << 14 | b[i + 2] << 7 | b[i + 3];
  int grande(int i, int n) => [for (var k = 0; k < n; k++) b[i + k]].fold(0, (x, y) => x << 8 | y);
  final v = b[3], fin = math.min(b.length, 10 + siete(6)), m = <String, String>{}, corto = v == 2;
  // Con desincronización se escriben ceros de más: es raro, y se prefiere no decir nada a decirlo mal.
  if (v < 2 || v > 4 || b[5] & 0x80 != 0) return m;
  var i = 10;
  if (b[5] & 0x40 != 0 && !corto) i += v == 4 ? siete(10) : 4 + grande(10, 4);
  final cab = corto ? 6 : 10;
  while (i + cab < fin && b[i] != 0) {
    final id = String.fromCharCodes(b, i, i + (corto ? 3 : 4));
    final n = corto ? grande(i + 3, 3) : v == 4 ? siete(i + 4) : grande(i + 4, 4);
    i += cab;
    if (n <= 0 || i + n > fin) break;
    if (_nombres.containsKey(id) && n > 1) m.putIfAbsent(id, () => _texto(b[i], Uint8List.sublistView(b, i + 1, i + n)));
    i += n;
  }
  for (final k in ['TCON', 'TCO']) {
    // «(17)Rock»: solo el nombre.
    if (m[k] case final x?) m[k] = x.replaceFirst(RegExp(r'^\(\d+\)(?=.)'), '');
  }
  return m;
}

String _texto(int modo, Uint8List b) {
  String s;
  if (modo == 1 || modo == 2) {
    final poco = b.length > 1 && b[0] == 0xff && b[1] == 0xfe, marca = poco || b.length > 1 && b[0] == 0xfe && b[1] == 0xff;
    s = String.fromCharCodes([for (var i = marca ? 2 : 0; i + 1 < b.length; i += 2) poco ? b[i] | b[i + 1] << 8 : b[i] << 8 | b[i + 1]]);
  } else {
    s = modo == 3 ? utf8.decode(b, allowMalformed: true) : latin1.decode(b);
  }
  return s.split('\u0000').where((x) => x.isNotEmpty).join(', ');
}

Map<String, String> _id3Viejo(Uint8List b) {
  if (!_es(b, 0, 'TAG')) return const {};
  String t(int i, int n) => latin1.decode(Uint8List.sublistView(b, i, i + n)).split('\u0000').first;
  return {'TIT2': t(3, 30), 'TPE1': t(33, 30), 'TALB': t(63, 30), 'TYER': t(93, 4)};
}

Map<String, String> _flac(Uint8List b) {
  for (var i = 4; i + 4 < b.length;) {
    final n = b[i + 1] << 16 | b[i + 2] << 8 | b[i + 3];
    if (b[i] & 0x7f == 4) return _comentarios(b, i + 4);
    if (b[i] & 0x80 != 0) break;
    i += 4 + n;
  }
  return const {};
}

Map<String, String> _ogg(Uint8List b) {
  // Las hojas del Ogg llevan cabeceras en medio: se quitan antes de buscar.
  final l = BytesBuilder(copy: false);
  for (var i = 0; _es(b, i, 'OggS') && l.length < 200000;) {
    final k = b[i + 26], datos = [for (var x = 0; x < k; x++) b[i + 27 + x]].fold(0, (x, y) => x + y), de = i + 27 + k;
    l.add(Uint8List.sublistView(b, math.min(de, b.length), math.min(b.length, de + datos)));
    i = de + datos;
  }
  final x = l.toBytes();
  for (var i = 0; i < math.min(x.length, 100000); i++) {
    if (_es(x, i, 'OpusTags')) return _comentarios(x, i + 8);
    if (_es(x, i, '\u0003vorbis')) return _comentarios(x, i + 7);
  }
  return const {};
}

Map<String, String> _comentarios(Uint8List b, int i) {
  final d = ByteData.sublistView(b), m = <String, String>{};
  i += 4 + d.getUint32(i, Endian.little);
  final n = d.getUint32(i, Endian.little);
  i += 4;
  for (var k = 0; k < n && k < 500; k++) {
    final largo = d.getUint32(i, Endian.little);
    i += 4;
    if (i + largo > b.length) break;
    if (largo < 4000) {
      final s = utf8.decode(Uint8List.sublistView(b, i, i + largo), allowMalformed: true), p = s.indexOf('=');
      if (p > 0) m.update(s.substring(0, p).toUpperCase(), (x) => '$x, ${s.substring(p + 1)}', ifAbsent: () => s.substring(p + 1));
    }
    i += largo;
  }
  return m;
}
