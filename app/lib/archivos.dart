import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';

/// Un archivo o una carpeta. [id] es la ruta en Windows y la dirección del documento (content://…) en Android.
class Elemento {
  const Elemento(this.id, this.nombre, {this.carpeta = false, this.tamano = 0, this.fecha});
  final String id, nombre;
  final bool carpeta;
  final int tamano;
  final DateTime? fecha;
}

/// Memoria, tarjeta o pendrive conectado.
class Unidad {
  const Unidad(this.nombre, {this.uuid, this.principal = false, this.extraible = false, this.capacidad = 0, this.libre = 0});
  final String nombre;
  final String? uuid;
  final bool principal, extraible;
  final int capacidad, libre;
}

const extensionesPartitura = ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif'];

bool esPartitura(String nombre) => extensionesPartitura.contains(nombre.split('.').last.toLowerCase());

/// Acceso a los archivos del aparato. Nunca escribe en los originales.
abstract class Archivos {
  factory Archivos() => Platform.isAndroid ? ArchivosAndroid() : ArchivosDisco();
  Archivos.base();

  /// null si se cancela.
  Future<List<Elemento>?> elegirArchivos({String? desde});
  Future<Elemento?> elegirCarpeta({String? desde, Unidad? unidad});
  Future<List<Elemento>> listar(String carpeta);

  /// Ruta que se puede leer directamente.
  Future<String> preparar(String id);
  Future<bool> existe(String id);

  /// Ya no se va a usar: se devuelve el permiso a Android, que tiene un máximo.
  Future<void> soltar(String id) async {}
  Future<List<Unidad>> unidades() async => const [];
  Future<void> expulsar() async {}
  Future<void> pantallaEncendida(bool si) async {}

  bool get tieneUnidades => false;
}

class ArchivosAndroid extends Archivos {
  ArchivosAndroid() : super.base();
  static const _canal = MethodChannel('totalatril/archivos');

  static Elemento _elemento(Map<Object?, Object?> m) => Elemento(
        m['id']! as String,
        m['nombre']! as String,
        carpeta: m['carpeta'] == true,
        tamano: m['tamano'] as int? ?? 0,
        fecha: switch (m['fecha']) { final int f when f > 0 => DateTime.fromMillisecondsSinceEpoch(f), _ => null },
      );

  Future<List<Elemento>?> _elegir(String metodo, Map<String, Object?> a) async =>
      (await _canal.invokeListMethod<Map<Object?, Object?>>(metodo, a))?.map(_elemento).toList();

  @override
  Future<List<Elemento>?> elegirArchivos({String? desde}) => _elegir('elegirArchivos', {'id': desde});

  @override
  Future<Elemento?> elegirCarpeta({String? desde, Unidad? unidad}) async =>
      (await _elegir('elegirCarpeta', {'id': desde, 'uuid': unidad?.uuid}))?.firstOrNull;

  @override
  Future<List<Elemento>> listar(String carpeta) async => await _elegir('listar', {'id': carpeta}) ?? const [];

  @override
  Future<String> preparar(String id) async => (await _canal.invokeMethod<String>('preparar', {'id': id}))!;

  @override
  Future<bool> existe(String id) async => await _canal.invokeMethod<bool>('existe', {'id': id}) ?? false;

  @override
  Future<void> soltar(String id) => _canal.invokeMethod('soltar', {'id': id});

  @override
  Future<void> expulsar() => _canal.invokeMethod('expulsar');

  @override
  Future<void> pantallaEncendida(bool si) => _canal.invokeMethod('pantallaEncendida', {'si': si});

  @override
  bool get tieneUnidades => true;

  @override
  Future<List<Unidad>> unidades() async => [
        for (final m in await _canal.invokeListMethod<Map<Object?, Object?>>('unidades') ?? const <Map<Object?, Object?>>[])
          Unidad(
            m['nombre']! as String,
            uuid: m['uuid'] as String?,
            principal: m['principal'] == true,
            extraible: m['extraible'] == true,
            capacidad: m['capacidad'] as int? ?? 0,
            libre: m['libre'] as int? ?? 0,
          ),
      ];
}

/// Windows (y las pruebas en Linux): rutas normales.
class ArchivosDisco extends Archivos {
  ArchivosDisco() : super.base();

  static String nombreDe(String ruta) =>
      ruta.split(RegExp(r'[/\\]')).lastWhere((x) => x.isNotEmpty, orElse: () => ruta);

  @override
  Future<List<Elemento>?> elegirArchivos({String? desde}) async {
    final f = await openFiles(
      acceptedTypeGroups: const [XTypeGroup(label: 'Partituras (PDF e imágenes)', extensions: extensionesPartitura)],
      initialDirectory: desde == null ? null : File(desde).parent.path,
    );
    return f.isEmpty ? null : [for (final x in f) Elemento(x.path, nombreDe(x.path))];
  }

  @override
  Future<Elemento?> elegirCarpeta({String? desde, Unidad? unidad}) async {
    final r = await getDirectoryPath(initialDirectory: desde);
    return r == null ? null : Elemento(r, nombreDe(r), carpeta: true);
  }

  @override
  Future<List<Elemento>> listar(String carpeta) async {
    final out = <Elemento>[];
    await for (final e in Directory(carpeta).list(followLinks: false)) {
      final s = await e.stat();
      out.add(Elemento(e.path, nombreDe(e.path),
          carpeta: s.type == FileSystemEntityType.directory, tamano: s.size, fecha: s.modified));
    }
    return out;
  }

  @override
  Future<String> preparar(String id) async => id;

  @override
  Future<bool> existe(String id) async => await FileSystemEntity.type(id) != FileSystemEntityType.notFound;
}

/// Dónde está, para leerlo una persona: «Memoria interna › Música», «Google Drive»…
String lugarDe(String id) {
  if (!id.startsWith('content:')) {
    final i = id.lastIndexOf(RegExp(r'[/\\]'));
    return i <= 0 ? id : id.substring(0, i);
  }
  final u = Uri.parse(id);
  final a = u.authority;
  if (a == 'com.android.externalstorage.documents') {
    final p = u.pathSegments;
    final esCarpeta = p.length == 2 && p.first == 'tree';
    final doc = p.last;
    final i = doc.indexOf(':');
    if (i < 0) return '';
    final raiz = switch (doc.substring(0, i)) {
      'primary' => 'Memoria interna',
      'home' => 'Documentos',
      _ => 'Tarjeta o USB',
    };
    final partes = doc.substring(i + 1).split('/').where((x) => x.isNotEmpty).toList();
    if (!esCarpeta && partes.isNotEmpty) partes.removeLast();
    return [raiz, ...partes].join(' › ');
  }
  if (a.startsWith('com.google.android.apps.docs')) return 'Google Drive';
  if (a.startsWith('com.dropbox')) return 'Dropbox';
  if (a.startsWith('com.microsoft.skydrive')) return 'OneDrive';
  if (a == 'com.android.providers.downloads.documents') return 'Descargas';
  if (a == 'com.android.providers.media.documents') return 'Imágenes del aparato';
  return 'Otra aplicación';
}

String tamanoTexto(int b) {
  if (b < 1024) return '$b B';
  const u = ['KB', 'MB', 'GB', 'TB'];
  var v = b / 1024, i = 0;
  while (v >= 1000 && i < u.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(v < 10 ? 1 : 0).replaceAll('.', ',')} ${u[i]}';
}

/// Sin acentos ni mayúsculas, para comparar y buscar.
String sinAcentos(String s) {
  const de = 'áàäâãéèëêíìïîóòöôõúùüûñç', a = 'aaaaaeeeeiiiiooooouuuunc';
  final b = StringBuffer();
  for (final c in s.toLowerCase().split('')) {
    // Tildes sueltas (nombres que vienen de un Mac).
    final u = c.codeUnitAt(0);
    if (u >= 0x300 && u <= 0x36f) continue;
    final i = de.indexOf(c);
    b.write(i < 0 ? c : a[i]);
  }
  return b.toString();
}

/// Todas las palabras de [busca], en cualquier orden.
bool coincide(String nombre, String busca) {
  final n = sinAcentos(nombre);
  return sinAcentos(busca).split(RegExp(r'\s+')).every(n.contains);
}

/// Orden natural: «Vals 2» va antes que «Vals 10».
int compararNombres(String x, String y) {
  final t = RegExp(r'\d+|\D+');
  final a = [for (final m in t.allMatches(sinAcentos(x))) m[0]!], b = [for (final m in t.allMatches(sinAcentos(y))) m[0]!];
  for (var i = 0; i < a.length && i < b.length; i++) {
    final na = BigInt.tryParse(a[i]), nb = BigInt.tryParse(b[i]);
    final c = na != null && nb != null ? na.compareTo(nb) : a[i].compareTo(b[i]);
    if (c != 0) return c;
  }
  return a.length != b.length ? a.length - b.length : x.compareTo(y);
}
