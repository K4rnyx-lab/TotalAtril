// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'package:flutter/material.dart';

import 'ajustes.dart';
import 'archivos.dart';
import 'campo.dart';
import 'colecciones.dart' show cuantas;
import 'dibujo.dart';
import 'ficha.dart';
import 'movible.dart';

/// La ficha de una partitura o de varias a la vez. [l]: la dirección y el nombre de cada una. true si se ha cambiado algo.
Future<bool> pedirFicha(BuildContext context, Ajustes ajustes, List<(String, String)> l) async =>
    l.isNotEmpty && (await dialogo<bool>(context: context, builder: (_) => DialogoFicha(ajustes: ajustes, l: l)) ?? false);

class DialogoFicha extends StatefulWidget {
  const DialogoFicha({super.key, required this.ajustes, required this.l});
  final Ajustes ajustes;
  final List<(String, String)> l;

  @override
  State<DialogoFicha> createState() => _DialogoFichaState();
}

/// Lo que se escribe.
enum _Texto {
  autor('Autor', 'Compositor o tradicional'),
  instrumento('Instrumento', ''),
  estilo('Estilo', ''),
  duracion('Duración', '3:45'),
  etiquetas('Etiquetas', 'Separadas por comas'),
  otros('Otros nombres', 'Moonlight, Sonata n.º 14');

  const _Texto(this.titulo, this.ayuda);
  final String titulo, ayuda;

  String de(Ficha f) => switch (this) {
        autor => f.compositor,
        instrumento => f.instrumento,
        estilo => f.genero,
        duracion => duracionTexto(f.duracion),
        etiquetas => f.etiquetas,
        otros => f.otros,
      };
  void poner(Ficha f, String t) => switch (this) {
        autor => f.compositor = t,
        instrumento => f.instrumento = t,
        estilo => f.genero = t,
        duracion => f.duracion = leerDuracion(t) ?? f.duracion,
        etiquetas => f.etiquetas = t,
        otros => f.otros = t,
      };

  /// Para empezar, si no se ha escrito aún ninguno.
  List<String> get frecuentes => switch (this) {
        autor => const ['Tradicional', 'Anónimo'],
        instrumento => const ['Laúd', 'Bandurria', 'Guitarra', 'Piano', 'Flauta', 'Clarinete', 'Dulzaina', 'Gaita', 'Acordeón', 'Violín', 'Voz', 'Rondalla'],
        estilo => const ['Jota', 'Pasodoble', 'Vals', 'Mazurca', 'Habanera', 'Marcha', 'Villancico', 'Clásica', 'Popular', 'Estudio'],
        _ => const [],
      };
}

class _DialogoFichaState extends State<DialogoFicha> {
  bool get _una => widget.l.length == 1;
  late final _fichas = [for (final (id, _) in widget.l) Ficha.leer(widget.ajustes.ficha(id)?.json)];

  /// Lo que tienen en común; null si no coinciden. Solo se cambia lo que se toque: lo demás se queda como está en cada una.
  T? _comun<T>(T Function(Ficha) f) => _fichas.every((x) => f(x) == f(_fichas.first)) ? f(_fichas.first) : null;

  late final _antes = {for (final x in _Texto.values) x: _comun(x.de)};
  late final _c = {for (final x in _Texto.values) x: TextEditingController(text: _antes[x] ?? '')};
  late final _tonos = _comun((f) => (f.tonalidad,)), _dificultades = _comun((f) => f.dificultad), _favoritas = _comun((f) => f.favorita);
  late Tonalidad? _tonalidad = _tonos?.$1;
  late int _dificultad = _dificultades ?? 0;
  late bool _favorita = _favoritas ?? false;
  late bool _tocadoTono = _tonos != null, _tocadaDificultad = _dificultades != null, _tocadaFavorita = _favoritas != null;
  String? _mal;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _guardar() {
    if (leerDuracion(_c[_Texto.duracion]!.text) == null) return setState(() => _mal = 'Minutos y segundos: 3:45');
    for (final (i, f) in _fichas.indexed) {
      for (final x in _Texto.values) {
        final t = _c[x]!.text.trim();
        if (t == (_antes[x] ?? '')) continue;
        // La primera letra, siempre mayúscula.
        x.poner(f, t.isEmpty ? '' : t[0].toUpperCase() + t.substring(1));
      }
      if (_tocadoTono) f.tonalidad = _tonalidad;
      if (_tocadaDificultad) f.dificultad = _dificultad;
      if (_tocadaFavorita) f.favorita = _favorita;
      widget.ajustes.ponerFicha(widget.l[i].$1, f, nombre: widget.l[i].$2);
    }
    Navigator.pop(context, true);
  }

  Future<void> _vaciar() async {
    final que = _una ? 'esta partitura' : cuantas(widget.l.length);
    if (!await confirmar(context, '¿Vaciar la ficha?', 'Se quita todo lo apuntado de $que. Los archivos no se tocan.', 'Vaciar') || !mounted) return;
    for (final (id, _) in widget.l) {
      widget.ajustes.ponerFicha(id, Ficha());
    }
    Navigator.pop(context, true);
  }

  /// Lo ya escrito en otras fichas, lo más usado delante, y algunos frecuentes.
  List<String> _propuestas(_Texto x) {
    final veces = <String, (String, int)>{};
    for (final f in widget.ajustes.fichas) {
      final t = x.de(f).trim(), k = sinAcentos(t);
      if (t.isNotEmpty) veces[k] = (veces[k]?.$1 ?? t, (veces[k]?.$2 ?? 0) + 1);
    }
    final l = veces.values.toList()..sort((a, b) => a.$2 != b.$2 ? b.$2 - a.$2 : compararNombres(a.$1, b.$1));
    return [...l.map((v) => v.$1), for (final y in x.frecuentes) if (!veces.containsKey(sinAcentos(y))) y].take(12).toList();
  }

  Widget _texto(_Texto x) {
    final varias = _antes[x] == null, c = _c[x]!, dura = x == _Texto.duracion;
    return TextField(
      controller: c,
      textCapitalization: TextCapitalization.sentences,
      textInputAction: TextInputAction.next,
      keyboardType: dura ? TextInputType.datetime : null,
      onChanged: dura && _mal != null ? (_) => setState(() => _mal = null) : null,
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        labelText: x.titulo,
        floatingLabelBehavior: varias ? FloatingLabelBehavior.always : null,
        hintText: varias ? 'Distintos' : x.ayuda,
        errorText: dura ? _mal : null,
        suffixIconConstraints: const BoxConstraints(maxHeight: 40),
        suffixIcon: x.frecuentes.isEmpty
            ? null
            : BotonMenu<String>(
                tooltip: 'Elegir ${x.titulo.toLowerCase()}',
                onSelected: (t) => c.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length)),
                itemBuilder: (_) => [for (final t in _propuestas(x)) PopupMenuItem(value: t, height: 42, child: Text(t))],
                child: const Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: Icon(Icons.arrow_drop_down)),
              ),
      ),
    );
  }

  Widget _tocable(String titulo, String valor, VoidCallback f, {bool flecha = true, Widget? delante}) => InkWell(
      borderRadius: BorderRadius.circular(10), onTap: f, child: CajaCampo(titulo, valor, flecha: flecha, delante: delante));

  Future<void> _elegirTono() async {
    final r = await dialogo<(Tonalidad?,)>(context: context, builder: (_) => ElegirTonalidad(_tonalidad));
    if (r == null || !mounted) return;
    setState(() {
      _tonalidad = r.$1;
      _tocadoTono = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), z = MediaQuery.sizeOf(context), ancho = z.width >= 600;
    final tono = _tocable('Tonalidad', !_tocadoTono ? 'Distintas' : _tonalidad?.nombre ?? 'Sin poner', _elegirTono);
    final dificultad = Campo<int>(
        'Dificultad',
        !_tocadaDificultad ? 'Distintas' : _dificultad == 0 ? 'Sin poner' : Ficha.dificultades[_dificultad],
        [for (final (i, n) in Ficha.dificultades.indexed) (i, i == 0 ? 'Sin poner' : n, '')],
        _tocadaDificultad ? _dificultad : -1,
        (v) => setState(() {
              _dificultad = v;
              _tocadaDificultad = true;
            }));
    final favorita = Semantics(
      checked: _favorita,
      child: _tocable('Favorita', !_tocadaFavorita ? 'Algunas' : _favorita ? 'Sí' : 'No', () => setState(() {
            _favorita = !_favorita;
            _tocadaFavorita = true;
          }),
          flecha: false,
          delante: Icon(_favorita ? Icons.star : Icons.star_border, color: _favorita ? const Color(0xfff59e0b) : t.colorScheme.onSurfaceVariant)),
    );
    Widget w(_Texto x) => _texto(x);
    final filas = ancho
        ? [
            [w(_Texto.autor), w(_Texto.instrumento), w(_Texto.estilo)],
            [tono, dificultad, w(_Texto.duracion)],
            [w(_Texto.etiquetas), if (_una) w(_Texto.otros), favorita],
          ]
        : [
            [w(_Texto.autor)],
            [w(_Texto.instrumento), w(_Texto.estilo)],
            [tono, dificultad],
            [w(_Texto.duracion), favorita],
            [w(_Texto.etiquetas)],
            if (_una) [w(_Texto.otros)],
          ];
    return AlertDialog(
      insetPadding: const EdgeInsets.all(12),
      titlePadding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18),
      actionsPadding: const EdgeInsets.fromLTRB(12, 6, 14, 10),
      scrollable: true,
      title: Row(children: [
        const Dibujo('clipboard', tamano: 26),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_una ? 'Ficha' : 'Ficha de ${cuantas(widget.l.length)}', style: t.textTheme.titleLarge),
            Text(_una ? widget.l.single.$2 : 'Lo que no toques se queda como está en cada una.',
                maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.bodySmall),
          ]),
        ),
      ]),
      content: SizedBox(
        width: ancho ? 720 : 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final f in filas)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final (i, x) in f.indexed) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: x)],
              ]),
            ),
          if (z.height >= 480)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('Se guarda en la app. El archivo no se toca.', style: t.textTheme.bodySmall),
            ),
        ]),
      ),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        TextButton(onPressed: _fichas.every((f) => f.vacia) ? null : _vaciar, child: const Text('Vaciar')),
        Row(mainAxisSize: MainAxisSize.min, children: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          const SizedBox(width: 6),
          FilledButton(onPressed: _guardar, child: const Text('Guardar')),
        ]),
      ],
    );
  }
}

/// La tónica y el modo, con la armadura que les toca para comprobarlo con la partitura.
class ElegirTonalidad extends StatefulWidget {
  const ElegirTonalidad(this.inicial, {super.key});
  final Tonalidad? inicial;

  @override
  State<ElegirTonalidad> createState() => _ElegirTonalidadState();
}

class _ElegirTonalidadState extends State<ElegirTonalidad> {
  late String? _tonica = widget.inicial?.tonica;
  late Modo _modo = widget.inicial?.modo ?? Modo.mayor;

  /// Las siete notas, cada una con su bemol, natural y sostenido debajo.
  static const _notas = ['Do', 'Re', 'Mi', 'Fa', 'Sol', 'La', 'Si'];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), c = t.colorScheme, z = MediaQuery.sizeOf(context), bajo = z.height < 480;
    final puesta = _tonica == null ? null : Tonalidad(_tonica!, _modo);
    // Todos del mismo tamaño y en el mismo sitio, elegidos o no.
    Widget boton(String n, bool si, VoidCallback? f) => Padding(
          padding: const EdgeInsets.all(2),
          child: Material(
            color: si ? c.primary : f == null ? Colors.transparent : c.surfaceContainerLow,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8), side: BorderSide(color: si ? c.primary : c.outlineVariant.withValues(alpha: f == null ? 0.4 : 1))),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: f,
              child: Container(
                height: bajo ? 36 : 42,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(n,
                      style: t.textTheme.titleSmall?.copyWith(color: si ? c.onPrimary : f == null ? c.onSurface.withValues(alpha: 0.3) : c.onSurface)),
                ),
              ),
            ),
          ),
        );
    Widget nota(String n) {
      if (!Tonalidad.tonicas.containsKey(n)) return const SizedBox();
      final x = Tonalidad(n, _modo);
      return boton(n, _tonica == n, x.existe ? () => setState(() => _tonica = n) : null);
    }

    final modos = [
      for (final m in Modo.values)
        boton(m.nombre[0].toUpperCase() + m.nombre.substring(1), _modo == m, () => setState(() {
              _modo = m;
              if (_tonica != null && !Tonalidad(_tonica!, m).existe) _tonica = null;
            })),
    ];
    return AlertDialog(
      insetPadding: const EdgeInsets.all(12),
      titlePadding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14),
      actionsPadding: const EdgeInsets.fromLTRB(12, 6, 14, 10),
      title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(puesta?.nombre ?? 'Tonalidad', style: t.textTheme.titleLarge),
        Text(puesta?.armaduraTexto ?? 'Elige la nota y el modo.', style: t.textTheme.bodySmall),
      ]),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final signo in const ['♭', '', '♯'])
            Row(children: [for (final n in _notas) Expanded(child: nota('$n$signo'))]),
          const SizedBox(height: 8),
          for (var i = 0; i < modos.length; i += bajo ? 6 : 3)
            Row(children: [for (final m in modos.skip(i).take(bajo ? 6 : 3)) Expanded(child: m)]),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, const (null as Tonalidad?,)), child: const Text('Sin poner')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: puesta == null ? null : () => Navigator.pop(context, (puesta as Tonalidad?,)), child: const Text('Aceptar')),
      ],
    );
  }
}
