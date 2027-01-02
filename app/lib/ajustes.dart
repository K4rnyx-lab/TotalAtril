// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import 'acompanar.dart';
import 'efectos.dart';
import 'grabacion.dart' show ComoGrabar;
import 'grabadora_ui.dart' show VistaGrabar;
import 'reproductor_ui.dart' show AspectoReproductor;
import 'tocar.dart';
import 'afinacion.dart';
import 'apuntes.dart';
import 'barras.dart';
import 'fondos.dart';
import 'archivos.dart';
import 'busqueda.dart';
import 'columnas.dart';
import 'ipp.dart' show Impresora;
import 'escaner.dart' show ComoEscanear, Escaner;
import 'esfera.dart';
import 'limpiar.dart' show ComoFoto;
import 'coleccion.dart';
import 'hojas.dart' show Impresion;
import 'instrumentos.dart';
import 'mandos.dart';
import 'nombres.dart';
import 'numero.dart';
import 'orden.dart';
import 'metronomo.dart';
import 'midi.dart';
import 'utiles.dart';
import 'vista.dart';
import 'video.dart' show TamanoTexto;

export 'columnas.dart' show Columna;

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
  Reciente(this._ids, this._nombre, {this.pagina = 0, this.paginas = 0, this.sub = const []});
  List<String> _ids;
  String _nombre, _clave = '';
  List<String> get ids => _ids;
  String get nombre => _nombre;
  int pagina, paginas;

  /// Subcarpetas desde la carpeta en la que se empezó a mirar: la copia anotada se guarda en las mismas.
  final List<String> sub;

  /// La misma aunque se haya llegado al archivo por dos caminos: eligiéndolo o desde su carpeta.
  String get clave => _clave.isEmpty ? _clave = claveDe(_ids.join('\n')) : _clave;

  /// El archivo [antes] se llama ahora de otra manera.
  void renombrado(String antes, Elemento ahora) {
    if (!_ids.any((x) => mismoArchivo(x, antes))) return;
    if (_ids.length == 1) _nombre = ahora.nombre;
    _ids = [for (final x in _ids) mismoArchivo(x, antes) ? trasRenombrar(x, antes, ahora.id) : x];
    _clave = '';
  }
  static String claveDe(String x) => x.split('\n').map(claveArchivo).join('\n');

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
  Estudio estudio = const Estudio();

  /// El La de referencia, en hercios.
  static const laMinimo = 390.0, laMaximo = 470.0;
  double la = 440;
  IndiceAcustico indice = IndiceAcustico.internacional;
  Transpositor transpositor = Transpositor.enDo;

  /// El instrumento que se toca, por su nombre. null: ninguno.
  String? instrumento = 'Laúd español';

  /// Los creados o corregidos por el usuario. Con el mismo nombre, valen más que los de fábrica.
  final List<Instrumento> propios = [];
  List<Instrumento> get instrumentos => [
        ...propios,
        for (final i in instrumentosDeFabrica) if (!propios.any((p) => p.nombre == i.nombre)) i,
      ];
  Instrumento? get actual => instrumentos.where((i) => i.nombre == instrumento).firstOrNull;

  /// Cómo se ve el afinador, y hasta cuántos cents da por afinada una nota.
  VistaAfinador vista = VistaAfinador.aguja;
  double margen = 3;

  VistaMetronomo vistaMetronomo = VistaMetronomo.pendulo;
  VistaDb vistaDb = VistaDb.aguja;

  /// Toda la pantalla se enciende en cada tiempo del metrónomo.
  bool destello = false;

  int timbreNota = 1, octava = 4;

  /// Con la pantalla de pie y entera: el piano de lado, con las teclas anchas, o dos octavas una sobre otra.
  bool pianoDeLado = true;
  double volumenNota = 0.6;

  /// El micrófono elegido, por su nombre: el número cambia cada vez que se enchufa. null: el que elija el sistema.
  String? entradaAfinador, entradaDb;

  /// Lo que se sube la señal en el afinador, en decibelios, y lo que se corrige el medidor. Con cada micrófono, lo suyo ('': automático).
  final Map<String, double> subidas = {}, correcciones = {};

  static Map<String, double> _porEntrada(Object? j, double a, double b) => {
        if (j is Map)
          for (final MapEntry(:key, :value) in j.entries)
            if (key is String && value is num) key: value.toDouble().clamp(a, b),
      };

  static AjustesMusica leer(Object? j) {
    final m = AjustesMusica();
    if (j is! Map) return m;
    if (j['instrumentos'] case final List<dynamic> l) m.propios.addAll(l.map(Instrumento.leer).nonNulls);
    double n(String k, double x, double a, double b) => j[k] is num ? (j[k] as num).toDouble().clamp(a, b) : x;
    return m
      ..pulso = Pulso.leer(j['pulso']) ?? const Pulso()
      ..timbreMetronomo = n('timbreMetronomo', 0, 0, 2).round()
      ..volumenMetronomo = n('volumenMetronomo', 1, 0, 1)
      ..estudio = Estudio.leer(j['estudio'])
      ..la = n('la', 440, laMinimo, laMaximo)
      ..indice = IndiceAcustico.values.asNameMap()[j['indice']] ?? IndiceAcustico.internacional
      ..transpositor = Transpositor.values.asNameMap()[j['transpositor']] ?? Transpositor.enDo
      ..instrumento = m.instrumentos.any((i) => i.nombre == j['instrumento'])
          ? j['instrumento'] as String
          : j['instrumento'] == ''
              ? null
              : m.instrumento
      ..vista = VistaAfinador.values.asNameMap()[j['vista']] ?? VistaAfinador.aguja
      ..margen = const [1.0, 3.0, 5.0].contains(n('margen', 3, 1, 5)) ? n('margen', 3, 1, 5) : 3
      ..vistaMetronomo = VistaMetronomo.values.asNameMap()[j['vistaMetronomo']] ?? VistaMetronomo.pendulo
      ..vistaDb = VistaDb.values.asNameMap()[j['vistaDb']] ?? VistaDb.aguja
      ..destello = j['destello'] == true
      ..timbreNota = n('timbreNota', 1, 0, 2).round()
      ..octava = n('octava', 4, 0, 8).round()
      ..pianoDeLado = j['pianoDeLado'] != false
      ..volumenNota = n('volumenNota', 0.6, 0, 1)
      ..entradaAfinador = j['entradaAfinador'] is String ? j['entradaAfinador'] as String : null
      ..entradaDb = j['entradaDb'] is String ? j['entradaDb'] as String : null
      ..subidas.addAll(_porEntrada(j['subidas'], 0, 40))
      // Hasta la prueba 17 solo había una.
      ..correcciones.addAll(_porEntrada(j['correcciones'] ?? {'': j['correccionDb']}, -30, 30));
  }

  Map<String, Object?> get json => {
        'pulso': pulso.json,
        'pianoDeLado': pianoDeLado,
        'timbreMetronomo': timbreMetronomo,
        'volumenMetronomo': volumenMetronomo,
        'estudio': estudio.json,
        'la': la,
        'indice': indice.name,
        'transpositor': transpositor.name,
        'instrumento': instrumento ?? '',
        'instrumentos': [for (final i in propios) i.json],
        'vista': vista.name,
        'margen': margen,
        'vistaMetronomo': vistaMetronomo.name,
        'vistaDb': vistaDb.name,
        'destello': destello,
        'timbreNota': timbreNota,
        'octava': octava,
        'volumenNota': volumenNota,
        'entradaAfinador': entradaAfinador,
        'entradaDb': entradaDb,
        'subidas': subidas,
        'correcciones': correcciones,
      };
}

/// Tema, color y recientes. Se guardan solos en ajustes.json.
class Ajustes extends ChangeNotifier {
  Ajustes([this._archivo]);

  /// null: no se guarda nada (pruebas).
  final File? _archivo;

  /// Las notas escritas, en su propio archivo.
  late final apuntes = Apuntes(_archivo == null ? null : File('${_archivo.parent.path}${Platform.pathSeparator}notas.json'));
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

  final Map<String, Disposicion> _columnas = {};
  Disposicion columnas(String lista) => _columnas[lista] ??= Disposicion.normal(lista);
  void ponerColumnas(String lista, Disposicion d) {
    _columnas[lista] = d;
    _cambio();
  }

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

  /// Las páginas en el orden en que se tocan, si no es el de la partitura.
  final Map<String, List<int>> _ordenes = {};
  List<int> ordenDe(Reciente? r) => _ordenes[r?.clave] ?? const [];
  void ponerOrden(Reciente r, List<int> l) {
    _ordenes.remove(r.clave);
    if (l.isNotEmpty) _ordenes[r.clave] = l;
    _cambio();
  }

  Papel _papel = Papel.blanco;
  Papel get papel => _papel;
  set papel(Papel p) {
    _papel = p;
    _cambio();
  }

  /// Al leer, ampliar más allá del ancho de la pantalla. Si no, se para ahí. Anotando siempre se puede.
  bool _zoomLibre = false;
  bool get zoomLibre => _zoomLibre;
  set zoomLibre(bool v) {
    _zoomLibre = v;
    _cambio();
  }

  DosToques _dosToques = DosToques.ancho;
  DosToques get dosToques => _dosToques;
  set dosToques(DosToques v) {
    _dosToques = v;
    _cambio();
  }

  /// Lo que hace cada pedal.
  Pedales _pedales = const Pedales();
  Pedales get pedales => _pedales;
  set pedales(Pedales v) {
    _pedales = v;
    _cambio();
  }

  /// Lo que hace cada parte de la pantalla con el bloqueo de concierto.
  Zonas _zonas = const Zonas();
  Zonas get zonas => _zonas;
  set zonas(Zonas v) {
    _zonas = v;
    _cambio();
  }

  OpcionesConcierto _concierto = const OpcionesConcierto();
  /// La barrita de lo que suena, con todos sus mandos.
  bool get oirEntera => _oirEntera;
  bool _oirEntera = true;
  set oirEntera(bool v) {
    _oirEntera = v;
    _cambio();
  }

  OpcionesConcierto get concierto => _concierto;
  set concierto(OpcionesConcierto v) {
    _concierto = v;
    _cambio();
  }

  /// El último escáner, cómo se escaneó y dónde se guardó.
  Escaner? _escaner;
  Escaner? get escaner => _escaner;
  set escaner(Escaner? e) {
    _escaner = e;
    _cambio();
  }

  /// La elegida para imprimir sin pasar por la ventana del sistema.
  Impresora? _impresora;
  Impresora? get impresora => _impresora;
  set impresora(Impresora? e) {
    _impresora = e;
    _cambio();
  }

  /// Prefiere la ventana de imprimir del sistema.
  bool _imprimeSistema = false;
  bool get imprimeSistema => _imprimeSistema;
  set imprimeSistema(bool v) {
    _imprimeSistema = v;
    _cambio();
  }

  ComoEscanear _comoEscanear = const ComoEscanear();
  ComoEscanear get comoEscanear => _comoEscanear;
  set comoEscanear(ComoEscanear c) {
    _comoEscanear = c;
    _cambio();
  }

  ComoFoto _comoFoto = const ComoFoto();
  ComoFoto get comoFoto => _comoFoto;
  set comoFoto(ComoFoto c) {
    _comoFoto = c;
    _cambio();
  }

  /// Cómo se graba, dónde se guarda y de qué partitura es cada grabación.
  ComoGrabar _comoGrabar = const ComoGrabar();
  ComoGrabar get comoGrabar => _comoGrabar;
  set comoGrabar(ComoGrabar c) {
    _comoGrabar = c;
    _cambio();
  }

  VistaGrabar _vistaGrabar = VistaGrabar.aguja;
  VistaGrabar get vistaGrabar => _vistaGrabar;
  set vistaGrabar(VistaGrabar v) {
    _vistaGrabar = v;
    _cambio();
  }

  AspectoReproductor _aspectoReproductor = AspectoReproductor.aparato;
  AspectoReproductor get aspectoReproductor => _aspectoReproductor;
  set aspectoReproductor(AspectoReproductor v) {
    _aspectoReproductor = v;
    _cambio();
  }

  /// Con qué sonidos se tocan los MIDI.
  BancoSonidos _bancoMidi = BancoSonidos.dentro;
  BancoSonidos get bancoMidi => _bancoMidi;
  set bancoMidi(BancoSonidos v) {
    _bancoMidi = v;
    _cambio();
  }

  bool _salaMidi = true;
  bool get salaMidi => _salaMidi;
  set salaMidi(bool v) {
    _salaMidi = v;
    _cambio();
  }

  AlFinal _alFinal = AlFinal.parar;
  AlFinal get alFinal => _alFinal;
  set alFinal(AlFinal v) {
    _alFinal = v;
    _cambio();
  }

  /// El tono, la velocidad, el volumen y el trozo de cada audio.
  final Map<String, ComoTocar> _comoTocar = {};
  ComoTocar comoTocar(String audio) => _comoTocar[claveArchivo(audio)] ?? const ComoTocar();
  void ponerComoTocar(String audio, ComoTocar c) {
    final k = claveArchivo(audio);
    if (c == (_comoTocar[k] ?? const ComoTocar())) return;
    c.deFabrica ? _comoTocar.remove(k) : _comoTocar[k] = c;
    _cambio();
  }

  /// El ecualizador y demás, para todos los audios.
  Efectos _efectos = const Efectos();
  Efectos get efectos => _efectos;
  set efectos(Efectos v) {
    _efectos = v;
    _cambio();
  }

  /// La lista, en cualquier orden.
  bool _alAzar = false;
  bool get alAzar => _alAzar;
  set alAzar(bool v) {
    _alAzar = v;
    _cambio();
  }

  /// Un audio largo sigue por donde se dejó.
  bool _seguirAudio = false;
  bool get seguirAudio => _seguirAudio;
  set seguirAudio(bool v) {
    _seguirAudio = v;
    _cambio();
  }

  /// El de los subtítulos.
  TamanoTexto _tamanoTexto = TamanoTexto.normal;
  TamanoTexto get tamanoTexto => _tamanoTexto;
  set tamanoTexto(TamanoTexto v) {
    _tamanoTexto = v;
    _cambio();
  }

  /// Las últimas que se han abierto de internet o de la red.
  List<String> _direcciones = const [];
  List<String> get direcciones => _direcciones;
  set direcciones(List<String> v) {
    _direcciones = List.unmodifiable(v);
    _cambio();
  }

  final Map<String, int> _porDonde = {};
  Duration? porDonde(String audio) => switch (_porDonde[claveArchivo(audio)]) { final ms? => Duration(milliseconds: ms), _ => null };

  /// Al principio o casi al final, la próxima vez empieza de nuevo.
  void ponerPorDonde(String audio, Duration va, Duration dura) {
    final k = claveArchivo(audio);
    final antes = _porDonde.remove(k);
    if (va > const Duration(seconds: 20) && va < dura - const Duration(seconds: 15)) _porDonde[k] = va.inMilliseconds;
    // Los últimos usados van al final: se olvidan los más viejos.
    if (_porDonde.length > 500) _porDonde.remove(_porDonde.keys.first);
    if (antes != _porDonde[k]) _cambio();
  }

  final Map<String, List<Marcador>> _marcadores = {};
  List<Marcador> marcadores(String audio) => _marcadores[claveArchivo(audio)] ?? const [];
  void ponerMarcadores(String audio, List<Marcador> l) {
    final k = claveArchivo(audio);
    l.isEmpty ? _marcadores.remove(k) : _marcadores[k] = ([...l]..sort((a, b) => a.en.compareTo(b.en)));
    _cambio();
  }

  /// La entrada, el pulso y el trozo de cada acompañamiento.
  final Map<String, ComoAcompanar> _acompanar = {};
  ComoAcompanar? acompanar(String audio) => _acompanar[claveArchivo(audio)];
  void ponerAcompanar(String audio, ComoAcompanar c) {
    _acompanar[claveArchivo(audio)] = c;
    _cambio();
  }

  /// Lo que se oye el acompañamiento mientras se graba, y lo que se oye uno mismo.
  double _volumenOir = 1, _oirme = 0;
  double get volumenOir => _volumenOir;
  set volumenOir(double v) {
    _volumenOir = v;
    _cambio();
  }

  double get oirme => _oirme;
  set oirme(double v) {
    _oirme = v;
    _cambio();
  }

  /// Lo que tarda el sonido en ir y volver con cada salida, en milésimas.
  final Map<String, int> _retrasos = {};
  int? retraso(String salida) => _retrasos[salida];
  void ponerRetraso(String salida, int ms) {
    _retrasos[salida] = ms;
    _cambio();
  }

  Ubicacion? _grabaciones;
  Ubicacion? get grabaciones => _grabaciones;
  set grabaciones(Ubicacion? u) {
    _grabaciones = u;
    _cambio();
  }

  final Map<String, Reciente> _audios = {};
  Reciente? partituraDe(String grabacion) => _audios[claveArchivo(grabacion)];
  bool tieneAudios(Reciente r) => _audios.values.any((x) => x.clave == r.clave);

  /// null la separa.
  void unirAudio(String grabacion, Reciente? r) {
    final k = claveArchivo(grabacion);
    r == null ? _audios.remove(k) : _audios[k] = r;
    _cambio();
  }

  Ubicacion? _escaneadas;
  Ubicacion? get escaneadas => _escaneadas;
  set escaneadas(Ubicacion? u) {
    _escaneadas = u;
    _cambio();
  }

  /// Cómo se imprimió la última vez.
  Impresion _impresion = const Impresion();
  Impresion get impresion => _impresion;
  set impresion(Impresion v) {
    _impresion = v;
    _cambio();
  }

  /// Las casillas para elegir archivos, siempre a la vista. Si no, salen al dejar pulsado uno.
  bool _casillas = false;
  bool get casillas => _casillas;
  set casillas(bool v) {
    _casillas = v;
    _cambio();
  }

  /// Cómo se numeran y se limpian los nombres de una colección.
  ComoNumerar _comoNumerar = const ComoNumerar();
  ComoNumerar get comoNumerar => _comoNumerar;
  set comoNumerar(ComoNumerar v) {
    _comoNumerar = v;
    _cambio();
  }

  VerNumero _verNumero = VerNumero.siFalta;
  VerNumero get verNumero => _verNumero;
  set verNumero(VerNumero v) {
    _verNumero = v;
    _cambio();
  }

  EstiloNumero _estiloNumero = const EstiloNumero();
  EstiloNumero get estiloNumero => _estiloNumero;
  set estiloNumero(EstiloNumero v) {
    _estiloNumero = v;
    _cambio();
  }

  /// El número impreso cuenta como lo demás al quitar los márgenes.
  Cortas _cortas = Cortas.igual;
  Cortas get cortas => _cortas;
  set cortas(Cortas v) {
    _cortas = v;
    _cambio();
  }

  bool _numeroCuenta = false;
  bool get numeroCuenta => _numeroCuenta;
  set numeroCuenta(bool v) {
    _numeroCuenta = v;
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

  /// La misma para todas, menos las zonas marcadas y el ajuste de las letras, que son de cada una.
  void ponerVistas(Iterable<Reciente> l, VistaPartitura v) {
    _recordarVista = true;
    for (final r in l) {
      final a = _vistas.remove(r.clave) ?? const VistaPartitura();
      final margenes = v.margenes == Margenes.area && a.areas.isEmpty ? Margenes.musica : v.margenes;
      _vistas[r.clave] = VistaPartitura(modo: v.modo, margenes: margenes, llenar: v.llenar, llenarMitad: v.llenarMitad, areas: a.areas, letra: a.letra);
    }
    _cambio();
  }

  /// Las que no llevan el número de página impreso, para poner el nuestro nada más abrirlas.
  final Map<String, bool> _sinNumero = {};
  bool sinNumero(Reciente r) => _sinNumero[r.clave] ?? false;
  void ponerSinNumero(Reciente r, bool si) {
    if (sinNumero(r) == si) return;
    _sinNumero.remove(r.clave);
    if (si) _sinNumero[r.clave] = true;
    if (_sinNumero.length > 3000) _sinNumero.remove(_sinNumero.keys.first);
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
    _anotados = null;
    _originales = null;
    _copias.remove(r.clave);
    if (c != null) _copias[r.clave] = c;
    if (_copias.length > 3000) _copias.remove(_copias.keys.first);
    _cambio();
  }

  // ---- Para buscar ----------------------------------------------------------

  /// Por el archivo, sin importar por qué carpeta se llegó a él.
  final Map<String, Ficha> _fichas = {};
  Ficha? ficha(String id) => _fichas[_claveFicha(id)];
  Iterable<Ficha> get fichas => _fichas.values;
  /// Con [nombre], una favorita entra también en la lista de Inicio.
  void ponerFicha(String id, Ficha f, {String? nombre}) {
    final k = _claveFicha(id);
    f.vacia ? _fichas.remove(k) : _fichas[k] = f;
    if (!f.favorita) {
      favoritas.removeWhere((r) => _claveFicha(r.ids.first) == k);
    } else if (nombre != null && !favoritas.any((r) => _claveFicha(r.ids.first) == k)) {
      favoritas.insert(0, Reciente([id], nombre));
    }
    _cambio();
  }

  /// Las de la estrella, en el orden que se les dé.
  final List<Reciente> favoritas = [];
  void moverFavorita(int de, int a) {
    favoritas.insert(a, favoritas.removeAt(de));
    _cambio();
  }

  /// La copia anotada tiene la ficha de su original, si no se le puso una aparte.
  String _claveFicha(String id) {
    final k = claveArchivo(id);
    if (_fichas.containsKey(k)) return k;
    return (_originales ??= {for (final MapEntry(:key, :value) in _copias.entries) claveArchivo(value.id): claveArchivo(key.split('\n').first)})[k] ?? k;
  }

  Map<String, String>? _originales;

  /// Los textos escritos encima de cada partitura, del original y de su copia.
  final Map<String, String> _escritos = {};
  String escrito(String id) => _escritos[claveArchivo(id)] ?? '';
  void ponerEscrito(Iterable<String> ids, String t) {
    for (final id in ids) {
      t.isEmpty ? _escritos.remove(claveArchivo(id)) : _escritos[claveArchivo(id)] = t;
    }
    _cambio();
  }

  Set<String>? _anotados;
  bool tieneCopia(String id) =>
      (_anotados ??= {for (final k in _copias.keys) for (final x in k.split('\n')) claveArchivo(x)}).contains(claveArchivo(id));

  static const maxHistorial = 50;
  final List<String> historial = [];
  void buscado(String t) {
    t = t.trim();
    if (t.length < 2 || historial.firstOrNull == t) return;
    historial
      ..remove(t)
      ..insert(0, t);
    if (historial.length > maxHistorial) historial.length = maxHistorial;
    _cambio();
  }

  /// Búsquedas con nombre.
  final Map<String, Filtros> busquedas = {};
  void busquedasCambiadas() => _cambio();

  Timer? _espera;
  Future<void> _escritura = Future.value();

  /// Iconos de colores, o los clásicos de una sola tinta.
  bool _iconosColores = true;
  bool get iconosColores => _iconosColores;
  set iconosColores(bool v) {
    _iconosColores = v;
    _cambio();
  }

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
    await a.apuntes.leer();
    return a;
  }

  void _leer(Object? j) {
    if (j is! Map) return;
    _tema = ThemeMode.values.asNameMap()[j['tema']] ?? ThemeMode.system;
    if (coloresTema.any((c) => c.$1 == j['color'])) _color = j['color'] as String;
    if (j['recientes'] case final List<dynamic> l) {
      final vistas = <String>{};
      recientes.addAll(l.map(Reciente.leer).nonNulls.where((x) => vistas.add(x.clave)));
    }
    _anotadas = Ubicacion.leer(j['anotadas']);
    _utiles = Utiles.leer(j['utiles']);
    if (j['abrirAnotada'] case final bool v) _abrirAnotada = v;
    _carpetaOfrecida = j['carpetaOfrecida'] == true;
    if (j['colecciones'] case final List<dynamic> l) colecciones.addAll(l.map(Coleccion.leer).nonNulls);
    _orden = Columna.values.asNameMap()[j['orden']] ?? Columna.nombre;
    _alReves = j['alReves'] == true;
    if (j['columnas'] case final Map<dynamic, dynamic> m) {
      for (final l in columnasDe.keys) {
        _columnas[l] = Disposicion.leer(l, m[l]);
      }
    }
    _papel = Papel.values.asNameMap()[j['papel']] ?? Papel.blanco;
    _zoomLibre = j['zoomLibre'] == true;
    _dosToques = DosToques.values.asNameMap()[j['dosToques']] ?? DosToques.ancho;
    _pedales = Pedales.leer(j['pedales']);
    _zonas = Zonas.leer(j['zonas']);
    _concierto = OpcionesConcierto.leer(j['concierto']);
    _oirEntera = j['oirEntera'] != false;
    _impresion = Impresion.leer(j['impresion']);
    _escaner = Escaner.leer(j['escaner']);
    _impresora = Impresora.leer(j['impresora']);
    _imprimeSistema = j['imprimeSistema'] == true;
    _comoEscanear = ComoEscanear.leer(j['comoEscanear']);
    _comoFoto = ComoFoto.leer(j['comoFoto']);
    _escaneadas = Ubicacion.leer(j['escaneadas']);
    _comoGrabar = ComoGrabar.leer(j['comoGrabar']);
    _vistaGrabar = VistaGrabar.values.asNameMap()[j['vistaGrabar']] ?? VistaGrabar.aguja;
    _aspectoReproductor = AspectoReproductor.values.asNameMap()[j['aspectoReproductor']] ?? AspectoReproductor.aparato;
    _bancoMidi = BancoSonidos.values.asNameMap()[j['bancoMidi']] ?? BancoSonidos.dentro;
    _salaMidi = j['salaMidi'] != false;
    _alFinal = AlFinal.values.asNameMap()[j['alFinal']] ?? AlFinal.parar;
    _efectos = Efectos.leer(j['efectos']);
    _alAzar = j['alAzar'] == true;
    _seguirAudio = j['seguirAudio'] == true;
    _tamanoTexto = TamanoTexto.values.asNameMap()[j['tamanoTexto']] ?? TamanoTexto.normal;
    if (j['direcciones'] case final List<Object?> l) _direcciones = List.unmodifiable(l.whereType<String>());
    if (j['porDonde'] case final Map<Object?, Object?> m) {
      for (final MapEntry(:key, :value) in m.entries) {
        if (value is int && value > 0) _porDonde['$key'] = value;
      }
    }
    if (j['marcadores'] case final Map<Object?, Object?> m) {
      for (final MapEntry(:key, :value) in m.entries) {
        if (value is List) _marcadores['$key'] = [for (final x in value) ?Marcador.leer(x)];
      }
    }
    if (j['acompanar'] case final Map<Object?, Object?> m) {
      for (final MapEntry(:key, :value) in m.entries) {
        if (ComoAcompanar.leer(value) case final c?) _acompanar['$key'] = c;
      }
    }
    if (j['retrasos'] case final Map<Object?, Object?> m) {
      for (final MapEntry(:key, :value) in m.entries) {
        if (value is int) _retrasos['$key'] = value.clamp(0, TomaCon.maxRetraso);
      }
    }
    if (j['volumenOir'] case final num v) _volumenOir = v.toDouble().clamp(0, 2);
    if (j['oirme'] case final num v) _oirme = v.toDouble().clamp(0, 1);
    if (j['comoTocar'] case final Map<Object?, Object?> m) {
      for (final MapEntry(:key, :value) in m.entries) {
        if (ComoTocar.leer(value) case final c?) _comoTocar['$key'] = c;
      }
    }
    _grabaciones = Ubicacion.leer(j['grabaciones']);
    if (j['audios'] case final Map<dynamic, dynamic> m) {
      for (final MapEntry(:key, :value) in m.entries) {
        if (Reciente.leer(value) case final r?) _audios['$key'] = r;
      }
    }
    _verNumero = VerNumero.values.asNameMap()[j['verNumero']] ?? VerNumero.siFalta;
    _numeroCuenta = j['numeroCuenta'] == true;
    _cortas = Cortas.values.asNameMap()[j['cortas']] ?? Cortas.igual;
    _estiloNumero = EstiloNumero.leer(j['estiloNumero']);
    _casillas = j['casillas'] == true;
    _comoNumerar = ComoNumerar.leer(j['comoNumerar']);
    _seguir = j['seguir'] == true;
    _recordarVista = j['recordarVista'] != false;
    _iconosColores = j['iconosColores'] != false;
    if (j['nombresAntes'] case final Map<dynamic, dynamic> m) {
      for (final MapEntry(:key, :value) in m.entries) {
        if (value is String) _deOrigen['$key'] = value;
      }
    }
    _sinNumero.addAll({for (final k in _textos(j['sinNumero'])) k: true});
    if (j['vistas'] case final Map<dynamic, dynamic> m) {
      for (final MapEntry(:key, :value) in m.entries) {
        _vistas[Reciente.claveDe('$key')] = VistaPartitura.leer(value);
      }
    }
    _musica = AjustesMusica.leer(j['musica']);
    if (j['pulsos'] case final Map<dynamic, dynamic> m) {
      for (final MapEntry(:key, :value) in m.entries) {
        if (Pulso.leer(value) case final p?) _pulsos[Reciente.claveDe('$key')] = p;
      }
    }
    if (j['ordenes'] case final Map<dynamic, dynamic> m) {
      for (final MapEntry(:key, :value) in m.entries) {
        if (leerOrden(value) case final l when l.isNotEmpty) _ordenes[Reciente.claveDe('$key')] = l;
      }
    }
    if (j['copias'] case final Map<dynamic, dynamic> m) {
      for (final MapEntry(:key, :value) in m.entries) {
        if (Copia.leer(value) case final c?) _copias[Reciente.claveDe('$key')] = c;
      }
    }
    if (j['fichas'] case final Map<dynamic, dynamic> m) {
      for (final MapEntry(:key, :value) in m.entries) {
        _fichas['$key'] = Ficha.leer(value);
      }
    }
    if (j['favoritas'] case final List<dynamic> l) favoritas.addAll(l.map(Reciente.leer).nonNulls);
    if (j['escritos'] case final Map<dynamic, dynamic> m) {
      for (final MapEntry(:key, :value) in m.entries) {
        if (value is String) _escritos['$key'] = value;
      }
    }
    if (j['historial'] case final List<dynamic> l) historial.addAll(l.whereType<String>().take(maxHistorial));
    if (j['busquedas'] case final Map<dynamic, dynamic> m) {
      for (final MapEntry(:key, :value) in m.entries) {
        busquedas['$key'] = Filtros.leer(value);
      }
    }
    _fondo = Fondo.values.asNameMap()[j['fondo']] ?? Fondo.pentagramas;
    _barras = BarrasSistema.values.asNameMap()[j['barras']] ?? BarrasSistema.escondidas;
    if (j['ubicaciones'] case final List<dynamic> l) ubicaciones.addAll(l.map(Ubicacion.leer).nonNulls);
    if (j['plegados'] case final List<dynamic> l) plegados.addAll(l.whereType<String>());
    if (j['tuyas'] case final List<dynamic> l) {
      tuyas.addAll(l.map(Ubicacion.leer).nonNulls);
    } else {
      // De una versión con una sola lista: las que ya tenía no se pierden de vista.
      tuyas.addAll(ubicaciones.where((u) => u.carpeta));
    }
  }

  /// La pone la primera, conservando la página en la que se dejó. Devuelve la que queda y las que salen por el máximo.
  (Reciente, List<Reciente>) anotar(Reciente r) {
    final i = recientes.indexWhere((x) => x.clave == r.clave);
    Reciente? antes;
    if (i >= 0) {
      antes = recientes.removeAt(i);
      r
        ..pagina = antes.pagina
        ..paginas = antes.paginas;
    }
    recientes.insert(0, r);
    final fuera = [...recientes.skip(maxRecientes), if (antes != null && antes.ids.join() != r.ids.join()) antes];
    recientes.length = recientes.length.clamp(0, maxRecientes);
    _cambio();
    return (r, fuera);
  }

  Fondo _fondo = Fondo.pentagramas;
  Fondo get fondo => _fondo;
  set fondo(Fondo f) {
    _fondo = f;
    _cambio();
  }

  BarrasSistema _barras = BarrasSistema.escondidas;
  BarrasSistema get barras => _barras;
  set barras(BarrasSistema b) {
    _barras = b;
    _cambio();
  }

  /// Las carpetas que el usuario ha fijado, en su orden. Usarlas no las cambia de sitio.
  final List<Ubicacion> tuyas = [];
  bool esTuya(Ubicacion u) => tuyas.any((x) => x.id == u.id);
  void fijarUbicacion(Ubicacion u) {
    if (esTuya(u)) return;
    tuyas.add(u);
    _cambio();
  }

  void quitarTuya(Ubicacion u) {
    tuyas.removeWhere((x) => x.id == u.id);
    _cambio();
  }

  void moverTuya(int de, int a) {
    tuyas.insert(a, tuyas.removeAt(de));
    _cambio();
  }

  /// Los apartados de «Tus sitios» que se han dejado plegados.
  final Set<String> plegados = {};
  void plegar(String cual) {
    if (!plegados.remove(cual)) plegados.add(cual);
    _cambio();
  }

  /// Todas las carpetas conocidas: las fijadas y, detrás, las recientes.
  List<Ubicacion> get carpetas => [...tuyas, for (final u in ubicaciones) if (u.carpeta && !esTuya(u)) u];

  void moverColeccion(int de, int a) {
    colecciones.insert(a, colecciones.removeAt(de));
    _cambio();
  }

  List<Ubicacion> anotarUbicacion(Ubicacion u) {
    // Una carpeta que se puede recorrer vale más que «de aquí salió un archivo».
    if (!u.carpeta) {
      final c = carpetas.where((x) => x.nombre == u.nombre).toList();
      if (c.isNotEmpty) u = c.firstWhere((x) => u.id.startsWith('${x.id}/'), orElse: () => c.first);
    }
    final nueva = u;
    ubicaciones
      // Dos carpetas distintas pueden llamarse igual (en dos pendrives).
      ..removeWhere((x) => x.id == nueva.id || (x.nombre == nueva.nombre && !(x.carpeta && nueva.carpeta)))
      ..insert(0, nueva);
    // Las nubes salen en «Tus sitios»: no se van solas por usar muchas carpetas.
    final fuera = ubicaciones.where((x) => !esNube(x.id)).skip(maxUbicaciones).toList();
    ubicaciones.removeWhere(fuera.contains);
    _cambio();
    return fuera;
  }

  /// El archivo [antes] se llama ahora de otra manera: se cambia en todo lo apuntado.
  /// Cómo se llamaba cada archivo antes de cambiarle el nombre desde aquí por primera vez.
  final Map<String, String> _deOrigen = {};
  String? nombreOriginal(String id) => _deOrigen[claveArchivo(id)];

  /// [nombre]: el que tenía.
  void renombrado(String antes, Elemento ahora, {String? nombre}) {
    if (nombre != null) _deOrigen.putIfAbsent(claveArchivo(antes), () => nombre);
    for (final r in [...recientes, ...favoritas, ..._audios.values, for (final c in colecciones) for (final p in c.piezas) p.partitura]) {
      r.renombrado(antes, ahora);
    }
    apuntes.renombrado(antes, ahora);
    final de = claveArchivo(antes), a = claveArchivo(ahora.id);
    void mover<T>(Map<String, T> m) {
      for (final k in m.keys.where((k) => k.split('\n').contains(de)).toList()) {
        m[k.split('\n').map((x) => x == de ? a : x).join('\n')] = m.remove(k) as T;
      }
    }

    if (de != a) {
      mover(_vistas);
      mover(_deOrigen);
      mover(_sinNumero);
      mover(_pulsos);
      mover(_ordenes);
      mover(_copias);
      mover(_fichas);
      mover(_audios);
      mover(_comoTocar);
      mover(_acompanar);
      mover(_porDonde);
      mover(_marcadores);
      mover(_escritos);
    }
    if (_deOrigen[a] == ahora.nombre) _deOrigen.remove(a);
    if (_deOrigen.length > 3000) _deOrigen.remove(_deOrigen.keys.first);
    _copias.updateAll((_, c) => mismoArchivo(c.id, antes) ? Copia(trasRenombrar(c.id, antes, ahora.id), ahora.nombre, c.dia) : c);
    for (final (i, u) in ubicaciones.indexed) {
      if (!u.carpeta && mismoArchivo(u.id, antes)) ubicaciones[i] = Ubicacion(trasRenombrar(u.id, antes, ahora.id), u.nombre, carpeta: false);
    }
    _anotados = null;
    _originales = null;
    _cambio();
  }

  /// Si algo de las listas sigue necesitando el permiso de [id]: el propio archivo o uno que se abrió desde esa carpeta.
  bool usa(String id) => [
        for (final r in recientes) ...r.ids,
        for (final r in favoritas) ...r.ids,
        for (final u in ubicaciones) u.id,
        for (final u in tuyas) u.id,
        for (final c in _copias.values) c.id,
        for (final c in colecciones) for (final p in c.piezas) ...p.partitura.ids,
        ?_anotadas?.id,
        ?_escaneadas?.id,
        ?_grabaciones?.id,
        for (final r in _audios.values) ...r.ids,
        for (final a in apuntes.todos) ...?a.partitura?.ids,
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

  bool _cerrado = false;

  /// Ya no se vuelve a escribir, ni las notas: los archivos van a ser otros.
  Future<void> cerrar() async {
    _cerrado = true;
    _espera?.cancel();
    await _escritura;
    await apuntes.cerrar();
  }

  /// Primero a un archivo aparte: si se corta a medias, queda el anterior.
  Future<void> guardar() {
    _espera?.cancel();
    final f = _archivo;
    if (f == null || _cerrado) return Future.value();
    final texto = jsonEncode({
      'tema': _tema.name,
      'color': _color,
      'anotadas': _anotadas?.json,
      'utiles': _utiles.json,
      'abrirAnotada': ?_abrirAnotada,
      'carpetaOfrecida': _carpetaOfrecida,
      'colecciones': [for (final c in colecciones) c.json],
      'orden': _orden.name,
      'columnas': {for (final MapEntry(:key, :value) in _columnas.entries) key: value.json},
      'alReves': _alReves,
      'papel': _papel.name,
      'zoomLibre': _zoomLibre,
      'dosToques': _dosToques.name,
      'pedales': _pedales.json,
      'zonas': _zonas.json,
      'concierto': _concierto.json,
      if (!_oirEntera) 'oirEntera': false,
      'impresion': _impresion.json,
      if (_escaner case final e?) 'escaner': e.json,
      if (_impresora case final e?) 'impresora': e.json,
      if (_imprimeSistema) 'imprimeSistema': true,
      'comoEscanear': _comoEscanear.json,
      'comoFoto': _comoFoto.json,
      if (_escaneadas case final u?) 'escaneadas': u.json,
      'comoGrabar': _comoGrabar.json,
      'vistaGrabar': _vistaGrabar.name,
      if (_efectos != const Efectos()) 'efectos': _efectos.json,
      if (_alAzar) 'alAzar': true,
      if (_seguirAudio) 'seguirAudio': true,
      if (_tamanoTexto != TamanoTexto.normal) 'tamanoTexto': _tamanoTexto.name,
      if (_direcciones.isNotEmpty) 'direcciones': _direcciones,
      if (_porDonde.isNotEmpty) 'porDonde': _porDonde,
      if (_marcadores.isNotEmpty) 'marcadores': {for (final MapEntry(:key, :value) in _marcadores.entries) key: [for (final m in value) m.json]},
      if (_acompanar.isNotEmpty) 'acompanar': {for (final MapEntry(:key, :value) in _acompanar.entries) key: value.json},
      if (_retrasos.isNotEmpty) 'retrasos': _retrasos,
      if (_volumenOir != 1) 'volumenOir': _volumenOir,
      if (_oirme != 0) 'oirme': _oirme,
      'aspectoReproductor': _aspectoReproductor.name,
      'alFinal': _alFinal.name,
      'bancoMidi': _bancoMidi.name,
      'salaMidi': _salaMidi,
      if (_comoTocar.isNotEmpty) 'comoTocar': {for (final MapEntry(:key, :value) in _comoTocar.entries) key: value.json},
      if (_grabaciones case final u?) 'grabaciones': u.json,
      if (_audios.isNotEmpty) 'audios': {for (final MapEntry(:key, :value) in _audios.entries) key: value.json},
      'verNumero': _verNumero.name,
      'numeroCuenta': _numeroCuenta,
      'cortas': _cortas.name,
      'estiloNumero': _estiloNumero.json,
      'casillas': _casillas,
      'comoNumerar': _comoNumerar.json,
      'seguir': _seguir,
      'recordarVista': _recordarVista,
      'iconosColores': _iconosColores,
      if (plegados.isNotEmpty) 'plegados': [...plegados],
      'tuyas': [for (final u in tuyas) u.json],
      'barras': _barras.name,
      'fondo': _fondo.name,
      'vistas': {for (final MapEntry(:key, :value) in _vistas.entries) key: value.json},
      'musica': _musica.json,
      if (_deOrigen.isNotEmpty) 'nombresAntes': _deOrigen,
      if (_sinNumero.isNotEmpty) 'sinNumero': [..._sinNumero.keys],
      if (_ordenes.isNotEmpty) 'ordenes': _ordenes,
      'pulsos': {for (final MapEntry(:key, :value) in _pulsos.entries) key: value.json},
      'copias': {for (final MapEntry(:key, :value) in _copias.entries) key: value.json},
      'favoritas': [for (final r in favoritas) r.json],
      'fichas': {for (final MapEntry(:key, :value) in _fichas.entries) key: value.json},
      'escritos': _escritos,
      'historial': historial,
      'busquedas': {for (final MapEntry(:key, :value) in busquedas.entries) key: value.json},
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
