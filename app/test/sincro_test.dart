// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Las notas en varios aparatos, con un Google de mentira: entrar con un código, subir, traer, cambios a la vez, eliminar y fotos.
import 'dart:async' show unawaited;
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:totalatril/abridor.dart';
import 'package:totalatril/ajustes.dart';
import 'package:totalatril/apuntes.dart';
import 'package:totalatril/apuntes_ui.dart';
import 'package:totalatril/nube.dart';
import 'package:totalatril/sincro.dart';
import 'package:totalatril/trazos.dart';

import 'cabe.dart';
import 'colecciones_test.dart' show CarpetaConPdf;
import 'fuentes_de_prueba.dart';
import 'inicio_test.dart' show foto;

class _Google {
  late HttpServer s;
  final archivos = <String, (Map<String, dynamic>, List<int>)>{};
  int preguntas = 0, esperas = 1, _n = 0, subidas = 0;
  bool caido = false, permisoFuera = false, sinCasilla = false;
  final vivos = <String>{};

  /// Archivos que la lista aún no enseña.
  final tardios = <String>{};
  Future<void> Function()? alBajar;

  Direcciones get en {
    final b = 'http://localhost:${s.port}';
    return (codigo: '$b/codigo', permiso: '$b/permiso', api: '$b/drive', subir: '$b/subir');
  }

  Future<void> abrir() async {
    s = await HttpServer.bind('localhost', 0);
    s.listen((r) async {
      try {
        await _atender(r);
      } catch (e, t) {
        stderr.writeln('$e\n$t');
        r.response.statusCode = 500;
        await r.response.close();
      }
    });
  }

  String _guardar(Map<String, dynamic> j, List<int> b) {
    expect(carpetas, contains((j['parents'] as List).single));
    (j['properties'] as Map?)?.forEach((k, v) => expect(utf8.encode('$k$v').length, lessThanOrEqualTo(124)));
    final id = 'f${++_n}';
    archivos[id] = ({...j, 'id': id, 'md5Checksum': '${md5.convert(b)}', 'createdTime': DateTime.now().toUtc().toIso8601String()}, b);
    subidas++;
    return jsonEncode(archivos[id]!.$1);
  }

  /// Las carpetas creadas, de la más antigua a la más nueva.
  final carpetas = <String>[];

  final _largas = <String, Map<String, dynamic>>{};

  Future<void> _atender(HttpRequest r) async {
    final b = [for (final x in await r.toList()) ...x], p = r.uri.path, q = r.uri.queryParameters;
    void di(int n, Object? j) {
      r.response
        ..statusCode = n
        ..headers.contentType = ContentType.json;
      if (j != null) r.response.write(j is String ? j : jsonEncode(j));
    }

    if (caido) {
      di(503, {});
    } else if (p == '/codigo') {
      final f = Uri.splitQueryString(utf8.decode(b));
      f['client_id'] == 'yo' && f['scope']!.endsWith('drive.file')
          ? di(200, {'device_code': 'secreto', 'user_code': 'ABCD-EFGH', 'verification_url': 'https://www.google.com/device', 'expires_in': 1800, 'interval': 0})
          : di(401, {'error': 'invalid_client'});
    } else if (p == '/permiso') {
      final f = Uri.splitQueryString(utf8.decode(b));
      if (f['grant_type'] == 'refresh_token') {
        final t = 'r${++_n}';
        if (permisoFuera) {
          di(400, {'error': 'invalid_grant'});
        } else {
          vivos.add(t);
          di(200, {'access_token': t, 'expires_in': 3600});
        }
      } else if (preguntas++ < esperas) {
        di(428, {'error': 'authorization_pending'});
      } else {
        vivos.add('a');
        di(200, {'access_token': 'a', 'refresh_token': 'dura', 'expires_in': 3600, 'scope': sinCasilla ? 'openid' : 'https://www.googleapis.com/auth/drive.file'});
      }
    } else if (!vivos.contains(r.headers.value('authorization')?.replaceFirst('Bearer ', ''))) {
      di(401, {});
    } else if (p == '/drive/about') {
      di(200, {
        'user': {'emailAddress': 'prueba@example.com'}
      });
    } else if (p == '/drive/files' && r.method == 'POST') {
      final j = jsonDecode(utf8.decode(b)) as Map;
      expect((j['mimeType'], (j['properties'] as Map)['totalatril']), ('application/vnd.google-apps.folder', 'notas'));
      carpetas.add('c${++_n}');
      di(200, {'id': carpetas.last});
    } else if (p == '/drive/files' && q['q']!.startsWith('mimeType = ')) {
      di(200, {
        'files': [for (final c in carpetas) {'id': c}]
      });
    } else if (p == '/drive/files') {
      expect((q['spaces'], q['q']!.contains('trashed = false')), ('drive', true));
      // De dos en dos, para que haya que pedir más páginas.
      final l = [for (final e in archivos.entries) if (!tardios.contains(e.key)) e.value.$1], i = int.parse(q['pageToken'] ?? '0');
      di(200, {'files': l.skip(i).take(2).toList(), if (i + 2 < l.length) 'nextPageToken': '${i + 2}'});
    } else if (p.startsWith('/drive/files/')) {
      final id = p.split('/').last;
      if (!archivos.containsKey(id)) {
        di(404, {});
      } else if (r.method == 'DELETE') {
        archivos.remove(id);
        di(204, null);
      } else {
        r.response.add(archivos[id]!.$2);
        final f = alBajar;
        alBajar = null;
        await f?.call();
      }
    } else if (p == '/subir/files' && q['uploadType'] == 'multipart') {
      final corte = r.headers.contentType!.parameters['boundary']!, t = latin1.decode(b), partes = t.split('--$corte');
      String cuerpo(String x) => x.substring(x.indexOf('\r\n\r\n') + 4, x.length - 2);
      di(200, _guardar(jsonDecode(utf8.decode(latin1.encode(cuerpo(partes[1])))) as Map<String, dynamic>, latin1.encode(cuerpo(partes[2]))));
    } else if (p == '/subir/files') {
      final k = 'l${++_n}';
      _largas[k] = jsonDecode(utf8.decode(b)) as Map<String, dynamic>;
      r.response.headers.set('location', 'http://localhost:${s.port}/subir/larga/$k');
      di(200, {});
    } else if (p.startsWith('/subir/larga/')) {
      di(200, _guardar(_largas.remove(p.split('/').last)!, b));
    } else {
      di(400, {});
    }
    await r.response.close();
  }

  /// Lo que dice ahora la nube de cada nota.
  List<Map<String, dynamic>> get notas => [for (final (j, b) in archivos.values) if ('${j['name']}'.startsWith('nota ')) jsonDecode(utf8.decode(gzip.decode(b))) as Map<String, dynamic>];
}

class _Aparato {
  _Aparato(this.g, String nombre) : dir = Directory.systemTemp.createTempSync('sincro_${pid}_$nombre');
  final _Google g;
  final Directory dir;
  late Apuntes n;
  late Sincro s;
  Reciente? Function(String)? conocida;

  /// Como al abrir la aplicación.
  Future<void> abrir() async {
    n = Apuntes(File('${dir.path}/notas.json'));
    await n.leer();
    s = Sincro(n, dir, en: g.en, conocida: conocida);
    await s.empezar();
    await s.ahora();
  }

  Future<void> cerrar() async {
    await n.guardar();
    await s.cerrar();
  }

  Future<void> entrar() async {
    final f = File('${dir.path}/client_secret.json')..writeAsStringSync('{"installed":{"client_id":"yo","client_secret":"calla"}}');
    await s.identificar(f.path);
    expect(await s.entrar((c) => expect(c.codigo, 'ABCD-EFGH'), () => true), isTrue);
    await s.ahora();
  }

  Apunte que(String titulo) => n.todos.singleWhere((a) => a.titulo == titulo);
  List<String> get titulos => [for (final a in n.todos) a.titulo]..sort();
}

Trazo _trazo(double x) => Trazo(pagina: 0, color: const Color(0xff1565c0), grosor: 2.4)
  ..anadir(Offset(x / 3, 10.123456789), 0.333333)
  ..anadir(Offset(x * 1.7, 20.987654321), 0.777777);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  late _Google g;
  late _Aparato a, b;
  setUp(() async {
    HttpOverrides.global = null;
    g = _Google();
    await g.abrir();
    a = _Aparato(g, 'a');
    b = _Aparato(g, 'b');
    await a.abrir();
    await b.abrir();
  });
  tearDown(() async {
    await a.cerrar();
    await b.cerrar();
    await g.s.close(force: true);
    a.dir.deleteSync(recursive: true);
    b.dir.deleteSync(recursive: true);
  });
  Future<void> vueltas([int n = 2]) async {
    for (var i = 0; i < n; i++) {
      await a.s.ahora();
      await b.s.ahora();
      expect((a.s.fallo, b.s.fallo), (null, null));
    }
  }

  test('Lo escrito a mano se lee igual las veces que haga falta', () {
    final x = Apunte(titulo: 'x', tinta: [_trazo(7), _trazo(11.1)], puestas: {'f.jpg': const FotoPuesta(true, 0, Rect.fromLTWH(0.123456, 0.2, 0.33333, 0.4), false)}, fotos: ['f.jpg']);
    final uno = jsonEncode(x.json), dos = jsonEncode(Apunte.leer(jsonDecode(uno))!.json);
    expect(dos, uno);
  });

  test('De un aparato a otro: crear, cambiar, tinta, casillas y eliminar', () async {
    await a.entrar();
    await b.entrar();
    expect((a.s.conectada, a.s.cuenta), (true, 'prueba@example.com'));
    a.n.cambiar(Apunte(titulo: 'Comprar', lista: [Punto('Púas')], tinta: [_trazo(5)], etiquetas: ['Cosas']));
    await vueltas();
    final x = b.que('Comprar');
    expect((x.lista!.single.texto, x.tinta.length, x.etiquetas.single), ('Púas', 1, 'Cosas'));
    expect(a.s.pendientes, 0);
    b.n.cambiar(x, () => x.lista!.single.hecho = true, true);
    expect(b.s.pendientes, 1);
    await b.s.ahora();
    await vueltas();
    expect(a.que('Comprar').lista!.single.hecho, isTrue);
    expect(g.notas.length, 1, reason: 'no se acumulan');
    // Sin cambios no se sube nada, ni al abrir otra vez.
    final antes = g.subidas;
    await a.cerrar();
    await a.abrir();
    await vueltas();
    expect((g.subidas, a.s.conectada, a.n.todos.length), (antes, true, 1));
    a.n.borrar([a.que('Comprar')]);
    await vueltas();
    expect('${(a.titulos, b.titulos, g.notas.single['borrada'], a.n.borradas)}', '${(<String>[], <String>[], true, <String>{})}');
    await b.cerrar();
    await b.abrir();
    await vueltas();
    expect(b.n.todos, isEmpty);
  });

  test('La misma nota cambiada en dos sin verse: quedan las dos, una sola vez', () async {
    await a.entrar();
    await b.entrar();
    a.n.cambiar(Apunte(titulo: 'Concierto', texto: 'base'));
    await vueltas();
    final x = a.que('Concierto'), y = b.que('Concierto');
    a.n.cambiar(x, () => x.texto = 'desde a', true);
    b.n.cambiar(y, () => y.texto = 'desde b', true);
    // A la vez: los dos suben sin haber visto lo del otro.
    await Future.wait([a.s.ahora(), b.s.ahora()]);
    await vueltas(3);
    for (final z in [a, b]) {
      expect(z.titulos, ['Concierto', 'Concierto (otra versión)']);
      expect({for (final n in z.n.todos) n.texto}, {'desde a', 'desde b'});
    }
    expect(a.que('Concierto').texto, b.que('Concierto').texto);
    final s = g.subidas;
    await vueltas();
    expect((g.subidas, g.notas.length), (s, 2));
  });

  test('Si solo cambia el color o dónde está, no se hace otra; y eliminar no gana a escribir', () async {
    await a.entrar();
    await b.entrar();
    a.n.cambiar(Apunte(titulo: 'Uno', texto: 'u'));
    a.n.cambiar(Apunte(titulo: 'Dos', texto: 'd'));
    await vueltas();
    a.n.cambiar(a.que('Uno'), () => a.que('Uno').color = ColorNota.azul);
    final u = b.que('Uno'), d = b.que('Dos');
    b.n.cambiar(u, () => u.texto = 'más', true);
    b.n.cambiar(d, () => d.texto = 'más', true);
    a.n.borrar([a.que('Dos')]);
    await vueltas(3);
    expect((a.que('Dos').texto, b.que('Dos').texto), ('más', 'más'));
    // Aquí sí: el texto es distinto.
    expect(b.titulos.where((t) => t.startsWith('Uno')).length, 2);
    final w = a.que('Dos'), v = b.que('Dos');
    a.n.cambiar(w, () => w.fijado = true);
    b.n.cambiar(v, () => v.color = ColorNota.rosa);
    await Future.wait([a.s.ahora(), b.s.ahora()]);
    await vueltas(3);
    expect(a.titulos.where((t) => t.startsWith('Dos')).length, 1);
    expect(jsonEncode(a.que('Dos').json), jsonEncode(b.que('Dos').json));
  });

  test('Fotos, también las grandes', () async {
    await a.entrar();
    await b.entrar();
    final grande = Uint8List.fromList(List.generate(4500000, (i) => i * 7 & 255));
    final f = await a.n.fotoNueva(), f2 = await a.n.fotoNueva();
    File(a.n.rutaFoto(f)).writeAsBytesSync([1, 2, 3, 13, 10, 45, 45]);
    File(a.n.rutaFoto(f2)).writeAsBytesSync(grande);
    a.n.cambiar(Apunte(titulo: 'Foto', fotos: [f, f2]));
    await vueltas();
    expect(File(b.n.rutaFoto(f)).readAsBytesSync(), [1, 2, 3, 13, 10, 45, 45]);
    expect(md5.convert(File(b.n.rutaFoto(f2)).readAsBytesSync()), md5.convert(grande));
    b.n.quitarFoto(b.que('Foto'), f2);
    await vueltas();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect('${(a.que('Foto').fotos, File(a.n.rutaFoto(f2)).existsSync())}', '${([f], false)}');
  });

  test('La partitura va por su nombre', () async {
    b.s.cerrar();
    b.conocida = (n) => n == 'Vals.pdf' ? Reciente(['/b/Vals.pdf'], 'Vals.pdf') : null;
    await b.abrir();
    await a.entrar();
    await b.entrar();
    a.n.cambiar(Apunte(titulo: 'V', partitura: Reciente(['content://a/v'], 'Vals.pdf')));
    a.n.cambiar(Apunte(titulo: 'J', partitura: Reciente(['content://a/j'], 'Jota.pdf')));
    await vueltas();
    expect(jsonEncode(g.notas), isNot(contains('content://')));
    expect(b.que('V').partitura!.ids, ['/b/Vals.pdf']);
    expect((b.que('J').partitura, b.que('J').partituraLejos), (null, 'Jota.pdf'));
    b.n.cambiar(b.que('J'), () => b.que('J').texto = 'nuevo', true);
    await vueltas();
    expect((a.que('J').texto, a.que('J').partitura!.ids.single), ('nuevo', 'content://a/j'));
  });

  test('Abierta, espera; y si se toca mientras llega, no se pisa', () async {
    await a.entrar();
    await b.entrar();
    a.n.cambiar(Apunte(titulo: 'N', texto: '1'));
    await vueltas();
    final x = a.que('N'), y = b.que('N');
    b.n.enUso.add(y);
    a.n.cambiar(x, () => x.texto = '2', true);
    await vueltas();
    expect('${(y.texto, b.s.esperan)}', '${('1', {y.id})}');
    b.n.enUso.remove(y);
    await b.s.ahora();
    expect('${(y.texto, b.s.esperan)}', '${('2', <String>{})}');
    a.n.cambiar(x, () => x.texto = '3', true);
    await a.s.ahora();
    g.alBajar = () async => b.n.cambiar(y, () => y.texto = 'mío', true);
    await b.s.ahora();
    expect(y.texto, 'mío');
    await vueltas(3);
    expect({for (final n in a.n.todos) n.texto}, {'3', 'mío'});
  });

  test('Cortes: Google caído, permiso retirado, espacio vaciado y la lista con retraso', () async {
    await a.entrar();
    await b.entrar();
    a.n.cambiar(Apunte(titulo: 'N', texto: '1'));
    await vueltas();
    g.caido = true;
    a.n.cambiar(a.que('N'), () => a.que('N').texto = '2', true);
    await a.s.ahora();
    expect((a.s.fallo!.pasajero, a.s.pendientes), (true, 1));
    g.caido = false;
    await vueltas();
    expect(b.que('N').texto, '2');
    // El permiso del rato caduca: se pide otro sin molestar.
    g.vivos.clear();
    await vueltas();
    // La lista no enseña aún lo último y repite lo de antes.
    final viejo = g.archivos.entries.single;
    a.n.cambiar(a.que('N'), () => a.que('N').texto = '3', true);
    await a.s.ahora();
    g.tardios.add(g.archivos.keys.single);
    g.archivos[viejo.key] = viejo.value;
    await a.s.ahora();
    expect(a.que('N').texto, '3');
    g.tardios.clear();
    await vueltas();
    expect((a.n.todos.length, b.que('N').texto), (1, '3'));
    // Se borra todo desde la página de Google: nadie pierde nada.
    g.archivos.clear();
    await a.cerrar();
    await a.abrir();
    await vueltas();
    expect('${(a.titulos, b.titulos, g.notas.length)}', '${(['N'], ['N'], 1)}');
    g.vivos.clear();
    g.permisoFuera = true;
    await a.s.ahora();
    expect((a.s.fallo!.entrar, a.que('N').texto), (true, '3'));
    g.permisoFuera = false;
    await a.entrar();
    await vueltas();
    expect(a.n.todos.length, 1);
  });

  test('Las notas perdidas aquí vuelven, y una copia recuperada no pisa lo nuevo', () async {
    await a.entrar();
    await b.entrar();
    a.n.cambiar(Apunte(titulo: 'N', texto: 'viejo'));
    await vueltas();
    await a.n.guardar();
    final copia = File('${a.dir.path}/notas.json').readAsStringSync();
    a.n.cambiar(a.que('N'), () => a.que('N').texto = 'nuevo', true);
    await vueltas();
    await a.cerrar();
    File('${a.dir.path}/notas.json').writeAsStringSync('esto no es nada');
    await a.abrir();
    await vueltas();
    expect((a.que('N').texto, b.que('N').texto), ('nuevo', 'nuevo'));
    await a.n.cerrar();
    await a.s.cerrar(olvidar: true);
    File('${a.dir.path}/notas.json').writeAsStringSync(copia);
    await a.abrir();
    await vueltas();
    expect({for (final n in b.n.todos) n.texto}, {'viejo', 'nuevo'});
  });

  test('Dejar de sincronizar no borra nada; sin la casilla, lo dice', () async {
    await a.entrar();
    a.n.cambiar(Apunte(titulo: 'N'));
    await vueltas();
    await a.s.salir();
    expect((a.s.conectada, a.n.todos.length, g.notas.length), (false, 1, 1));
    await a.entrar();
    await vueltas();
    expect((a.n.todos.length, g.notas.length), (1, 1));
    g.sinCasilla = true;
    await expectLater(b.entrar(), throwsA(isA<FalloNube>().having((e) => e.texto, 'texto', contains('casilla'))));
    expect(b.s.conectada, isFalse);
  });

  for (final (nombre, z) in const [('a55', Size(360, 780)), ('pequeno', Size(320, 568)), ('p605', Size(1280, 800)), ('p605_pie', Size(800, 1280))]) {
    testWidgets('La ventana cabe entera: $nombre', (t) async {
      await t.runAsync(cargarFuentes);
      t.view
        ..physicalSize = z * 1.0
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final ab = Abridor(CarpetaConPdf(), Ajustes(), Directory('${a.dir.path}/r'));
      for (final x in [Apunte(titulo: 'Concierto', texto: 'Llegar antes', partituraLejos: 'Jota vieja.pdf'), Apunte(titulo: 'Comprar', lista: [Punto('Púas')])]) {
        ab.ajustes.apuntes.todos.add(x);
      }
      final s = ab.sincro = Sincro(ab.ajustes.apuntes, null, en: g.en);
      await t.pumpWidget(RepaintBoundary(key: const Key('foto'), child: MaterialApp(debugShowCheckedModeBanner: false, navigatorKey: ab.navegador, home: PantallaApuntes(abridor: ab))));
      Future<void> mira(String x) async {
        await t.pump(const Duration(milliseconds: 400));
        expect(t.takeException(), isNull);
        expect(malCortados(t), isEmpty, reason: x);
        await foto(t, 'nube_${nombre}_$x');
      }

      await t.tap(find.byTooltip('Notas en todos tus aparatos'));
      await mira('sin_archivo');
      final f = File('${a.dir.path}/c.json')..writeAsStringSync('{"installed":{"client_id":"yo","client_secret":"calla"}}');
      await t.runAsync(() => s.identificar(f.path));
      await mira('entrar');
      Future<void> gira(bool Function() ya) async {
        for (var i = 0; i < 200 && !ya(); i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
          await t.pump(const Duration(milliseconds: 20));
        }
        expect(ya(), isTrue);
      }

      g.esperas = 1000000;
      await t.tap(find.text('Entrar con Google'));
      await gira(() => find.text('ABCD-EFGH').evaluate().isNotEmpty);
      await mira('codigo');
      g.esperas = 0;
      await gira(() => s.conectada && !s.trabajando && s.ultima != null);
      expect(find.textContaining('Todo al día'), findsOneWidget);
      await mira('al_dia');
      await t.tap(find.text('Cerrar'));
      await mira('notas');
      // Abierta, y cambia en otro aparato.
      await t.tap(find.text('Concierto'));
      await t.pumpAndSettle();
      final n = ab.ajustes.apuntes.todos.firstWhere((x) => x.titulo == 'Concierto');
      await t.runAsync(() async {
        await b.entrar();
        final y = b.que('Concierto');
        b.n.cambiar(y, () => y.texto = 'Llegar una hora antes', true);
        await b.s.ahora();
      });
      unawaited(s.ahora());
      await gira(() => s.esperan.contains(n.id) && !s.trabajando);
      await mira('aviso');
      await t.tap(find.text('Verla'));
      await gira(() => n.texto == 'Llegar una hora antes' && !s.trabajando);
      await t.pumpAndSettle();
      expect(find.text('Llegar una hora antes'), findsOneWidget);
      expect(find.text('Verla'), findsNothing);
      await t.runAsync(s.cerrar);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 6));
    });
  }
}
