// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'ajustes.dart';
import 'coleccion.dart';

/// Cuántas cifras lleva el número, como poco.
enum Numeracion {
  dos('01', 2),
  tres('001', 3),
  cuatro('0001', 4);

  const Numeracion(this.nombre, this.cifras);
  final String nombre;
  final int cifras;
}

/// Lo que se pone donde había un espacio.
enum Espacios {
  guion('Con guiones', '-', '-'),
  bajo('Con guion bajo', '_', '_'),
  juntas('Todo junto', '', '-'),
  igual('Con espacios', ' ', ' - ');

  const Espacios(this.nombre, this.entre, this.trasNumero);
  final String nombre, entre, trasNumero;
}

enum Mayusculas {
  palabras('Cada Palabra'),
  primera('Solo la primera'),
  igual('Como están');

  const Mayusculas(this.nombre);
  final String nombre;

  static String _alta(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  /// Solo sube letras: lo que ya va en mayúsculas (BWV, SATB) se queda.
  String poner(String s) => switch (this) {
        palabras => s.replaceAllMapped(RegExp(r'(^|[\s\-–_(\[«"¡¿])(\p{Ll})', unicode: true), (m) => '${m[1]}${m[2]!.toUpperCase()}'),
        primera => _alta(s),
        igual => s,
      };
}

/// También los de esta aplicación sin espacios: «01-Vals», «02B_Jota».
final _numero = RegExp(r'^(\d{4}[A-Z]|\d{1,3}[A-Z]?)(\s*[-–_)]+\s*|\.\s+)(?=\S)');

/// Sin el número de orden que lleve delante: «0003A - Vals», «03. Vals».
String sinNumero(String s) => s.replaceFirst(_numero, '');

/// (nombre, extensión con su punto)
(String, String) partir(String n) {
  final i = n.lastIndexOf('.');
  return i > 0 && n.length - i <= 7 ? (n.substring(0, i), n.substring(i)) : (n, '');
}

/// Lo que admiten Windows, Android y las tarjetas de memoria.
String nombreValido(String s) => s
    .replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1f]'), '-')
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceFirst(RegExp(r'[. ]+$'), '')
    .trim();


const _de = 'áàäâãåāéèëêēíìïîīóòöôõōúùüûūýÿñçÁÀÄÂÃÅĀÉÈËÊĒÍÌÏÎĪÓÒÖÔÕŌÚÙÜÛŪÝÑÇ', _a = 'aaaaaaaeeeeeiiiiioooooouuuuuyyncAAAAAAAEEEEEIIIIIOOOOOOUUUUUYNC';

/// Sin tildes, sin ñ y sin signos: solo letras, números, guiones y espacios.
String sinSignos(String s) {
  // Algunos móviles y Mac guardan la tilde como un signo aparte.
  final b = StringBuffer();
  for (final c in s.replaceAll(RegExp(r'[\u0300-\u036f]'), '').split('')) {
    final i = _de.indexOf(c);
    b.write(i < 0 ? c : _a[i]);
  }
  return b.toString().replaceAll(RegExp(r"['’´`ºª°]"), '').replaceAll(RegExp(r'[^\p{L}\p{N}\-_ ]', unicode: true), ' ').trim();
}

/// Cómo se numeran los archivos de una colección y cómo queda su nombre.
class ComoNumerar {
  const ComoNumerar({
    this.cifras = Numeracion.dos,
    this.letra = false,
    this.mayusculas = Mayusculas.palabras,
    this.espacios = Espacios.igual,
    this.sencillo = true,
    this.quitar = true,
  });
  final Numeracion cifras;

  /// Una A detrás de todos los números: deja sitio para una 01B.
  final bool letra;
  final Mayusculas mayusculas;
  final Espacios espacios;

  /// Sin tildes, ñ ni signos.
  final bool sencillo;

  /// Quita antes el número que ya lleve.
  final bool quitar;

  ComoNumerar con({Numeracion? cifras, bool? letra, Mayusculas? mayusculas, Espacios? espacios, bool? sencillo, bool? quitar}) => ComoNumerar(
      cifras: cifras ?? this.cifras,
      letra: letra ?? this.letra,
      mayusculas: mayusculas ?? this.mayusculas,
      espacios: espacios ?? this.espacios,
      sencillo: sencillo ?? this.sencillo,
      quitar: quitar ?? this.quitar);

  static ComoNumerar leer(Object? j) => j is! Map
      ? const ComoNumerar()
      : ComoNumerar(
          cifras: Numeracion.values.asNameMap()[j['cifras']] ?? Numeracion.dos,
          letra: j['letra'] == true,
          mayusculas: Mayusculas.values.asNameMap()[j['mayusculas']] ?? Mayusculas.palabras,
          espacios: Espacios.values.asNameMap()[j['espacios']] ?? Espacios.igual,
          sencillo: j['sencillo'] != false,
          quitar: j['quitar'] != false);
  Map<String, Object?> get json => {
        'cifras': cifras.name, 'letra': letra, 'mayusculas': mayusculas.name, 'espacios': espacios.name, 'sencillo': sencillo, 'quitar': quitar, //
      };

  /// Con el número delante. [base], sin la extensión.
  String nombre(String numero, String base) {
    var x = quitar ? sinNumero(base) : base;
    x = mayusculas.poner(x);
    if (sencillo) x = sinSignos(x);
    x = nombreValido(x);
    if (espacios != Espacios.igual) {
      final e = espacios.entre;
      // «Vals - En re» no puede quedar «Vals---En-Re».
      x = x.replaceAll(RegExp(r'\s*[-_]\s+|\s+[-_]\s*'), espacios == Espacios.juntas ? '-' : ' ').replaceAll(RegExp(r'\s+'), e);
    } else {
      // «Vals_de-ana» lleva espacios; los de «Vals - En re» y «1-2» se quedan.
      x = x.replaceAll('_', ' ').replaceAll(RegExp(r'(?<=[^\s\d])-(?=\S)|(?<=\S)-(?=[^\s\d])'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    }
    return '$numero${espacios.trasNumero}$x';
  }
}

/// El número de cada pieza, por su orden: «1», «2», «2B»… Las que son otra versión de la anterior llevan su número y la letra siguiente,
/// salvo que a alguna se le haya puesto otra, o ninguna.
List<(int, String)> puestos(List<Pieza> l, {bool letra = false}) {
  final out = <(int, String)>[];
  var n = 0, v = 0; // v: la letra que toca
  for (final (i, p) in l.indexed) {
    if (p.version && i > 0) {
      v++;
    } else {
      n++;
      v = 0;
    }
    final sigue = i + 1 < l.length && l[i + 1].version;
    switch (p.letra) {
      case null:
        out.add((n, v > 0 || sigue || letra || (p.version && i > 0) ? String.fromCharCode(65 + (v > 25 ? 25 : v)) : ''));
      case '':
        out.add((n, ''));
        v--; // esa letra queda para la siguiente
      case final x:
        out.add((n, x));
        v = x.codeUnitAt(0) - 65;
    }
  }
  return out;
}

/// Un archivo de la colección y cómo se va a llamar.
class Cambio {
  Cambio(this.id, this.antes, this.despues, {this.pega});
  final String id, antes, despues;

  /// Por qué no se le cambia.
  final String? pega;
  bool get cambia => pega == null && antes != despues;
}

/// Cómo quedan sin el número que llevan delante, o con el nombre que tenía cada uno al principio: [original] lo da, si se sabe.
List<Cambio> desnumerar(Coleccion c, {String? Function(Reciente)? original}) {
  final vistas = <String>{};
  return [
    for (final p in c.piezas)
      if (vistas.add(p.partitura.clave))
        if (p.partitura case final r)
          if (r.ids.length > 1)
            Cambio(r.ids.first, r.nombre, r.nombre, pega: 'Son varias fotos: no se le cambia')
          else if (original != null)
            Cambio(r.ids.first, r.nombre, original(r) ?? r.nombre)
          else if (partir(r.nombre) case (final base, final ext))
            Cambio(r.ids.first, r.nombre, '${sinNumero(base)}$ext'),
  ];
}

/// Los nombres nuevos, por el orden de la colección. Una pieza repetida lleva el número de la primera vez.
List<Cambio> numerar(Coleccion c, ComoNumerar como) {
  final vistas = <String>{}, l = [for (final p in c.piezas) if (vistas.add(p.partitura.clave)) p], n = puestos(l, letra: como.letra);
  final cifras = n.isEmpty || '${n.last.$1}'.length < como.cifras.cifras ? como.cifras.cifras : '${n.last.$1}'.length;
  return [
    for (final (i, p) in l.indexed)
      if (p.partitura case final r)
        if (partir(r.nombre) case (final base, final ext))
          r.ids.length > 1
              ? Cambio(r.ids.first, r.nombre, r.nombre, pega: 'Son varias fotos: no se le cambia')
              : Cambio(r.ids.first, r.nombre, '${como.nombre('${'${n[i].$1}'.padLeft(cifras, '0')}${n[i].$2}', base)}$ext'),
  ];
}
