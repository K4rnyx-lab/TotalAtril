// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart' show Color, IconData, Rect;

import 'ajustes.dart' show Reciente;
import 'archivos.dart';
import 'trazos.dart';

/// El papel de una nota: uno para el tema claro y otro para el oscuro.
enum ColorNota {
  ninguno('Sin color', null, null),
  amarillo('Amarillo', Color(0xffffeb9c), Color(0xff6b5200)),
  naranja('Naranja', Color(0xffffd3a8), Color(0xff753b00)),
  rojo('Rojo', Color(0xffffc9c4), Color(0xff7a2a25)),
  rosa('Rosa', Color(0xfffdcfe8), Color(0xff6f2c55)),
  morado('Morado', Color(0xffe2d2fb), Color(0xff4c3575)),
  azul('Azul', Color(0xffc5dcfb), Color(0xff20477c)),
  turquesa('Turquesa', Color(0xffbdeae6), Color(0xff0c5550)),
  verde('Verde', Color(0xffd0edbf), Color(0xff2f5520)),
  marron('Marrón', Color(0xffe8d8c6), Color(0xff57412c)),
  gris('Gris', Color(0xffdfe2e8), Color(0xff43474f));

  const ColorNota(this.nombre, this.claro, this.oscuro);
  final String nombre;
  final Color? claro, oscuro;
}

/// La pauta de la hoja en la que se escribe a mano.
enum PapelNota {
  liso('Hoja lisa', Icons.crop_portrait),
  rayas('Rayas', Icons.view_headline),
  cuadros('Cuadros', Icons.grid_4x4),
  pauta5('Pentagramas (5 líneas)', Icons.music_note_outlined, 5, 10),
  pauta4('Pautas de 4 líneas', Icons.music_note_outlined, 4, 12),
  pauta6('Tablatura (6 líneas)', Icons.music_note_outlined, 6, 13);

  const PapelNota(this.nombre, this.icono, [this.lineas = 0, this.hueco = 0]);
  final String nombre;

  /// Las de cada pauta de música, y lo que hay entre ellas.
  final int lineas;
  final IconData icono;
  final double hueco;

  Color get color => lineas > 0 ? const Color(0xff44506a) : const Color(0xff9db3d1);
}

/// Lo separadas que van las líneas. En una pantalla hace falta más sitio que en un papel.
enum TamanoPauta {
  normal('Líneas juntas, como en papel', 1),
  grande('Líneas separadas', 1.6),
  enorme('Líneas muy separadas', 2.3);

  const TamanoPauta(this.nombre, this.veces);
  final String nombre;
  final double veces;
}

/// La hoja DIN A4 en la que se escribe a mano: de pie o tumbada, y con su pauta. Un DIN A4 de pie tiene 600 de ancho.
class PapelMano {
  const PapelMano([this.tipo = PapelNota.liso, this.tamano = TamanoPauta.grande, this.tumbada = false]);
  final PapelNota tipo;
  final TamanoPauta tamano;
  final bool tumbada;

  static const _corto = 600.0, _largo = 600.0 * 297 / 210;
  double get ancho => tumbada ? _largo : _corto;
  double get alto => tumbada ? _corto : _largo;
  PapelMano con({PapelNota? tipo, TamanoPauta? tamano, bool? tumbada}) => PapelMano(tipo ?? this.tipo, tamano ?? this.tamano, tumbada ?? this.tumbada);

  static PapelMano leer(Object? j) => j is! Map
      ? const PapelMano()
      : PapelMano(PapelNota.values.asNameMap()[j['tipo']] ?? PapelNota.liso, TamanoPauta.values.asNameMap()[j['tamano']] ?? TamanoPauta.grande, j['tumbada'] == true);
  Map<String, Object?> get json => {'tipo': tipo.name, 'tamano': tamano.name, if (tumbada) 'tumbada': true};
}

/// Con qué se escribe a mano en las notas.
class Pluma {
  Color color = const Color(0xff1565c0), marcador = const Color(0xffffeb3b);
  double grosor = 2.4;
  bool gomaFina = false;
  PapelMano papel = const PapelMano();

  void leer(Object? j) {
    if (j is! Map) return;
    if (j['color'] case final int c) color = Color(c);
    if (j['marcador'] case final int c) marcador = Color(c);
    if (j['grosor'] case final num g) grosor = g.toDouble().clamp(0.4, 20);
    gomaFina = j['gomaFina'] == true;
    papel = PapelMano.leer(j['papel']);
  }

  Map<String, Object?> get json => {'color': color.toARGB32(), 'marcador': marcador.toARGB32(), 'grosor': grosor, 'gomaFina': gomaFina, 'papel': papel.json};
}

enum OrdenNotas {
  cambio('Última cambiada'),
  creacion('Más nueva'),
  titulo('Título');

  const OrdenNotas(this.nombre);
  final String nombre;
}

/// Una línea de una lista con casillas.
class Punto {
  Punto(this.texto, [this.hecho = false]);
  String texto;
  bool hecho;

  static Punto? leer(Object? j) => switch (j) {
        {'texto': final String t} => Punto(t, j['hecho'] == true),
        _ => null,
      };
  Map<String, Object?> get json => {'texto': texto, if (hecho) 'hecho': true};
}

/// Dónde se ha puesto una foto en las hojas DIN A4 de la nota.
class FotoPuesta {
  const FotoPuesta(this.mano, this.hoja, this.en, this.delante);

  /// En las hojas escritas a mano, o en las del texto.
  final bool mano;
  final int hoja;

  /// En partes de la hoja: de 0 a 1.
  final Rect en;

  /// Por encima de lo escrito, o por detrás.
  final bool delante;

  static FotoPuesta? leer(Object? j) => switch (j) {
        {'hoja': final int h, 'en': [final num x, final num y, final num w, final num a]} when h >= 0 && w > 0 && a > 0 =>
          FotoPuesta(j['mano'] == true, h, Rect.fromLTWH(x.toDouble(), y.toDouble(), w.toDouble(), a.toDouble()), j['delante'] == true),
        _ => null,
      };
  Map<String, Object?> get json => {
        'hoja': hoja,
        'en': [for (final v in [en.left, en.top, en.width, en.height]) (v * 10000).round() / 10000],
        if (mano) 'mano': true,
        if (delante) 'delante': true,
      };
}

/// Una nota escrita: un texto o una lista con casillas.
class Apunte {
  Apunte({String? id, this.titulo = '', this.texto = '', this.lista, this.color = ColorNota.ninguno, this.fijado = false, this.archivado = false, this.tirado,
      List<String>? etiquetas, Reciente? partitura, this.partituraLejos, DateTime? creado, DateTime? cambiado, this.tinta = const [], this.papel = const PapelMano(), this.rayado = false, List<String>? fotos, Map<String, FotoPuesta>? puestas})
      : id = id ?? _nuevoId(),
        _partitura = partitura,
        etiquetas = etiquetas ?? [],
        fotos = fotos ?? [],
        puestas = puestas ?? {},
        creado = creado ?? DateTime.now(),
        cambiado = cambiado ?? creado ?? DateTime.now();

  /// Deja esta como [b], que es la misma nota llegada de otro aparato.
  void como(Apunte b) {
    titulo = b.titulo;
    texto = b.texto;
    lista = b.lista;
    color = b.color;
    tinta = b.tinta;
    papel = b.papel;
    rayado = b.rayado;
    fotos.replaceRange(0, fotos.length, b.fotos);
    puestas
      ..clear()
      ..addAll(b.puestas);
    fijado = b.fijado;
    archivado = b.archivado;
    tirado = b.tirado;
    etiquetas.replaceRange(0, etiquetas.length, b.etiquetas);
    partitura = b.partitura;
    partituraLejos = b.partituraLejos;
    cambiado = b.cambiado;
    vuelta++;
  }

  static int _cuenta = 0;
  static String _nuevoId() => '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${(_cuenta++).toRadixString(36)}';

  final String id;
  String titulo, texto;

  /// null: es de texto.
  List<Punto>? lista;
  ColorNota color;

  /// Lo escrito a mano, en hojas seguidas hacia abajo.
  List<Trazo> tinta;
  PapelMano papel;

  /// Lo escrito con el teclado va sobre rayas, como en un cuaderno.
  bool rayado;

  /// Las fotos: cómo se llaman en la carpeta de las notas.
  final List<String> fotos;

  /// Las que se han colocado en la hoja. Las demás van detrás del texto.
  final Map<String, FotoPuesta> puestas;
  bool fijado, archivado;

  /// Cuándo se llevó a la papelera. De ahí solo se borra si se pide.
  DateTime? tirado;
  final List<String> etiquetas;
  Reciente? _partitura;
  Reciente? get partitura => _partitura;
  set partitura(Reciente? r) {
    _partitura = r;
    partituraLejos = null;
  }

  /// La partitura a la que se unió en otro aparato, si en este no se sabe cuál es.
  String? partituraLejos;

  /// Sube con cada cambio: así se sabe si hay algo nuevo sin mirarla entera.
  int vuelta = 0;
  final DateTime creado;
  DateTime cambiado;

  bool get vacio => tinta.isEmpty && fotos.isEmpty && sinTexto;
  bool get sinTexto => titulo.trim().isEmpty && texto.trim().isEmpty && (lista?.every((p) => p.texto.trim().isEmpty) ?? true);
  int get hechos => lista?.where((p) => p.hecho).length ?? 0;

  /// Para una lista: el título o, si no tiene, cómo empieza.
  String get nombre {
    for (final x in [titulo, ...texto.split('\n'), for (final p in lista ?? const <Punto>[]) p.texto]) {
      if (x.trim().isNotEmpty) return x.trim();
    }
    return tinta.isNotEmpty ? 'Nota a mano' : fotos.isNotEmpty ? 'Foto' : 'Nota vacía';
  }

  /// Todo lo escrito, para copiarlo o mandarlo.
  String get entero => [
        if (titulo.trim().isNotEmpty) ...[titulo.trim(), ''],
        if (lista case final l?) for (final p in l) '${p.hecho ? '☑' : '☐'} ${p.texto}' else texto,
      ].join('\n').trim();

  void aLista() {
    if (lista != null) return;
    lista = [for (final x in texto.split('\n')) if (x.trim().isNotEmpty) Punto(x.trim())];
    texto = '';
  }

  void aTexto() {
    final l = lista;
    if (l == null) return;
    texto = [for (final p in l) p.texto].join('\n');
    lista = null;
  }

  Apunte copia() => Apunte(
      titulo: titulo, texto: texto, lista: lista == null ? null : [for (final p in lista!) Punto(p.texto, p.hecho)], color: color, etiquetas: [...etiquetas], papel: papel, rayado: rayado, fotos: [...fotos], puestas: {...puestas}, tinta: [for (final t in tinta) t.copia()],
      partitura: partitura == null ? null : Reciente([...partitura!.ids], partitura!.nombre, sub: partitura!.sub), partituraLejos: partituraLejos);

  static DateTime? _fecha(Object? x) => x is String ? DateTime.tryParse(x) : null;

  static Apunte? leer(Object? j) {
    if (j is! Map || j['id'] is! String) return null;
    String t(String k) => j[k] is String ? j[k] as String : '';
    return Apunte(
      id: j['id'] as String,
      titulo: t('titulo'),
      texto: t('texto'),
      lista: j['lista'] is List ? [...(j['lista'] as List).map(Punto.leer).nonNulls] : null,
      color: ColorNota.values.asNameMap()[j['color']] ?? ColorNota.ninguno,
      fijado: j['fijado'] == true,
      archivado: j['archivado'] == true,
      tirado: _fecha(j['tirado']),
      etiquetas: j['etiquetas'] is List ? [...(j['etiquetas'] as List).whereType<String>()] : null,
      partitura: Reciente.leer(j['partitura']),
      partituraLejos: j['partitura_de'] is String ? j['partitura_de'] as String : null,
      creado: _fecha(j['creado']),
      cambiado: _fecha(j['cambiado']),
      tinta: j['tinta'] is List ? [...(j['tinta'] as List).map((x) => Trazo.leer(x)).nonNulls] : const [],
      papel: PapelMano.leer(j['papel']),
      rayado: j['rayado'] == true,
      fotos: j['fotos'] is List ? [...(j['fotos'] as List).whereType<String>().where((x) => !x.contains(RegExp(r'[\\/]')))] : null,
      puestas: {
        if (j['puestas'] case final Map<dynamic, dynamic> m)
          for (final e in m.entries)
            if (FotoPuesta.leer(e.value) case final p?) '${e.key}': p,
      },
    );
  }

  Map<String, Object?> get json => {
        'id': id,
        if (titulo.isNotEmpty) 'titulo': titulo,
        if (texto.isNotEmpty) 'texto': texto,
        if (lista case final l?) 'lista': [for (final p in l) p.json],
        if (color != ColorNota.ninguno) 'color': color.name,
        if (tinta.isNotEmpty) 'tinta': [for (final t in tinta) t.json()],
        if (tinta.isNotEmpty || puestas.values.any((p) => p.mano)) 'papel': papel.json,
        if (rayado) 'rayado': true,
        if (fotos.isNotEmpty) 'fotos': fotos,
        if (puestas.isNotEmpty) 'puestas': {for (final e in puestas.entries) e.key: e.value.json},
        if (fijado) 'fijado': true,
        if (archivado) 'archivado': true,
        if (tirado case final d?) 'tirado': d.toIso8601String(),
        if (etiquetas.isNotEmpty) 'etiquetas': etiquetas,
        if (partitura case final r?) 'partitura': r.json else if (partituraLejos case final n?) 'partitura_de': n,
        'creado': creado.toIso8601String(),
        'cambiado': cambiado.toIso8601String(),
      };
}

enum SitioNotas {
  notas('Notas'),
  archivo('Archivo'),
  papelera('Papelera');

  const SitioNotas(this.nombre);
  final String nombre;
}

/// Todas las notas. Se guardan solas en notas.json, aparte de los ajustes.
class Apuntes extends ChangeNotifier {
  Apuntes([this._archivo]);

  /// null: no se guarda nada (pruebas).
  final File? _archivo;
  final List<Apunte> todos = [];

  /// Las eliminadas para siempre, hasta que se sepa también en los otros aparatos.
  final Set<String> borradas = {};

  /// Las que se están viendo o escribiendo: no se cambian por debajo.
  final Set<Apunte> enUso = {};
  OrdenNotas _orden = OrdenNotas.cambio;
  OrdenNotas get orden => _orden;
  set orden(OrdenNotas o) {
    _orden = o;
    _cambio();
  }

  /// En tarjetas o, con false, una debajo de otra.
  bool _tarjetas = true;
  bool get tarjetas => _tarjetas;
  set tarjetas(bool si) {
    _tarjetas = si;
    _cambio();
  }

  final pluma = Pluma();
  void plumaCambiada() => _cambio();

  Timer? _espera;
  Future<void> _escritura = Future.value();

  Future<void> leer() async {
    final f = _archivo;
    if (f == null) return;
    try {
      if (!await f.exists()) return;
      final j = jsonDecode(await f.readAsString()) as Map;
      final vistos = <String>{};
      todos.addAll((j['notas'] as List).map(Apunte.leer).nonNulls.where((a) => vistos.add(a.id)));
      if (j['borradas'] case final List<dynamic> l) borradas.addAll(l.whereType<String>());
      _orden = OrdenNotas.values.asNameMap()[j['orden']] ?? OrdenNotas.cambio;
      _tarjetas = j['tarjetas'] != false;
      pluma.leer(j['pluma']);
    } catch (e) {
      debugPrint('No se han podido leer las notas: $e');
      // Lo que haya no se pisa: se aparta entero.
      try {
        await f.copy('${f.path}.${DateTime.now().millisecondsSinceEpoch}.roto');
      } catch (_) {}
    }
  }

  void _cambio() {
    notifyListeners();
    if (_archivo == null) return;
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 500), guardar);
  }

  bool _cerrado = false;

  /// Ya no se vuelve a escribir: el archivo va a ser otro.
  Future<void> cerrar() {
    _cerrado = true;
    _espera?.cancel();
    return _escritura;
  }

  /// Primero a un archivo aparte: si se corta a medias, queda el anterior.
  Future<void> guardar() {
    _espera?.cancel();
    final f = _archivo;
    if (f == null || _cerrado) return Future.value();
    final texto = jsonEncode({
      'orden': _orden.name,
      'tarjetas': _tarjetas,
      'pluma': pluma.json,
      if (borradas.isNotEmpty) 'borradas': [...borradas],
      'notas': [for (final a in todos) a.json],
    });
    return _escritura = _escritura.then((_) async {
      try {
        await f.parent.create(recursive: true);
        final t = File('${f.path}.nuevo');
        await t.writeAsString(texto, flush: true);
        await t.rename(f.path);
      } catch (e) {
        debugPrint('No se han podido guardar las notas: $e');
      }
    });
  }

  /// [tocado]: ha cambiado lo escrito, y no solo dónde está o de qué color es.
  void cambiar(Apunte a, [void Function()? f, bool tocado = false]) {
    f?.call();
    if (tocado) a.cambiado = DateTime.now();
    a.vuelta++;
    if (!todos.contains(a)) todos.add(a);
    _cambio();
  }

  void borrar(Iterable<Apunte> l) {
    borradas.addAll([for (final a in l) a.id]);
    _sacar(l.toSet());
  }

  void _sacar(Set<Apunte> fuera) {
    todos.removeWhere(fuera.contains);
    for (final a in fuera) {
      a.fotos.forEach(_tirarFoto);
    }
    _cambio();
  }

  /// Pone lo llegado de otro aparato, sin que cuente como un cambio de este.
  void llega(Apunte b) {
    final a = todos.where((x) => x.id == b.id).firstOrNull;
    if (a == null) {
      todos.add(b);
    } else {
      final antes = [...a.fotos];
      a.como(b);
      antes.forEach(_tirarFoto);
    }
    borradas.remove(b.id);
    _cambio();
  }

  /// Se ha eliminado en otro aparato.
  void seVa(Apunte a) => _sacar({a});

  /// Ya se sabe en los demás aparatos.
  void borradaEnTodos(String id) {
    if (borradas.remove(id)) _cambio();
  }

  late final _fotos = Directory('${(_archivo?.parent ?? Directory.systemTemp).path}${Platform.pathSeparator}fotos_notas');
  String rutaFoto(String nombre) => '${_fotos.path}${Platform.pathSeparator}$nombre';

  /// Un nombre libre para otra foto.
  Future<String> fotoNueva() async {
    await _fotos.create(recursive: true);
    return '${Apunte._nuevoId()}.jpg';
  }

  void quitarFoto(Apunte a, String f) {
    cambiar(a, () {
      a.fotos.remove(f);
      a.puestas.remove(f);
    }, true);
    _tirarFoto(f);
  }

  /// Una nota duplicada usa las mismas.
  void _tirarFoto(String f) {
    if (todos.any((a) => a.fotos.contains(f))) return;
    unawaited(File(rutaFoto(f)).delete().then<void>((_) {}, onError: (Object e) => debugPrint('No se ha podido borrar la foto: $e')));
  }

  void renombrado(String antes, Elemento ahora) {
    for (final a in todos) {
      final n = a.partitura?.nombre;
      a.partitura?.renombrado(antes, ahora);
      if (a.partitura?.nombre != n) a.vuelta++;
    }
    if (todos.any((a) => a.partitura != null)) _cambio();
  }

  static SitioNotas sitioDe(Apunte a) => a.tirado != null ? SitioNotas.papelera : a.archivado ? SitioNotas.archivo : SitioNotas.notas;

  /// Las fijadas, delante.
  List<Apunte> en(SitioNotas s, {String busca = '', Set<String> etiquetas = const {}, ColorNota? color, Reciente? de, bool? listas}) {
    final l = [
      for (final a in todos)
        if (sitioDe(a) == s &&
            (de == null || a.partitura?.clave == de.clave) &&
            (color == null || a.color == color) &&
            (listas == null || (a.lista != null) == listas) &&
            etiquetas.every(a.etiquetas.contains) &&
            (busca.trim().isEmpty || coincide([a.titulo, a.texto, for (final p in a.lista ?? const <Punto>[]) p.texto, ...a.etiquetas, a.partitura?.nombre ?? ''].join('\n'), busca.trim())))
          a,
    ];
    int orden(Apunte x, Apunte y) {
      if (s == SitioNotas.papelera) return y.tirado!.compareTo(x.tirado!);
      if (x.fijado != y.fijado) return x.fijado ? -1 : 1;
      return switch (_orden) {
        OrdenNotas.cambio => y.cambiado.compareTo(x.cambiado),
        OrdenNotas.creacion => y.creado.compareTo(x.creado),
        OrdenNotas.titulo => compararNombres(x.nombre, y.nombre),
      };
    }

    return l..sort(orden);
  }

  int cuantasDe(Reciente r) => todos.where((a) => a.tirado == null && a.partitura?.clave == r.clave).length;

  /// Las etiquetas en uso, por orden alfabético.
  List<String> get etiquetas => {for (final a in todos) ...a.etiquetas}.toList()..sort(compararNombres);
}
