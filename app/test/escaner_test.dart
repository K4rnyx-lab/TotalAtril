// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Escanear por la red, con impresoras de mentira que contestan como las de verdad.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:totalatril/buscar_escaner.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/archivos.dart';
import 'package:totalatril/documento.dart';
import 'package:totalatril/escanear.dart';
import 'package:totalatril/escaner.dart';
import 'package:totalatril/imagen_pdf.dart';
import 'package:totalatril/taller.dart';

import 'cabe.dart';
import 'fuentes_de_prueba.dart';
import 'inicio_test.dart' show foto, poner, Falsos;

final _lib = Platform.environment['PDFIUM_LIB'];

/// Un JPEG de verdad de 850 × 1100 (letter a 100 ppp), con la esquina de arriba a la izquierda negra.
final hojaJpg = File('test/hoja.jpg').readAsBytesSync();

const _capsEscl = '''<?xml version="1.0"?>
<scan:ScannerCapabilities xmlns:scan="http://schemas.hp.com/imaging/escl/2011/05/03" xmlns:pwg="http://www.pwg.org/schemas/2010/12/sm">
<pwg:MakeAndModel>Prueba 1</pwg:MakeAndModel>
<scan:Platen><scan:PlatenInputCaps><scan:MaxWidth>2550</scan:MaxWidth><scan:MaxHeight>3508</scan:MaxHeight>
<scan:SettingProfiles><scan:SettingProfile><scan:ColorModes><scan:ColorMode>BlackAndWhite1</scan:ColorMode><scan:ColorMode>Grayscale8</scan:ColorMode><scan:ColorMode>RGB24</scan:ColorMode></scan:ColorModes>
<scan:DocumentFormats><pwg:DocumentFormat>application/pdf</pwg:DocumentFormat><pwg:DocumentFormat>image/jpeg</pwg:DocumentFormat><scan:DocumentFormatExt>image/jpeg</scan:DocumentFormatExt></scan:DocumentFormats>
<scan:SupportedResolutions><scan:DiscreteResolutions>
<scan:DiscreteResolution><scan:XResolution>300</scan:XResolution><scan:YResolution>300</scan:YResolution></scan:DiscreteResolution>
<scan:DiscreteResolution><scan:XResolution>100</scan:XResolution><scan:YResolution>100</scan:YResolution></scan:DiscreteResolution>
</scan:DiscreteResolutions></scan:SupportedResolutions></scan:SettingProfile></scan:SettingProfiles></scan:PlatenInputCaps></scan:Platen>
<scan:Adf><scan:AdfSimplexInputCaps><scan:MaxWidth>2550</scan:MaxWidth><scan:MaxHeight>4200</scan:MaxHeight>
<scan:SettingProfiles><scan:SettingProfile><scan:ColorModes><scan:ColorMode>Grayscale8</scan:ColorMode></scan:ColorModes>
<scan:SupportedResolutions><scan:XResolutionRange><scan:Min>100</scan:Min><scan:Max>300</scan:Max></scan:XResolutionRange></scan:SupportedResolutions></scan:SettingProfile></scan:SettingProfiles>
</scan:AdfSimplexInputCaps></scan:Adf></scan:ScannerCapabilities>''';

String _soap(String cuerpo) => '<?xml version="1.0"?><SOAP-ENV:Envelope xmlns:SOAP-ENV="http://www.w3.org/2003/05/soap-envelope" '
    'xmlns:wscn="http://schemas.microsoft.com/windows/2006/08/wdp/scan" xmlns:wsa="http://schemas.xmlsoap.org/ws/2004/08/addressing" '
    'xmlns:d="http://schemas.xmlsoap.org/ws/2005/04/discovery"><SOAP-ENV:Body>$cuerpo</SOAP-ENV:Body></SOAP-ENV:Envelope>';

String _lado(String n, String s) => '<wscn:$n>${s == 'Platen' ? '' : ''}'
    '<wscn:${s}Resolutions><wscn:Widths><wscn:Width>100</wscn:Width><wscn:Width>300</wscn:Width></wscn:Widths>'
    '<wscn:Heights><wscn:Height>100</wscn:Height><wscn:Height>300</wscn:Height><wscn:Height>600</wscn:Height></wscn:Heights></wscn:${s}Resolutions>'
    '<wscn:${s}Color><wscn:ColorEntry>RGB24</wscn:ColorEntry><wscn:ColorEntry>Grayscale8</wscn:ColorEntry></wscn:${s}Color>'
    '<wscn:${s}MinimumSize><wscn:Width>1</wscn:Width><wscn:Height>1</wscn:Height></wscn:${s}MinimumSize>'
    '<wscn:${s}MaximumSize><wscn:Width>8500</wscn:Width><wscn:Height>11700</wscn:Height></wscn:${s}MaximumSize></wscn:$n>';

/// Una multifunción que habla los dos idiomas.
class Impresora {
  late final HttpServer s;
  RawDatagramSocket? dns, wsd;
  int arriba = 0, ocupada = 0, preparando = 0;
  bool atasco = false, hablaEscl = true, sinSrv = false;
  final pedidos = <String>[], borrados = <String>[];

  Future<void> encender() async {
    s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    s.listen(_http);
    dns = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    dns!.listen((e) {
      final g = e == RawSocketEvent.read ? dns!.receive() : null;
      if (g != null && hablaEscl) dns!.send(_dns(g.data), g.address, g.port);
    });
    wsd = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    wsd!.listen((e) {
      final g = e == RawSocketEvent.read ? wsd!.receive() : null;
      if (g == null) return;
      expect(utf8.decode(g.data), contains('discovery/Probe'));
      // La dirección que dice tener no es por la que se la encuentra.
      final r = '<d:ProbeMatches><d:ProbeMatch><wsa:EndpointReference><wsa:Address>urn:uuid:abc</wsa:Address></wsa:EndpointReference>'
          '<d:Types>wsdp:Device wprt:PrintDeviceType wscn:ScanDeviceType</d:Types><d:XAddrs>http://10.9.9.9:${s.port}/ficha</d:XAddrs></d:ProbeMatch></d:ProbeMatches>';
      wsd!.send(utf8.encode(_soap(r)), g.address, g.port);
    });
  }

  Future<void> apagar() async {
    dns?.close();
    wsd?.close();
    await s.close(force: true);
  }

  static List<int> _n(String x) => [for (final p in x.split('.')) ...[utf8.encode(p).length, ...utf8.encode(p)], 0];
  Uint8List _dns(Uint8List q) {
    const sv = '_uscan._tcp.local';
    final pideTodos = String.fromCharCodes(q).contains('_uscans');
    final quien = [9, ...utf8.encode('Láser 1.')]; // un punto dentro del nombre
    final b = BytesBuilder();
    var n = 0;
    void poner(List<int> nombre, int tipo, List<int> d) {
      n++;
      b.add([...nombre, 0, tipo, 0, 1, 0, 0, 0, 10, d.length >> 8, d.length & 255, ...d]);
    }

    // El nombre del servicio está en el 12; el del aparato apunta a él.
    if (pideTodos) poner(_n(sv), 12, [...quien, 0xc0, 12]);
    final completo = pideTodos ? [...quien, 0xc0, 12] : [...quien, ..._n(sv)];
    if (!sinSrv || !pideTodos) {
      poner(completo, 33, [0, 0, 0, 0, s.port >> 8, s.port & 255, ..._n('laser.local')]);
      poner(completo, 16, [for (final t in ['ty=Marca Láser 1', 'rs=/eSCL/']) ...[utf8.encode(t).length, ...utf8.encode(t)]]);
    }
    return Uint8List.fromList([0, 0, 0x84, 0, 0, 0, 0, n, 0, 0, 0, 0, ...b.takeBytes()]);
  }

  Future<void> _http(HttpRequest q) async {
    final cuerpo = await utf8.decoder.bind(q).join(), r = q.response, ruta = q.uri.path;
    void xml(String x) => r
      ..headers.set('Content-Type', 'application/soap+xml')
      ..add(utf8.encode(x));
    void fallo(String c) {
      r.statusCode = 500;
      xml(_soap('<SOAP-ENV:Fault><SOAP-ENV:Code><SOAP-ENV:Value>x</SOAP-ENV:Value><SOAP-ENV:Subcode><SOAP-ENV:Value>wscn:$c</SOAP-ENV:Value></SOAP-ENV:Subcode></SOAP-ENV:Code></SOAP-ENV:Fault>'));
    }

    if (cuerpo.isNotEmpty) pedidos.add(cuerpo);
    if (ruta == '/eSCL/ScannerCapabilities') {
      hablaEscl ? xml(_capsEscl) : r.statusCode = 404;
    } else if (ruta == '/eSCL/ScannerStatus') {
      xml('<s:ScannerStatus xmlns:s="a" xmlns:p="b"><p:State>Idle</p:State><s:AdfState>${atasco ? 'ScannerAdfJam' : arriba > 0 ? 'ScannerAdfLoaded' : 'ScannerAdfEmpty'}</s:AdfState></s:ScannerStatus>');
    } else if (ruta == '/eSCL/ScanJobs') {
      if (ocupada-- > 0) {
        r.statusCode = 503;
      } else {
        r
          ..statusCode = 201
          ..headers.set('Location', 'http://impresora-de-casa.hp/eSCL/ScanJobs/7/');
      }
    } else if (ruta == '/eSCL/ScanJobs/7/NextDocument') {
      final platen = pedidos.last.contains('Platen');
      if (preparando-- > 0) {
        r.statusCode = 503;
      } else if (platen || arriba-- > 0 && !atasco) {
        r
          ..headers.set('Content-Type', 'image/jpeg')
          ..add(hojaJpg);
      } else {
        arriba = 0;
        r.statusCode = 404;
      }
    } else if (q.method == 'DELETE') {
      borrados.add(ruta);
    } else if (ruta == '/ficha') {
      expect(cuerpo, contains('urn:uuid:abc'));
      xml(_soap('<m:Metadata xmlns:m="m" xmlns:p="p"><p:ThisModel><p:Manufacturer>Marca</p:Manufacturer><p:ModelName>DCP Láser</p:ModelName></p:ThisModel>'
          '<p:Hosted><wsa:EndpointReference><wsa:Address>http://10.9.9.9:${s.port}/imprimir</wsa:Address></wsa:EndpointReference><p:Types>wprt:PrinterServiceType</p:Types></p:Hosted>'
          '<p:Hosted><wsa:EndpointReference><wsa:Address>http://10.9.9.9:${s.port}/escanear</wsa:Address></wsa:EndpointReference><p:Types>wscn:ScannerServiceType</p:Types></p:Hosted></m:Metadata>'));
    } else if (ruta == '/escanear' && cuerpo.contains('ScannerConfiguration')) {
      xml(_soap('<wscn:ScannerConfiguration><wscn:DeviceSettings><wscn:FormatsSupported><wscn:FormatValue>dib</wscn:FormatValue><wscn:FormatValue>exif</wscn:FormatValue></wscn:FormatsSupported></wscn:DeviceSettings>'
          '${_lado('Platen', 'Platen')}<wscn:ADF><wscn:ADFSupportsDuplex>0</wscn:ADFSupportsDuplex>${_lado('ADFFront', 'ADF')}</wscn:ADF></wscn:ScannerConfiguration>'));
    } else if (ruta == '/escanear' && cuerpo.contains('ScannerStatus')) {
      xml(_soap('<wscn:ScannerStatus><wscn:ScannerState>${ocupada > 0 ? 'Stopped' : 'Idle'}</wscn:ScannerState><wscn:ScannerStateReasons><wscn:ScannerStateReason>${ocupada > 0 ? 'LampWarming' : atasco ? 'MediaJam' : 'None'}</wscn:ScannerStateReason></wscn:ScannerStateReasons></wscn:ScannerStatus>'));
    } else if (ruta == '/escanear' && cuerpo.contains('CreateScanJobRequest')) {
      ocupada-- > 0
          ? fallo('ServerErrorTemporaryError')
          : cuerpo.contains('>ADF<') && arriba == 0
              ? fallo('ServerErrorNotAcceptingJobs')
              : xml(_soap('<wscn:CreateScanJobResponse><wscn:JobId>5</wscn:JobId><wscn:JobToken>a&amp;b</wscn:JobToken></wscn:CreateScanJobResponse>'));
    } else if (ruta == '/escanear' && cuerpo.contains('RetrieveImageRequest')) {
      expect(cuerpo, contains('<sca:JobToken>a&amp;b</sca:JobToken>'));
      if (atasco || pedidos.lastWhere((x) => x.contains('CreateScanJobRequest')).contains('>ADF<') && arriba-- <= 0) {
        arriba = 0;
        fallo('ClientErrorNoImagesAvailable');
      } else {
        r
          ..headers.set('Content-Type', 'multipart/related; type="application/xop+xml"; boundary="==lim=="; start="<1>"')
          ..add(utf8.encode('\r\n--==lim==\r\nContent-Type: application/xop+xml\r\n\r\n${_soap('ok')}\r\n--==lim==\r\nContent-Type: application/binary\r\nContent-ID: <2>\r\n\r\n'))
          ..add(hojaJpg)
          ..add(utf8.encode('\r\n--==lim==--\r\n'));
      }
    } else if (ruta == '/escanear' && cuerpo.contains('CancelJob')) {
      borrados.add('wsd');
    } else {
      r.statusCode = 404;
    }
    await r.close();
  }
}

Future<List<Escaner>> buscarEn(Impresora i, {String? direccion}) async {
  final b = BuscadorEscaneres(mdns: i.dns!.port, wsd: i.wsd!.port);
  await b.buscar(direccion: direccion ?? '127.0.0.1', espera: Duration.zero);
  b.cerrar();
  return b.encontrados.value;
}

class _Disco extends ArchivosDisco {
  _Disco(this.d);
  final Directory d;
  @override
  Future<Elemento?> elegirCarpeta({String? desde, Unidad? unidad, bool escribir = false}) async => Elemento(d.path, 'Escaneadas', carpeta: true);
}

/// Encuentra la impresora de mentira en vez de preguntar a la red.
class _Busca extends BuscadorEscaneres {
  _Busca(this.i, this.hay);
  final Impresora i;
  final bool hay;
  @override
  Future<void> buscar({String? direccion, Duration espera = Duration.zero}) async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    if (hay || direccion != null) {
      encontrados.value = [Escaner('Marca Láser 1', Uri.parse('http://127.0.0.1:${i.s.port}/eSCL'), Idioma.escl)];
    }
  }
}

void main() {
  setUpAll(() async {
    await cargarFuentes();
    HttpOverrides.global = null;
    if (_lib != null) {
      Pdfrx.pdfiumModulePath = _lib;
      await pdfrxInitialize();
    }
  });
  late Impresora i;
  setUp(() async {
    Conexion.pausa = const Duration(milliseconds: 5);
    i = Impresora();
    await i.encender();
  });
  tearDown(() => i.apagar());

  Escaner escl() => Escaner('E', Uri.parse('http://127.0.0.1:${i.s.port}/eSCL'), Idioma.escl);
  Escaner wsd() => Escaner('W', Uri.parse('http://127.0.0.1:${i.s.port}/escanear'), Idioma.wsd);
  const a4 = (8.27, 11.69);

  test('se encuentra por los dos idiomas', () async {
    var l = await buscarEn(i);
    expect((l.single.nombre, l.single.idioma, '${l.single.url}'), ('Marca Láser 1', Idioma.escl, 'http://127.0.0.1:${i.s.port}/eSCL'));
    i.sinSrv = true;
    l = await buscarEn(i);
    expect(l.single.nombre, 'Marca Láser 1');
    i.hablaEscl = false;
    l = await buscarEn(i);
    expect((l.single.nombre, l.single.idioma, '${l.single.url}'), ('Marca DCP Láser', Idioma.wsd, 'http://127.0.0.1:${i.s.port}/escanear'));
    expect(Escaner.leer(jsonDecode(jsonEncode(l.single.json)))!.json, l.single.json);
    expect(Escaner.leer({'nombre': 'x', 'url': '', 'idioma': 'wsd'}), isNull);
  });

  for (final (n, e) in [('eSCL', escl), ('WSD', wsd)]) {
    group(n, () {
      late Conexion c;
      late Capacidades k;
      setUp(() async {
        c = Conexion(e());
        k = await c.capacidades();
      });
      tearDown(() => c.cerrar());
      Pedido p(Origen o) => Pedido(o, ColorEscaneo.gris, 100, a4.$1, a4.$2);

      test('lo que admite, y una hoja del cristal', () async {
        expect(k.origenes.keys, [Origen.cristal, Origen.alimentador]);
        expect(k.origenes[Origen.cristal]!.ppp, [100, 300]);
        expect(k.origenes[Origen.cristal]!.colores, {ColorEscaneo.gris, ColorEscaneo.color});
        i
          ..ocupada = 2
          ..preparando = 2;
        final l = await c.escanear(k, p(Origen.cristal)).toList();
        expect(l.single, hojaJpg);
        expect(i.pedidos.join(), contains('Grayscale8'));
      });

      test('todas las del alimentador, vacío y atasco', () async {
        await expectLater(c.escanear(k, p(Origen.alimentador)).toList(), throwsA(isA<FalloEscaner>().having((f) => f.mensaje, '', contains('No hay hojas'))));
        i.arriba = 3;
        expect(await c.escanear(k, p(Origen.alimentador)).length, 3);
        i
          ..arriba = 3
          ..atasco = true;
        await expectLater(c.escanear(k, p(Origen.alimentador)).toList(), throwsA(isA<FalloEscaner>().having((f) => f.mensaje, '', contains(n == 'eSCL' ? 'atascado' : ''))));
      });

      test('cancelar a medias', () async {
        i.arriba = 50;
        var hojas = 0;
        await expectLater(() async {
          await for (final _ in c.escanear(k, p(Origen.alimentador))) {
            if (++hojas == 2) await c.cancelar();
          }
        }(), throwsA(isA<Cancelado>()));
        expect(hojas, 2);
        expect(i.borrados, [n == 'eSCL' ? '/eSCL/ScanJobs/7' : 'wsd']);
      });
    });
  }

  test('no contesta nadie', () async {
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0), puerto = s.port;
    await s.close();
    final c = Conexion(Escaner('x', Uri.parse('http://127.0.0.1:$puerto/eSCL'), Idioma.escl));
    await expectLater(c.capacidades(), throwsA(isA<FalloEscaner>()));
  });

  testWidgets('a PDF, a su tamaño y girada', (t) async {
    await t.runAsync(() async {
      final d = Directory.systemTemp.createTempSync('esc');
      final f = '${d.path}/h.jpg';
      File(f).writeAsBytesSync(hojaJpg);
      await imagenesAPdf([f, f, f, f], '${d.path}/s.pdf', escaneos: [for (var g = 0; g < 4; g++) (ppp: 100, hoja: const Size(595.44, 702), cuartos: g)]);
      final doc = await Documento.abrir(['${d.path}/s.pdf']);
      for (final (p, esquina) in const [(0, Offset(0, 0)), (1, Offset(1, 0)), (2, Offset(1, 1)), (3, Offset(0, 1))]) {
        final z = doc.tamano(p);
        expect((z.width.round(), z.height.round()), p.isEven ? (595, 702) : (702, 595));
        final i = await doc.dibujar(p, Offset.zero & z, z.width.round(), z.height.round());
        final b = (await i.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        int gris(Offset e) {
          final x = e.dx == 0 ? 15 : i.width - 16, y = e.dy == 0 ? 15 : i.height - 16;
          return b.getUint8((y * i.width + x) * 4);
        }

        for (final e in const [Offset(0, 0), Offset(1, 0), Offset(1, 1), Offset(0, 1)]) {
          expect(gris(e) < 60, e == esquina, reason: 'página $p, esquina $e: ${gris(e)}');
        }
      }
      doc.cerrar();
      d.deleteSync(recursive: true);
    });
  });

  Future<void> pasa(WidgetTester t, [int n = 8]) async {
    for (var k = 0; k < n; k++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 80));
    }
  }

  for (final (n, z) in const [('movil', Size(384, 832)), ('tumbado', Size(832, 384)), ('tableta', Size(800, 1280)), ('tableta_tumbada', Size(1280, 800))]) {
    testWidgets('la pantalla: $n', (t) async {
      enNegrita(t);
      t.view.physicalSize = z;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final d = Directory.systemTemp.createTempSync('esc'), a = Ajustes();
      Taller.base = Directory('${d.path}/taller');
      Reciente? sale;
      var hay = false;
      await t.pumpWidget(RepaintBoundary(
          key: const Key('foto'),
          child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ThemeData(colorSchemeSeed: const Color(0xff0057b8)),
              home: Builder(
                  builder: (c) => TextButton(
                      onPressed: () async => sale = await Navigator.of(c).push(MaterialPageRoute<Reciente>(
                          builder: (_) => PantallaEscanear(archivos: _Disco(d), ajustes: a, buscador: () => _Busca(i, hay)))),
                      child: const Text('ir'))))));
      Future<void> tocar(Finder f) async {
        await t.tap(f, warnIfMissed: false);
        await pasa(t);
        expect(malCortados(t), isEmpty);
        expect(escondido(t), 0);
      }

      await tocar(find.text('ir'));
      expect(find.text('No se ha encontrado ninguno'), findsOneWidget);
      await foto(t, 'es_${n}_nada');
      await tocar(find.text('No se ha encontrado ninguno'));
      await foto(t, 'es_${n}_aparatos');
      hay = true;
      await tocar(find.text('Buscar otra vez'));
      expect(find.text('Listo para escanear'), findsOneWidget);
      expect(a.escaner?.nombre, 'Marca Láser 1');
      await tocar(find.byTooltip('Desde'));
      await foto(t, 'es_${n}_desde');
      await tocar(find.text('El alimentador'));
      await tocar(find.text('Escanear'));
      expect(find.textContaining('No hay hojas'), findsOneWidget);
      await foto(t, 'es_${n}_vacio');
      await t.pump(const Duration(seconds: 6));
      await pasa(t);
      i.arriba = 2;
      await tocar(find.text('Escanear'));
      await pasa(t, 14);
      expect(find.text('2 de 2'), findsOneWidget);
      await tocar(find.byTooltip('Moverla antes'));
      await tocar(find.byTooltip('Mejorar la hoja'));
      await tocar(find.byTooltip('Aspecto'));
      await tocar(find.text('Limpia, en grises'));
      await foto(t, 'es_${n}_mejorar');
      await tocar(find.text('Listo'));
      await pasa(t, 14);
      expect([for (final h in t.state<PantallaEscanearState>(find.byType(PantallaEscanear)).hojas) h.hecha != null], [true, false]);
      await tocar(find.byTooltip('Girar la hoja'));
      await foto(t, 'es_${n}_dos');
      await tocar(find.text('Guardar…'));
      await t.enterText(find.byType(TextField), 'vals de ana');
      await t.pump();
      await tocar(find.text('Guardar'));
      for (var k = 0; k < 20 && sale == null; k++) {
        await pasa(t);
      }
      expect((sale?.nombre, a.escaneadas?.id, a.comoEscanear.origen), ('Vals de ana.pdf', d.path, Origen.alimentador));
      await t.runAsync(() async {
        final doc = await Documento.abrir([...sale!.ids]);
        // A 300 ppp, la hoja de prueba es pequeña: 850 × 1100 puntos.
        expect((doc.paginas, doc.tamano(0).width.round(), doc.tamano(1).width.round()), (2, 264, 204));
        doc.cerrar();
      });
      await t.pump(const Duration(seconds: 8));
      d.deleteSync(recursive: true);
    });
  }

  for (final (n, z) in const [('movil', Size(360, 780)), ('tumbado', Size(780, 360)), ('tableta', Size(800, 1280))]) {
    testWidgets('en Inicio: $n', (t) async {
      enNegrita(t);
      await poner(t, Falsos(), Ajustes(), z);
      expect(find.text('Escanear'), findsOneWidget);
      expect(malCortados(t), isEmpty);
      await foto(t, 'es_inicio_$n');
    });
  }
}
