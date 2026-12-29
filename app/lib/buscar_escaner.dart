import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:xml/xml.dart';

import 'escaner.dart';

/// Busca escáneres en la red: pregunta por los dos idiomas (mDNS para eSCL, WS-Discovery para WSD) y va avisando de los que contestan.
/// Un aparato que habla los dos sale una vez, por eSCL.
class BuscadorEscaneres {
  BuscadorEscaneres({this.mdns = 5353, this.wsd = 3702});

  /// Los puertos de cada pregunta (se cambian en las pruebas).
  final int mdns, wsd;

  final encontrados = ValueNotifier<List<Escaner>>(const []);
  final _porIp = <String, Escaner>{};
  final _puertas = <RawDatagramSocket>[];
  final _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 3)
    ..findProxy = ((_) => 'DIRECT')
    ..badCertificateCallback = ((_, _, _) => true); // solo se le pregunta qué es
  final _vistos = <String>{};
  bool _cerrado = false;

  static const _servicios = ['_uscan._tcp.local', '_uscans._tcp.local'];

  /// Con [direccion] (192.168.1.20), solo a ese aparato: por si la red no deja preguntar a todos.
  Future<void> buscar({String? direccion, Duration espera = const Duration(seconds: 6)}) async {
    final a = direccion == null ? null : InternetAddress.tryParse(direccion) ?? (await InternetAddress.lookup(direccion)).first;
    final desde = <InternetAddress>[InternetAddress.anyIPv4];
    if (a == null) {
      try {
        // Con la wifi y los datos a la vez, hay que preguntar por la wifi.
        for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
          desde.addAll(i.addresses);
        }
      } catch (e) {
        debugPrint('Sin interfaces de red: $e');
      }
    }
    for (final d in desde) {
      try {
        final s = await RawDatagramSocket.bind(d, 0);
        if (_cerrado) return s.close();
        _puertas.add(s);
        s.listen((e) {
          if (e != RawSocketEvent.read) return;
          for (var g = s.receive(); g != null; g = s.receive()) {
            _llega(s, g);
          }
        }, onError: (_) {});
      } catch (e) {
        debugPrint('Sin puerta en ${d.address}: $e');
      }
    }
    final fin = DateTime.now().add(espera);
    final directo = a == null ? null : _probarDirecto(a);
    // Un datagrama se puede perder: se pregunta varias veces.
    for (final ms in const [0, 500, 1200, 1800]) {
      await Future<void>.delayed(Duration(milliseconds: ms));
      if (_cerrado) return;
      for (final s in _puertas) {
        void mandar(List<int> b, String todos, int puerto) {
          try {
            s.send(b, a ?? InternetAddress(todos), puerto);
          } catch (_) {
            // Esta red no lo admite.
          }
        }

        mandar(preguntaDns([for (final x in _servicios) (x, 12)]), '224.0.0.251', mdns);
        mandar(utf8.encode(sobreSonda()), '239.255.255.250', wsd);
      }
    }
    await directo;
    final queda = fin.difference(DateTime.now());
    if (!queda.isNegative && !_cerrado) await Future<void>.delayed(queda);
  }

  void cerrar() {
    _cerrado = true;
    for (final s in _puertas) {
      s.close();
    }
    _http.close(force: true);
  }

  void _poner(String ip, Escaner e) {
    if (_cerrado || _porIp[ip]?.idioma == Idioma.escl) return;
    _porIp[ip] = e;
    encontrados.value = _porIp.values.toList()..sort((a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()));
  }

  void _llega(RawDatagramSocket s, Datagram g) {
    try {
      if (g.data.isNotEmpty && String.fromCharCodes(g.data.take(200)).trimLeft().startsWith('<')) {
        unawaited(_wsd(g).catchError((Object e) => debugPrint('WSD: $e')));
      } else {
        _dns(s, g);
      }
    } catch (e) {
      debugPrint('Respuesta rara de ${g.address.address}: $e');
    }
  }

  // ---- mDNS -----------------------------------------------------------------

  void _dns(RawDatagramSocket s, Datagram g) {
    final l = leerDns(g.data), ip = g.address.address;
    for (final r in l.where((r) => r.tipo == 12 && _servicios.contains(r.nombre.toLowerCase()))) {
      final quien = r.texto, srv = l.where((x) => x.tipo == 33 && x.nombre == quien).firstOrNull;
      if (srv == null) {
        // No ha contado dónde: se le pregunta a él.
        if (_vistos.add('$ip $quien')) s.send(preguntaDns([(quien, 33), (quien, 16)]), g.address, g.port);
        continue;
      }
      _servicio(ip, srv, l);
    }
    for (final srv in l.where((x) => x.tipo == 33 && _servicios.any((v) => x.nombre.toLowerCase().endsWith(v)))) {
      _servicio(ip, srv, l);
    }
  }

  void _servicio(String ip, RegistroDns srv, List<RegistroDns> l) {
    final txt = l.where((x) => x.tipo == 16 && x.nombre == srv.nombre).firstOrNull?.txt ?? const {};
    final seguro = srv.nombre.toLowerCase().endsWith(_servicios[1]);
    if (seguro && _porIp[ip]?.idioma == Idioma.escl) return;
    var ruta = txt['rs'] ?? 'eSCL';
    ruta = ruta.replaceAll(RegExp(r'^/+|/+$'), '');
    final nombre = (txt['ty'] ?? '').trim().isNotEmpty ? txt['ty']!.trim() : srv.nombre.split('._usc').first;
    _poner(ip, Escaner(nombre, Uri(scheme: seguro ? 'https' : 'http', host: ip, port: srv.puerto, path: '/$ruta'), Idioma.escl));
  }

  // ---- WSD ------------------------------------------------------------------

  Future<void> _wsd(Datagram g) async {
    final x = XmlDocument.parse(utf8.decode(g.data, allowMalformed: true)), ip = g.address.address;
    for (final m in x.descendantElements.where((e) => e.name.local == 'ProbeMatch')) {
      String de(String n) => m.descendantElements.where((e) => e.name.local == n).firstOrNull?.innerText.trim() ?? '';
      for (final u in de('XAddrs').split(RegExp(r'\s+')).map(Uri.tryParse).nonNulls) {
        if (u.scheme != 'http' && u.scheme != 'https' || !_vistos.add('$ip ${u.port}${u.path}')) continue;
        await _ficha(ip, u.replace(host: ip), de('Address'));
      }
    }
  }

  /// Le pide su ficha, donde pone cómo se llama y cuál es su puerta de escanear.
  Future<void> _ficha(String ip, Uri u, String quien) async {
    final p = await _http.postUrl(u);
    final b = utf8.encode(sobreFicha(quien));
    p.headers.set('Content-Type', 'application/soap+xml; charset=utf-8');
    p.contentLength = b.length;
    p.add(b);
    final r = await (await p.close()).timeout(const Duration(seconds: 8)).fold(BytesBuilder(), (x, y) => x..add(y));
    final x = XmlDocument.parse(utf8.decode(r.takeBytes(), allowMalformed: true));
    String de(String n) => x.descendantElements.where((e) => e.name.local == n).firstOrNull?.innerText.trim() ?? '';
    for (final h in x.descendantElements.where((e) => e.name.local == 'Hosted')) {
      if (!h.descendantElements.any((e) => e.name.local == 'Types' && e.innerText.contains('ScannerServiceType'))) continue;
      for (final a in h.descendantElements.where((e) => e.name.local == 'Address')) {
        final s = Uri.tryParse(a.innerText.trim());
        if (s == null || !s.scheme.startsWith('http')) continue;
        final modelo = de('ModelName'), marca = de('Manufacturer'), amigo = de('FriendlyName');
        final nombre = modelo.isEmpty
            ? (amigo.isEmpty ? 'Escáner' : amigo)
            : modelo.toLowerCase().startsWith(marca.toLowerCase()) ? modelo : '$marca $modelo';
        return _poner(ip, Escaner(nombre, s.replace(host: ip), Idioma.wsd));
      }
    }
  }

  /// Por si no contesta a preguntas sueltas: se llama a las puertas de costumbre.
  Future<void> _probarDirecto(InternetAddress a) => Future.wait([
        for (final (e, p) in const [('http', 80), ('http', 8080), ('https', 443), ('http', 9095)])
          () async {
            final u = Uri(scheme: e, host: a.address, port: p, path: '/eSCL');
            try {
              final q = await _http.getUrl(u.replace(path: '/eSCL/ScannerCapabilities'));
              final r = await (await q.close()).timeout(const Duration(seconds: 5)).fold(BytesBuilder(), (x, y) => x..add(y));
              final x = XmlDocument.parse(utf8.decode(r.takeBytes(), allowMalformed: true));
              final m = x.descendantElements.where((e) => e.name.local == 'MakeAndModel').firstOrNull?.innerText.trim();
              if (x.rootElement.name.local == 'ScannerCapabilities') _poner(a.address, Escaner(m ?? 'Escáner', u, Idioma.escl));
            } catch (_) {
              // Por ahí no.
            }
          }(),
      ]);
}

String sobreSonda() => sobre('http://schemas.xmlsoap.org/ws/2005/04/discovery/Probe', 'urn:schemas-xmlsoap-org:ws:2005:04:discovery',
    '<wsd:Probe><wsd:Types>wsdp:Device</wsd:Types></wsd:Probe>',
    responder: false);
String sobreFicha(String quien) => sobre('http://schemas.xmlsoap.org/ws/2004/09/transfer/Get', quien, '');

// ---- Lo justo de DNS --------------------------------------------------------

class RegistroDns {
  RegistroDns(this.nombre, this.tipo, {this.texto = '', this.puerto = 0, this.txt = const {}});
  final String nombre;

  /// 12 PTR, 16 TXT, 33 SRV
  final int tipo;
  final String texto;
  final int puerto;
  final Map<String, String> txt;
}

/// (nombre, tipo). Se pide que contesten solo a quien pregunta.
Uint8List preguntaDns(List<(String, int)> l) {
  final b = BytesBuilder()..add([0, 0, 0, 0, 0, l.length, 0, 0, 0, 0, 0, 0]);
  for (final (n, t) in l) {
    // El nombre del aparato puede llevar puntos: solo son separadores los del servicio.
    final i = n.indexOf('._usc');
    for (final p in [if (i > 0) n.substring(0, i), ...n.substring(i > 0 ? i + 1 : 0).split('.')]) {
      final x = utf8.encode(p);
      b
        ..addByte(x.length)
        ..add(x);
    }
    b.add([0, t >> 8, t & 255, 0x80, 1]);
  }
  return b.takeBytes();
}

List<RegistroDns> leerDns(Uint8List d) {
  final v = ByteData.sublistView(d), out = <RegistroDns>[];
  if (d.length < 12 || v.getUint16(2) & 0x8000 == 0) return out;
  // Los nombres repetidos se apuntan con un salto hacia atrás.
  (String, int) nombre(int i) {
    final partes = <String>[];
    var fin = -1;
    for (var saltos = 0; saltos < 40;) {
      final n = d[i];
      if (n == 0) return (partes.join('.'), fin < 0 ? i + 1 : fin);
      if (n >= 0xc0) {
        if (fin < 0) fin = i + 2;
        i = v.getUint16(i) & 0x3fff;
        saltos++;
      } else {
        partes.add(utf8.decode(d.sublist(i + 1, i + 1 + n), allowMalformed: true));
        i += n + 1;
      }
    }
    throw const FormatException('Nombre sin fin');
  }

  var i = 12;
  for (var q = v.getUint16(4); q > 0; q--) {
    i = nombre(i).$2 + 4;
  }
  for (var r = v.getUint16(6) + v.getUint16(8) + v.getUint16(10); r > 0 && i < d.length; r--) {
    final (n, j) = nombre(i);
    final tipo = v.getUint16(j), largo = v.getUint16(j + 8), a = j + 10;
    i = a + largo;
    if (i > d.length) break;
    switch (tipo) {
      case 12:
        out.add(RegistroDns(n, 12, texto: nombre(a).$1));
      case 33:
        out.add(RegistroDns(n, 33, puerto: v.getUint16(a + 4), texto: nombre(a + 6).$1));
      case 16:
        final m = <String, String>{};
        for (var k = a; k < i;) {
          final z = d[k], s = utf8.decode(d.sublist(k + 1, (k + 1 + z).clamp(0, d.length)), allowMalformed: true), e = s.indexOf('=');
          if (e > 0) m[s.substring(0, e).toLowerCase()] = s.substring(e + 1);
          k += z + 1;
        }
        out.add(RegistroDns(n, 16, txt: m));
    }
  }
  return out;
}
