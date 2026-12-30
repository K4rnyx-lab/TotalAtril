// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:xml/xml.dart';

import 'escaner.dart';
import 'red.dart';

/// Busca escáneres en la red: pregunta por los dos idiomas (mDNS para eSCL, WS-Discovery para WSD).
/// Un aparato que habla los dos sale una vez, por eSCL.
class BuscadorEscaneres extends BuscadorRed<Escaner> {
  BuscadorEscaneres({super.mdns, super.wsd});

  @override
  List<String> get servicios => const ['_uscan._tcp.local', '_uscans._tcp.local'];
  @override
  String nombreDe(Escaner x) => x.nombre;
  @override
  String? sonda() => sobreSonda();

  void _poner(String ip, Escaner e) {
    if (porIp[ip]?.idioma != Idioma.escl) poner(ip, e);
  }

  @override
  void servicio(String ip, RegistroDns srv, Map<String, String> txt) {
    final seguro = srv.nombre.toLowerCase().endsWith(servicios[1]);
    if (seguro && porIp[ip]?.idioma == Idioma.escl) return;
    var ruta = txt['rs'] ?? 'eSCL';
    ruta = ruta.replaceAll(RegExp(r'^/+|/+$'), '');
    final nombre = (txt['ty'] ?? '').trim().isNotEmpty ? txt['ty']!.trim() : srv.nombre.split('._usc').first;
    _poner(ip, Escaner(nombre, Uri(scheme: seguro ? 'https' : 'http', host: ip, port: srv.puerto, path: '/$ruta'), Idioma.escl));
  }

  // ---- WSD ------------------------------------------------------------------

  @override
  Future<void> llegaXml(Datagram g) async {
    final x = XmlDocument.parse(utf8.decode(g.data, allowMalformed: true)), ip = g.address.address;
    for (final m in x.descendantElements.where((e) => e.name.local == 'ProbeMatch')) {
      String de(String n) => m.descendantElements.where((e) => e.name.local == n).firstOrNull?.innerText.trim() ?? '';
      for (final u in de('XAddrs').split(RegExp(r'\s+')).map(Uri.tryParse).nonNulls) {
        if (u.scheme != 'http' && u.scheme != 'https' || !vistos.add('$ip ${u.port}${u.path}')) continue;
        await _ficha(ip, u.replace(host: ip), de('Address'));
      }
    }
  }

  /// Le pide su ficha, donde pone cómo se llama y cuál es su puerta de escanear.
  Future<void> _ficha(String ip, Uri u, String quien) async {
    final p = await http.postUrl(u);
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

  @override
  Future<void> probarDirecto(InternetAddress a) => Future.wait([
        for (final (e, p) in const [('http', 80), ('http', 8080), ('https', 443), ('http', 9095)])
          () async {
            final u = Uri(scheme: e, host: a.address, port: p, path: '/eSCL');
            try {
              final q = await http.getUrl(u.replace(path: '/eSCL/ScannerCapabilities'));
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
