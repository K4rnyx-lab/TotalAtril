// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'red.dart';

/// Una impresora de la red, a la que se habla en IPP: el idioma de todas las que se anuncian con AirPrint o Mopria, de la marca que
/// sean. [uuid] la reconoce aunque le cambie la dirección.
class Impresora {
  const Impresora(this.nombre, this.url, [this.uuid = '']);
  final String nombre, uuid;

  /// http o https.
  final Uri url;

  /// Como quiere que se la llame dentro del mensaje.
  String get uri => url.replace(scheme: url.scheme == 'https' ? 'ipps' : 'ipp', port: url.port).toString();

  bool esLaMisma(Impresora o) => uuid.isNotEmpty && o.uuid.isNotEmpty ? uuid == o.uuid : nombre == o.nombre;

  static Impresora? leer(Object? j) => switch (j) {
        {'nombre': final String n, 'url': final String u} when (Uri.tryParse(u)?.host ?? '').isNotEmpty =>
          Impresora(n, Uri.parse(u), j['uuid'] is String ? j['uuid'] as String : ''),
        _ => null,
      };
  Map<String, Object?> get json => {'nombre': nombre, 'url': '$url', 'uuid': uuid};
}

String _soloUuid(String s) => s.toLowerCase().replaceFirst('urn:uuid:', '').trim();

/// Lo que se le puede contar a la persona.
class FalloImpresora implements Exception {
  const FalloImpresora(this.mensaje, [this.estado = 0]);
  final String mensaje;
  final int estado;
  @override
  String toString() => mensaje;
}

class ImpresionParada implements Exception {}

/// Las que se anuncian solas en la red (también en la que crea la propia impresora con Wi-Fi Direct).
class BuscadorImpresoras extends BuscadorRed<Impresora> {
  BuscadorImpresoras({super.mdns, this.puertas = const [('http', 631), ('https', 631), ('http', 80)]});
  final List<(String, int)> puertas;

  @override
  List<String> get servicios => const ['_ipp._tcp.local', '_ipps._tcp.local'];
  @override
  String nombreDe(Impresora x) => x.nombre;

  @override
  void servicio(String ip, RegistroDns srv, Map<String, String> txt) {
    final seguro = srv.nombre.toLowerCase().endsWith(servicios[1]);
    if (seguro && porIp[ip]?.url.scheme == 'http') return;
    final ruta = (txt['rp'] ?? 'ipp/print').replaceAll(RegExp(r'^/+'), '');
    final ty = (txt['ty'] ?? '').trim(), uuid = _soloUuid(txt['uuid'] ?? '');
    // Con cable y wifi a la vez, contesta por las dos.
    if (uuid.isNotEmpty && porIp.entries.any((e) => e.key != ip && e.value.uuid == uuid)) return;
    poner(
        ip,
        Impresora(ty.isNotEmpty ? ty : srv.nombre.split('._ipp').first,
            Uri(scheme: seguro ? 'https' : 'http', host: ip, port: srv.puerto, path: '/$ruta'), uuid));
  }

  @override
  Future<void> probarDirecto(InternetAddress a) async {
    for (final ruta in const ['/ipp/print', '/ipp/printer', '/ipp', '/']) {
      await Future.wait([
        for (final (e, p) in puertas)
          () async {
            final u = Uri(scheme: e, host: a.address, port: p, path: ruta), c = ConexionImpresora(Impresora('Impresora', u));
            try {
              final s = await c.mirar();
              if (!porIp.containsKey(a.address)) poner(a.address, Impresora(s.nombre.isEmpty ? 'Impresora' : s.nombre, u, s.uuid));
            } catch (_) {
              // Por ahí no.
            } finally {
              c.cerrar();
            }
          }(),
      ]);
      if (cerrado || porIp.isNotEmpty) return;
    }
  }
}

// ---- El idioma --------------------------------------------------------------

/// Un valor con su clase (0x21 número, 0x22 sí o no, 0x44 palabra clave…).
typedef Valor = (int clase, Object valor);

class Grupo {
  Grupo(this.clase, [Map<String, List<Valor>>? datos]) : datos = datos ?? {};

  /// 1 la operación, 2 el trabajo, 4 la impresora.
  final int clase;
  final Map<String, List<Valor>> datos;

  List<T> de<T>(String n) => [for (final (_, v) in datos[n] ?? const <Valor>[]) if (v is T) v as T];
  T? uno<T>(String n) => de<T>(n).firstOrNull;
}

const _numero = 0x21, _siNo = 0x22, _elegida = 0x23, _nombre = 0x42, _clave = 0x44, _uri = 0x45, _juego = 0x47, _lengua = 0x48, _tipo = 0x49;

Uint8List escribirIpp(int que, int pedido, List<Grupo> l) {
  final b = BytesBuilder();
  void corto(int n) => b.add([n >> 8 & 255, n & 255]);
  void largo(int n) => b.add([n >> 24 & 255, n >> 16 & 255, n >> 8 & 255, n & 255]);
  // La 1.1 la entienden todas.
  b.add([1, 1]);
  corto(que);
  largo(pedido);
  for (final g in l) {
    b.addByte(g.clase);
    g.datos.forEach((n, valores) {
      for (final (i, (c, v)) in valores.indexed) {
        b.addByte(c);
        final nombre = i == 0 ? ascii.encode(n) : const <int>[];
        corto(nombre.length);
        b.add(nombre);
        switch (v) {
          case final bool x:
            corto(1);
            b.addByte(x ? 1 : 0);
          case final int x:
            corto(4);
            largo(x);
          case final (int, int) x:
            corto(9);
            largo(x.$1);
            largo(x.$2);
            b.addByte(3); // puntos por pulgada
          default:
            final x = utf8.encode('$v');
            corto(x.length);
            b.add(x);
        }
      }
    });
  }
  b.addByte(3);
  return b.takeBytes();
}

/// (resultado, grupos). Lo que va dentro de otro (los papeles puestos, con sus márgenes) se salta.
(int, List<Grupo>) leerIpp(Uint8List d) {
  final v = ByteData.sublistView(d), l = <Grupo>[];
  if (d.length < 9) throw const FormatException('Respuesta corta');
  var i = 8, dentro = 0;
  var nombre = '';
  while (i < d.length) {
    final c = d[i++];
    if (c == 3) return (v.getUint16(2), l);
    if (c < 0x10) {
      l.add(Grupo(c));
      dentro = 0;
      continue;
    }
    final n = v.getUint16(i), s = utf8.decode(d.sublist(i + 2, i + 2 + n), allowMalformed: true);
    i += 2 + n;
    final z = v.getUint16(i), a = i + 2;
    i = a + z;
    if (i > d.length) break;
    if (c == 0x34) dentro++;
    if (c == 0x37) dentro--;
    if (dentro > 0 || c == 0x37 || c == 0x34 || c == 0x4a) continue;
    if (n > 0) nombre = s;
    if (l.isEmpty) throw const FormatException('Valor suelto');
    final Object? x = switch (c) {
      _numero || _elegida when z == 4 => v.getInt32(a),
      _siNo when z == 1 => d[a] != 0,
      0x32 when z == 9 => d[a + 8] == 4 ? ((v.getInt32(a) * 2.54).round(), (v.getInt32(a + 4) * 2.54).round()) : (v.getInt32(a), v.getInt32(a + 4)),
      0x33 when z == 8 => (v.getInt32(a), v.getInt32(a + 4)),
      0x35 || 0x36 when z > 4 => utf8.decode(d.sublist(a + 4 + v.getUint16(a), i), allowMalformed: true),
      >= 0x40 => utf8.decode(d.sublist(a, i), allowMalformed: true),
      _ => null,
    };
    if (x != null) (l.last.datos[nombre] ??= []).add((c, x));
  }
  throw const FormatException('Respuesta cortada');
}

// ---- Lo que sabe hacer y cómo está ------------------------------------------

enum FormatoImpresion {
  pdf('application/pdf'),
  pwg('image/pwg-raster'),
  urf('image/urf');

  const FormatoImpresion(this.tipo);
  final String tipo;
}

/// Cómo hay que darle la cara de detrás para que salga derecha.
enum Detras { normal, volteada, girada, aMano }

class SabeImprimir {
  SabeImprimir(this.g);
  final Grupo g;

  String get nombre => (g.uno<String>('printer-make-and-model') ?? g.uno<String>('printer-info') ?? '').trim();
  String get uuid => _soloUuid(g.uno<String>('printer-uuid') ?? '');

  late final List<String> formatos = g.de<String>('document-format-supported');

  /// El que se le va a dar: el PDF tal cual si lo entiende; si no, las hojas ya dibujadas.
  FormatoImpresion? get formato => FormatoImpresion.values.where((f) => formatos.contains(f.tipo)).firstOrNull;

  bool get dobleCara => g.de<String>('sides-supported').any((s) => s.startsWith('two-sided'));
  bool get color => g.uno<bool>('color-supported') ?? true;
  int get copias => g.uno<(int, int)>('copies-supported')?.$2 ?? g.uno<int>('copies-supported') ?? 1;
  bool admite(String atributo, String valor) => g.de<String>(atributo).contains(valor);

  /// Los papeles que no tenga en su lista no los puede coger. Sin lista, no se sabe.
  bool conPapel(String medida) {
    final l = g.de<String>('media-supported');
    return l.isEmpty || l.any((x) => x == medida || x.startsWith('${medida}_'));
  }

  /// Hasta 600 puntos: más no se nota en una partitura, y tarda.
  int get ppp {
    var l = [for (final (x, y) in g.de<(int, int)>('pwg-raster-document-resolution-supported')) if (x == y) x];
    if (formato == FormatoImpresion.urf) {
      l = [
        for (final s in g.de<String>('urf-supported'))
          if (s.toUpperCase().startsWith('RS')) ...s.substring(2).split('-').map(int.tryParse).nonNulls,
      ];
    }
    if (l.isEmpty) return 300;
    final caben = l.where((x) => x <= 600);
    return caben.isEmpty ? l.reduce(math.min) : caben.reduce(math.max);
  }

  bool _tipo(String pwg, String urf) {
    final l = formato == FormatoImpresion.urf ? g.de<String>('urf-supported').map((s) => s.toUpperCase()) : g.de<String>('pwg-raster-document-type-supported');
    return l.isEmpty || l.contains(formato == FormatoImpresion.urf ? urf : pwg);
  }

  bool get puedeGris => _tipo('sgray_8', 'W8');
  bool get puedeRgb => _tipo('srgb_8', 'SRGB24');

  Detras get detras {
    if (formato == FormatoImpresion.urf) {
      final l = g.de<String>('urf-supported').map((s) => s.toUpperCase());
      return l.contains('DM2') ? Detras.volteada : l.contains('DM3') ? Detras.girada : l.contains('DM4') ? Detras.aMano : Detras.normal;
    }
    return switch (g.uno<String>('pwg-raster-document-sheet-back')) {
      'flipped' => Detras.volteada,
      'rotated' => Detras.girada,
      'manual-tumble' => Detras.aMano,
      _ => Detras.normal,
    };
  }

  bool get parada => g.uno<int>('printer-state') == 5 || g.uno<bool>('printer-is-accepting-jobs') == false;

  /// Lo que le pasa, si le pasa algo: lo primero, lo que no la deja imprimir.
  List<String> get avisos => _avisos(g.de<String>('printer-state-reasons'));
  bool get atascada => g.de<String>('printer-state-reasons').any((r) => _graves.any(r.startsWith));
}

const _graves = ['media-empty', 'media-needed', 'media-jam', 'cover-open', 'door-open', 'interlock-open', 'toner-empty', 'marker-supply-empty', 'input-tray-missing', 'output-area-full'];

List<String> _avisos(Iterable<String> l) {
  const dicho = {
    'media-empty': 'No tiene papel',
    'media-needed': 'Pide papel',
    'media-jam': 'Tiene papel atascado',
    'cover-open': 'Tiene una tapa abierta',
    'door-open': 'Tiene una tapa abierta',
    'interlock-open': 'Tiene una tapa abierta',
    'toner-empty': 'No le queda tóner',
    'marker-supply-empty': 'No le queda tinta o tóner',
    'input-tray-missing': 'Le falta la bandeja',
    'output-area-full': 'La bandeja de salida está llena',
    'paused': 'Está en pausa',
    'media-low': 'Le queda poco papel',
    'toner-low': 'Le queda poco tóner',
    'marker-supply-low': 'Le queda poca tinta o tóner',
  };
  return {for (final e in dicho.entries) if (l.any((r) => r.startsWith(e.key))) e.value}.toList();
}

/// Lo que se le pide.
class PedidoImpresion {
  const PedidoImpresion(this.nombre, this.medida, {this.color = true, this.doble = false, this.corto = false, this.copias = 1});
  final String nombre;

  /// El papel como lo llama IPP: iso_a4_210x297mm.
  final String medida;
  final bool color, doble, corto;
  final int copias;
}

/// Una conversación con la impresora.
class ConexionImpresora {
  ConexionImpresora(Impresora i)
      : _i = i,
        _http = HttpClient()
          ..connectionTimeout = const Duration(seconds: 5)
          ..findProxy = ((_) => 'DIRECT')
          ..badCertificateCallback = ((_, _, _) => true); // el suyo se lo firma ella misma
  Impresora _i;
  Impresora get impresora => _i;
  final HttpClient _http;
  int _pedidos = 0;
  int? _trabajo;
  bool _parar = false;

  void cerrar() => _http.close(force: true);

  static Grupo _operacion(Impresora i, [Map<String, List<Valor>> mas = const {}]) => Grupo(1, {
        'attributes-charset': [(_juego, 'utf-8')],
        'attributes-natural-language': [(_lengua, 'es')],
        'printer-uri': [(_uri, i.uri)],
        ...mas,
      });

  Future<(int, List<Grupo>)> _pedir(int que, Map<String, List<Valor>> operacion,
      {Grupo? trabajo, File? archivo, Duration espera = const Duration(seconds: 12), void Function(double)? va}) async {
    for (var vez = 0;; vez++) {
      final b = escribirIpp(que, ++_pedidos, [_operacion(_i, operacion), ?trabajo]);
      final int estado;
      final Uint8List cuerpo;
      try {
        final p = await _http.postUrl(_i.url);
        p.headers.contentType = ContentType('application', 'ipp');
        final largo = archivo == null ? 0 : await archivo.length();
        p.contentLength = b.length + largo;
        p.add(b);
        if (archivo != null) {
          var van = 0;
          await p.addStream(archivo.openRead().map((x) {
            if (_parar) throw ImpresionParada();
            va?.call((van += x.length) / largo);
            return x;
          }));
        }
        final r = await p.close().timeout(espera);
        estado = r.statusCode;
        cuerpo = (await r.timeout(espera).fold(BytesBuilder(), (x, y) => x..add(y))).takeBytes();
      } on ImpresionParada {
        rethrow;
      } on TimeoutException {
        throw const FalloImpresora('La impresora tarda demasiado en contestar.');
      } on IOException {
        throw const FalloImpresora('No se llega a la impresora. Mira que esté encendida y en tu misma red.');
      }
      // Algunas solo hablan cifrado.
      if (estado == 426 && vez == 0 && _i.url.scheme == 'http') {
        _i = Impresora(_i.nombre, _i.url.replace(scheme: 'https', port: _i.url.port), _i.uuid);
        continue;
      }
      if (estado == 401 || estado == 403) throw const FalloImpresora('La impresora no deja imprimir sin una contraseña.');
      if (estado != 200) throw FalloImpresora('La impresora ha contestado con un error ($estado).', estado);
      try {
        return leerIpp(cuerpo);
      } on Object {
        throw const FalloImpresora('La impresora ha contestado algo que no se entiende.');
      }
    }
  }

  Future<SabeImprimir> mirar() async {
    final (r, l) = await _pedir(0x000b, {
      'requested-attributes': [(_clave, 'all')]
    });
    final g = l.where((g) => g.clase == 4).firstOrNull;
    if (r >= 0x100 || g == null) throw const FalloImpresora('La impresora no ha querido decir qué sabe hacer.');
    return SabeImprimir(g);
  }

  /// Le manda [archivo], ya en el [f] que entiende. Después, [seguir].
  Future<void> mandar(SabeImprimir s, PedidoImpresion p, FormatoImpresion f, File archivo, {void Function(double)? va}) async {
    final lados = !p.doble ? 'one-sided' : p.corto ? 'two-sided-short-edge' : 'two-sided-long-edge';
    final color = [if (p.color) ...['color', 'auto'] else 'monochrome'].where((x) => s.admite('print-color-mode-supported', x)).firstOrNull;
    final trabajo = Grupo(2, {
      if (s.copias > 1) 'copies': [(_numero, p.copias)],
      if (p.copias > 1 && s.admite('multiple-document-handling-supported', 'separate-documents-collated-copies'))
        'multiple-document-handling': [(_clave, 'separate-documents-collated-copies')],
      if (s.g.datos.containsKey('sides-supported')) 'sides': [(_clave, lados)],
      'media': [(_clave, p.medida)],
      if (color != null) 'print-color-mode': [(_clave, color)],
      // Ya va con sus márgenes: que no la encoja otra vez.
      if (s.admite('print-scaling-supported', 'none')) 'print-scaling': [(_clave, 'none')],
      if (f != FormatoImpresion.pdf && s.g.de<(int, int)>('printer-resolution-supported').contains((s.ppp, s.ppp)))
        'printer-resolution': [(0x32, (s.ppp, s.ppp))],
    });
    // Los nombres, sin pasarse de lo que admite IPP.
    var nombre = p.nombre;
    while (utf8.encode(nombre).length > 120) {
      nombre = nombre.substring(0, nombre.length - 1);
    }
    final (r, l) = await _pedir(
        0x0002,
        {
          'requesting-user-name': [(_nombre, 'TotalAtril')],
          'job-name': [(_nombre, nombre)],
          'document-format': [(_tipo, f.tipo)],
        },
        trabajo: trabajo,
        archivo: archivo,
        espera: const Duration(minutes: 3),
        va: va);
    if (r >= 0x100) {
      throw FalloImpresora(
          switch (r) {
            0x040a => 'La impresora no entiende el formato de las hojas.',
            0x040b => 'La impresora no puede con ese papel o con esas opciones.',
            0x0403 || 0x0401 || 0x0402 => 'La impresora no deja imprimir a este aparato.',
            0x0506 => 'La impresora no acepta trabajos ahora mismo.',
            0x0507 => 'La impresora está ocupada. Prueba en un momento.',
            _ => 'La impresora no ha aceptado el trabajo.',
          },
          r);
    }
    _trabajo = l.where((g) => g.clase == 2).firstOrNull?.uno<int>('job-id');
  }

  /// Hasta que salgan las hojas, contando cómo va. Si deja de contestar, se da por mandado: false.
  Future<bool> seguir(void Function(String) cuenta, {Duration cada = const Duration(seconds: 2)}) async {
    final id = _trabajo;
    if (id == null) return false;
    var fallos = 0;
    while (true) {
      if (_parar) throw ImpresionParada();
      final Grupo g;
      try {
        final (r, l) = await _pedir(0x0009, {
          'job-id': [(_numero, id)],
          'requesting-user-name': [(_nombre, 'TotalAtril')],
          'requested-attributes': [for (final x in const ['job-state', 'job-state-reasons', 'job-impressions-completed', 'job-printer-state-reasons']) (_clave, x)],
        });
        // Las hay que olvidan el trabajo en cuanto acaban.
        if (r == 0x0406 || r == 0x0407) return true;
        final t = l.where((g) => g.clase == 2).firstOrNull;
        if (r >= 0x100 || t == null) return false;
        g = t;
        fallos = 0;
      } on FalloImpresora {
        if (_parar) throw ImpresionParada();
        if (++fallos == 3) return false;
        await Future<void>.delayed(cada);
        continue;
      }
      switch (g.uno<int>('job-state')) {
        case 9:
          return true;
        case 7:
          if (_parar) throw ImpresionParada();
          throw const FalloImpresora('Se ha cancelado en la impresora.');
        case 8:
          throw const FalloImpresora('La impresora ha dejado el trabajo a medias.');
        case final e:
          List<String> l = const [];
          try {
            final s = await mirar();
            if (s.atascada || e == 6) l = s.avisos;
          } on FalloImpresora {
            // Ya se verá en la siguiente vuelta.
          }
          cuenta(l.isNotEmpty ? '${l.first}: esperando…' : e == 5 ? 'Imprimiendo…' : 'En la cola de la impresora…');
      }
      await Future<void>.delayed(cada);
    }
  }

  /// Deja de mandar y, si ya había llegado, le pide que lo tire.
  Future<void> parar() async {
    _parar = true;
    if (_trabajo case final id?) {
      try {
        await _pedir(0x0008, {
          'job-id': [(_numero, id)],
          'requesting-user-name': [(_nombre, 'TotalAtril')],
        });
      } on FalloImpresora {
        // Puede que ya hubiera acabado.
      }
    }
  }
}

/// La guardada, donde esté ahora: se prueba su dirección de siempre y, si ya no es la suya, se la busca por la red.
/// null si no aparece.
Future<(Impresora, SabeImprimir)?> encontrar(Impresora i, {BuscadorImpresoras Function() buscador = BuscadorImpresoras.new}) async {
  Future<(Impresora, SabeImprimir)?> probar(Impresora x) async {
    final c = ConexionImpresora(x);
    try {
      final s = await c.mirar();
      // Otra impresora puede tener ahora esa dirección.
      if (i.uuid.isNotEmpty && s.uuid.isNotEmpty && i.uuid != s.uuid) return null;
      return (Impresora(x.nombre, c.impresora.url, s.uuid.isEmpty ? x.uuid : s.uuid), s);
    } on FalloImpresora {
      return null;
    } finally {
      c.cerrar();
    }
  }

  if (await probar(i) case final r?) return r;
  final b = buscador(), vista = Completer<(Impresora, SabeImprimir)?>(), probadas = <Uri>{};
  var pendientes = 1;
  void una((Impresora, SabeImprimir)? r) {
    pendientes--;
    if (!vista.isCompleted && (r != null || pendientes == 0)) vista.complete(r);
  }

  b.encontrados.addListener(() {
    for (final x in b.encontrados.value.where(i.esLaMisma)) {
      // Puede salir por varias puertas, y no todas abren.
      if (vista.isCompleted || !probadas.add(x.url)) continue;
      pendientes++;
      unawaited(probar(Impresora(i.nombre, x.url, i.uuid)).then(una));
    }
  });
  unawaited(b.buscar().then((_) => una(null), onError: (_) => una(null)));
  final r = await vista.future;
  b.cerrar();
  return r;
}
