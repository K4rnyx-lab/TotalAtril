// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'raices_google.dart';

/// Con qué se presenta la aplicación ante Google. No da acceso a nada por sí sola, pero no va en el repositorio: se pone al
/// compilar o se elige el archivo que da Google.
class Identificacion {
  const Identificacion(this.id, this.clave);
  final String id, clave;

  static const _id = String.fromEnvironment('GOOGLE_ID'), _clave = String.fromEnvironment('GOOGLE_CLAVE');
  static Identificacion? get deFabrica => _id.isEmpty || _clave.isEmpty ? null : const Identificacion(_id, _clave);

  /// El archivo de Google («client_secret_….json») o lo apuntado por [json].
  static Identificacion? leer(Object? j) {
    if (j is! Map) return null;
    final m = j['installed'] ?? j['web'] ?? j;
    return m is Map && m['client_id'] is String && m['client_secret'] is String ? Identificacion(m['client_id'] as String, m['client_secret'] as String) : null;
  }

  Map<String, Object?> get json => {'client_id': id, 'client_secret': clave};
}

/// Lo que ha fallado, dicho para el usuario.
class FalloNube implements Exception {
  const FalloNube(this.texto, {this.entrar = false, this.pasajero = false});
  final String texto;

  /// El permiso ya no vale: hay que volver a entrar.
  final bool entrar;

  /// Se arregla solo: no hay internet o Google está ocupado.
  final bool pasajero;

  @override
  String toString() => texto;
}

/// El código que se escribe en otro aparato para dar permiso a este.
typedef Codigo = ({String codigo, String pagina, String secreto, int cada, DateTime hasta});

/// Un archivo de la aplicación en el Drive del usuario. No se cambian nunca: lo nuevo es otro archivo que dice a cuáles [sustituye].
typedef EnNube = ({String id, String nombre, String md5, DateTime creado, List<String> sustituye});

typedef Direcciones = ({String codigo, String permiso, String api, String subir});
const Direcciones direccionesGoogle = (
  codigo: 'https://oauth2.googleapis.com/device/code',
  permiso: 'https://oauth2.googleapis.com/token',
  api: 'https://www.googleapis.com/drive/v3',
  subir: 'https://www.googleapis.com/upload/drive/v3',
);

/// Los archivos que esta aplicación guarda en el Drive del usuario, en una carpeta a la vista. Con este permiso no se ve nada más de su
/// Drive. El espacio escondido (`drive.appdata`) no vale: Google no lo admite al entrar con un código.
class Nube {
  Nube(this.quien, {this.permiso, this.en = direccionesGoogle});
  final Identificacion quien;
  final Direcciones en;

  /// El que dura. El de cada rato se pide con él.
  String? permiso;
  String? _rato;
  DateTime _caduca = DateTime(0);

  static const _alcance = 'https://www.googleapis.com/auth/drive.file';
  static const _espera = Duration(seconds: 30);

  late final _http = HttpClient(context: SecurityContext(withTrustedRoots: true)..setTrustedCertificatesBytes(utf8.encode(raicesGoogle)))
    ..connectionTimeout = const Duration(seconds: 15)
    ..idleTimeout = const Duration(seconds: 20)
    ..userAgent = 'TotalAtril (gzip)';

  /// La hora de Google, de su última respuesta: la del aparato puede estar mal.
  DateTime? hora;

  void cerrar() => _http.close(force: true);

  Future<(int, Uint8List, HttpHeaders)> _pedir(String metodo, Uri u, {Map<String, String> cabeceras = const {}, List<int>? cuerpo, Duration espera = _espera}) async {
    HttpClientRequest? r;
    try {
      return await () async {
        r = await _http.openUrl(metodo, u);
        cabeceras.forEach((k, v) => r!.headers.set(k, v));
        r!.contentLength = cuerpo?.length ?? 0;
        if (cuerpo != null) r!.add(cuerpo);
        final x = await r!.close(), b = BytesBuilder(copy: false);
        await x.forEach(b.add);
        try {
          hora = x.headers.date ?? hora;
        } on Exception catch (_) {}
        return (x.statusCode, b.takeBytes(), x.headers);
      }()
          .timeout(espera);
    } on HandshakeException catch (_) {
      throw const FalloNube('No se ha podido comprobar que se habla con Google. Mira que la fecha y la hora del aparato estén bien.');
    } on TimeoutException catch (_) {
      r?.abort();
      throw const FalloNube('Google no contesta. Se volverá a intentar.', pasajero: true);
    } on IOException catch (_) {
      throw const FalloNube('No hay internet. Se hará en cuanto haya.', pasajero: true);
    }
  }

  static Map<dynamic, dynamic> _json(List<int> b) {
    try {
      final j = jsonDecode(utf8.decode(b));
      return j is Map ? j : const {};
    } on FormatException catch (_) {
      return const {};
    }
  }

  Future<Map<dynamic, dynamic>> _formulario(String u, Map<String, String> datos) async {
    final (n, b, _) = await _pedir('POST', Uri.parse(u),
        cabeceras: {'content-type': 'application/x-www-form-urlencoded'}, cuerpo: utf8.encode([for (final e in datos.entries) '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}'].join('&')));
    if (n >= 500 || n == 429) throw const FalloNube('Google está ocupado. Se volverá a intentar.', pasajero: true);
    return _json(b);
  }

  // ---- Entrar ----

  Future<Codigo> pedirCodigo() async {
    final j = await _formulario(en.codigo, {'client_id': quien.id, 'scope': _alcance});
    if (j case {'device_code': final String d, 'user_code': final String u, 'expires_in': final num s}) {
      return (
        codigo: u,
        pagina: '${j['verification_url'] ?? j['verification_uri'] ?? 'https://www.google.com/device'}',
        secreto: d,
        cada: (j['interval'] as num?)?.toInt() ?? 5,
        hasta: DateTime.now().add(Duration(seconds: s.toInt())),
      );
    }
    throw FalloNube('Google no reconoce la identificación de la aplicación (${j['error'] ?? 'sin respuesta'}).');
  }

  /// Espera a que se dé permiso en el otro aparato. false si [seguir] dice que ya no.
  Future<bool> esperarPermiso(Codigo c, bool Function() seguir) async {
    var cada = c.cada;
    while (true) {
      await Future<void>.delayed(Duration(milliseconds: cada * 1000));
      if (!seguir()) return false;
      if (DateTime.now().isAfter(c.hasta)) throw const FalloNube('El código ha caducado. Pide otro.');
      final Map<dynamic, dynamic> j;
      try {
        j = await _formulario(en.permiso,
            {'client_id': quien.id, 'client_secret': quien.clave, 'device_code': c.secreto, 'grant_type': 'urn:ietf:params:oauth:grant-type:device_code'});
      } on FalloNube catch (e) {
        if (!e.pasajero) rethrow;
        continue;
      }
      if (!seguir()) return false;
      if (j['refresh_token'] case final String r) {
        if (j['scope'] case final String s when !s.split(' ').contains(_alcance)) {
          throw const FalloNube('Al dar permiso ha quedado sin marcar la casilla de Google Drive. Pide otro código y márcala.');
        }
        permiso = r;
        _conRato(j);
        return true;
      }
      switch (j['error']) {
        case 'authorization_pending':
          break;
        case 'slow_down':
          cada += 5;
        case 'access_denied':
          throw const FalloNube('No se ha dado permiso.');
        case 'expired_token' || 'invalid_grant':
          throw const FalloNube('El código ha caducado. Pide otro.');
        case final e:
          throw FalloNube('Google no ha dejado entrar ($e).');
      }
    }
  }

  void _conRato(Map<dynamic, dynamic> j) {
    _rato = j['access_token'] as String?;
    _caduca = DateTime.now().add(Duration(seconds: math.max(0, ((j['expires_in'] as num?)?.toInt() ?? 3600) - 120)));
  }

  Future<String> _delRato() async {
    if (_rato case final r? when DateTime.now().isBefore(_caduca)) return r;
    final p = permiso;
    if (p == null) throw const FalloNube('Hay que entrar con la cuenta de Google.', entrar: true);
    final j = await _formulario(en.permiso, {'client_id': quien.id, 'client_secret': quien.clave, 'refresh_token': p, 'grant_type': 'refresh_token'});
    if (j['access_token'] is! String) {
      if (j['error'] == 'invalid_grant') throw const FalloNube('El permiso de Google ya no vale. Hay que volver a entrar.', entrar: true);
      throw FalloNube('Google no ha dejado entrar (${j['error'] ?? 'sin respuesta'}).');
    }
    _conRato(j);
    return _rato!;
  }

  // ---- Archivos ----

  Future<(Uint8List, HttpHeaders)> _drive(String metodo, String u, {Map<String, String> cabeceras = const {}, List<int>? cuerpo, bool puedeFaltar = false, Duration espera = _espera}) async {
    for (var vez = 0;; vez++) {
      final (n, b, h) = await _pedir(metodo, Uri.parse(u), cabeceras: {...cabeceras, 'authorization': 'Bearer ${await _delRato()}'}, cuerpo: cuerpo, espera: espera);
      if (n < 300 || n == 404 && puedeFaltar) return (b, h);
      if (n == 401 && vez == 0) {
        _rato = null;
        continue;
      }
      final e = _json(b)['error'], motivo = e is Map && e['errors'] is List && (e['errors'] as List).isNotEmpty ? '${((e['errors'] as List).first as Map)['reason']}' : '$n';
      if (n == 401) throw const FalloNube('El permiso de Google ya no vale. Hay que volver a entrar.', entrar: true);
      if (n >= 500 || n == 429 || motivo.contains('ateLimit')) throw const FalloNube('Google está ocupado. Se volverá a intentar.', pasajero: true);
      throw FalloNube(switch (motivo) {
        'storageQuotaExceeded' => 'No queda sitio en tu cuenta de Google.',
        'accessNotConfigured' => 'En la página de Google falta activar «Google Drive API».',
        'insufficientPermissions' || 'insufficientScopes' => 'Falta el permiso de Google Drive. Vuelve a entrar y marca la casilla.',
        _ => 'Google Drive no lo ha admitido ($motivo).',
      });
    }
  }

  /// De quién es la cuenta. null si Google no lo dice.
  Future<String?> cuenta() async {
    final j = _json((await _drive('GET', '${en.api}/about?fields=user(emailAddress)')).$1);
    return switch (j) { {'user': {'emailAddress': final String c}} => c, _ => null };
  }

  static const _esCarpeta = 'application/vnd.google-apps.folder', nombreCarpeta = 'Notas de TotalAtril';

  /// Dónde se guardan. Para leerlos no hace falta: pueden estar en cualquier sitio.
  String? _carpeta;

  Future<String> _donde() async {
    if (_carpeta case final c?) return c;
    final j = _json((await _drive('GET',
            '${en.api}/files?spaces=drive&orderBy=createdTime&fields=${Uri.encodeQueryComponent('files(id)')}&q=${Uri.encodeQueryComponent("mimeType = '$_esCarpeta' and trashed = false and properties has { key='totalatril' and value='notas' }")}'))
        .$1);
    // Si dos aparatos la crean a la vez, desde entonces todos usan la más antigua.
    if (j case {'files': [{'id': final String c}, ...]}) return _carpeta = c;
    final n = _json((await _drive('POST', '${en.api}/files?fields=id',
            cabeceras: {'content-type': 'application/json; charset=UTF-8'},
            cuerpo: utf8.encode(jsonEncode({
              'name': nombreCarpeta,
              'mimeType': _esCarpeta,
              'description': 'La usa TotalAtril para llevar tus notas de un aparato a otro. No hace falta abrirla ni tocarla.',
              'properties': {'totalatril': 'notas'},
            }))))
        .$1);
    if (n['id'] case final String c) return _carpeta = c;
    throw const FalloNube('Google ha contestado algo que no se entiende. Se volverá a intentar.', pasajero: true);
  }

  static const _campos = 'id,name,md5Checksum,createdTime,properties';

  static EnNube _archivo(Map<dynamic, dynamic> j) {
    final p = j['properties'];
    return (
      id: j['id'] as String,
      nombre: '${j['name']}',
      md5: '${j['md5Checksum']}',
      creado: DateTime.tryParse('${j['createdTime']}') ?? DateTime(2100),
      sustituye: [if (p is Map) for (final e in p.entries) if ('${e.key}'.startsWith('s')) '${e.value}'],
    );
  }

  Future<List<EnNube>> lista() async {
    final l = <EnNube>[];
    // Puede haberse eliminado en Drive: se vuelve a mirar en cada vuelta.
    _carpeta = null;
    String? sigue;
    do {
      final j = _json((await _drive('GET',
              '${en.api}/files?spaces=drive&pageSize=1000&q=${Uri.encodeQueryComponent("mimeType != '$_esCarpeta' and trashed = false")}&fields=${Uri.encodeQueryComponent('nextPageToken,files($_campos)')}${sigue == null ? '' : '&pageToken=${Uri.encodeQueryComponent(sigue)}'}'))
          .$1);
      // Sin esto, una respuesta rara parecería que no hay nada.
      if (j['files'] is! List) throw const FalloNube('Google ha contestado algo que no se entiende. Se volverá a intentar.', pasajero: true);
      l.addAll([for (final f in j['files'] as List) _archivo(f as Map)]);
      sigue = j['nextPageToken'] as String?;
    } while (sigue != null);
    return l;
  }

  Future<Uint8List> bajar(String id) async => (await _drive('GET', '${en.api}/files/$id?alt=media', espera: const Duration(minutes: 5))).$1;

  Future<EnNube> subir(String nombre, List<int> b, {String tipo = 'application/octet-stream', Iterable<String> sustituye = const []}) async {
    final datos = utf8.encode(jsonEncode({
      'name': nombre,
      'parents': [await _donde()],
      // Google no admite más de 30.
      if (sustituye.isNotEmpty) 'properties': {for (final (i, x) in sustituye.take(28).indexed) 's$i': x},
    }));
    const larga = Duration(minutes: 5);
    final Uint8List r;
    if (b.length < 4000000) {
      const corte = 'totalatril-7c1f9e';
      r = (await _drive('POST', '${en.subir}/files?uploadType=multipart&fields=$_campos',
              cabeceras: {'content-type': 'multipart/related; boundary=$corte'},
              cuerpo: [...utf8.encode('--$corte\r\ncontent-type: application/json; charset=UTF-8\r\n\r\n'), ...datos, ...utf8.encode('\r\n--$corte\r\ncontent-type: $tipo\r\n\r\n'), ...b, ...utf8.encode('\r\n--$corte--')],
              espera: larga))
          .$1;
    } else {
      final (_, h) = await _drive('POST', '${en.subir}/files?uploadType=resumable&fields=$_campos',
          cabeceras: {'content-type': 'application/json; charset=UTF-8', 'x-upload-content-type': tipo, 'x-upload-content-length': '${b.length}'}, cuerpo: datos);
      r = (await _drive('PUT', h.value('location')!, cabeceras: {'content-type': tipo}, cuerpo: b, espera: larga)).$1;
    }
    final j = _json(r);
    if (j['id'] is! String) throw const FalloNube('Google ha contestado algo que no se entiende. Se volverá a intentar.', pasajero: true);
    return _archivo(j);
  }

  Future<void> quitar(String id) => _drive('DELETE', '${en.api}/files/$id', puedeFaltar: true);
}
