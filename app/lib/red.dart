// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// La conexión de este aparato.
class RedPropia {
  const RedPropia();
  static const _canal = MethodChannel('totalatril/red');

  Future<T?> _pedir<T>(String que, [Object? con]) async {
    try {
      return await _canal.invokeMethod<T>(que, con);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('Red: ${e.message} ${e.details}');
      return null;
    }
  }

  /// La dirección en la wifi o el cable. null si no está en ninguna red.
  Future<String?> direccion() async {
    if (Platform.isAndroid) return (await _pedir<Map<Object?, Object?>>('estado'))?['ip'] as String?;
    for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      return i.addresses.first.address;
    }
    return null;
  }

  /// Habla por la wifi aunque no tenga internet, como la que crea una impresora. Al acabar, con false.
  Future<void> porLaWifi(bool si) => _pedir<void>('porLaWifi', si);

  /// Abre una página en el navegador. false si no hay con qué.
  Future<bool> web(String u) async => Platform.isWindows ? (await Process.run('rundll32', ['url.dll,FileProtocolHandler', u])).exitCode == 0 : await _pedir<bool>('web', u) ?? false;

  Future<void> ajustesWifi() async => Platform.isWindows ? await Process.run('cmd', ['/c', 'start', 'ms-settings:network-wifi']) : await _pedir<void>('ajustes', 'wifi');
  Future<void> ajustesImprimir() async => Platform.isWindows ? await Process.run('cmd', ['/c', 'start', 'ms-settings:printers']) : await _pedir<void>('ajustes', 'imprimir');
}

/// Busca aparatos en la red preguntando a todos a la vez (mDNS y, si hace falta, WS-Discovery) y va avisando de los que contestan.
/// Lo que se busca lo dice quien la extiende. Un aparato sale una sola vez, por su IP.
abstract class BuscadorRed<T> {
  BuscadorRed({this.mdns = 5353, this.wsd = 3702});

  /// Los puertos de cada pregunta (se cambian en las pruebas).
  final int mdns, wsd;

  final encontrados = ValueNotifier<List<T>>(const []);
  final porIp = <String, T>{};
  final _puertas = <RawDatagramSocket>[];
  final http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 3)
    ..findProxy = ((_) => 'DIRECT')
    ..badCertificateCallback = ((_, _, _) => true); // solo se le pregunta qué es
  final vistos = <String>{};
  bool cerrado = false;

  /// '_ipp._tcp.local'…
  List<String> get servicios;
  String nombreDe(T x);

  /// Ha contestado que tiene uno de los [servicios]. [txt] es lo que cuenta de sí mismo.
  void servicio(String ip, RegistroDns srv, Map<String, String> txt);

  /// La pregunta de WS-Discovery, si se usa, y su respuesta.
  String? sonda() => null;
  Future<void> llegaXml(Datagram g) async {}

  /// Por si no contesta a preguntas sueltas: se llama a las puertas de costumbre.
  Future<void> probarDirecto(InternetAddress a);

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
        if (cerrado) return s.close();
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
    final directo = a == null ? null : probarDirecto(a);
    // Un datagrama se puede perder: se pregunta varias veces.
    for (final ms in const [0, 500, 1200, 1800]) {
      await Future<void>.delayed(Duration(milliseconds: ms));
      if (cerrado) return;
      for (final s in _puertas) {
        void mandar(List<int> b, String todos, int puerto) {
          try {
            s.send(b, a ?? InternetAddress(todos), puerto);
          } catch (_) {
            // Esta red no lo admite.
          }
        }

        mandar(preguntaDns([for (final x in servicios) (x, 12)]), '224.0.0.251', mdns);
        if (sonda() case final p?) mandar(utf8.encode(p), '239.255.255.250', wsd);
      }
    }
    await directo;
    final queda = fin.difference(DateTime.now());
    if (!queda.isNegative && !cerrado) await Future<void>.delayed(queda);
  }

  void cerrar() {
    cerrado = true;
    for (final s in _puertas) {
      s.close();
    }
    http.close(force: true);
  }

  void poner(String ip, T x) {
    if (cerrado) return;
    porIp[ip] = x;
    encontrados.value = porIp.values.toList()..sort((a, b) => nombreDe(a).toLowerCase().compareTo(nombreDe(b).toLowerCase()));
  }

  void _llega(RawDatagramSocket s, Datagram g) {
    try {
      if (g.data.isNotEmpty && String.fromCharCodes(g.data.take(200)).trimLeft().startsWith('<')) {
        unawaited(llegaXml(g).catchError((Object e) => debugPrint('WSD: $e')));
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
    for (final r in l.where((r) => r.tipo == 12 && servicios.contains(r.nombre.toLowerCase()))) {
      final quien = r.texto, srv = l.where((x) => x.tipo == 33 && x.nombre == quien).firstOrNull;
      if (srv == null) {
        // No ha contado dónde: se le pregunta a él.
        if (vistos.add('$ip $quien')) s.send(preguntaDns([(quien, 33), (quien, 16)]), g.address, g.port);
        continue;
      }
      _con(s, g, srv, l);
    }
    for (final srv in l.where((x) => x.tipo == 33 && servicios.any((v) => x.nombre.toLowerCase().endsWith(v)))) {
      _con(s, g, srv, l);
    }
    // Lo que cuenta de sí mismo puede llegar aparte, si no cabía.
    for (final t in l.where((x) => x.tipo == 16)) {
      if (_srv['$ip ${t.nombre}'] case final srv? when !l.any((x) => x.tipo == 33 && x.nombre == t.nombre)) _contado(ip, srv, t.txt);
    }
  }

  void _contado(String ip, RegistroDns srv, Map<String, String> txt) {
    _contados.add('$ip ${srv.nombre}');
    servicio(ip, srv, txt);
  }

  final _srv = <String, RegistroDns>{};
  void _con(RawDatagramSocket s, Datagram g, RegistroDns srv, List<RegistroDns> l) {
    final ip = g.address.address, k = '$ip ${srv.nombre}', txt = l.where((x) => x.tipo == 16 && x.nombre == srv.nombre).firstOrNull;
    if (txt == null || txt.txt.isEmpty) {
      // Ya se sabe todo de él.
      if (_contados.contains(k)) return;
      _srv[k] = srv;
      if (vistos.add('txt $k')) s.send(preguntaDns([(srv.nombre, 16)]), g.address, g.port);
    } else {
      _contados.add(k);
    }
    servicio(ip, srv, txt?.txt ?? const {});
  }

  final _contados = <String>{};
}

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
    final i = n.indexOf(RegExp(r'\._[a-z]+\._tcp'));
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
