// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

/// Lo que hay en una copia de seguridad.
typedef Resumen = ({DateTime fecha, int notas, int colecciones, int fichas, int fotos});

const _manifiesto = 'totalatril.json', _archivos = ['ajustes.json', 'notas.json'], _fotos = 'fotos_notas';
const _no = FormatException('Ese archivo no es una copia de seguridad de TotalAtril o está dañado.');

String _en(String dir, String n) => '$dir${Platform.pathSeparator}${n.replaceAll('/', Platform.pathSeparator)}';

/// Deja en [salida] una copia de los ajustes, las colecciones, las fichas y las notas con sus fotos. Es un ZIP corriente.
/// Las partituras y las grabaciones están en las carpetas del usuario y no van dentro.
Future<Resumen> hacerRespaldo(Directory datos, String salida) => Isolate.run(() {
      final f = File('$salida.nuevo'), z = _Escribe(f.openSync(mode: FileMode.write));
      try {
        final d = datos.path, r = _cuenta(d, DateTime.now());
        z.poner(_manifiesto, utf8.encode(jsonEncode({'version': 1, 'fecha': r.fecha.toIso8601String()})));
        for (final n in _archivos) {
          final x = File(_en(d, n));
          if (x.existsSync()) z.poner(n, x.readAsBytesSync());
        }
        final fotos = Directory(_en(d, _fotos));
        if (fotos.existsSync()) {
          for (final x in fotos.listSync().whereType<File>()) {
            z.poner('$_fotos/${x.uri.pathSegments.last}', x.readAsBytesSync());
          }
        }
        z.acabar();
        f.renameSync(salida);
        return r;
      } catch (_) {
        z.cerrar();
        if (f.existsSync()) f.deleteSync();
        rethrow;
      }
    });

Resumen _cuenta(String d, DateTime fecha) {
  Object? j(String n) {
    final f = File(_en(d, n));
    return f.existsSync() ? jsonDecode(f.readAsStringSync()) : null;
  }

  return _deJson(j(_archivos[0]), j(_archivos[1]), fecha);
}

Resumen _deJson(Object? a, Object? n, DateTime fecha) {
  int de(Object? j, String k) => j is Map ? switch (j[k]) { final List<dynamic> l => l.length, final Map<dynamic, dynamic> m => m.length, _ => 0 } : 0;
  var fotos = 0;
  if (n case {'notas': final List<dynamic> l}) {
    for (final x in l) {
      fotos += de(x, 'fotos');
    }
  }
  return (fecha: fecha, notas: de(n, 'notas'), colecciones: de(a, 'colecciones'), fichas: de(a, 'fichas'), fotos: fotos);
}

/// Mira si [ruta] es una copia de seguridad entera y qué tiene. Si no vale, lo dice con una excepción.
Future<Resumen> mirarRespaldo(String ruta) => Isolate.run(() => _conZip(ruta, (z) {
      final m = jsonDecode(utf8.decode(z.leer(_manifiesto) ?? (throw _no)));
      if (m is! Map || m['version'] is! int) throw _no;
      if ((m['version'] as int) > 1) throw const FormatException('Esta copia es de una versión más nueva de TotalAtril. Actualiza la aplicación.');
      Object? j(String n) {
        final b = z.leer(n);
        return b == null ? null : jsonDecode(utf8.decode(b));
      }

      final a = j(_archivos[0]), n = j(_archivos[1]);
      if (a is! Map) throw _no;
      // Que se pueda leer todo antes de tocar nada.
      z.nombres.where((x) => x.startsWith('$_fotos/')).forEach(z.leer);
      return _deJson(a, n, DateTime.tryParse('${m['fecha']}') ?? DateTime.now());
    }));

/// Pone lo de la copia en lugar de lo que hay. Las fotos de ahora no se borran. La aplicación tiene que volver a empezar después.
Future<void> recuperarRespaldo(String ruta, Directory datos) => Isolate.run(() => _conZip(ruta, (z) {
      final d = datos.path, listos = <(File, String)>[];
      Directory(_en(d, _fotos)).createSync(recursive: true);
      for (final n in z.nombres) {
        final foto = n.startsWith('$_fotos/') && !n.substring(_fotos.length + 1).contains(RegExp(r'[\\/:]|\.\.'));
        if (!foto && !_archivos.contains(n)) continue;
        final f = File('${_en(d, n)}.recuperado')..writeAsBytesSync(z.leer(n)!, flush: true);
        listos.add((f, _en(d, n)));
      }
      // Hasta aquí no se ha tocado nada. Si la copia no llevaba notas, no quedan las de ahora.
      if (!z.nombres.contains(_archivos[1])) {
        final n = File(_en(d, _archivos[1]));
        if (n.existsSync()) n.deleteSync();
      }
      for (final (f, a) in listos) {
        f.renameSync(a);
      }
    }));

T _conZip<T>(String ruta, T Function(_Lee) f) {
  final r = File(ruta).openSync();
  try {
    return f(_Lee(r));
  } on FileSystemException {
    rethrow;
  } on FormatException catch (e) {
    throw e.message.startsWith('Es') ? e : _no;
  } on Error {
    throw _no;
  } finally {
    r.closeSync();
  }
}

final _tabla = () {
  final t = Uint32List(256);
  for (var i = 0; i < 256; i++) {
    var c = i;
    for (var k = 0; k < 8; k++) {
      c = c & 1 != 0 ? 0xedb88320 ^ (c >> 1) : c >> 1;
    }
    t[i] = c;
  }
  return t;
}();

int _crc(List<int> b) {
  var c = 0xffffffff;
  for (final x in b) {
    c = _tabla[(c ^ x) & 0xff] ^ (c >> 8);
  }
  return c ^ 0xffffffff;
}

/// Un archivo detrás de otro: en la memoria solo hay uno a la vez.
class _Escribe {
  _Escribe(this._f);
  final RandomAccessFile _f;
  final _indice = BytesBuilder();
  int _cuantos = 0;

  void poner(String nombre, List<int> datos) {
    final n = utf8.encode(nombre), json = nombre.endsWith('.json');
    final b = json ? ZLibEncoder(raw: true).convert(datos) : datos; // una foto ya está comprimida
    final donde = _f.positionSync();
    if (donde + b.length > 0xf0000000) throw const FormatException('Hay demasiadas fotos para una sola copia.');
    final comun = ByteData(26)
      ..setUint16(0, 20, Endian.little)
      ..setUint16(2, 0x800, Endian.little)
      ..setUint16(4, json ? 8 : 0, Endian.little)
      ..setUint16(8, 0x21, Endian.little) // una fecha válida: 1/1/1980
      ..setUint32(10, _crc(datos), Endian.little)
      ..setUint32(14, b.length, Endian.little)
      ..setUint32(18, datos.length, Endian.little)
      ..setUint16(22, n.length, Endian.little);
    final c = comun.buffer.asUint8List();
    _f
      ..writeFromSync([0x50, 0x4b, 3, 4, ...c, ...n])
      ..writeFromSync(b);
    _indice
      ..add([0x50, 0x4b, 1, 2, 20, 0, ...c, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
      ..add((ByteData(4)..setUint32(0, donde, Endian.little)).buffer.asUint8List())
      ..add(n);
    _cuantos++;
  }

  void acabar() {
    final donde = _f.positionSync(), i = _indice.takeBytes();
    _f
      ..writeFromSync(i)
      ..writeFromSync((ByteData(22)
            ..setUint32(0, 0x06054b50, Endian.little)
            ..setUint16(8, _cuantos, Endian.little)
            ..setUint16(10, _cuantos, Endian.little)
            ..setUint32(12, i.length, Endian.little)
            ..setUint32(16, donde, Endian.little))
          .buffer
          .asUint8List())
      ..flushSync();
    cerrar();
  }

  bool _cerrado = false;
  void cerrar() {
    if (!_cerrado) _f.closeSync();
    _cerrado = true;
  }
}

class _Lee {
  _Lee(this._f) {
    final largo = _f.lengthSync();
    if (largo < 22) throw _no;
    final cola = largo < 66000 ? largo : 66000;
    final b = _trozo(largo - cola, cola), d = ByteData.sublistView(b);
    var fin = cola - 22;
    while (fin >= 0 && d.getUint32(fin, Endian.little) != 0x06054b50) {
      fin--;
    }
    if (fin < 0) throw _no;
    final i = _trozo(d.getUint32(fin + 16, Endian.little), d.getUint32(fin + 12, Endian.little)), e = ByteData.sublistView(i);
    for (var p = 0, n = d.getUint16(fin + 10, Endian.little); n > 0; n--) {
      if (e.getUint32(p, Endian.little) != 0x02014b50) throw _no;
      int c(int k) => e.getUint32(p + k, Endian.little);
      final l = e.getUint16(p + 28, Endian.little);
      _sitios[utf8.decode(i.sublist(p + 46, p + 46 + l))] = (e.getUint16(p + 10, Endian.little), c(16), c(20), c(24), c(42));
      p += 46 + l + e.getUint16(p + 30, Endian.little) + e.getUint16(p + 32, Endian.little);
    }
  }

  final RandomAccessFile _f;
  final _sitios = <String, (int, int, int, int, int)>{};
  Iterable<String> get nombres => _sitios.keys;

  Uint8List _trozo(int donde, int largo) {
    if (donde < 0 || largo < 0 || donde + largo > _f.lengthSync()) throw _no;
    _f.setPositionSync(donde);
    return _f.readSync(largo);
  }

  /// null si no está. Comprueba que ha llegado entero.
  Uint8List? leer(String n) {
    final s = _sitios[n];
    if (s == null) return null;
    final (metodo, crc, comprimido, entero, donde) = s;
    if (entero > 300 << 20) throw _no;
    final c = ByteData.sublistView(_trozo(donde, 30));
    final b = _trozo(donde + 30 + c.getUint16(26, Endian.little) + c.getUint16(28, Endian.little), comprimido);
    final r = metodo == 0 ? b : Uint8List.fromList(ZLibDecoder(raw: true).convert(b));
    if (r.length != entero || _crc(r) != crc) throw _no;
    return r;
  }
}
