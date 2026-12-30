// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'archivos.dart';
import 'ficha.dart';
import 'sesion.dart' show diaDe;

export 'ficha.dart' show Ficha;

/// Un archivo o una carpeta de los sitios donde se busca.
class Hallado {
  Hallado(this.e, this.raiz, this.lugar, this.sub);
  final Elemento e;

  /// El sitio del que cuelga, y las carpetas desde él.
  final String raiz;
  final List<String> sub;

  /// Dónde está, para leerlo.
  final String lugar;
  late final clave = claveArchivo(e.id);
  late final nombre = sinAcentos(e.nombre);
  late final carpeta = sinAcentos(lugar);

  /// Para ordenar: «vals 2» antes que «vals 10».
  late final orden = nombre.replaceAllMapped(RegExp(r'\d+'), (m) => m[0]!.padLeft(12, '0'));
  late final extension = e.carpeta ? '' : extensionDe(nombre);

  /// Hecha por TotalAtril: lleva la fecha al final.
  late final anotada = !e.carpeta && diaDe(e.nombre).isNotEmpty;
}

String extensionDe(String n) {
  final i = n.lastIndexOf('.');
  return i > 0 ? n.substring(i + 1).toLowerCase() : '';
}

/// El mismo archivo, aunque se haya llegado a él por dos caminos.
String claveArchivo(String id) {
  if (!id.startsWith('content:')) return id;
  final u = Uri.parse(id);
  return '${u.authority}/${u.pathSegments.last}';
}

// ---- Lo que se escribe ------------------------------------------------------

/// «bach son», «"claro de luna"», «sonata -piano», «vals O mazurca», «mari*», «*.pdf», «bach *.mp?»…
class Consulta {
  Consulta._(this._grupos, this._no, this._patrones, this._noPatrones);

  /// Todos los grupos; de cada uno, cualquiera de sus partes.
  final List<List<_Parte>> _grupos;
  final List<_Parte> _no;

  /// De nombre entero: vale cualquiera.
  final List<RegExp> _patrones, _noPatrones;

  bool get vacia => _grupos.isEmpty && _no.isEmpty && _patrones.isEmpty && _noPatrones.isEmpty;

  /// Con patrones no salen carpetas: no tienen extensión.
  bool get soloArchivos => _patrones.isNotEmpty || _noPatrones.isNotEmpty;

  /// [extensiones]: en su casilla, «pdf» ya es «*.pdf».
  factory Consulta(String texto, {bool extensiones = false}) {
    final grupos = <List<_Parte>>[], no = <_Parte>[], pat = <RegExp>[], noPat = <RegExp>[];
    var o = false;
    for (final m in RegExp(r'(-?)"([^"]*)"?|(\S+)').allMatches(extensiones ? texto.replaceAll(RegExp('[,;]'), ' ') : texto)) {
      var t = m[2] ?? m[3]!;
      final entero = m[2] != null;
      if (!entero && !extensiones && (t == 'O' || t == 'OR')) {
        o = grupos.isNotEmpty;
        continue;
      }
      var fuera = m[1] == '-';
      if (!entero && t.length > 1 && t.startsWith('-')) {
        fuera = true;
        t = t.substring(1);
      }
      t = sinAcentos(t).trim();
      if (t.isEmpty || t == '-') continue;
      if (extensiones && !t.contains(RegExp('[*?]'))) {
        t = t.replaceFirst(RegExp(r'^\.'), '');
        if (!fuera && t.isNotEmpty) {
          // Con el principio basta: «jp» encuentra jpg y jpeg, y mientras se escribe no se queda en blanco.
          pat.add(RegExp('\\.${RegExp.escape(t)}[^.]*\$'));
          continue;
        }
        t = '*.$t';
      }
      final palabra = !extensiones && RegExp(r'^[^.*?]+\*$').hasMatch(t);
      if ((extensiones || !entero) && !palabra && (t.contains('*') || t.contains('?') && t.contains('.'))) {
        (fuera ? noPat : pat).add(_patron(t));
        o = false;
        continue;
      }
      final p = palabra ? _Parte(t.substring(0, t.length - 1), true) : _Parte(t, false);
      if (fuera) {
        no.add(p);
      } else if (o) {
        grupos.last.add(p);
      } else {
        grupos.add([p]);
      }
      o = false;
    }
    return Consulta._(grupos, no, pat, noPat);
  }

  static RegExp _patron(String t) => t == '*.'
      ? RegExp(r'^[^.]+$')
      : RegExp('^${RegExp.escape(t).replaceAll(r'\*', '.*').replaceAll(r'\?', '.')}\$');

  /// [textos]: donde se busca, ya sin acentos.
  bool vale(String nombre, List<String> textos) =>
      _grupos.every((g) => g.any((p) => p.en(textos))) && !_no.any((p) => p.en(textos)) && valeNombre(nombre);

  /// Si una palabra no está en el nombre y sí en [texto], lo que la rodea.
  String? trozo(String nombre, String texto) {
    if (texto.isEmpty) return null;
    for (final p in _grupos.expand((g) => g)) {
      if (p.en([nombre])) continue;
      final i = p.donde(texto);
      if (i < 0) continue;
      final a = i > 24 ? i - 24 : 0, b = i + p.texto.length + 40;
      return '${a > 0 ? '…' : ''}${texto.substring(a, b < texto.length ? b : texto.length).replaceAll('\n', ' · ').trim()}${b < texto.length ? '…' : ''}';
    }
    return null;
  }

  bool valeNombre(String nombre) =>
      (_patrones.isEmpty || _patrones.any((p) => p.hasMatch(nombre))) && !_noPatrones.any((p) => p.hasMatch(nombre));
}

class _Parte {
  _Parte(this.texto, this.empieza) : _re = empieza ? RegExp('(^|[^\\p{L}\\p{N}])${RegExp.escape(texto)}', unicode: true) : null;
  final String texto;

  /// «mari*»: solo al empezar una palabra.
  final bool empieza;
  final RegExp? _re;

  int donde(String s) => _re == null ? s.indexOf(texto) : _re.firstMatch(s)?.start ?? -1;
  bool en(List<String> l) => l.any(_re != null ? _re.hasMatch : (s) => s.contains(texto));
}

// ---- Las opciones -----------------------------------------------------------

/// Dónde se mira lo escrito.
enum Campo {
  nombre('Nombre', ''),
  carpeta('Carpeta', 'El nombre de las carpetas en las que está.'),
  ficha('Ficha', 'Autor, instrumento, estilo, tonalidad, dificultad, etiquetas y otros nombres.'),
  anotaciones('Lo que he escrito encima', 'Los textos de tus copias anotadas.'),
  dentro('Texto de los PDF y las letras', 'Títulos, autores y letras. La primera vez hay que leerlos y tarda.');

  const Campo(this.titulo, this.ayuda);
  final String titulo, ayuda;
}

enum Clase {
  pdf('PDF', ['pdf']),
  imagen('Imágenes', ['jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif']),
  letra('Letras', extensionesLetra),
  carpeta('Carpetas', []);

  const Clase(this.titulo, this.extensiones);
  final String titulo;
  final List<String> extensiones;

  static Clase de(Hallado h) => h.e.carpeta ? carpeta : pdf.extensiones.contains(h.extension) ? pdf : letra.extensiones.contains(h.extension) ? letra : imagen;

  /// Se puede buscar por lo que lleva escrito dentro.
  bool get conTexto => this == pdf || this == letra;
}

enum Anotadas {
  todas('Todas'),
  con('Con anotaciones'),
  sin('Sin anotaciones'),
  copias('Solo las copias anotadas'),
  originales('Solo los originales');

  const Anotadas(this.titulo);
  final String titulo;
}

enum Cuando {
  siempre('Cualquier fecha', 0),
  semana('Última semana', 7),
  mes('Último mes', 31),
  ano('Último año', 366),
  entre('Entre dos fechas…', 0);

  const Cuando(this.titulo, this.dias);
  final String titulo;
  final int dias;
}

enum Criterio {
  nombre('Nombre', 'Sin contar (1) ni «copia».'),
  tamano('Tamaño', 'Exacto.'),
  fecha('Fecha', 'De modificación, con 2 segundos de margen.'),
  extension('Extensión', 'No mezcla un PDF con una foto.'),
  contenido('Contenido', 'El más seguro: los compara enteros. Más lento.');

  const Criterio(this.titulo, this.ayuda);
  final String titulo, ayuda;
}

/// Cuánto dura, en segundos.
enum Dura {
  igual('Cualquiera', 0, 0),
  poco('Menos de 3 min', 1, 180),
  media('De 3 a 5 min', 180, 300),
  larga('De 5 a 10 min', 300, 600),
  mucho('10 min o más', 600, duracionMayor + 1),
  sin('Sin poner', 0, 1);

  const Dura(this.titulo, this.desde, this.hasta);
  final String titulo;

  /// Sin llegar a [hasta].
  final int desde, hasta;
  bool vale(int s) => this == igual || s >= desde && s < hasta;
}

/// Todo lo elegido en la búsqueda. Se puede guardar con un nombre.
class Filtros {
  String texto = '', extensiones = '';
  Set<Campo> campos = {Campo.nombre, Campo.carpeta, Campo.ficha, Campo.anotaciones};
  Set<Clase> clases = {...Clase.values};

  /// Los sitios. null: todos.
  Set<String>? lugares;

  /// Solo dentro de esta subcarpeta.
  List<String> dentroDe = const [];
  Anotadas anotadas = Anotadas.todas;
  Cuando cuando = Cuando.siempre;
  DateTime? desde, hasta;

  /// En KB. 0: sin límite.
  int minimo = 0, maximo = 0;
  bool favoritas = false, enColeccion = false;
  String compositor = '', instrumento = '', genero = '';
  Tonalidad? tonalidad;

  /// 0: cualquiera.
  int dificultad = 0;
  Dura dura = Dura.igual;
  bool duplicados = false;
  Set<Criterio> criterios = {Criterio.nombre, Criterio.tamano, Criterio.fecha, Criterio.extension};

  static Set<T> _varios<T extends Enum>(Object? j, List<T> todos, Set<T> si) {
    final l = j is List ? {for (final x in j) ?todos.asNameMap()[x]} : const <Never>{};
    return l.isEmpty ? si : {...l};
  }

  static Filtros leer(Object? j) {
    final f = Filtros();
    if (j is! Map) return f;
    String t(String k) => j[k] is String ? j[k] as String : '';
    int n(String k) => j[k] is int && (j[k] as int) > 0 ? j[k] as int : 0;
    return f
      ..texto = t('texto')
      ..extensiones = t('extensiones')
      ..campos = _varios(j['campos'], Campo.values, f.campos)
      ..clases = _varios(j['clases'], Clase.values, f.clases)
      ..lugares = j['lugares'] is List ? {...(j['lugares'] as List).whereType<String>()} : null
      ..dentroDe = j['dentroDe'] is List ? [...(j['dentroDe'] as List).whereType<String>()] : const []
      ..anotadas = Anotadas.values.asNameMap()[j['anotadas']] ?? Anotadas.todas
      ..cuando = Cuando.values.asNameMap()[j['cuando']] ?? Cuando.siempre
      ..desde = DateTime.tryParse(t('desde'))
      ..hasta = DateTime.tryParse(t('hasta'))
      ..minimo = n('minimo')
      ..maximo = n('maximo')
      ..favoritas = j['favoritas'] == true
      ..enColeccion = j['enColeccion'] == true
      ..compositor = t('compositor')
      ..instrumento = t('instrumento')
      ..genero = t('genero')
      ..tonalidad = Tonalidad.leer(t('tonalidad'))
      ..dificultad = n('dificultad').clamp(0, 5)
      ..dura = Dura.values.asNameMap()[j['dura']] ?? Dura.igual
      ..duplicados = j['duplicados'] == true
      ..criterios = _varios(j['criterios'], Criterio.values, f.criterios);
  }

  Map<String, Object?> get json => {
        'texto': texto,
        'extensiones': extensiones,
        'campos': [for (final c in campos) c.name],
        'clases': [for (final c in clases) c.name],
        if (lugares case final l?) 'lugares': [...l],
        if (dentroDe.isNotEmpty) 'dentroDe': dentroDe,
        'anotadas': anotadas.name,
        'cuando': cuando.name,
        if (desde case final d?) 'desde': d.toIso8601String(),
        if (hasta case final d?) 'hasta': d.toIso8601String(),
        'minimo': minimo,
        'maximo': maximo,
        'favoritas': favoritas,
        'enColeccion': enColeccion,
        'compositor': compositor,
        'instrumento': instrumento,
        'genero': genero,
        if (tonalidad case final x?) 'tonalidad': x.nombre,
        'dificultad': dificultad,
        'dura': dura.name,
        'duplicados': duplicados,
        'criterios': [for (final c in criterios) c.name],
      };

  /// Lo que está puesto además del texto, para verlo y quitarlo de uno en uno.
  List<(String, void Function())> get puestos {
    final nada = Filtros();
    bool igual<T>(Set<T> a, Set<T> b) => a.length == b.length && a.containsAll(b);
    String f(DateTime? d) => d == null ? '…' : '${d.day}/${d.month}/${d.year}';
    return [
      if (dentroDe.isNotEmpty) ('En ${dentroDe.last}', () => dentroDe = const []),
      if (lugares != null) ('En ${lugares!.length} ${lugares!.length == 1 ? 'sitio' : 'sitios'}', () {
        lugares = null;
        dentroDe = const [];
      }),
      if (!igual(campos, nada.campos)) ('Mira en: ${campos.map((c) => c.titulo.toLowerCase()).join(', ')}', () => campos = nada.campos),
      if (!igual(clases, nada.clases)) (clases.map((c) => c.titulo).join(', '), () => clases = nada.clases),
      if (extensiones.trim().isNotEmpty) ('Extensiones: ${extensiones.trim()}', () => extensiones = ''),
      if (anotadas != Anotadas.todas) (anotadas.titulo, () => anotadas = Anotadas.todas),
      if (cuando == Cuando.entre) ('Del ${f(desde)} al ${f(hasta)}', () => cuando = Cuando.siempre)
      else if (cuando != Cuando.siempre) (cuando.titulo, () => cuando = Cuando.siempre),
      if (minimo > 0) ('Desde ${tamanoTexto(minimo * 1024)}', () => minimo = 0),
      if (maximo > 0) ('Hasta ${tamanoTexto(maximo * 1024)}', () => maximo = 0),
      if (favoritas) ('Favoritas', () => favoritas = false),
      if (enColeccion) ('En colecciones', () => enColeccion = false),
      if (compositor.isNotEmpty) (compositor, () => compositor = ''),
      if (instrumento.isNotEmpty) (instrumento, () => instrumento = ''),
      if (genero.isNotEmpty) (genero, () => genero = ''),
      if (tonalidad case final x?) (x.nombre, () => tonalidad = null),
      if (dificultad > 0) ('Dificultad: ${Ficha.dificultades[dificultad].toLowerCase()}', () => dificultad = 0),
      if (dura != Dura.igual) ('Duración: ${dura.titulo.toLowerCase()}', () => dura = Dura.igual),
      if (duplicados) ('Solo duplicados', () => duplicados = false),
    ];
  }

  bool get vacios => texto.trim().isEmpty && puestos.isEmpty;
}

/// Lo que hace falta saber de cada archivo además de lo que da la carpeta.
abstract interface class Datos {
  Ficha? ficha(Hallado h);

  /// Lo escrito encima, y el texto de dentro del PDF, ya sin acentos.
  String escrito(Hallado h);
  String dentro(Hallado h);
  bool conCopia(Hallado h);
  bool enColeccion(Hallado h);
}

List<Hallado> filtrar(Iterable<Hallado> todo, Filtros f, Datos d, {DateTime? ahora}) {
  final q = Consulta(f.texto), ext = Consulta(f.extensiones, extensiones: true);
  final hoy = ahora ?? DateTime.now();
  final desde = f.cuando == Cuando.entre ? f.desde : f.cuando.dias > 0 ? hoy.subtract(Duration(days: f.cuando.dias)) : null;
  final hasta = f.cuando == Cuando.entre && f.hasta != null ? DateTime(f.hasta!.year, f.hasta!.month, f.hasta!.day + 1) : null;
  final soloArchivos = q.soloArchivos ||
      ext.soloArchivos ||
      desde != null ||
      hasta != null ||
      f.minimo > 0 ||
      f.maximo > 0 ||
      f.favoritas ||
      f.enColeccion ||
      f.tonalidad != null ||
      f.dificultad > 0 ||
      f.dura != Dura.igual ||
      f.duplicados ||
      f.anotadas != Anotadas.todas;
  bool ficha(String pide, String? tiene) => pide.isEmpty || tiene != null && sinAcentos(tiene).trim() == sinAcentos(pide).trim();
  final vistos = <String>{};
  return [
    for (final h in todo)
      if (!(h.e.carpeta && soloArchivos) &&
          f.clases.contains(Clase.de(h)) &&
          (f.lugares == null || f.lugares!.contains(h.raiz)) &&
          (f.dentroDe.isEmpty || h.sub.length >= f.dentroDe.length && _empieza(h.sub, f.dentroDe)) &&
          (ext.vacia || ext.valeNombre(h.nombre)) &&
          (f.minimo == 0 || h.e.tamano >= f.minimo * 1024) &&
          (f.maximo == 0 || h.e.tamano <= f.maximo * 1024) &&
          (desde == null || h.e.fecha != null && !h.e.fecha!.isBefore(desde)) &&
          (hasta == null || h.e.fecha != null && h.e.fecha!.isBefore(hasta)) &&
          switch (f.anotadas) {
            Anotadas.todas => true,
            Anotadas.con => h.anotada || d.conCopia(h),
            Anotadas.sin => !h.anotada && !d.conCopia(h),
            Anotadas.copias => h.anotada,
            Anotadas.originales => !h.anotada,
          } &&
          (!f.favoritas || (d.ficha(h)?.favorita ?? false)) &&
          (!f.enColeccion || d.enColeccion(h)) &&
          ficha(f.compositor, d.ficha(h)?.compositor) &&
          ficha(f.instrumento, d.ficha(h)?.instrumento) &&
          ficha(f.genero, d.ficha(h)?.genero) &&
          (f.tonalidad == null || d.ficha(h)?.tonalidad == f.tonalidad) &&
          (f.dificultad == 0 || d.ficha(h)?.dificultad == f.dificultad) &&
          f.dura.vale(d.ficha(h)?.duracion ?? 0) &&
          (q.vacia ||
              q.vale(h.nombre, [
                if (f.campos.contains(Campo.nombre)) h.nombre,
                if (f.campos.contains(Campo.carpeta)) h.carpeta,
                if (f.campos.contains(Campo.ficha)) sinAcentos(d.ficha(h)?.texto ?? ''),
                if (f.campos.contains(Campo.anotaciones)) d.escrito(h),
                if (f.campos.contains(Campo.dentro)) d.dentro(h),
              ])) &&
          // Una carpeta puede estar dentro de otra de la lista: cada archivo, una vez.
          vistos.add(h.clave))
        h,
  ];
}

bool _empieza(List<String> l, List<String> con) {
  for (var i = 0; i < con.length; i++) {
    if (l[i] != con[i]) return false;
  }
  return true;
}

// ---- Duplicados -------------------------------------------------------------

/// Sin la extensión ni lo que añaden los programas al copiar: «(1)», «- copia», «copia de».
String nombreBase(Hallado h) {
  var n = h.extension.isEmpty ? h.nombre : h.nombre.substring(0, h.nombre.length - h.extension.length - 1);
  for (var antes = ''; antes != n;) {
    antes = n;
    n = n
        .replaceFirst(RegExp(r'\s*\(\d+\)$'), '')
        .replaceFirst(RegExp(r'\s*[-_]\s*(copia|copy)(\s*\d+)?$'), '')
        .replaceFirst(RegExp(r'^(copia de|copy of)\s+'), '')
        .trim();
  }
  return n.isEmpty ? h.nombre : n;
}

/// Grupos de repetidos. Las copias anotadas no cuentan: son distintas de su original.
/// [iguales] separa por contenido los que podrían serlo; solo se llama si está elegido ese criterio.
Future<List<List<Hallado>>> repetidos(List<Hallado> l, Set<Criterio> c,
    Future<List<List<Hallado>>> Function(List<Hallado>) iguales) async {
  final g = <String, List<Hallado>>{};
  for (final h in l) {
    if (h.e.carpeta || h.anotada || h.e.tamano <= 0) continue;
    final k = [
      if (c.contains(Criterio.nombre)) nombreBase(h),
      // Con distinto tamaño, el contenido no puede ser igual.
      if (c.contains(Criterio.tamano) || c.contains(Criterio.contenido)) h.e.tamano,
      if (c.contains(Criterio.extension)) h.extension,
    ].join('\n');
    (g[k] ??= []).add(h);
  }
  var grupos = [...g.values];
  if (c.contains(Criterio.fecha)) {
    grupos = [
      for (final x in grupos)
        if (x.length > 1) ..._porFecha(x),
    ];
  }
  grupos.removeWhere((x) => x.length < 2);
  if (c.contains(Criterio.contenido)) grupos = [for (final x in grupos) ...await iguales(x)];
  return grupos.where((x) => x.length > 1).toList();
}

List<List<Hallado>> _porFecha(List<Hallado> l) {
  final con = l.where((h) => h.e.fecha != null).toList()..sort((a, b) => a.e.fecha!.compareTo(b.e.fecha!));
  final out = <List<Hallado>>[];
  for (final h in con) {
    if (out.isNotEmpty && h.e.fecha!.difference(out.last.first.e.fecha!).inMilliseconds <= 2000) {
      out.last.add(h);
    } else {
      out.add([h]);
    }
  }
  return out;
}

/// Cuál convendría conservar y por qué. Solo es un consejo.
(Hallado, String) aConservar(List<Hallado> g, Datos d) {
  for (final (vale, motivo) in <(bool Function(Hallado), String)>[
    (d.conCopia, 'es la que has anotado'),
    ((h) => !(d.ficha(h)?.vacia ?? true), 'tiene ficha'),
    (d.enColeccion, 'está en una colección'),
  ]) {
    final l = g.where(vale).toList();
    if (l.length == 1) return (l.single, motivo);
  }
  final limpios = g.where((h) => nombreBase(h) == h.nombre.substring(0, h.nombre.length - (h.extension.isEmpty ? 0 : h.extension.length + 1))).toList();
  if (limpios.length == 1) return (limpios.single, 'su nombre no parece el de una copia');
  final fechas = g.where((h) => h.e.fecha != null).toList()..sort((a, b) => a.e.fecha!.compareTo(b.e.fecha!));
  if (fechas.length == g.length && fechas[0].e.fecha != fechas[1].e.fecha) return (fechas.first, 'es la más antigua');
  final cortos = [...g]..sort((a, b) => a.sub.length != b.sub.length ? a.sub.length - b.sub.length : a.lugar.compareTo(b.lugar));
  return (cortos.first, 'está en la carpeta más a mano');
}
