// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:xml/xml.dart';

/// Los dos lenguajes de escanear por red que entiende casi cualquier multifunción, sin el programa de su marca: eSCL (el de
/// AirPrint y Mopria) y WSD (el de Windows). Muchas hablan solo uno de ellos.
enum Idioma { escl, wsd }

enum Origen {
  cristal('El cristal', 'Una hoja cada vez'),
  alimentador('El alimentador', 'Todas las hojas que pongas arriba'),
  dosCaras('El alimentador, dos caras', 'Por delante y por detrás');

  const Origen(this.nombre, this.ayuda);
  final String nombre, ayuda;
}

enum ColorEscaneo {
  gris('Grises', 'Lo mejor para partituras', 'Grayscale8'),
  color('Color', 'Con anotaciones o portadas', 'RGB24');

  const ColorEscaneo(this.nombre, this.ayuda, this.clave);
  final String nombre, ayuda, clave;
}

/// Un aparato de la red. [url] es la de su servicio de escanear.
class Escaner {
  const Escaner(this.nombre, this.url, this.idioma);
  final String nombre;
  final Uri url;
  final Idioma idioma;

  static Escaner? leer(Object? j) => switch (j) {
        {'nombre': final String n, 'url': final String u, 'idioma': final String i}
            when (Uri.tryParse(u)?.host ?? '').isNotEmpty && Idioma.values.asNameMap()[i] != null =>
          Escaner(n, Uri.parse(u), Idioma.values.byName(i)),
        _ => null,
      };
  Map<String, Object?> get json => {'nombre': nombre, 'url': '$url', 'idioma': idioma.name};
}

/// Lo que admite desde un sitio. Las medidas, en pulgadas.
class Admite {
  Admite(this.ppp, this.colores, this.ancho, this.alto);
  final List<int> ppp;
  final Set<ColorEscaneo> colores;
  final double ancho, alto;
}

class Capacidades {
  Capacidades(this.origenes, this.formato, {this.extendido = false});
  final Map<Origen, Admite> origenes;

  /// Como lo llama su idioma: image/jpeg, jfif…
  final String formato;
  final bool extendido;
}

enum HojaEscaneo {
  a4('A4', 8.268, 11.693),
  carta('Carta', 8.5, 11),
  a5('A5', 5.827, 8.268),
  todo('Todo lo que quepa', 100, 100);

  const HojaEscaneo(this.nombre, this.ancho, this.alto);
  final String nombre;
  final double ancho, alto;
}

/// Lo elegido la última vez.
class ComoEscanear {
  const ComoEscanear({this.origen = Origen.cristal, this.color = ColorEscaneo.gris, this.ppp = 300, this.hoja = HojaEscaneo.a4});
  final Origen origen;
  final ColorEscaneo color;
  final int ppp;
  final HojaEscaneo hoja;

  ComoEscanear con({Origen? origen, ColorEscaneo? color, int? ppp, HojaEscaneo? hoja}) =>
      ComoEscanear(origen: origen ?? this.origen, color: color ?? this.color, ppp: ppp ?? this.ppp, hoja: hoja ?? this.hoja);

  /// Lo más parecido que admita este aparato.
  ComoEscanear para(Capacidades c) {
    final o = c.origenes.containsKey(origen) ? origen : c.origenes.keys.first, a = c.origenes[o]!;
    return ComoEscanear(
      origen: o,
      color: a.colores.contains(color) ? color : a.colores.first,
      ppp: a.ppp.reduce((x, y) => (y - ppp).abs() < (x - ppp).abs() ? y : x),
      hoja: hoja,
    );
  }

  static ComoEscanear leer(Object? j) => j is! Map
      ? const ComoEscanear()
      : ComoEscanear(
          origen: Origen.values.asNameMap()[j['origen']] ?? Origen.cristal,
          color: ColorEscaneo.values.asNameMap()[j['color']] ?? ColorEscaneo.gris,
          ppp: switch (j['ppp']) { final int n when n > 0 => n, _ => 300 },
          hoja: HojaEscaneo.values.asNameMap()[j['hoja']] ?? HojaEscaneo.a4,
        );
  Map<String, Object?> get json => {'origen': origen.name, 'color': color.name, 'ppp': ppp, 'hoja': hoja.name};
}

/// [ancho] y [alto], en pulgadas; se recortan a lo que admita.
class Pedido {
  const Pedido(this.origen, this.color, this.ppp, this.ancho, this.alto);
  final Origen origen;
  final ColorEscaneo color;
  final int ppp;
  final double ancho, alto;
}

/// Lo que se le puede contar a la persona.
class FalloEscaner implements Exception {
  const FalloEscaner(this.mensaje);
  final String mensaje;
  @override
  String toString() => mensaje;
}

class Cancelado implements Exception {}

/// Los nombres vienen con prefijos distintos en cada marca: se mira solo lo de detrás.
Iterable<XmlElement> _todos(XmlNode x, String n) => x.descendantElements.where((e) => e.name.local == n);
XmlElement? _uno(XmlNode x, String n) => _todos(x, n).firstOrNull;
String _texto(XmlNode x, String n) => _uno(x, n)?.innerText.trim() ?? '';
XmlDocument _xml(List<int> b) {
  try {
    return XmlDocument.parse(utf8.decode(b, allowMalformed: true).replaceFirst('\ufeff', '').trimLeft());
  } on XmlException {
    throw const FalloEscaner('El escáner ha contestado algo que no se entiende.');
  }
}

String _limpio(String s) => const HtmlEscape(HtmlEscapeMode.element).convert(s);

String _uuid() {
  final r = math.Random.secure(), b = [for (var i = 0; i < 16; i++) r.nextInt(256)];
  b[6] = b[6] & 0x0f | 0x40;
  b[8] = b[8] & 0x3f | 0x80;
  final h = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

class _Respuesta {
  _Respuesta(this.estado, this.cabeceras, this.datos);
  final int estado;
  final HttpHeaders cabeceras;
  final Uint8List datos;
}

/// Lo que tienen en común los dos idiomas.
abstract class Conexion {
  Conexion._(this.escaner);
  factory Conexion(Escaner e) => e.idioma == Idioma.escl ? _Escl(e) : _Wsd(e);

  final Escaner escaner;
  late final _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 6)
    ..idleTimeout = const Duration(seconds: 3)
    ..findProxy = ((_) => 'DIRECT')
    // Las impresoras se hacen su propio certificado: solo vale para ella.
    ..badCertificateCallback = ((_, host, _) => host == escaner.url.host);
  bool _cancelado = false;

  /// Cuánto se espera entre un intento y otro.
  @visibleForTesting
  static Duration pausa = const Duration(seconds: 1);
  static const _tope = 250 << 20;

  Future<Capacidades> capacidades();

  /// Escanea y va dando cada hoja. Acaba cuando no quedan.
  Stream<Uint8List> escanear(Capacidades c, Pedido p);

  Future<void> _dejarlo();

  Future<void> cancelar() async {
    if (_cancelado) return;
    _cancelado = true;
    try {
      await _dejarlo().timeout(const Duration(seconds: 5));
    } catch (_) {
      // Ya ha acabado o no contesta.
    }
    _http.close(force: true);
  }

  void cerrar() => _http.close(force: true);

  Future<_Respuesta> _pedir(String metodo, Uri u,
      {String? cuerpo, String tipo = 'text/xml', Map<String, String> cabeceras = const {}, Duration espera = const Duration(seconds: 15)}) async {
    try {
      return await () async {
        final p = await _http.openUrl(metodo, u);
        p.followRedirects = false;
        cabeceras.forEach(p.headers.set);
        if (cuerpo != null) {
          final b = utf8.encode(cuerpo);
          p.headers.set('Content-Type', tipo);
          p.contentLength = b.length;
          p.add(b);
        }
        final r = await p.close(), out = BytesBuilder(copy: false);
        await for (final x in r) {
          out.add(x);
          if (out.length > _tope) throw const FalloEscaner('La hoja ocupa demasiado. Prueba con menos calidad.');
        }
        return _Respuesta(r.statusCode, r.headers, out.takeBytes());
      }()
          .timeout(espera);
    } on FalloEscaner {
      rethrow;
    } on TimeoutException {
      if (_cancelado) throw Cancelado();
      throw const FalloEscaner('El escáner tarda demasiado en contestar.');
    } catch (e) {
      if (_cancelado) throw Cancelado();
      debugPrint('Escáner: $e');
      throw const FalloEscaner('No se puede hablar con el escáner. Mira que esté encendido y en la misma wifi.');
    }
  }

  Future<void> _esperar() async {
    await Future<void>.delayed(pausa);
    if (_cancelado) throw Cancelado();
  }

  static (double, double) _region(Admite a, Pedido p) => (math.min(a.ancho, p.ancho), math.min(a.alto, p.alto));
}

const _vacio = FalloEscaner('No hay hojas en el alimentador.');
const _ocupado = FalloEscaner('El escáner está ocupado. Espera un poco y prueba otra vez.');

// ---- eSCL -------------------------------------------------------------------

class _Escl extends Conexion {
  _Escl(super.e) : super._();
  Uri? _trabajo;

  Uri _en(String x) => escaner.url.replace(path: '${escaner.url.path.replaceFirst(RegExp(r'/+$'), '')}/$x');

  @override
  Future<Capacidades> capacidades() async {
    final r = await _pedir('GET', _en('ScannerCapabilities'));
    if (r.estado != 200) throw const FalloEscaner('Este aparato no deja escanear por la red.');
    return leerEscl(r.datos);
  }

  Future<(String estado, String alimentador)> _estado() async {
    try {
      final r = await _pedir('GET', _en('ScannerStatus'));
      final x = _xml(r.datos);
      return (_texto(x, 'State'), _texto(x, 'AdfState'));
    } on FalloEscaner {
      return ('', '');
    }
  }

  Never _fallo((String, String) e, bool arriba) {
    if (arriba) {
      switch (e.$2) {
        case 'ScannerAdfEmpty':
          throw _vacio;
        case 'ScannerAdfJam' || 'ScannerAdfMispick' || 'ScannerAdfMultipickDetected':
          throw const FalloEscaner('Se ha atascado una hoja en el alimentador.');
        case 'ScannerAdfDoorOpen' || 'ScannerAdfHatchOpen':
          throw const FalloEscaner('La tapa del alimentador está abierta.');
      }
    }
    if (e.$1 == 'Processing') throw _ocupado;
    throw const FalloEscaner('El escáner no ha podido hacerlo. Mira si avisa de algo en su pantalla.');
  }

  @override
  Stream<Uint8List> escanear(Capacidades c, Pedido p) async* {
    final arriba = p.origen != Origen.cristal;
    if (arriba && (await _estado()).$2 == 'ScannerAdfEmpty') throw _vacio;
    final cuerpo = pedidoEscl(c, p);
    _Respuesta r;
    var cabeceras = const <String, String>{};
    for (var i = 0;; i++) {
      r = await _pedir('POST', _en('ScanJobs'), cuerpo: cuerpo, cabeceras: cabeceras, espera: const Duration(seconds: 45));
      if (r.estado == 201) break;
      if (r.estado == 403 && cabeceras.isEmpty) {
        // Algunas HP solo aceptan a quien dice venir de la propia impresora.
        cabeceras = const {'Host': 'localhost'};
      } else if (r.estado != 503 || i >= 10) {
        _fallo(await _estado(), arriba);
      } else {
        await _esperar();
      }
    }
    final l = r.cabeceras.value('location') ?? '';
    if (l.isEmpty) throw const FalloEscaner('El escáner ha contestado algo que no se entiende.');
    // El nombre que se da a sí misma no siempre vale: se queda el suyo de verdad.
    final ruta = Uri.parse(l.replaceFirst(RegExp(r'^https?://[^/]*'), '')).path;
    final trabajo = _trabajo = ruta.startsWith('/') ? escaner.url.replace(path: ruta.replaceFirst(RegExp(r'/+$'), '')) : _en('ScanJobs/$ruta');
    var hojas = 0, esperas = 0;
    while (true) {
      if (_cancelado) throw Cancelado();
      final h = await _pedir('GET', trabajo.replace(path: '${trabajo.path}/NextDocument'), espera: const Duration(minutes: 3));
      if (h.estado == 200 && h.datos.isNotEmpty) {
        hojas++;
        esperas = 0;
        yield h.datos;
        if (!arriba) break;
      } else if (h.estado == 503 && esperas++ < 60) {
        await _esperar();
      } else if (hojas > 0 && (h.estado == 404 || h.estado == 410)) {
        break;
      } else {
        final e = await _estado();
        // Si se ha atascado a medias, hay que decirlo: falta música.
        if (hojas > 0 && e.$2 == 'ScannerAdfEmpty') break;
        _fallo(e, arriba);
      }
    }
    try {
      await _dejarlo();
    } catch (_) {
      // Ya lo ha dado por acabado.
    }
  }

  @override
  Future<void> _dejarlo() async {
    if (_trabajo case final t?) {
      _trabajo = null;
      await _pedir('DELETE', t, espera: const Duration(seconds: 4));
    }
  }
}

Capacidades leerEscl(List<int> datos) {
  final x = _xml(datos), origenes = <Origen, Admite>{}, formatos = <String>{};
  void poner(Origen o, XmlElement? e) {
    if (e == null) return;
    formatos.addAll([
      for (final n in const ['DocumentFormat', 'DocumentFormatExt']) ..._todos(e, n).map((f) => f.innerText.trim().toLowerCase()),
    ]);
    final ppp = {for (final r in _todos(e, 'DiscreteResolution')) int.tryParse(_texto(r, 'XResolution')) ?? 0}..remove(0);
    if (ppp.isEmpty) {
      // Las que admiten cualquiera entre dos.
      final r = _uno(e, 'XResolutionRange') ?? _uno(e, 'XResolution');
      final a = int.tryParse(r == null ? '' : _texto(r, 'Min')) ?? 75, b = int.tryParse(r == null ? '' : _texto(r, 'Max')) ?? 300;
      ppp.addAll([100, 150, 200, 300, 400, 600].where((v) => v >= a && v <= b));
    }
    if (ppp.isEmpty) ppp.add(300);
    final modos = {for (final m in _todos(e, 'ColorMode')) m.innerText.trim()};
    origenes[o] = Admite(ppp.toList()..sort(), {for (final c in ColorEscaneo.values) if (modos.isEmpty || modos.contains(c.clave)) c},
        (int.tryParse(_texto(e, 'MaxWidth')) ?? 2550) / 300, (int.tryParse(_texto(e, 'MaxHeight')) ?? 3508) / 300);
  }

  poner(Origen.cristal, _uno(x, 'PlatenInputCaps'));
  poner(Origen.alimentador, _uno(x, 'AdfSimplexInputCaps'));
  poner(Origen.dosCaras, _uno(x, 'AdfDuplexInputCaps'));
  origenes.removeWhere((_, a) => a.colores.isEmpty);
  if (origenes.isEmpty) throw const FalloEscaner('Este aparato no dice cómo escanear.');
  final f = ['image/jpeg', 'image/png'].where(formatos.contains).firstOrNull ?? 'image/jpeg';
  return Capacidades(origenes, f, extendido: _uno(x, 'DocumentFormatExt') != null);
}

String pedidoEscl(Capacidades c, Pedido p) {
  final (w, h) = Conexion._region(c.origenes[p.origen]!, p);
  final cristal = p.origen == Origen.cristal;
  return '<?xml version="1.0" encoding="UTF-8"?>\n'
      '<scan:ScanSettings xmlns:pwg="http://www.pwg.org/schemas/2010/12/sm" xmlns:scan="http://schemas.hp.com/imaging/escl/2011/05/03">'
      '<pwg:Version>2.0</pwg:Version>'
      '<pwg:ScanRegions><pwg:ScanRegion>'
      '<pwg:ContentRegionUnits>escl:ThreeHundredthsOfInches</pwg:ContentRegionUnits>'
      '<pwg:XOffset>0</pwg:XOffset><pwg:YOffset>0</pwg:YOffset>'
      '<pwg:Width>${(w * 300).floor()}</pwg:Width><pwg:Height>${(h * 300).floor()}</pwg:Height>'
      '</pwg:ScanRegion></pwg:ScanRegions>'
      '<pwg:InputSource>${cristal ? 'Platen' : 'Feeder'}</pwg:InputSource>'
      '<scan:ColorMode>${p.color.clave}</scan:ColorMode>'
      '<pwg:DocumentFormat>${c.formato}</pwg:DocumentFormat>'
      '${c.extendido ? '<scan:DocumentFormatExt>${c.formato}</scan:DocumentFormatExt>' : ''}'
      '<scan:XResolution>${p.ppp}</scan:XResolution><scan:YResolution>${p.ppp}</scan:YResolution>'
      '${cristal ? '' : '<scan:Duplex>${p.origen == Origen.dosCaras}</scan:Duplex>'}'
      '</scan:ScanSettings>';
}

// ---- WSD --------------------------------------------------------------------

const _espacioWsd = 'http://schemas.microsoft.com/windows/2006/08/wdp/scan';
const _anonimo = 'http://schemas.xmlsoap.org/ws/2004/08/addressing/role/anonymous';

/// Un mensaje de los de WSD.
String sobre(String accion, String a, String cuerpo, {bool responder = true}) => '<?xml version="1.0" encoding="utf-8"?>'
    '<soap:Envelope xmlns:soap="http://www.w3.org/2003/05/soap-envelope" xmlns:wsa="http://schemas.xmlsoap.org/ws/2004/08/addressing" '
    'xmlns:wsd="http://schemas.xmlsoap.org/ws/2005/04/discovery" xmlns:wsdp="http://schemas.xmlsoap.org/ws/2006/02/devprof" '
    'xmlns:sca="$_espacioWsd">'
    '<soap:Header><wsa:MessageID>urn:uuid:${_uuid()}</wsa:MessageID><wsa:To>${_limpio(a)}</wsa:To>'
    '${responder ? '<wsa:ReplyTo><wsa:Address>$_anonimo</wsa:Address></wsa:ReplyTo>' : ''}'
    '<wsa:Action>$accion</wsa:Action></soap:Header>'
    '<soap:Body>$cuerpo</soap:Body></soap:Envelope>';

class _Wsd extends Conexion {
  _Wsd(super.e) : super._();
  String? _trabajo;

  Future<_Respuesta> _llamar(String accion, String cuerpo, {Duration espera = const Duration(seconds: 15)}) =>
      _pedir('POST', escaner.url, cuerpo: sobre('$_espacioWsd/$accion', '${escaner.url}', cuerpo), tipo: 'application/soap+xml; charset=utf-8', espera: espera);

  /// El motivo del fallo, o null si ha ido bien. Hay quien lo manda con un 200.
  static String? _pega(_Respuesta r) {
    if (_partes(r) != null) return null;
    final t = latin1.decode(r.datos.sublist(0, math.min(r.datos.length, 20000)));
    if (r.estado == 200 && !t.contains('addressing/fault') && !RegExp(r'<(\w+:)?Fault[\s>]').hasMatch(t)) return null;
    try {
      final s = _uno(_xml(r.datos), 'Subcode');
      return s == null ? '' : _texto(s, 'Value').split(':').last;
    } on FalloEscaner {
      return '';
    }
  }

  static String _pregunta(List<String> l) => '<sca:GetScannerElementsRequest><sca:RequestedElements>'
      '${[for (final x in l) '<sca:Name>sca:$x</sca:Name>'].join()}</sca:RequestedElements></sca:GetScannerElementsRequest>';

  @override
  Future<Capacidades> capacidades() async {
    final r = await _llamar('GetScannerElements', _pregunta(['ScannerConfiguration']));
    if (_pega(r) != null) throw const FalloEscaner('Este aparato no deja escanear por la red.');
    return leerWsd(r.datos);
  }

  Future<(String, Set<String>)> _estado() async {
    try {
      final x = _xml((await _llamar('GetScannerElements', _pregunta(['ScannerStatus']))).datos);
      return (_texto(x, 'ScannerState'), {for (final m in _todos(x, 'ScannerStateReason')) m.innerText.trim()});
    } on FalloEscaner {
      return ('', <String>{});
    }
  }

  Never _fallo(String codigo, (String, Set<String>) e, bool arriba) {
    if (arriba &&
        (const {'ClientErrorNoImagesAvailable', 'ClientErrorJobIdNotFound'}.contains(codigo) ||
            codigo == 'ServerErrorNotAcceptingJobs' && e.$1 == 'Idle')) {
      throw _vacio;
    }
    if (e.$2.any(const {'MediaJam', 'MultipleFeedError'}.contains)) throw const FalloEscaner('Se ha atascado una hoja en el alimentador.');
    if (e.$2.any(const {'CoverOpen', 'InterlockOpen'}.contains)) throw const FalloEscaner('Hay una tapa abierta en el escáner.');
    if (codigo == 'ServerErrorNotAcceptingJobs' || e.$1 == 'Processing') throw _ocupado;
    throw const FalloEscaner('El escáner no ha podido hacerlo. Mira si avisa de algo en su pantalla.');
  }

  @override
  Stream<Uint8List> escanear(Capacidades c, Pedido p) async* {
    final arriba = p.origen != Origen.cristal, cuerpo = pedidoWsd(c, p);
    _Respuesta r;
    for (var i = 0;; i++) {
      r = await _llamar('CreateScanJob', cuerpo, espera: const Duration(seconds: 45));
      final f = _pega(r);
      if (f == null) break;
      final e = await _estado();
      // Calentando la lámpara: se espera.
      if (i >= 30 || f != 'ServerErrorTemporaryError' && !e.$2.any(const {'Calibrating', 'LampWarming'}.contains)) _fallo(f, e, arriba);
      await _esperar();
    }
    final x = _xml(r.datos), id = _texto(x, 'JobId'), llave = _texto(x, 'JobToken');
    if (id.isEmpty) throw const FalloEscaner('El escáner ha contestado algo que no se entiende.');
    _trabajo = id;
    var hojas = 0;
    while (true) {
      if (_cancelado) throw Cancelado();
      final h = await _llamar(
          'RetrieveImage',
          '<sca:RetrieveImageRequest><sca:DocumentDescription><sca:DocumentName>hoja.jpg</sca:DocumentName></sca:DocumentDescription>'
              '<sca:JobId>${_limpio(id)}</sca:JobId><sca:JobToken>${_limpio(llave)}</sca:JobToken></sca:RetrieveImageRequest>',
          espera: const Duration(minutes: 3));
      final f = _pega(h);
      if (f == null) {
        final l = _partes(h);
        if (l == null || l.length < 2 || l[1].isEmpty) throw const FalloEscaner('El escáner ha contestado algo que no se entiende.');
        hojas++;
        yield l[1];
        if (arriba) continue;
        break;
      }
      if (arriba && hojas > 0 && const {'ClientErrorNoImagesAvailable', 'ClientErrorJobIdNotFound'}.contains(f)) break;
      final e = await _estado();
      if (arriba && hojas > 0 && e.$1 == 'Idle' && e.$2.difference(const {'None', ''}).isEmpty) break;
      _fallo(f, e, arriba);
    }
    _trabajo = null;
  }

  @override
  Future<void> _dejarlo() async {
    if (_trabajo case final t?) {
      _trabajo = null;
      await _llamar('CancelJob', '<sca:CancelJobRequest><sca:JobId>${_limpio(t)}</sca:JobId></sca:CancelJobRequest>',
          espera: const Duration(seconds: 4));
    }
  }

  /// Los trozos de una respuesta multipart: el sobre y la imagen. null si no lo es.
  static List<Uint8List>? _partes(_Respuesta r) {
    final t = r.cabeceras.value('content-type') ?? '';
    if (!t.toLowerCase().startsWith('multipart/')) return null;
    final m = RegExp('boundary=(?:"([^"]+)"|([^;\\s]+))', caseSensitive: false).firstMatch(t);
    return m == null ? null : partirMime(r.datos, m[1] ?? m[2]!);
  }
}

@visibleForTesting
List<Uint8List> partirMime(Uint8List d, String limite) {
  int buscar(List<int> q, int desde) {
    fuera:
    for (var i = d.indexOf(q[0], desde); i >= 0 && i + q.length <= d.length; i = d.indexOf(q[0], i + 1)) {
      for (var k = 1; k < q.length; k++) {
        if (d[i + k] != q[k]) continue fuera;
      }
      return i;
    }
    return -1;
  }

  final marca = latin1.encode('--$limite'), out = <Uint8List>[];
  var i = buscar(marca, 0);
  while (i >= 0) {
    var a = i + marca.length;
    if (a + 1 < d.length && d[a] == 45 && d[a + 1] == 45) break; // --: el final
    final c = buscar(const [13, 10, 13, 10], a);
    if (c < 0) break;
    a = c + 4;
    final b = buscar([13, 10, ...marca], a - 2);
    out.add(Uint8List.sublistView(d, a, b < 0 ? d.length : math.max(a, b)));
    i = b < 0 ? -1 : b + 2;
  }
  return out;
}

Capacidades leerWsd(List<int> datos) {
  final x = _xml(datos), origenes = <Origen, Admite>{};
  final formatos = {for (final f in _todos(x, 'FormatValue')) f.innerText.trim()};
  void poner(Origen o, XmlElement? e, String cual) {
    if (e == null) return;
    Set<int> medidas(String ejes, String eje) {
      final r = _uno(e, '${cual}Resolutions'), l = r == null ? null : _uno(r, ejes);
      return {if (l != null) for (final v in _todos(l, eje)) int.tryParse(v.innerText.trim()) ?? 0}..remove(0);
    }

    final px = medidas('Widths', 'Width'), py = medidas('Heights', 'Height'), ppp = (py.isEmpty ? px : px.intersection(py)).toList()..sort();
    final modos = {for (final c in _todos(e, 'ColorEntry')) c.innerText.trim()}, m = _uno(e, '${cual}MaximumSize');
    final w = (int.tryParse(m == null ? '' : _texto(m, 'Width')) ?? 8500) / 1000, h = (int.tryParse(m == null ? '' : _texto(m, 'Height')) ?? 11690) / 1000;
    origenes[o] = Admite(ppp.isEmpty ? [300] : ppp, {for (final c in ColorEscaneo.values) if (modos.isEmpty || modos.contains(c.clave)) c},
        // Hay quien las da cambiadas.
        math.min(w, h), math.max(w, h));
  }

  poner(Origen.cristal, _uno(x, 'Platen'), 'Platen');
  final arriba = _uno(x, 'ADF');
  if (arriba != null) {
    final delante = _uno(arriba, 'ADFFront');
    poner(Origen.alimentador, delante, 'ADF');
    // Alguna Brother dice que no, pero describe la cara de detrás.
    if (const {'1', 'true'}.contains(_texto(arriba, 'ADFSupportsDuplex')) || _uno(arriba, 'ADFBack') != null) {
      poner(Origen.dosCaras, delante, 'ADF');
    }
  }
  origenes.removeWhere((_, a) => a.colores.isEmpty);
  if (origenes.isEmpty) throw const FalloEscaner('Este aparato no dice cómo escanear.');
  final f = ['jfif', 'exif', 'png'].where(formatos.contains).firstOrNull;
  if (f == null) throw const FalloEscaner('Este escáner no da las hojas en un formato que TotalAtril entienda.');
  return Capacidades(origenes, f);
}

String pedidoWsd(Capacidades c, Pedido p) {
  final (w, h) = Conexion._region(c.origenes[p.origen]!, p);
  final an = (w * 1000).floor(), al = (h * 1000).floor();
  final cara = '<sca:ColorProcessing>${p.color.clave}</sca:ColorProcessing>'
      '<sca:Resolution><sca:Width>${p.ppp}</sca:Width><sca:Height>${p.ppp}</sca:Height></sca:Resolution>'
      '<sca:ScanRegion><sca:ScanRegionXOffset>0</sca:ScanRegionXOffset><sca:ScanRegionYOffset>0</sca:ScanRegionYOffset>'
      '<sca:ScanRegionWidth>$an</sca:ScanRegionWidth><sca:ScanRegionHeight>$al</sca:ScanRegionHeight></sca:ScanRegion>';
  return '<sca:CreateScanJobRequest><sca:ScanTicket>'
      // Las Canon no aceptan el trabajo sin JobInformation.
      '<sca:JobDescription><sca:JobName>TotalAtril</sca:JobName><sca:JobOriginatingUserName>TotalAtril</sca:JobOriginatingUserName>'
      '<sca:JobInformation>TotalAtril</sca:JobInformation></sca:JobDescription>'
      '<sca:DocumentParameters><sca:Format>${c.formato}</sca:Format>'
      // 0: hasta que no queden.
      '<sca:ImagesToTransfer>${p.origen == Origen.cristal ? 1 : 0}</sca:ImagesToTransfer>'
      '<sca:InputSize><sca:InputMediaSize><sca:Width>$an</sca:Width><sca:Height>$al</sca:Height></sca:InputMediaSize></sca:InputSize>'
      '<sca:InputSource>${switch (p.origen) { Origen.cristal => 'Platen', Origen.alimentador => 'ADF', Origen.dosCaras => 'ADFDuplex' }}</sca:InputSource>'
      '<sca:MediaSides><sca:MediaFront>$cara</sca:MediaFront>${p.origen == Origen.dosCaras ? '<sca:MediaBack>$cara</sca:MediaBack>' : ''}</sca:MediaSides>'
      '</sca:DocumentParameters></sca:ScanTicket></sca:CreateScanJobRequest>';
}
