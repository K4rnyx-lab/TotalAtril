// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';

import 'ajustes.dart' show Reciente;
import 'apuntes.dart';
import 'nube.dart';

/// Lo último que se sabe de una nota que está igual aquí y en la nube: qué archivo es allí y la huella de aquí.
typedef _Base = ({String de, String huella});

/// Una versión de una nota. [nota] null: eliminada para siempre.
class _Version {
  _Version(this.nota, {this.archivo});
  final Map<String, dynamic>? nota;
  final EnNube? archivo;

  /// Lo que no es escribir: si dos versiones solo se diferencian en esto, no hace falta guardar las dos.
  static const _menor = {'cambiado', 'fijado', 'archivado', 'tirado', 'color', 'rayado', 'etiquetas', 'partitura_de'};
  late final String contenido = nota == null ? '' : _resumen({for (final e in nota!.entries) if (!_menor.contains(e.key)) e.key: e.value});
  late final String entera = nota == null ? '' : _resumen({...nota!}..remove('cambiado'));
  DateTime get cambiado => DateTime.tryParse('${nota?['cambiado']}') ?? DateTime(0);

  static String _resumen(Map<String, dynamic> m) => '${md5.convert(utf8.encode(jsonEncode({for (final k in m.keys.toList()..sort()) k: m[k]})))}';
}

/// Lleva las notas a la cuenta de Google del usuario y trae las de sus otros aparatos.
///
/// En la nube cada cambio es un archivo nuevo que dice a cuál sustituye. Si dos aparatos cambian la misma nota sin verse, quedan
/// dos archivos y se guardan las dos versiones: no se pierde nada, y no se depende de que los relojes estén en hora.
class Sincro extends ChangeNotifier {
  Sincro(this.notas, this._datos, {this.conocida, this.en = direccionesGoogle});
  final Apuntes notas;

  /// null: no se guarda nada (pruebas).
  final Directory? _datos;
  final Direcciones en;

  /// La partitura de este aparato que se llama así.
  final Reciente? Function(String nombre)? conocida;

  Identificacion? _quien = Identificacion.deFabrica;
  Nube? _nube;
  String? cuenta;
  DateTime? ultima;
  FalloNube? fallo;
  bool trabajando = false;
  final Map<String, _Base> _bases = {};

  /// Los archivos ya sustituidos desde aquí. La lista de Google puede tardar en enterarse.
  final List<String> _viejos = [];
  final Map<String, DateTime> _recientes = {};

  /// Las abiertas que han cambiado en otro aparato: se ponen al día al cerrarlas.
  final Set<String> esperan = {};
  final _huellas = <Apunte, (int, String)>{};

  bool get conIdentificacion => _quien != null;
  bool get conectada => _nube?.permiso != null;

  File? get _archivo => _datos == null ? null : File('${_datos.path}${Platform.pathSeparator}nube.json');
  Timer? _reloj, _pronto;
  AppLifecycleListener? _vida;
  bool _cerrada = false;

  Future<void> empezar() async {
    try {
      final f = _archivo;
      if (f != null && await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map;
        _quien = Identificacion.leer(j['quien']) ?? _quien;
        cuenta = j['cuenta'] as String?;
        ultima = DateTime.tryParse('${j['ultima']}');
        if (j['notas'] case final Map<dynamic, dynamic> m) {
          for (final e in m.entries) {
            if (e.value case [final String de, final String h]) _bases['${e.key}'] = (de: de, huella: h);
          }
        }
        if (j['viejos'] case final List<dynamic> l) _viejos.addAll(l.whereType<String>());
        if ((_quien, j['permiso']) case (final q?, final String p)) _nube = Nube(q, permiso: p, en: en);
      }
    } catch (e) {
      debugPrint('No se ha podido leer lo de la nube: $e');
      _bases.clear();
    }
    if (_cerrada) return;
    notas.addListener(_cambio);
    _vida = AppLifecycleListener(onResume: () {
      _enMarcha();
      unawaited(ahora());
    }, onHide: () {
      _reloj?.cancel();
      // Antes de que Android la pare.
      if (_pronto?.isActive ?? false) unawaited(ahora());
    });
    _enMarcha();
    notifyListeners();
    unawaited(ahora());
  }

  void _enMarcha() {
    _reloj?.cancel();
    if (conectada && !_cerrada) _reloj = Timer.periodic(const Duration(seconds: 60), (_) => unawaited(ahora()));
  }

  void _cambio() {
    if (!conectada || _cerrada) return;
    _pronto?.cancel();
    _pronto = Timer(const Duration(seconds: 5), () => unawaited(ahora()));
  }

  /// Con [olvidar], las notas de aquí pasan a ser otras (se ha recuperado una copia): la próxima vez se comparan enteras.
  Future<void> cerrar({bool olvidar = false}) async {
    _cerrada = true;
    _reloj?.cancel();
    _pronto?.cancel();
    _vida?.dispose();
    _vida = null;
    notas.removeListener(_cambio);
    _nube?.cerrar();
    await _enCurso;
    if (olvidar && conectada) {
      _bases.clear();
      await _guardar();
    }
  }

  Future<void> _guardar() async {
    final f = _archivo;
    if (f == null) return;
    try {
      final t = File('${f.path}.nuevo');
      await t.writeAsString(
          jsonEncode({
            if (_quien case final q? when q.id != Identificacion.deFabrica?.id) 'quien': q.json,
            'permiso': ?_nube?.permiso,
            'cuenta': ?cuenta,
            if (ultima case final u?) 'ultima': u.toIso8601String(),
            'notas': {for (final e in _bases.entries) e.key: [e.value.de, e.value.huella]},
            'viejos': _viejos,
          }),
          flush: true);
      await t.rename(f.path);
    } catch (e) {
      debugPrint('No se ha podido guardar lo de la nube: $e');
    }
  }

  // ---- Entrar y salir ----

  /// El archivo que da Google al registrar la aplicación.
  Future<void> identificar(String ruta) async {
    Identificacion? q;
    try {
      q = Identificacion.leer(jsonDecode(await File(ruta).readAsString()));
    } on FormatException catch (_) {}
    if (q == null) throw const FalloNube('Ese no es el archivo de Google. Se llama «client_secret_….json».');
    _quien = q;
    await _guardar();
    notifyListeners();
  }

  /// Pide un código, lo enseña con [ver] y espera. false si [seguir] dice que ya no.
  Future<bool> entrar(void Function(Codigo) ver, bool Function() seguir) async {
    final n = Nube(_quien!, en: en);
    try {
      final c = await n.pedirCodigo();
      if (!seguir()) return false;
      ver(c);
      if (!await n.esperarPermiso(c, seguir)) return false;
      final quien = await n.cuenta().then<String?>((x) => x, onError: (_) => null);
      await _enCurso;
      // Con otra cuenta, lo sabido de la anterior no sirve.
      if (quien == null || quien != cuenta) {
        _bases.clear();
        _viejos.clear();
        ultima = null;
      }
      cuenta = quien;
      _nube?.cerrar();
      _nube = n;
      fallo = null;
      await _guardar();
      _enMarcha();
      notifyListeners();
      unawaited(ahora());
      return true;
    } finally {
      if (_nube != n) n.cerrar();
    }
  }

  /// Este aparato deja de hacerlo. Ni aquí ni en la nube se borra nada. No se le dice a Google: lo retiraría de todos los aparatos.
  Future<void> salir() async {
    _reloj?.cancel();
    final n = _nube;
    _nube = null;
    n?.cerrar();
    await _enCurso;
    fallo = null;
    esperan.clear();
    await _guardar();
    notifyListeners();
  }

  // ---- Poner al día ----

  Future<void>? _enCurso;

  /// Si ya se está haciendo, espera a que acabe.
  Future<void> ahora() {
    if (!conectada || _cerrada) return Future.value();
    return _enCurso ??= _hacer().whenComplete(() => _enCurso = null);
  }

  Future<void> _hacer() async {
    final nube = _nube!;
    _pronto?.cancel();
    trabajando = true;
    notifyListeners();
    try {
      await _pase(nube);
      ultima = DateTime.now();
      fallo = null;
    } on FalloNube catch (e) {
      fallo = e;
    } catch (e, s) {
      debugPrint('Nube: $e\n$s');
      fallo = const FalloNube('No se han podido poner al día las notas. Se volverá a intentar.', pasajero: true);
    }
    trabajando = false;
    if (_cerrada || _nube != nube) return;
    await _guardar();
    notifyListeners();
  }

  static const _nota = 'nota ', _foto = 'foto ', _formato = 1;

  Future<void> _pase(Nube nube) async {
    final porNota = <String, List<EnNube>>{}, fotos = <String, EnNube>{};
    for (final f in await nube.lista()) {
      if (f.nombre.startsWith(_nota)) (porNota[f.nombre.substring(_nota.length)] ??= []).add(f);
      if (f.nombre.startsWith(_foto)) fotos[f.nombre.substring(_foto.length)] = f;
    }
    _huellas.removeWhere((a, _) => !notas.todos.contains(a));
    esperan.clear();
    FalloNube? mal;
    var todas = true;
    for (final id in {for (final a in notas.todos) a.id, ...notas.borradas, ...porNota.keys}) {
      if (_nube != nube || _cerrada) return;
      try {
        todas &= await _una(nube, id, porNota[id] ?? const [], fotos);
      } on FalloNube catch (e) {
        // Lo que falla en una nota no para a las demás.
        if (e.entrar || e.pasajero) rethrow;
        mal ??= e;
      }
      // Que no se note al escribir.
      await Future<void>.delayed(Duration.zero);
    }
    if (mal != null) throw mal;
    if (todas) await _barrer(nube, fotos);
  }

  /// Las fotos que ya no están en ninguna nota, al cabo de un mes: otro aparato puede no haber acabado de subir la suya.
  Future<void> _barrer(Nube nube, Map<String, EnNube> fotos) async {
    final usadas = {for (final a in notas.todos) ...a.fotos}, hoy = nube.hora;
    if (hoy == null) return;
    for (final e in fotos.entries) {
      if (!usadas.contains(e.key) && hoy.difference(e.value.creado).inDays > 30) await nube.quitar(e.value.id);
    }
  }

  static Map<String, dynamic> _paraSubir(Apunte a) {
    // Dónde está la partitura solo vale en este aparato. Va el nombre.
    final j = Map<String, dynamic>.of(a.json)..remove('partitura');
    final p = a.partitura?.nombre ?? a.partituraLejos;
    return {...j, 'partitura_de': ?p};
  }

  String _huella(Apunte a) {
    if (_huellas[a] case (final v, final h) when v == a.vuelta) return h;
    final h = '${md5.convert(utf8.encode(jsonEncode(_paraSubir(a))))}';
    _huellas[a] = (a.vuelta, h);
    return h;
  }

  static const _eliminada = 'eliminada';

  /// false si ha quedado algo por hacer.
  Future<bool> _una(Nube nube, String id, List<EnNube> todos, Map<String, EnNube> fotos) async {
    final a = notas.todos.where((x) => x.id == id).firstOrNull;
    final borrada = a == null && notas.borradas.contains(id);
    var base = _bases[id];
    // Ha desaparecido de aquí sin que nadie la elimine: se vuelve a traer.
    if (a == null && !borrada && base != null && base.huella != _eliminada) base = null;

    final sustituidos = {..._viejos, for (final f in todos) ...f.sustituye};
    final puntas = [for (final f in todos) if (!sustituidos.contains(f.id)) f];
    for (final f in todos) {
      if (sustituidos.contains(f.id)) await nube.quitar(f.id);
    }
    final cambiada = base == null ? a != null || borrada : a != null ? _huella(a) != base.huella : borrada && base.huella != _eliminada;
    final nuevas = [for (final f in puntas) if (f.id != base?.de) f];

    if (nuevas.isEmpty) {
      if (a == null && !borrada) return true;
      if (puntas.isEmpty) {
        if (borrada && base == null) {
          notas.borradaEnTodos(id);
          return true;
        }
        // Acaba de subirse y la lista aún no lo sabe.
        if (!cambiada && DateTime.now().difference(_recientes[id] ?? DateTime(0)).inMinutes < 2) return true;
      } else if (!cambiada) {
        if (borrada) notas.borradaEnTodos(id);
        return true;
      }
      // Recién empezada y sin nada escrito.
      if (a != null && a.vacio && base == null) return true;
      await _subir(nube, id, a, puntas, fotos);
      return true;
    }

    if (a != null && notas.enUso.contains(a)) {
      esperan.add(id);
      return false;
    }
    final vuelta = a?.vuelta, versiones = <_Version>[];
    for (final f in nuevas) {
      final j = jsonDecode(utf8.decode(gzip.decode(await nube.bajar(f.id)))) as Map<String, dynamic>;
      if (j['v'] is int && (j['v'] as int) > _formato) throw const FalloNube('Hay notas hechas con una versión más nueva. Actualiza la aplicación en este aparato.');
      if (j['borrada'] != true && (j['id'] != id || Apunte.leer(j) == null)) throw const FalloNube('Una de las notas de la nube está dañada y no se ha traído.');
      versiones.add(_Version(j['borrada'] == true ? null : (j..remove('v')), archivo: f));
    }
    // La de aquí cuenta si se ha tocado o si nadie la ha sustituido.
    final suya = puntas.where((f) => f.id == base?.de).firstOrNull;
    if (a != null && (cambiada || suya != null)) versiones.add(_Version(jsonDecode(jsonEncode(_paraSubir(a))) as Map<String, dynamic>, archivo: cambiada ? null : suya));
    if (borrada && base != null) versiones.add(_Version(null, archivo: suya));

    // Delante, la que se queda con el sitio: una viva, fuera de la papelera, la más nueva.
    versiones.sort((x, y) {
      int si(bool b) => b ? 0 : 1;
      var r = si(x.nota != null) - si(y.nota != null);
      if (r == 0) r = si(x.nota?['tirado'] == null) - si(y.nota?['tirado'] == null);
      if (r == 0) r = y.cambiado.compareTo(x.cambiado);
      if (r == 0) r = x.entera.compareTo(y.entera);
      return r != 0 ? r : si(x.archivo != null) - si(y.archivo != null);
    });
    final gana = versiones.first, vistas = {gana.contenido}, otras = [for (final v in versiones.skip(1)) if (v.nota != null && vistas.add(v.contenido)) v];
    for (final v in [gana, ...otras]) {
      await _traerFotos(nube, v.nota, fotos);
    }
    // Mientras tanto se ha abierto, tocado o eliminado: otra vez será.
    final ya = notas.todos.where((x) => x.id == id).firstOrNull;
    if (_nube != nube || _cerrada || ya != a || a?.vuelta != vuelta || a != null && notas.enUso.contains(a) || borrada != (ya == null && notas.borradas.contains(id))) return false;

    for (final v in otras) {
      // El mismo nombre en todos los aparatos: si dos lo arreglan a la vez, sale una sola.
      final id2 = '$id-${v.contenido.substring(0, 8)}';
      if (_bases.containsKey(id2) || notas.todos.any((x) => x.id == id2)) continue;
      final b = _deNube({...v.nota!, 'id': id2}, null);
      b.titulo = '${b.nombre} (otra versión)';
      notas.llega(b);
    }
    final unica = puntas.length == 1 ? puntas.single : null;
    if (gana.nota case final j?) {
      // La de aquí ya está puesta.
      if (a == null || _Version(jsonDecode(jsonEncode(_paraSubir(a))) as Map<String, dynamic>).entera != gana.entera) notas.llega(_deNube(j, a));
    } else if (a != null) {
      notas.seVa(a);
    }
    final ahora = notas.todos.where((x) => x.id == id).firstOrNull;
    if (gana.archivo != null && gana.archivo!.id == unica?.id || unica != null && versiones.any((v) => v.archivo?.id == unica.id && v.entera == gana.entera && (v.nota == null) == (gana.nota == null))) {
      _bases[id] = (de: unica!.id, huella: ahora == null ? _eliminada : _huella(ahora));
      notas.borradaEnTodos(id);
    } else {
      await _subir(nube, id, ahora, puntas, fotos);
    }
    for (final v in otras) {
      final b = notas.todos.where((x) => x.id == '$id-${v.contenido.substring(0, 8)}').firstOrNull;
      if (b != null && !_bases.containsKey(b.id)) await _subir(nube, b.id, b, const [], fotos);
    }
    return true;
  }

  Apunte _deNube(Map<String, dynamic> j, Apunte? aqui) {
    final b = Apunte.leer(j)!;
    if (b.partituraLejos case final n?) {
      final p = aqui?.partitura?.nombre == n ? aqui!.partitura : conocida?.call(n);
      if (p != null) b.partitura = p;
    }
    return b;
  }

  Future<void> _subir(Nube nube, String id, Apunte? a, List<EnNube> puntas, Map<String, EnNube> fotos) async {
    for (final f in [...?a?.fotos]) {
      final r = File(notas.rutaFoto(f));
      if (!fotos.containsKey(f) && await r.exists()) fotos[f] = await nube.subir('$_foto$f', await r.readAsBytes(), tipo: 'image/jpeg');
    }
    final h = a == null ? _eliminada : _huella(a);
    final b = gzip.encode(utf8.encode(jsonEncode({'v': _formato, ...a == null ? {'id': id, 'borrada': true} : _paraSubir(a)})));
    final f = await nube.subir('$_nota$id', b, tipo: 'application/gzip', sustituye: puntas.map((x) => x.id));
    _bases[id] = (de: f.id, huella: h);
    _recientes[id] = DateTime.now();
    _viejos.addAll(puntas.take(28).map((x) => x.id));
    if (_viejos.length > 400) _viejos.removeRange(0, _viejos.length - 400);
    if (a == null) notas.borradaEnTodos(id);
    await _guardar();
    for (final x in puntas.take(28)) {
      await nube.quitar(x.id);
    }
  }

  Future<void> _traerFotos(Nube nube, Map<String, dynamic>? j, Map<String, EnNube> fotos) async {
    for (final f in j == null ? const <String>[] : Apunte.leer(j)!.fotos) {
      final r = File(notas.rutaFoto(f)), e = fotos[f];
      if (e == null || await r.exists()) continue;
      final b = await nube.bajar(e.id);
      if ('${md5.convert(b)}' != e.md5) throw const FalloNube('Una foto ha llegado a medias. Se volverá a intentar.', pasajero: true);
      await r.parent.create(recursive: true);
      final t = File('${r.path}.nuevo');
      await t.writeAsBytes(b, flush: true);
      await t.rename(r.path);
    }
  }

  /// Cuántas faltan por subir.
  int get pendientes => math.max(0, notas.todos.where((a) => !a.vacio && _bases[a.id]?.huella != _huella(a)).length + notas.borradas.where(_bases.containsKey).length);
}
