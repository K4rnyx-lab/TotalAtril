// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:xml/xml.dart';

import 'escrito.dart';

/// Los archivos de dentro de un ZIP que hacen falta.
class Zip {
  Zip(this._b) {
    final d = ByteData.sublistView(_b);
    var fin = _b.length - 22;
    while (fin >= 0 && d.getUint32(fin, Endian.little) != 0x06054b50) {
      fin--;
    }
    if (fin < 0) throw const FormatException('El documento está dañado o incompleto.');
    var p = d.getUint32(fin + 16, Endian.little);
    for (var n = d.getUint16(fin + 10, Endian.little); n > 0; n--) {
      if (d.getUint32(p, Endian.little) != 0x02014b50) break;
      final largo = d.getUint16(p + 28, Endian.little);
      _sitios[utf8.decode(_b.sublist(p + 46, p + 46 + largo), allowMalformed: true).replaceAll(r'\', '/')] = (
        d.getUint16(p + 10, Endian.little), d.getUint32(p + 20, Endian.little), d.getUint32(p + 24, Endian.little), d.getUint32(p + 42, Endian.little), //
      );
      p += 46 + largo + d.getUint16(p + 30, Endian.little) + d.getUint16(p + 32, Endian.little);
    }
  }

  final Uint8List _b;
  final _sitios = <String, (int, int, int, int)>{};

  /// Más que esto no es una letra de canción: sería un archivo hecho para bloquear el aparato.
  static const _tope = 200 << 20;

  bool tiene(String n) => _sitios.containsKey(n);

  Uint8List? leer(String n) {
    final s = _sitios[n];
    if (s == null) return null;
    final (metodo, comprimido, entero, donde) = s;
    if (entero > _tope) throw const FormatException('El documento es demasiado grande.');
    final d = ByteData.sublistView(_b);
    final p = donde + 30 + d.getUint16(donde + 26, Endian.little) + d.getUint16(donde + 28, Endian.little);
    final c = Uint8List.sublistView(_b, p, p + comprimido);
    return metodo == 0 ? c : Uint8List.fromList(ZLibDecoder(raw: true).convert(c));
  }
}

/// Lee un documento de Word (.docx).
Escrito leerDocx(Uint8List b) {
  try {
    return _Docx(Zip(b)).leer();
  } on RangeError {
    throw const FormatException('El documento está dañado o incompleto.');
  } on XmlException {
    throw const FormatException('El documento está dañado o incompleto.');
  }
}

extension on XmlElement {
  /// Los hijos y los atributos, sin mirar el prefijo.
  XmlElement? hijo(String n) {
    for (final e in childElements) {
      if (e.localName == n) return e;
    }
    return null;
  }

  Iterable<XmlElement> hijos(String n) => childElements.where((e) => e.localName == n);
  String? at(String n) {
    for (final a in attributes) {
      if (a.localName == n) return a.value;
    }
    return null;
  }

  String? val(String n) => hijo(n)?.at('val');
  Iterable<XmlElement> dentro(String n) => descendantElements.where((e) => e.localName == n);
}

/// Un sí o no de Word: puesto sin valor es sí.
bool? _si(XmlElement? p, String n) {
  final e = p?.hijo(n);
  if (e == null) return null;
  return !const ['0', 'false', 'off', 'none'].contains(e.at('val'));
}

double? _puntos(String? twips) {
  final v = double.tryParse(twips ?? '');
  return v == null ? null : v / 20;
}

int? _color(String? c) => c == null || c.length != 6 ? null : int.tryParse(c, radix: 16);

const _marcados = {
  'yellow': 0xffff00, 'green': 0x00ff00, 'cyan': 0x00ffff, 'magenta': 0xff00ff, 'blue': 0x0000ff, 'red': 0xff0000, 'darkBlue': 0x000080, //
  'darkCyan': 0x008080, 'darkGreen': 0x008000, 'darkMagenta': 0x800080, 'darkRed': 0x800000, 'darkYellow': 0x808000, 'darkGray': 0x808080,
  'lightGray': 0xc0c0c0, 'black': 0,
};

/// Lo que dicen los estilos y el propio párrafo se va poniendo encima.
class _R {
  String? fuente;
  double tamano = 10;
  bool negrita = false, cursiva = false, subrayado = false, tachado = false, mayusculas = false, oculto = false;
  int color = 0, sube = 0;
  int? fondo;

  _R();
  _R.de(_R o)
      : fuente = o.fuente, tamano = o.tamano, negrita = o.negrita, cursiva = o.cursiva, subrayado = o.subrayado, tachado = o.tachado,
        mayusculas = o.mayusculas, oculto = o.oculto, color = o.color, sube = o.sube, fondo = o.fondo;

  void poner(XmlElement? p, Map<String, String> tema) {
    if (p == null) return;
    if (p.hijo('rFonts') case final f?) {
      final t = f.at('asciiTheme') ?? f.at('hAnsiTheme');
      fuente = (t == null ? null : tema[t.startsWith('major') ? 'major' : 'minor']) ?? f.at('ascii') ?? f.at('hAnsi') ?? fuente;
    }
    if (double.tryParse(p.val('sz') ?? '') case final t? when t > 0) tamano = t / 2;
    negrita = _si(p, 'b') ?? negrita;
    cursiva = _si(p, 'i') ?? cursiva;
    subrayado = _si(p, 'u') ?? subrayado;
    tachado = _si(p, 'strike') ?? _si(p, 'dstrike') ?? tachado;
    mayusculas = _si(p, 'caps') ?? _si(p, 'smallCaps') ?? mayusculas;
    oculto = _si(p, 'vanish') ?? oculto;
    if (p.val('color') case final c?) color = _color(c) ?? 0;
    if (p.val('vertAlign') case final v?) sube = v == 'superscript' ? 1 : v == 'subscript' ? -1 : 0;
    if (p.hijo('shd')?.at('fill') case final c?) fondo = _color(c);
    if (p.val('highlight') case final c?) fondo = _marcados[c];
  }

  Estilo get estilo => Estilo(
      fuente: fuenteParecida(fuente), tamano: tamano, negrita: negrita, cursiva: cursiva, subrayado: subrayado, tachado: tachado,
      color: color, fondo: fondo, sube: sube);
}

class _P {
  Alineacion alineacion = Alineacion.izquierda;
  double izquierda = 0, derecha = 0, primera = 0, antes = 0, despues = 0, interlineado = 1, exacto = 0, minimo = 0;
  Map<double, Alineacion> paradas = {};
  bool saltoAntes = false, conSiguiente = false, juntoAIguales = false, sinSueltos = true;
  String? lista;
  int nivel = 0;

  _P();
  _P.de(_P o)
      : alineacion = o.alineacion, izquierda = o.izquierda, derecha = o.derecha, primera = o.primera, antes = o.antes, despues = o.despues,
        interlineado = o.interlineado, exacto = o.exacto, minimo = o.minimo, paradas = {...o.paradas}, saltoAntes = o.saltoAntes,
        conSiguiente = o.conSiguiente, sinSueltos = o.sinSueltos, juntoAIguales = o.juntoAIguales, lista = o.lista, nivel = o.nivel;

  static Alineacion _al(String? v) => switch (v) {
        'center' => Alineacion.centro,
        'right' || 'end' || 'decimal' => Alineacion.derecha,
        'both' || 'distribute' => Alineacion.justificado,
        _ => Alineacion.izquierda,
      };

  void poner(XmlElement? p) {
    if (p == null) return;
    if (p.val('jc') case final v?) alineacion = _al(v);
    if (p.hijo('ind') case final i?) {
      izquierda = _puntos(i.at('left') ?? i.at('start')) ?? izquierda;
      derecha = _puntos(i.at('right') ?? i.at('end')) ?? derecha;
      if (_puntos(i.at('hanging')) case final v?) {
        primera = -v;
      } else {
        primera = _puntos(i.at('firstLine')) ?? primera;
      }
    }
    if (p.hijo('spacing') case final s?) {
      antes = s.at('beforeAutospacing') == '1' ? 14 : _puntos(s.at('before')) ?? antes;
      despues = s.at('afterAutospacing') == '1' ? 14 : _puntos(s.at('after')) ?? despues;
      if (double.tryParse(s.at('line') ?? '') case final v?) {
        final regla = s.at('lineRule'), fija = regla == 'exact' || regla == 'atLeast';
        interlineado = fija ? 1 : v / 240;
        exacto = regla == 'exact' ? v / 20 : 0;
        minimo = regla == 'atLeast' ? v / 20 : 0;
      }
    }
    for (final t in p.hijo('tabs')?.hijos('tab') ?? const <XmlElement>[]) {
      final x = _puntos(t.at('pos')), v = t.at('val');
      if (x == null || v == 'bar') continue;
      v == 'clear' ? paradas.remove(x) : paradas[x] = _al(v);
    }
    saltoAntes = _si(p, 'pageBreakBefore') ?? saltoAntes;
    conSiguiente = _si(p, 'keepNext') ?? conSiguiente;
    sinSueltos = _si(p, 'widowControl') ?? sinSueltos;
    juntoAIguales = _si(p, 'contextualSpacing') ?? juntoAIguales;
    if (p.hijo('numPr') case final n?) {
      lista = n.val('numId') ?? lista;
      nivel = int.tryParse(n.val('ilvl') ?? '') ?? nivel;
    }
  }

  Formato formato(String estilo) => Formato(
      alineacion: alineacion, izquierda: izquierda, derecha: derecha, primera: primera, antes: antes, despues: despues,
      interlineado: interlineado, exacto: exacto, minimo: minimo, saltoAntes: saltoAntes, conSiguiente: conSiguiente, sinSueltos: sinSueltos,
      juntoAIguales: juntoAIguales, estilo: estilo,
      paradas: [for (final MapEntry(:key, :value) in paradas.entries) (key, value)]..sort((a, b) => a.$1.compareTo(b.$1)));
}

class _Docx {
  _Docx(this._zip);
  final Zip _zip;
  final _tema = <String, String>{};
  final _estilos = <String, XmlElement>{};
  final _baseR = _R();
  final _baseP = _P();
  String? _normal;
  final _niveles = <String, Map<int, XmlElement>>{}, _empieza = <String, Map<int, int>>{};
  final _cuentas = <String, List<int?>>{};
  final _imagenes = <String, Uint8List>{};
  Map<String, String> _enlaces = {};

  XmlElement? _xml(String n) {
    final b = _zip.leer(n);
    return b == null ? null : XmlDocument.parse(utf8.decode(b, allowMalformed: true).replaceFirst('\ufeff', '')).rootElement;
  }

  Map<String, String> _relaciones(String de) {
    final i = de.lastIndexOf('/'), carpeta = de.substring(0, i + 1);
    return {
      for (final r in _xml('${carpeta}_rels/${de.substring(i + 1)}.rels')?.hijos('Relationship') ?? const <XmlElement>[])
        if (r.at('TargetMode') != 'External')
          r.at('Id') ?? '': (r.at('Target') ?? '').startsWith('/')
              ? r.at('Target')!.substring(1)
              : Uri.parse('$carpeta${r.at('Target')}').normalizePath().path,
    };
  }

  Escrito leer() {
    final principal = _relaciones('/').values.where((x) => x.endsWith('document.xml')).firstOrNull ?? 'word/document.xml';
    final cuerpo = _xml(principal)?.hijo('body');
    if (cuerpo == null) throw const FormatException('No es un documento de Word.');
    final carpeta = principal.substring(0, principal.lastIndexOf('/') + 1);
    final fuentes = _xml('${carpeta}theme/theme1.xml')?.dentro('fontScheme').firstOrNull;
    for (final q in ['major', 'minor']) {
      if (fuentes?.hijo('${q}Font')?.hijo('latin')?.at('typeface') case final f?) _tema[q] = f;
    }
    final estilos = _xml('${carpeta}styles.xml'), defecto = estilos?.hijo('docDefaults');
    _baseR.poner(defecto?.hijo('rPrDefault')?.hijo('rPr'), _tema);
    _baseP.poner(defecto?.hijo('pPrDefault')?.hijo('pPr'));
    for (final e in estilos?.hijos('style') ?? const <XmlElement>[]) {
      final id = e.at('styleId') ?? '';
      _estilos[id] = e;
      if (e.at('type') == 'paragraph' && const ['1', 'true'].contains(e.at('default'))) _normal = id;
    }
    _leerListas(_xml('${carpeta}numbering.xml'));
    final enlaces = _enlaces = _relaciones(principal);

    final secciones = <Seccion>[];
    var bloques = <Bloque>[];
    void cerrar(XmlElement? s) {
      final x = _seccion(s, carpeta, secciones.lastOrNull)..bloques = bloques;
      _enlaces = enlaces;
      secciones.add(x);
      bloques = [];
    }

    void recorrer(XmlElement p) {
      for (final e in p.childElements) {
        if (e.localName == 'sdt') {
          if (e.hijo('sdtContent') case final c?) recorrer(c);
        } else if (e.localName == 'sectPr') {
          cerrar(e);
        } else {
          bloques.addAll(_bloque(e));
          if (e.localName == 'p') {
            if (e.hijo('pPr')?.hijo('sectPr') case final s?) cerrar(s);
          }
        }
      }
    }

    recorrer(cuerpo);
    if (bloques.isNotEmpty || secciones.isEmpty) cerrar(null);
    return Escrito(secciones,
        imagenes: _imagenes, tabulador: _puntos(_xml('${carpeta}settings.xml')?.val('defaultTabStop')) ?? 36);
  }

  Seccion _seccion(XmlElement? s, String carpeta, Seccion? antes) {
    final r = Seccion();
    if (s == null) return r;
    final z = s.hijo('pgSz'), m = s.hijo('pgMar'), c = s.hijo('cols');
    r
      ..ancho = _puntos(z?.at('w')) ?? r.ancho
      ..alto = _puntos(z?.at('h')) ?? r.alto
      ..izquierda = (_puntos(m?.at('left')) ?? r.izquierda) + (_puntos(m?.at('gutter')) ?? 0)
      ..derecha = _puntos(m?.at('right')) ?? r.derecha
      ..arriba = (_puntos(m?.at('top')) ?? r.arriba).abs()
      ..abajo = (_puntos(m?.at('bottom')) ?? r.abajo).abs()
      ..cabecera = _puntos(m?.at('header')) ?? r.cabecera
      ..pie = _puntos(m?.at('footer')) ?? r.pie
      ..columnas = (int.tryParse(c?.at('num') ?? '') ?? 1).clamp(1, 8)
      ..espacio = _puntos(c?.at('space')) ?? r.espacio
      ..seguida = s.val('type') == 'continuous';
    List<Bloque>? parte(String que, String tipo) {
      for (final x in s.hijos('${que}Reference')) {
        final ruta = _enlacesDe(x.at('id'));
        if ((x.at('type') ?? 'default') != tipo || ruta == null) continue;
        final e = _xml(ruta);
        if (e == null) return null;
        final fuera = _enlaces;
        _enlaces = _relaciones(ruta);
        final l = [for (final y in e.childElements) ..._bloque(y)];
        _enlaces = fuera;
        // Un párrafo vacío no es nada.
        return l.every((b) => b is Parrafo && b.piezas.isEmpty) ? const [] : l;
      }
      return null;
    }

    // Lo que no se dice es como en la sección anterior.
    r
      ..arribaTodas = parte('header', 'default') ?? antes?.arribaTodas ?? const []
      ..abajoTodas = parte('footer', 'default') ?? antes?.abajoTodas ?? const [];
    if (_si(s, 'titlePg') ?? false) {
      r
        ..arribaPrimera = parte('header', 'first') ?? const []
        ..abajoPrimera = parte('footer', 'first') ?? const [];
    }
    return r;
  }

  String? _enlacesDe(String? id) => id == null ? null : _enlaces[id];

  // ---- Listas ---------------------------------------------------------------

  void _leerListas(XmlElement? n) {
    if (n == null) return;
    final modelos = <String, Map<int, XmlElement>>{
      for (final a in n.hijos('abstractNum'))
        a.at('abstractNumId') ?? '': {for (final l in a.hijos('lvl')) int.tryParse(l.at('ilvl') ?? '') ?? 0: l},
    };
    for (final x in n.hijos('num')) {
      final id = x.at('numId') ?? '';
      _niveles[id] = {...?modelos[x.val('abstractNumId')]};
      for (final o in x.hijos('lvlOverride')) {
        final i = int.tryParse(o.at('ilvl') ?? '') ?? 0;
        if (o.hijo('lvl') case final l?) _niveles[id]![i] = l;
        if (int.tryParse(o.val('startOverride') ?? '') case final e?) (_empieza[id] ??= {})[i] = e;
      }
    }
  }

  static String _cifra(int n, String? f) {
    String letras(int n) => n <= 0 ? '' : String.fromCharCode(97 + (n - 1) % 26) * ((n - 1) ~/ 26 + 1);
    String romano(int n) {
      final b = StringBuffer();
      var x = n;
      for (final (v, s) in const [
        (1000, 'm'), (900, 'cm'), (500, 'd'), (400, 'cd'), (100, 'c'), (90, 'xc'), (50, 'l'), (40, 'xl'), (10, 'x'), (9, 'ix'), (5, 'v'), (4, 'iv'), (1, 'i'), //
      ]) {
        while (x >= v) {
          b.write(s);
          x -= v;
        }
      }
      return b.toString();
    }

    return switch (f) {
      'lowerLetter' => letras(n),
      'upperLetter' => letras(n).toUpperCase(),
      'lowerRoman' => romano(n),
      'upperRoman' => romano(n).toUpperCase(),
      'none' => '',
      'decimalZero' => '$n'.padLeft(2, '0'),
      _ => '$n',
    };
  }

  String _numero(String lista, int nivel, XmlElement l) {
    final f = l.val('numFmt'), t = l.val('lvlText') ?? '';
    // Las viñetas de Symbol y Wingdings no son letras.
    if (f == 'bullet') return t.isEmpty || t.runes.first >= 0xe000 ? '•' : t == 'o' ? '○' : t;
    final c = _cuentas[lista] ??= List.filled(10, null);
    int desde(int i) => _empieza[lista]?[i] ?? int.tryParse(_niveles[lista]?[i]?.val('start') ?? '') ?? 1;
    c[nivel] = (c[nivel] ?? desde(nivel) - 1) + 1;
    for (var i = nivel + 1; i < c.length; i++) {
      c[i] = null;
    }
    return t.replaceAllMapped(RegExp('%([1-9])'), (m) {
      final i = int.parse(m[1]!) - 1;
      return _cifra(c[i] ?? desde(i), _niveles[lista]?[i]?.val('numFmt'));
    });
  }

  // ---- Párrafos y tablas ----------------------------------------------------

  /// Del más general al más concreto.
  List<XmlElement> _cadena(String? id) {
    final l = <XmlElement>[];
    for (var e = _estilos[id]; e != null && l.length < 20 && !l.contains(e); e = _estilos[e.val('basedOn')]) {
      l.insert(0, e);
    }
    return l;
  }

  List<Bloque> _bloque(XmlElement e) => switch (e.localName) {
        'p' => _parrafo(e),
        'tbl' => [_tabla(e)],
        'sdt' => [for (final x in e.hijo('sdtContent')?.childElements ?? const <XmlElement>[]) ..._bloque(x)],
        _ => const [],
      };

  List<Bloque> _parrafo(XmlElement e) {
    final p = _P.de(_baseP), r = _R.de(_baseR), pp = e.hijo('pPr');
    final id = pp?.val('pStyle') ?? _normal ?? '', cadena = _cadena(id);
    for (final s in [..._deTabla, ...cadena]) {
      p.poner(s.hijo('pPr'));
      r.poner(s.hijo('rPr'), _tema);
    }
    // La sangría de la lista vale menos que la del párrafo y más que la del estilo.
    final propio = _P.de(p)..poner(pp);
    final nivel = propio.lista == '0' ? null : _niveles[propio.lista]?[propio.nivel];
    if (nivel != null) p.poner(nivel.hijo('pPr'));
    p.poner(pp);
    Texto? vineta;
    if (nivel != null) {
      final rv = _R.de(r)..poner(pp?.hijo('rPr'), _tema)..poner(nivel.hijo('rPr'), _tema);
      final t = _numero(propio.lista!, propio.nivel, nivel);
      if (rv.fuente case final f? when RegExp('symbol|wingdings', caseSensitive: false).hasMatch(f)) rv.fuente = null;
      if (t.isNotEmpty) vineta = Texto(t, rv.estilo);
    }
    final l = _Lector(this, r)..recorrer(e);
    final marca = _R.de(r)..poner(pp?.hijo('rPr'), _tema);
    // Las partes de las listas y del texto: si el párrafo solo lleva un cuadro de texto, no ocupa.
    return [
      if (l.piezas.isNotEmpty || l.cuadros.isEmpty) Parrafo(l.piezas, formato: p.formato(id), base: marca.estilo, vineta: vineta),
      ...l.cuadros,
    ];
  }

  /// El estilo de la tabla en la que se está, que vale menos que el del párrafo.
  List<XmlElement> _deTabla = const [];

  Tabla _tabla(XmlElement t) {
    final fuera = _deTabla;
    _deTabla = _cadena(t.hijo('tblPr')?.val('tblStyle'));
    try {
      return _hacerTabla(t);
    } finally {
      _deTabla = fuera;
    }
  }

  Tabla _hacerTabla(XmlElement t) {
    final pr = t.hijo('tblPr');
    bool lineas(XmlElement? b) =>
        b != null && b.childElements.any((x) => !const ['nil', 'none', null].contains(x.at('val')));
    final conBorde = lineas(pr?.hijo('tblBorders')) ||
        pr?.hijo('tblBorders') == null && _cadena(pr?.val('tblStyle')).any((s) => lineas(s.hijo('tblPr')?.hijo('tblBorders')));
    final rejilla = [for (final c in t.hijo('tblGrid')?.hijos('gridCol') ?? const <XmlElement>[]) _puntos(c.at('w')) ?? 72.0];
    final filas = <List<Celda>>[];
    for (final f in t.dentro('tr').where((f) => f.ancestorElements.firstWhere((a) => a.localName == 'tbl') == t)) {
      final celdas = <Celda>[];
      var k = int.tryParse(f.hijo('trPr')?.val('gridBefore') ?? '') ?? 0;
      if (k > 0) celdas.add(Celda(rejilla.take(k).fold(0, (a, b) => a + b), const []));
      for (final c in f.childElements.expand((x) => x.localName == 'sdt' ? x.hijo('sdtContent')?.childElements ?? const <XmlElement>[] : [x])) {
        if (c.localName != 'tc') continue;
        final cp = c.hijo('tcPr'), n = int.tryParse(cp?.val('gridSpan') ?? '') ?? 1;
        final w = k + n <= rejilla.length ? rejilla.sublist(k, k + n).fold(0.0, (a, b) => a + b) : _puntos(cp?.hijo('tcW')?.at('w')) ?? 72;
        k += n;
        final sigue = cp?.hijo('vMerge') != null && cp?.val('vMerge') != 'restart';
        celdas.add(Celda(w, sigue ? const [] : [for (final x in c.childElements) ..._bloque(x)],
            fondo: _color(cp?.hijo('shd')?.at('fill')), borde: cp?.hijo('tcBorders') == null ? conBorde : lineas(cp!.hijo('tcBorders'))));
      }
      if (celdas.isNotEmpty) filas.add(celdas);
    }
    return Tabla(filas, x: _puntos(pr?.hijo('tblInd')?.at('w')) ?? 0);
  }
}

/// Lo de dentro de un párrafo.
class _Lector {
  _Lector(this._d, this._base);
  final _Docx _d;
  final _R _base;
  final piezas = <Pieza>[], cuadros = <Bloque>[];

  /// Un campo de Word: lo que pide, y si lo que sigue es su resultado.
  String? _campo;
  bool _resultado = false;

  void recorrer(XmlElement p) {
    for (final e in p.childElements) {
      switch (e.localName) {
        case 'r':
          _tramo(e);
        case 'fldSimple':
          if (_esNumero(e.at('instr'))) {
            piezas.add(NumeroPagina(_base.estilo));
          } else {
            recorrer(e);
          }
        case 'hyperlink' || 'ins' || 'smartTag' || 'customXml' || 'moveTo' || 'dir' || 'bdo':
          recorrer(e);
        case 'sdt':
          if (e.hijo('sdtContent') case final c?) recorrer(c);
      }
    }
  }

  static bool _esNumero(String? s) => RegExp(r'^\s*PAGE\b').hasMatch(s ?? '');

  void _tramo(XmlElement e) {
    final r = _R.de(_base), p = e.hijo('rPr');
    for (final s in _d._cadena(p?.val('rStyle'))) {
      r.poner(s.hijo('rPr'), _d._tema);
    }
    r.poner(p, _d._tema);
    if (r.oculto) return;
    final estilo = r.estilo;
    void texto(String s) {
      if (s.isEmpty || _resultado && _esNumero(_campo)) return;
      piezas.add(Texto(r.mayusculas ? s.toUpperCase() : s, estilo));
    }

    void ver(XmlElement x) {
      switch (x.localName) {
        case 't':
          texto(x.innerText.replaceAll(RegExp('[\r\n]'), ' '));
        case 'tab' || 'ptab':
          piezas.add(Tabulador(estilo));
        case 'br':
          piezas.add(Salto(switch (x.at('type')) { 'page' => TipoSalto.pagina, 'column' => TipoSalto.columna, _ => TipoSalto.linea }));
        case 'cr':
          piezas.add(const Salto(TipoSalto.linea));
        case 'noBreakHyphen':
          texto('\u2011');
        case 'sym':
          texto('•');
        case 'fldChar':
          switch (x.at('fldCharType')) {
            case 'begin':
              _campo = '';
              _resultado = false;
            case 'separate':
              _resultado = true;
              if (_esNumero(_campo)) piezas.add(NumeroPagina(estilo));
            case 'end':
              if (!_resultado && _esNumero(_campo)) piezas.add(NumeroPagina(estilo));
              _campo = null;
              _resultado = false;
          }
        case 'instrText':
          _campo = (_campo ?? '') + x.innerText;
        case 'AlternateContent':
          for (final y in (x.hijo('Choice') ?? x.hijo('Fallback'))?.childElements ?? const <XmlElement>[]) {
            ver(y);
          }
        case 'drawing' || 'pict' || 'object':
          _dibujo(x);
      }
    }

    e.childElements.forEach(ver);
  }

  void _dibujo(XmlElement x) {
    for (final c in x.dentro('txbxContent')) {
      for (final y in c.childElements) {
        cuadros.addAll(_d._bloque(y));
      }
    }
    double? em(String? s) => double.tryParse(s ?? '') == null ? null : double.parse(s!) / 12700;
    // Con un cuadro de texto, las imágenes de dentro ya se han leído.
    bool fuera(XmlElement y) => !y.ancestorElements.any((a) => a.localName == 'txbxContent');
    for (final b in x.dentro('blip').where(fuera)) {
      final marco = b.ancestorElements.where((a) => const ['inline', 'anchor'].contains(a.localName)).firstOrNull;
      _imagen(b.at('embed'), em(marco?.hijo('extent')?.at('cx')), em(marco?.hijo('extent')?.at('cy')));
    }
    for (final v in x.dentro('imagedata').where(fuera)) {
      final s = v.parentElement?.at('style') ?? '';
      double? medida(String n) {
        final m = RegExp('(?:^|;)\\s*$n:\\s*([\\d.]+)(pt|in|px|cm)?').firstMatch(s);
        return m == null ? null : double.parse(m[1]!) * switch (m[2]) { 'in' => 72, 'cm' => 28.35, 'px' => 0.75, _ => 1 };
      }

      _imagen(v.at('id'), medida('width'), medida('height'));
    }
  }

  void _imagen(String? id, double? w, double? h) {
    final ruta = _d._enlacesDe(id);
    if (ruta == null || w == null || h == null || w < 1 || h < 1) return;
    final b = _d._zip.leer(ruta);
    if (b == null) return;
    _d._imagenes[ruta] = b;
    piezas.add(ImagenEscrita(ruta, w, h));
  }
}
