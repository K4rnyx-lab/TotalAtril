// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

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

const extensionesLetra = ['docx', 'docm', 'doc', 'txt', 'cho', 'chopro', 'crd'];
const extensionesPartitura = ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif', ...extensionesLetra];

String _extension(String nombre) => nombre.split('.').last.toLowerCase();
bool esPartitura(String nombre) => extensionesPartitura.contains(_extension(nombre));
bool esLetra(String nombre) => extensionesLetra.contains(_extension(nombre));

/// Unas hojas listas para la impresora. [hoja], en puntos y ya de pie o tumbada; [papel], el nombre de [TipoPapel].
class Trabajo {
  const Trabajo(this.ruta, this.nombre, {required this.caras, required this.papel, required this.hoja, this.color = true, this.doble = false, this.corto = false});
  final String ruta, nombre, papel;
  final int caras;
  final Size hoja;
  final bool color, doble, corto;
}

/// Acceso a los archivos del aparato. Nunca escribe en los originales.
abstract class Archivos {
  factory Archivos() => Platform.isAndroid ? ArchivosAndroid() : ArchivosDisco();
  Archivos.base();

  /// null si se cancela.
  Future<List<Elemento>?> elegirArchivos({String? desde, bool imagenes = false});

  /// Como [elegirArchivos], pero con la galería de fotos del aparato si la tiene.
  Future<List<Elemento>?> elegirFotos() => elegirArchivos(imagenes: true);

  /// Una copia de seguridad de la aplicación.
  Future<Elemento?> elegirCopia() async => (await elegirArchivos())?.firstOrNull;
  Future<Elemento?> elegirCarpeta({String? desde, Unidad? unidad, bool escribir = false});
  Future<List<Elemento>> listar(String carpeta);

  /// Ruta que se puede leer directamente.
  Future<String> preparar(String id);
  Future<bool> existe(String id);

  /// Como [preparar], con todos listos a la vez.
  Future<List<String>> prepararVarios(List<String> ids) async => [for (final id in ids) await preparar(id)];

  /// El menú de compartir del sistema (Bluetooth, correo…) con estos archivos, ya preparados.
  bool get puedeCompartir => false;
  Future<void> enviar(List<String> rutas) async {}
  Future<void> enviarTexto(String texto, String titulo) async {}

  /// La ventana de imprimir del sistema, con las hojas ya compuestas en [t]. Si ahí se elige otro papel, llama a
  /// [componer] con su medida en puntos. false si se cancela.
  bool get puedeImprimir => false;
  Future<bool> imprimir(Trabajo t, Future<(String ruta, int caras)> Function(Size papel) componer) async => false;

  /// Abre en el explorador del sistema la carpeta en la que está.
  bool puedeVerCarpeta(String id) => false;
  Future<void> verCarpeta(String id) async {}

  /// Abre el archivo en su programa (Word…), para cambiarlo allí. false si solo le deja leerlo.
  bool get puedeEditar => false;
  Future<bool> editar(String id) async => false;

  /// Le cambia el nombre, sin tocar lo de dentro, cuando lo pide la persona. Nunca pisa a otro archivo.
  Future<Elemento> renombrar(String id, String nombre);

  // Solo para las copias anotadas: los originales no se tocan nunca.

  /// La carpeta [nombre] dentro de [donde]; si ya está, esa misma.
  Future<String> crearCarpeta(String donde, String nombre);

  /// Un archivo nuevo con lo que hay en [ruta]. Si el nombre está ocupado, se le pone un número.
  Future<Elemento> guardarEn(String ruta, String carpeta, String nombre);
  Future<void> sobrescribir(String ruta, String id);

  /// Elimina una grabación, cuando lo pide y lo confirma la persona. Nunca una partitura.
  Future<void> borrar(String id);

  /// «Guardar como…»: el sistema pregunta dónde (también Drive o Dropbox) y avisa si ya existe. null si se cancela.
  Future<Elemento?> elegirDestino(String nombre, {String? desde});

  /// Ya no se va a usar: se devuelve el permiso a Android, que tiene un máximo.
  Future<void> soltar(String id) async {}
  Future<List<Unidad>> unidades() async => const [];
  Future<void> expulsar() async {}

  /// Abre la cámara del aparato y deja la foto, entera, en [ruta]. false si no se hace.
  bool get puedeFoto => false;
  Future<bool> foto(String ruta) async => false;

  /// Los ajustes de Bluetooth del sistema, para emparejar el pedal.
  bool get puedeBluetooth => false;
  Future<void> bluetooth() async {}
  Future<void> pantallaEncendida(bool si) async {}

  bool get tieneUnidades => false;

  /// Dónde está PDFium, si no vale el de siempre.
  Future<String?> pdfium() async => null;

  /// Lo que otra aplicación (Drive, WhatsApp, el correo…) ha mandado aquí, ya copiado. [alLlegar] avisa de que hay algo.
  Future<List<Elemento>> recibidos() async => const [];
  set alLlegar(void Function()? f) {}

  /// La aplicación de Drive, para abrir desde ella lo que no sale en el selector de Android.
  Future<bool> tieneDrive() async => false;
  Future<bool> abrirDrive() async => false;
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

  @override
  Future<String?> pdfium() => _canal.invokeMethod<String>('pdfium');
  @override
  Future<List<Elemento>> recibidos() async => await _elegir('recibidos', {}) ?? const [];
  @override
  set alLlegar(void Function()? f) => _canal.setMethodCallHandler(f == null ? null : (l) async => l.method == 'llega' ? f() : throw MissingPluginException());
  @override
  Future<bool> tieneDrive() async => await _canal.invokeMethod<bool>('tieneDrive') ?? false;
  @override
  Future<bool> abrirDrive() async => await _canal.invokeMethod<bool>('abrirDrive') ?? false;

  Future<List<Elemento>?> _elegir(String metodo, Map<String, Object?> a) async =>
      (await _canal.invokeListMethod<Map<Object?, Object?>>(metodo, a))?.map(_elemento).toList();

  @override
  bool get puedeFoto => true;
  @override
  Future<bool> foto(String ruta) async => await _canal.invokeMethod<bool>('foto', {'ruta': ruta}) ?? false;

  @override
  Future<List<Elemento>?> elegirArchivos({String? desde, bool imagenes = false}) =>
      _elegir('elegirArchivos', {'id': desde, 'imagenes': imagenes});

  @override
  Future<List<Elemento>?> elegirFotos() => _elegir('elegirFotos', {});

  @override
  Future<Elemento?> elegirCarpeta({String? desde, Unidad? unidad, bool escribir = false}) async =>
      (await _elegir('elegirCarpeta', {'id': desde, 'uuid': unidad?.uuid, 'escribir': escribir}))?.firstOrNull;

  @override
  Future<String> crearCarpeta(String donde, String nombre) async =>
      (await _canal.invokeMethod<String>('crearCarpeta', {'id': donde, 'nombre': nombre}))!;

  @override
  Future<Elemento> guardarEn(String ruta, String carpeta, String nombre) async => _elemento(
      (await _canal.invokeMapMethod<Object?, Object?>('guardarEn', {'ruta': ruta, 'id': carpeta, 'nombre': nombre}))!);

  @override
  Future<void> sobrescribir(String ruta, String id) => _canal.invokeMethod('sobrescribir', {'ruta': ruta, 'id': id});

  @override
  Future<void> borrar(String id) => _canal.invokeMethod('borrar', {'id': id});

  @override
  Future<Elemento?> elegirDestino(String nombre, {String? desde}) async =>
      (await _elegir('elegirDestino', {'nombre': nombre, 'id': desde}))?.firstOrNull;

  @override
  Future<List<Elemento>> listar(String carpeta) async => await _elegir('listar', {'id': carpeta}) ?? const [];

  @override
  Future<String> preparar(String id) async => (await _canal.invokeMethod<String>('preparar', {'id': id}))!;

  @override
  Future<bool> existe(String id) async => await _canal.invokeMethod<bool>('existe', {'id': id}) ?? false;

  @override
  Future<List<String>> prepararVarios(List<String> ids) async =>
      await _canal.invokeListMethod<String>('prepararVarios', {'ids': ids}) ?? const [];

  @override
  bool get puedeCompartir => true;
  @override
  Future<void> enviar(List<String> rutas) => _canal.invokeMethod('enviar', {'rutas': rutas});
  @override
  Future<void> enviarTexto(String texto, String titulo) => _canal.invokeMethod('enviarTexto', {'texto': texto, 'titulo': titulo});

  @override
  Future<Elemento> renombrar(String id, String nombre) async =>
      _elemento((await _canal.invokeMapMethod<Object?, Object?>('renombrar', {'id': id, 'nombre': nombre}))!);

  static const _impresora = MethodChannel('totalatril/imprimir');
  @override
  bool get puedeImprimir => true;
  @override
  Future<bool> imprimir(Trabajo t, Future<(String, int)> Function(Size) componer) async {
    _impresora.setMethodCallHandler((l) async {
      if (l.method != 'componer') throw MissingPluginException();
      final (ruta, caras) = await componer(Size((l.arguments as Map)['ancho'] as double, (l.arguments as Map)['alto'] as double));
      return {'ruta': ruta, 'caras': caras};
    });
    try {
      return await _impresora.invokeMethod<bool>('imprimir', {
            'ruta': t.ruta,
            'nombre': t.nombre,
            'caras': t.caras,
            'papel': t.papel,
            'ancho': t.hoja.width,
            'alto': t.hoja.height,
            'color': t.color,
            'doble': t.doble,
            'corto': t.corto,
          }) ??
          false;
    } finally {
      _impresora.setMethodCallHandler(null);
    }
  }

  @override
  bool get puedeEditar => true;
  @override
  Future<bool> editar(String id) async => await _canal.invokeMethod<bool>('editar', {'id': id}) ?? false;

  @override
  bool puedeVerCarpeta(String id) => id.startsWith('content://com.android.externalstorage.documents/');
  @override
  Future<void> verCarpeta(String id) => _canal.invokeMethod('verCarpeta', {'id': id});

  @override
  Future<void> soltar(String id) => _canal.invokeMethod('soltar', {'id': id});

  @override
  Future<void> expulsar() => _canal.invokeMethod('expulsar');

  @override
  bool get puedeBluetooth => true;
  @override
  Future<void> bluetooth() => _canal.invokeMethod('bluetooth');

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
  Future<List<Elemento>?> elegirArchivos({String? desde, bool imagenes = false}) async {
    final f = await openFiles(
      acceptedTypeGroups: [
        imagenes
            ? const XTypeGroup(label: 'Fotos', extensions: ['jpg', 'jpeg', 'png', 'webp', 'bmp'])
            : const XTypeGroup(label: 'Partituras y letras (PDF, imágenes, Word y texto)', extensions: extensionesPartitura),
      ],
      initialDirectory: desde == null ? null : File(desde).parent.path,
    );
    return f.isEmpty ? null : [for (final x in f) Elemento(x.path, nombreDe(x.path))];
  }

  @override
  Future<Elemento?> elegirCarpeta({String? desde, Unidad? unidad, bool escribir = false}) async {
    final r = await getDirectoryPath(initialDirectory: desde);
    return r == null ? null : Elemento(r, nombreDe(r), carpeta: true);
  }

  static String unir(String a, String b) => RegExp(r'[/\\]$').hasMatch(a) ? '$a$b' : '$a${Platform.pathSeparator}$b';

  @override
  Future<String> crearCarpeta(String donde, String nombre) async => (await Directory(unir(donde, nombre)).create()).path;

  @override
  Future<Elemento> guardarEn(String ruta, String carpeta, String nombre) async {
    final p = nombre.lastIndexOf('.'), base = nombre.substring(0, p), ext = nombre.substring(p);
    var n = nombre;
    for (var i = 2; await FileSystemEntity.type(unir(carpeta, n)) != FileSystemEntityType.notFound; i++) {
      n = '$base ($i)$ext';
    }
    await sobrescribir(ruta, unir(carpeta, n));
    return Elemento(unir(carpeta, n), n);
  }

  /// Primero entero al lado y luego se cambia por el otro: si se corta a medias, queda el anterior.
  @override
  Future<void> sobrescribir(String ruta, String id) async {
    final t = File('$id.nuevo');
    try {
      await t.writeAsBytes(await File(ruta).readAsBytes(), flush: true);
      await t.rename(id);
    } catch (_) {
      if (await t.exists()) await t.delete();
      rethrow;
    }
  }

  @override
  Future<void> borrar(String id) => File(id).delete();

  @override
  Future<Elemento?> elegirDestino(String nombre, {String? desde}) async {
    final l = await getSaveLocation(
      suggestedName: nombre,
      initialDirectory: desde,
      acceptedTypeGroups: const [XTypeGroup(label: 'PDF', extensions: ['pdf'])],
    );
    if (l == null) return null;
    final r = l.path;
    if (r.toLowerCase().endsWith('.pdf')) return Elemento(r, nombreDe(r));
    if (await File('$r.pdf').exists()) throw FormatException('Ya hay un archivo «${nombreDe(r)}.pdf» en esa carpeta.');
    return Elemento('$r.pdf', '${nombreDe(r)}.pdf');
  }

  @override
  Future<Elemento> renombrar(String id, String nombre) async {
    final r = unir(File(id).parent.path, nombre);
    // «vals» y «Vals» son el mismo en Windows.
    if (r.toLowerCase() != id.toLowerCase() && await FileSystemEntity.type(r) != FileSystemEntityType.notFound) {
      throw FormatException('Ya hay un archivo «$nombre» en esa carpeta.');
    }
    await File(id).rename(r);
    return Elemento(r, nombre);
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
  Future<Elemento?> elegirCopia() async {
    final f = await openFile(acceptedTypeGroups: [const XTypeGroup(label: 'Copias de TotalAtril', extensions: ['totalatril'])]);
    return f == null ? null : Elemento(f.path, f.name);
  }

  @override
  Future<String> preparar(String id) async => id;

  @override
  bool get puedeEditar => Platform.isWindows;
  @override
  Future<bool> editar(String id) async {
    await Process.start('explorer.exe', [id.replaceAll('/', r'\')], mode: ProcessStartMode.detached);
    return true;
  }

  @override
  bool puedeVerCarpeta(String id) => Platform.isWindows;
  @override
  Future<void> verCarpeta(String id) async =>
      Process.start('explorer.exe', ['/select,${id.replaceAll('/', r'\')}'], mode: ProcessStartMode.detached);

  @override
  Future<bool> existe(String id) async => await FileSystemEntity.type(id) != FileSystemEntityType.notFound;
}

/// Las que han mandado otras aplicaciones: una copia en la memoria de la nuestra.
const _recibidas = 'es.k4rnyx.totalatril.recibidas';

/// Si [id] viene de Drive, Dropbox u otra nube, y no de la memoria del aparato.
bool esNube(String id) => id.startsWith('content:') && !Uri.parse(id).authority.startsWith('com.android.') && !const ['media', _recibidas].contains(Uri.parse(id).authority);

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
  if (a == _recibidas) return 'Recibidas de otras aplicaciones';
  return 'Otra aplicación';
}

/// En Android, el mismo archivo tiene direcciones distintas según se haya elegido suelto o desde una carpeta.
bool mismoArchivo(String a, String b) {
  if (a == b) return true;
  final ca = a.startsWith('content:'), cb = b.startsWith('content:');
  if (ca != cb) return false;
  if (!ca) return Platform.isWindows && a.replaceAll('/', r'\').toLowerCase() == b.replaceAll('/', r'\').toLowerCase();
  final x = Uri.parse(a), y = Uri.parse(b);
  return x.authority == y.authority && x.pathSegments.last == y.pathSegments.last;
}

/// La dirección que le queda a [suya], otra forma de llegar al archivo [antes], ahora que es [ahora].
String trasRenombrar(String suya, String antes, String ahora) {
  if (suya == antes || !suya.startsWith('content:') || Uri.parse(suya).pathSegments.first != 'tree') return ahora;
  return '${suya.substring(0, suya.lastIndexOf('/') + 1)}${Uri.encodeComponent(Uri.parse(ahora).pathSegments.last)}';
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
