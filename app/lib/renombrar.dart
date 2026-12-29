import 'dart:async';

import 'package:flutter/material.dart';

import 'abridor.dart';
import 'archivos.dart';
import 'busqueda.dart' show claveArchivo;
import 'campo.dart';
import 'coleccion.dart';
import 'dibujo.dart';
import 'movible.dart';

/// Cómo se numeran los archivos de una colección.
enum Numeracion {
  letra('0001A', 'La letra deja sitio para meter otra después: 0001B'),
  tres('001', ''),
  dos('01', '');

  const Numeracion(this.nombre, this.ayuda);
  final String nombre, ayuda;

  String de(int n) => switch (this) {
        letra => '${'$n'.padLeft(4, '0')}A',
        tres => '$n'.padLeft(3, '0'),
        dos => '$n'.padLeft(2, '0'),
      };
}

enum Mayusculas {
  palabras('Cada Palabra'),
  primera('Solo la primera'),
  igual('Como están');

  const Mayusculas(this.nombre);
  final String nombre;

  static String _alta(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  /// Solo sube letras: lo que ya va en mayúsculas (BWV, SATB) se queda.
  String poner(String s) => switch (this) {
        palabras => s.replaceAllMapped(RegExp(r'(^|[\s\-–_(\[«"¡¿])(\p{Ll})', unicode: true), (m) => '${m[1]}${m[2]!.toUpperCase()}'),
        primera => _alta(s),
        igual => s,
      };
}

final _numero = RegExp(r'^(\d{4}[A-Z]|\d{1,3}[A-Z]?)(\s*[-–_)]+\s*|\.\s+)(?=\S)');

/// Sin el número de orden que lleve delante: «0003A - Vals», «03. Vals».
String sinNumero(String s) => s.replaceFirst(_numero, '');

/// (nombre, extensión con su punto)
(String, String) partir(String n) {
  final i = n.lastIndexOf('.');
  return i > 0 && n.length - i <= 7 ? (n.substring(0, i), n.substring(i)) : (n, '');
}

/// Lo que admiten Windows, Android y las tarjetas de memoria.
String nombreValido(String s) => s
    .replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1f]'), '-')
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceFirst(RegExp(r'[. ]+$'), '')
    .trim();

/// Cambia el nombre de un archivo y lo apunta en todas las listas.
Future<Elemento> _cambiar(Abridor a, String id, String nombre) async {
  final e = await a.archivos.renombrar(id, nombre);
  a.ajustes.renombrado(id, e);
  a.indice.renombrado(id, e);
  return e;
}

/// Pregunta el nombre nuevo de un archivo. true si se ha cambiado.
Future<bool> renombrarArchivo(NavigatorState nav, Abridor a, String id, String nombre) async {
  if (a.enLector(id)) {
    avisar(nav, 'No se le puede cambiar el nombre ahora', const FormatException('La tienes abierta en el lector: ciérrala antes.'));
    return false;
  }
  final (base, ext) = partir(nombre);
  final n = await dialogo<String>(context: nav.context, builder: (_) => _PedirNombre(base, ext));
  if (n == null || n == base) return false;
  try {
    final e = await _cambiar(a, id, '$n$ext');
    if (nav.mounted) {
      ScaffoldMessenger.of(nav.context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text('Ahora se llama «${e.nombre}»')));
    }
    return true;
  } catch (e) {
    avisar(nav, 'No se ha podido cambiar el nombre', e);
    return false;
  }
}

class _PedirNombre extends StatefulWidget {
  const _PedirNombre(this.nombre, this.extension);
  final String nombre, extension;

  @override
  State<_PedirNombre> createState() => _PedirNombreState();
}

class _PedirNombreState extends State<_PedirNombre> {
  late final _c = TextEditingController(text: widget.nombre)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.nombre.length);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// La primera letra, siempre en mayúscula.
  String get _nuevo => Mayusculas.primera.poner(nombreValido(_c.text));
  void _aceptar() => _nuevo.isEmpty ? null : Navigator.pop(context, _nuevo);

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Cambiar el nombre del archivo'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
            controller: _c,
            autofocus: true,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.done,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(border: const OutlineInputBorder(), suffixText: widget.extension),
            onSubmitted: (_) => _aceptar(),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final m in [Mayusculas.palabras, Mayusculas.primera])
              OutlinedButton(
                  onPressed: () => setState(() => _c.text = m.poner(m == Mayusculas.primera ? _c.text.toLowerCase() : _c.text)),
                  child: Text(m.nombre)),
          ]),
          const SizedBox(height: 8),
          Text('Solo cambia el nombre. Lo de dentro, tu copia anotada y las colecciones siguen igual.',
              style: Theme.of(context).textTheme.bodySmall),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(onPressed: _aceptar, child: const Text('Cambiar')),
        ],
      );
}

/// Un archivo de la colección y cómo se va a llamar.
class Cambio {
  Cambio(this.id, this.antes, this.despues, {this.pega});
  final String id, antes, despues;

  /// Por qué no se le cambia.
  final String? pega;
  bool get cambia => pega == null && antes != despues;
}

/// Los nombres nuevos, por el orden de la colección. Una pieza repetida lleva el número de la primera vez.
List<Cambio> numerar(Coleccion c, Numeracion n, Mayusculas m, {bool quitar = true}) {
  final out = <Cambio>[], vistas = <String>{};
  for (final p in c.piezas) {
    final r = p.partitura;
    if (!vistas.add(r.clave)) continue;
    final (base, ext) = partir(r.nombre);
    out.add(r.ids.length > 1
        ? Cambio(r.ids.first, r.nombre, r.nombre, pega: 'Son varias fotos: no se le cambia')
        : Cambio(r.ids.first, r.nombre, '${n.de(out.length + 1)} - ${nombreValido(m.poner(quitar ? sinNumero(base) : base))}$ext'));
  }
  return out;
}

/// Hace los cambios. Si algo falla, para ahí: lo cambiado, cambiado está. Devuelve lo necesario para volver atrás.
Future<(List<Cambio> hechos, Object? fallo)> cambiarNombres(Abridor a, List<Cambio> l, {void Function(int)? alIr}) async {
  final hechos = <Cambio>[];
  final ids = {for (final c in l) c: c.id};
  // Si uno va a coger el nombre que otro todavía tiene, ese se aparta antes.
  final ocupa = {for (final c in l) c.antes.toLowerCase(): c};
  final apartados = <Cambio>[];
  try {
    for (final c in l) {
      final o = ocupa[c.despues.toLowerCase()];
      if (o != null && o != c && !apartados.contains(o)) {
        final (b, e) = partir(o.antes);
        ids[o] = (await _cambiar(a, ids[o]!, '$b ~$e')).id;
        apartados.add(o);
      }
    }
    for (final (i, c) in l.indexed) {
      alIr?.call(i);
      final e = await _cambiar(a, ids[c]!, c.despues);
      ids[c] = e.id;
      apartados.remove(c);
      hechos.add(Cambio(e.id, e.nombre, c.antes));
    }
    return (hechos, null);
  } catch (e) {
    for (final o in apartados) {
      try {
        await _cambiar(a, ids[o]!, o.antes);
      } catch (x) {
        debugPrint('Se queda con «~»: ${o.antes}: $x');
      }
    }
    return (hechos, e);
  }
}

/// Pone delante del nombre de cada archivo su número en la colección, viendo antes cómo queda.
class PantallaNumerar extends StatefulWidget {
  const PantallaNumerar({super.key, required this.abridor, required this.coleccion});
  final Abridor abridor;
  final Coleccion coleccion;

  @override
  State<PantallaNumerar> createState() => _PantallaNumerarState();
}

class _PantallaNumerarState extends State<PantallaNumerar> {
  var _n = Numeracion.letra;
  var _m = Mayusculas.palabras;
  bool _quitar = true;
  int? _van;

  Abridor get _a => widget.abridor;

  Future<void> _hacer(List<Cambio> l) async {
    final nav = Navigator.of(context);
    if (l.any((c) => _a.enLector(c.id))) {
      return avisar(nav, 'Ahora no se puede', const FormatException('Tienes una de estas partituras abierta en el lector: ciérrala antes.'));
    }
    final claves = {for (final c in l) claveArchivo(c.id)};
    final otras = [
      for (final o in _a.ajustes.colecciones)
        if (o != widget.coleccion && o.piezas.any((p) => p.partitura.ids.any((id) => claves.contains(claveArchivo(id))))) '«${o.nombre}»',
    ];
    final que = l.length == 1 ? 'el nombre de 1 archivo' : 'el nombre de ${l.length} archivos';
    if (!await confirmar(
        context,
        '¿Cambiar los nombres?',
        'Se cambiará $que en su carpeta. Lo de dentro no se toca, y podrás volver a los nombres de antes.'
            '${otras.isEmpty ? '' : '\n\nTambién se verán con el nombre nuevo en ${otras.join(', ')}.'}',
        'Cambiar')) {
      return;
    }
    setState(() => _van = 0);
    final (hechos, fallo) = await cambiarNombres(_a, l, alIr: (i) => mounted ? setState(() => _van = i) : null);
    if (!nav.mounted) return;
    if (mounted) nav.pop();
    final hecho = hechos.length == 1 ? '1 archivo cambiado' : '${hechos.length} archivos cambiados';
    ScaffoldMessenger.of(nav.context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        duration: const Duration(seconds: 10),
        content: Text(fallo == null ? '$hecho de nombre.' : '$hecho. El siguiente no se ha podido: ${motivo(fallo)}'),
        action: hechos.isEmpty
            ? null
            : SnackBarAction(
                label: 'Deshacer',
                onPressed: () async {
                  final (h, f) = await cambiarNombres(_a, hechos);
                  if (!nav.mounted) return;
                  ScaffoldMessenger.of(nav.context).showSnackBar(SnackBar(
                      content: Text(f == null ? 'Vuelven a llamarse como antes.' : 'Solo se han podido devolver ${h.length}. ${motivo(f)}')));
                }),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), l = numerar(widget.coleccion, _n, _m, quitar: _quitar);
    final van = [for (final c in l) if (c.cambia) c];
    return PopScope(
      canPop: _van == null,
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: Row(children: [
            const Dibujo('pencil', tamano: 26),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Numerar los archivos', style: t.textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(widget.coleccion.nombre, style: t.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
          ]),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: FilledButton(
              onPressed: van.isEmpty || _van != null ? null : () => _hacer(van),
              child: Text(_van != null
                  ? 'Cambiando ${_van! + 1} de ${van.length}…'
                  : van.isEmpty
                      ? 'Ya se llaman así'
                      : 'Cambiar ${van.length == 1 ? '1 nombre' : '${van.length} nombres'}'),
            ),
          ),
        ),
        body: AbsorbPointer(
          absorbing: _van != null,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              child: Row(children: [
                Expanded(
                  child: Campo<Numeracion>('Número', _n.nombre, [for (final x in Numeracion.values) (x, x.nombre, x.ayuda)], _n,
                      (x) => setState(() => _n = x)),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Campo<Mayusculas>('Mayúsculas', _m.nombre, [for (final x in Mayusculas.values) (x, x.nombre, '')], _m,
                      (x) => setState(() => _m = x)),
                ),
              ]),
            ),
            CheckboxListTile(
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Quitar antes el número que ya lleven'),
              value: _quitar,
              onChanged: (v) => setState(() => _quitar = v!),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                itemCount: l.length,
                itemBuilder: (_, i) {
                  final c = l[i];
                  return Container(
                    color: i.isOdd ? t.colorScheme.surfaceContainerLow : null,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.despues, style: t.textTheme.bodyLarge),
                      Text(c.pega ?? (c.cambia ? 'Ahora: ${c.antes}' : 'Se queda igual'),
                          style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                    ]),
                  );
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
