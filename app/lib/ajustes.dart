import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import 'afinacion.dart';
import 'esfera.dart';
import 'coleccion.dart';
import 'metronomo.dart';
import 'utiles.dart';
import 'vista.dart';

/// Colores principales que se pueden elegir. El primero es el de fábrica.
const coloresTema = <(String, String, Color)>[
  ('azul', 'Azul', Color(0xff2f6fd0)),
  ('morado', 'Morado', Color(0xff8156c9)),
  ('burdeos', 'Burdeos', Color(0xffa93a55)),
  ('pizarra', 'Pizarra', Color(0xff54687e)),
  ('caoba', 'Caoba', Color(0xff9a5b34)),
  ('verde', 'Verde TotalTeca', Color(0xff0f766e)),
];

/// Una partitura abierta hace poco: un PDF o varias imágenes.
class Reciente {
  Reciente(this.ids, this.nombre, {this.pagina = 0, this.paginas = 0, this.sub = const []});
  final List<String> ids;
  final String nombre;
  int pagina, paginas;

  /// Subcarpetas desde la carpeta en la que se empezó a mirar: la copia anotada se guarda en las mismas.
  final List<String> sub;

  String get clave => ids.join('\n');

  static Reciente? leer(Object? j) => switch (j) {
        {'ids': final List<dynamic> ids, 'nombre': final String n} when ids.isNotEmpty && ids.every((x) => x is String) =>
          Reciente(ids.cast(), n, pagina: _entero(j['pagina']), paginas: _entero(j['paginas']), sub: _textos(j['sub'])),
        _ => null,
      };
  Map<String, Object?> get json => {'ids': ids, 'nombre': nombre, 'pagina': pagina, 'paginas': paginas, if (sub.isNotEmpty) 'sub': sub};
}

int _entero(Object? x) => x is int && x >= 0 ? x : 0;
List<String> _textos(Object? x) => x is List ? [...x.whereType<String>()] : const [];

/// La copia anotada de una partitura. [dia]: 2026-12-28.
class Copia {
  const Copia(this.id, this.nombre, this.dia);
  final String id, nombre, dia;

  static Copia? leer(Object? j) => switch (j) {
        {'id': final String id, 'nombre': final String n, 'dia': final String d} => Copia(id, n, d),
        _ => null,
      };
  Map<String, Object?> get json => {'id': id, 'nombre': nombre, 'dia': dia};
}

/// Un sitio usado hace poco. Si [carpeta], se puede recorrer; si no, es de donde salió un archivo
/// ([id]) y se vuelve a él con el selector del sistema.
class Ubicacion {
  const Ubicacion(this.id, this.nombre, {required this.carpeta});
  final String id, nombre;
  final bool carpeta;

  static Ubicacion? leer(Object? j) => switch (j) {
        {'id': final String id, 'nombre': final String n, 'carpeta': final bool c} => Ubicacion(id, n, carpeta: c),
        _ => null,
      };
  Map<String, Object?> get json => {'id': id, 'nombre': nombre, 'carpeta': carpeta};
}

enum Columna { nombre, tipo, tamano, fecha }

/// El color de la página al leer. No cambia el archivo.
enum Papel {
  blanco('Día'),
  sepia('Sepia'),
  noche('Noche');

  const Papel(this.nombre);
  final String nombre;

  ColorFilter? get filtro => switch (this) {
        blanco => null,
        sepia => const ColorFilter.mode(Color(0xfff4e6c9), BlendMode.modulate),
        // Se invierte la claridad y se conserva el tono: el rojo sigue siendo rojo.
        noche => const ColorFilter.matrix([
            0.52, -1.29, -0.13, 0, 240, //
            -0.38, -0.39, -0.13, 0, 240,
            -0.38, -1.29, 0.77, 0, 240,
            0, 0, 0, 1, 0,
          ]),
      };

  /// El reverso de la hoja al pasarla.
  Color get reverso => switch (this) {
        blanco => const Color(0xe6f6f4ef),
        sepia => const Color(0xe6eadcbe),
        noche => const Color(0xe6262a2e),
      };
}

/// Lo elegido en el metrónomo, el afinador, las notas y los decibelios.
class AjustesMusica {
  Pulso pulso = const Pulso();
  int timbreMetronomo = 0;
  double volumenMetronomo = 1;

  /// El La de referencia, en hercios.
  static const laMinimo = 390.0, laMaximo = 470.0;
  double la = 440;
  IndiceAcustico indice = IndiceAcustico.internacional;
  Transpositor transpositor = Transpositor.enDo;

  /// Las cuerdas que se enseñan (el nombre de [cuerdas]). null: ninguna.
  String? instrumento;

  /// Cómo se ve el afinador, y hasta cuántos cents da por afinada una nota.
  VistaAfinador vista = VistaAfinador.aguja;
  double margen = 3;

  int timbreNota = 1, octava = 4;
  double volumenNota = 0.6;
  double correccionDb = 0;

  static AjustesMusica leer(Object? j) {
    final m = AjustesMusica();
    if (j is! Map) return m;
    double n(String k, double x, double a, double b) => j[k] is num ? (j[k] as num).toDouble().clamp(a, b) : x;
    return m
      ..pulso = Pulso.leer(j['pulso']) ?? const Pulso()
      ..timbreMetronomo = n('timbreMetronomo', 0, 0, 2).round()
      ..volumenMetronomo = n('volumenMetronomo', 1, 0, 1)
      ..la = n('la', 440, laMinimo, laMaximo)
      ..indice = IndiceAcustico.values.asNameMap()[j['indice']] ?? IndiceAcustico.internacional
      ..transpositor = Transpositor.values.asNameMap()[j['transpositor']] ?? Transpositor.enDo
      ..instrumento = cuerdas.any((c) => c.$1 == j['instrumento']) ? j['instrumento'] as String : null
      ..vista = VistaAfinador.values.asNameMap()[j['vista']] ?? VistaAfinador.aguja
      ..margen = const [1.0, 3.0, 5.0].contains(n('margen', 3, 1, 5)) ? n('margen', 3, 1, 5) : 3
      ..timbreNota = n('timbreNota', 1, 0, 2).round()
      ..octava = n('octava', 4, 0, 8).round()
      ..volumenNota = n('volumenNota', 0.6, 0, 1)
      ..correccionDb = n('correccionDb', 0, -30, 30);
  }

  Map<String, Object?> get json => {
        'pulso': pulso.json,
        'timbreMetronomo': timbreMetronomo,
        'volumenMetronomo': volumenMetronomo,
        'la': la,
        'indice': indice.name,
        'transpositor': transpositor.name,
        'instrumento': ?instrumento,
        'vista': vista.name,
        'margen': margen,
        'timbreNota': timbreNota,
        'octava': octava,
        'volumenNota': volumenNota,
        'correccionDb': correccionDb,
      };
}

/// Tema, color y recientes. Se guardan solos en ajustes.json.
class Ajustes extends ChangeNotifier {
  Ajustes([this._archivo]);

  /// null: no se guarda nada (pruebas).
  final File? _archivo;
  ThemeMode _tema = ThemeMode.system;
  String _color = coloresTema.first.$1;
  final List<Reciente> recientes = [];
  final List<Ubicacion> ubicaciones = [];
  static const maxRecientes = 30, maxUbicaciones = 12;

  /// Dónde se guardan las copias anotadas. null: aún no se ha elegido.
  Ubicacion? _anotadas;
  Ubicacion? get anotadas => _anotadas;
  set anotadas(Ubicacion? u) {
    _anotadas = u;
    _cambio();
  }

  /// Los colores, grosores y demás de las herramientas.
  Utiles _utiles = Utiles();
  Utiles get utiles => _utiles;
  void utilesCambiados() => _cambio();

  /// Con una copia anotada: true la abre, false abre el original, null pregunta.
  bool? _abrirAnotada;
  bool? get abrirAnotada => _abrirAnotada;
  set abrirAnotada(bool? v) {
    _abrirAnotada = v;
    _cambio();
  }

  /// Listas de partituras: conciertos, clases… La primera es la última creada.
  final List<Coleccion> colecciones = [];
  void coleccionesCambiadas() => _cambio();

  /// Cómo se ordenan las carpetas.
  Columna _orden = Columna.nombre;
  bool _alReves = false;
  Columna get orden => _orden;
  bool get alReves => _alReves;

  /// Pedir la misma columna otra vez le da la vuelta.
  void ordenarPor(Columna c) {
    _alReves = c == _orden && !_alReves;
    _orden = c;
    _cambio();
  }

  AjustesMusica _musica = AjustesMusica();
  AjustesMusica get musica => _musica;
  void musicaCambiada() => _cambio();

  /// El tempo de cada partitura.
  final Map<String, Pulso> _pulsos = {};
  Pulso pulsoDe(Reciente? r) => _pulsos[r?.clave] ?? _musica.pulso;
  void ponerPulso(String clave, Pulso p) {
    _pulsos.remove(clave);
    _pulsos[clave] = p;
    if (_pulsos.length > 3000) _pulsos.remove(_pulsos.keys.first);
    _cambio();
  }

  Papel _papel = Papel.blanco;
  Papel get papel => _papel;
  set papel(Papel p) {
    _papel = p;
    _cambio();
  }

  /// Abrir por donde se dejó. Si no, por la primera página.
  bool _seguir = false;
  bool get seguir => _seguir;
  set seguir(bool v) {
    _seguir = v;
    _cambio();
  }

  /// Cada partitura se abre con el ajuste que tenía. Si no, siempre con el automático.
  bool _recordarVista = true;
  bool get recordarVista => _recordarVista;
  set recordarVista(bool v) {
    _recordarVista = v;
    _cambio();
  }

  final Map<String, VistaPartitura> _vistas = {};
  VistaPartitura vistaDe(Reciente? r) => _recordarVista && _vistas[r?.clave] != null ? _vistas[r!.clave]! : const VistaPartitura();
  void ponerVista(Reciente r, VistaPartitura v) {
    _vistas.remove(r.clave);
    _vistas[r.clave] = v;
    if (_vistas.length > 3000) _vistas.remove(_vistas.keys.first);
    _cambio();
  }

  /// Ya se ofreció crear la carpeta y se dejó para más tarde.
  bool _carpetaOfrecida = false;
  bool get carpetaOfrecida => _carpetaOfrecida;
  void ofrecida() {
    _carpetaOfrecida = true;
    _cambio();
  }

  /// La última copia anotada de cada partitura (por la clave de sus originales).
  final Map<String, Copia> _copias = {};
  Copia? copiaDe(Reciente r) => _copias[r.clave];
  void ponerCopia(Reciente r, Copia? c) {
    _copias.remove(r.clave);
    if (c != null) _copias[r.clave] = c;
    if (_copias.length > 3000) _copias.remove(_copias.keys.first);
    _cambio();
  }

  Timer? _espera;
  Future<void> _escritura = Future.value();

  ThemeMode get tema => _tema;
  set tema(ThemeMode t) {
    _tema = t;
    _cambio();
  }

  String get color => _color;
  set color(String c) {
    _color = c;
    _cambio();
  }

  Color get semilla => coloresTema.firstWhere((c) => c.$1 == _color, orElse: () => coloresTema.first).$3;

  static Future<Ajustes> cargar(File f) async {
    final a = Ajustes(f);
    try {
      if (await f.exists()) a._leer(jsonDecode(await f.readAsString()));
    } catch (_) {
      // Un archivo de ajustes dañado no debe impedir que la app abra.
    }
    return a;
  }

  void _leer(Object? j) {
    if (j is! Map) return;
    _tema = ThemeMode.values.asNameMap()[j['tema']] ?? ThemeMode.system;
    if (coloresTema.any((c) => c.$1 == j['color'])) _color = j['color'] as String;
    if (j['recientes'] case final List<dynamic> l) recientes.addAll(l.map(Reciente.leer).nonNulls);
    _anotadas = Ubicacion.leer(j['anotadas']);
    _utiles = Utiles.leer(j['utiles']);
    if (j['abrirAnotada'] case final bool v) _abrirAnotada = v;
    _carpetaOfrecida = j['carpetaOfrecida'] == true;
    if (j['colecciones'] case final List<dynamic> l) colecciones.addAll(l.map(Coleccion.leer).nonNulls);
    _orden = Columna.values.asNameMap()[j['orden']] ?? Columna.nombre;
    _alReves = j['alReves'] == true;
    _papel = Papel.values.asNameMap()[j['papel']] ?? Papel.blanco;
    _seguir = j['seguir'] == true;
    _recordarVista = j['recordarVista'] != false;
    if (j['vistas'] case final Map<dynamic, dynamic> m) {
      for (final MapEntry(:key, :value) in m.entries) {
        _vistas['$key'] = VistaPartitura.leer(value);
      }
    }
    _musica = AjustesMusica.leer(j['musica']);
    if (j['pulsos'] case final Map<dynamic, dynamic> m) {
      for (final MapEntry(:key, :value) in m.entries) {
        if (Pulso.leer(value) case final p?) _pulsos['$key'] = p;
      }
    }
    if (j['copias'] case final Map<dynamic, dynamic> m) {
      for (final MapEntry(:key, :value) in m.entries) {
        if (Copia.leer(value) case final c?) _copias['$key'] = c;
      }
    }
    if (j['ubicaciones'] case final List<dynamic> l) ubicaciones.addAll(l.map(Ubicacion.leer).nonNulls);
  }

  /// La pone la primera, conservando la página en la que se dejó. Devuelve la que queda y las que salen por el máximo.
  (Reciente, List<Reciente>) anotar(Reciente r) {
    final i = recientes.indexWhere((x) => x.clave == r.clave);
    if (i >= 0) {
      final antes = recientes.removeAt(i);
      r
        ..pagina = antes.pagina
        ..paginas = antes.paginas;
    }
    recientes.insert(0, r);
    final fuera = recientes.skip(maxRecientes).toList();
    recientes.length = recientes.length.clamp(0, maxRecientes);
    _cambio();
    return (r, fuera);
  }

  List<Ubicacion> anotarUbicacion(Ubicacion u) {
    // Una carpeta que se puede recorrer vale más que «de aquí salió un archivo».
    if (!u.carpeta) {
      final c = ubicaciones.where((x) => x.carpeta && x.nombre == u.nombre).toList();
      if (c.isNotEmpty) u = c.firstWhere((x) => u.id.startsWith('${x.id}/'), orElse: () => c.first);
    }
    final nueva = u;
    ubicaciones
      // Dos carpetas distintas pueden llamarse igual (en dos pendrives).
      ..removeWhere((x) => x.id == nueva.id || (x.nombre == nueva.nombre && !(x.carpeta && nueva.carpeta)))
      ..insert(0, nueva);
    final fuera = ubicaciones.skip(maxUbicaciones).toList();
    ubicaciones.length = ubicaciones.length.clamp(0, maxUbicaciones);
    _cambio();
    return fuera;
  }

  /// Si algo de las listas sigue necesitando el permiso de [id]: el propio archivo o uno que se abrió desde esa carpeta.
  bool usa(String id) => [
        for (final r in recientes) ...r.ids,
        for (final u in ubicaciones) u.id,
        for (final c in _copias.values) c.id,
        for (final c in colecciones) for (final p in c.piezas) ...p.partitura.ids,
        ?_anotadas?.id,
      ].any((x) => x == id || x.startsWith('$id/'));

  void quitarReciente(Reciente r) {
    recientes.remove(r);
    _cambio();
  }

  void quitarUbicacion(Ubicacion u) {
    ubicaciones.remove(u);
    _cambio();
  }

  void pagina(Reciente r, int pagina, int paginas) {
    r
      ..pagina = pagina
      ..paginas = paginas;
    _cambio();
  }

  void _cambio() {
    notifyListeners();
    if (_archivo == null) return;
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 500), guardar);
  }

  /// Primero a un archivo aparte: si se corta a medias, queda el anterior.
  Future<void> guardar() {
    _espera?.cancel();
    final f = _archivo;
    if (f == null) return Future.value();
    final texto = jsonEncode({
      'tema': _tema.name,
      'color': _color,
      'anotadas': _anotadas?.json,
      'utiles': _utiles.json,
      'abrirAnotada': ?_abrirAnotada,
      'carpetaOfrecida': _carpetaOfrecida,
      'colecciones': [for (final c in colecciones) c.json],
      'orden': _orden.name,
      'alReves': _alReves,
      'papel': _papel.name,
      'seguir': _seguir,
      'recordarVista': _recordarVista,
      'vistas': {for (final MapEntry(:key, :value) in _vistas.entries) key: value.json},
      'musica': _musica.json,
      'pulsos': {for (final MapEntry(:key, :value) in _pulsos.entries) key: value.json},
      'copias': {for (final MapEntry(:key, :value) in _copias.entries) key: value.json},
      'recientes': [for (final r in recientes) r.json],
      'ubicaciones': [for (final u in ubicaciones) u.json],
    });
    return _escritura = _escritura.then((_) async {
      try {
        await f.parent.create(recursive: true);
        final t = File('${f.path}.nuevo');
        await t.writeAsString(texto, flush: true);
        await t.rename(f.path);
      } catch (e) {
        debugPrint('No se han podido guardar los ajustes: $e');
      }
    });
  }
}
