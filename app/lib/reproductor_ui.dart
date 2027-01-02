// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import 'abridor.dart';
import 'acompanar_ui.dart';
import 'ajustes.dart';
import 'aparatos.dart';
import 'apuntes_ui.dart' show unirA;
import 'archivos.dart';
import 'dibujo.dart';
import 'efectos.dart';
import 'grabacion.dart';
import 'grabadora_ui.dart';
import 'mas_reproductor.dart';
import 'mesa.dart';
import 'midi_ui.dart';
import 'movible.dart';
import 'renombrar.dart';
import 'sesion.dart' show nombreObra;
import 'tocar.dart';
import 'video.dart';
import 'video_ui.dart';

/// Los tres dibujos del reproductor. Todos hacen lo mismo.
enum AspectoReproductor {
  aparato('Aparato con ruedas'),
  ondas('Ondas'),
  casete('Casete');

  const AspectoReproductor(this.nombre);
  final String nombre;
}

Future<void> opcionesReproductor(BuildContext context, Abridor ab) {
  final a = ab.ajustes;
  return ventana<void>(
      context,
      'Opciones del reproductor',
      (context) => ListenableBuilder(
        listenable: a,
        builder: (context, _) {
          final t = Theme.of(context).textTheme;
          return Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Aspecto', style: t.labelLarge),
            const SizedBox(height: 4),
            fichas(a.aspectoReproductor, [for (final x in AspectoReproductor.values) (x, x.nombre)], (v) => a.aspectoReproductor = v),
            const SizedBox(height: 12),
            Text('Al llegar al final', style: t.labelLarge),
            const SizedBox(height: 4),
            fichas(a.alFinal, [for (final x in AlFinal.values) (x, x.nombre)], (v) => a.alFinal = v),
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: () => unawaited(sonidosMidi(context, ab)), icon: const Icon(Icons.piano), label: const Text('Sonidos de los MIDI…')),
          ]);
        },
      ),
    );
}

// ---- Los tres mandos --------------------------------------------------------

/// Tono, velocidad y volumen: lo mismo para las ruedas y para las barras.
enum _Mando {
  tono('Tono', '−12', '0', '+12'),
  velocidad('Velocidad', '25', '100', '200'),
  volumen('Volumen', '0', '100', '200');

  const _Mando(this.nombre, this.izq, this.medio, this.der);
  final String nombre, izq, medio, der;

  String texto(ComoTocar c) => switch (this) {
        tono => c.textoTono,
        velocidad => '${(c.velocidad * 100).round()} %',
        volumen => '${(c.volumen * 100).round()} %',
      };
  String corto(ComoTocar c) => switch (this) {
        tono => c.semitonos == 0 ? '0' : '${c.semitonos > 0 ? '+' : '−'}${c.semitonos.abs()}',
        _ => texto(c),
      };

  (String, String, String) textos(ComoTocar c) => (texto(c), texto(paso(c, 1)), texto(paso(c, -1)));

  /// El sitio en el recorrido, de 0 a 1. Lo normal queda siempre en medio.
  double sitio(ComoTocar c) => switch (this) {
        tono => (c.semitonos + ComoTocar.maxSemitonos) / (2 * ComoTocar.maxSemitonos),
        velocidad => c.velocidad <= 1 ? (c.velocidad - 0.25) / 1.5 : c.velocidad / 2,
        volumen => c.volumen / 2,
      };
  ComoTocar desde(ComoTocar c, double x) {
    x = x.clamp(0.0, 1.0);
    // Cerca de lo normal se engancha: si no, cuesta acertar con el 100 % justo.
    if (this != tono && (x - 0.5).abs() < 0.012) x = 0.5;
    return switch (this) {
      tono => c.con(semitonos: (x * 2 * ComoTocar.maxSemitonos).round() - ComoTocar.maxSemitonos),
      velocidad => c.con(velocidad: x <= 0.5 ? 0.25 + x * 1.5 : x * 2),
      volumen => c.con(volumen: x * 2),
    };
  }

  ComoTocar paso(ComoTocar c, int s) => switch (this) {
        tono => c.con(semitonos: c.semitonos + s),
        velocidad => c.con(velocidad: ((c.velocidad * 20).round() + s) / 20),
        volumen => c.con(volumen: ((c.volumen * 20).round() + s) / 20),
      };
  ComoTocar normal(ComoTocar c) => switch (this) { tono => c.con(semitonos: 0), velocidad => c.con(velocidad: 1), volumen => c.con(volumen: 1) };
  bool esNormal(ComoTocar c) => normal(c) == c;
  bool pasado(ComoTocar c) => this == volumen && c.volumen > 1;

  /// De dónde sale el color: el volumen, desde cero; los otros, desde lo normal.
  double get centro => this == volumen ? 0 : 0.5;
}

const _naranja = Color(0xffff8f1f), _ambar = Color(0xffffb300);

// ---- La pantalla ------------------------------------------------------------

class PanelReproductor extends StatefulWidget {
  const PanelReproductor(this.abridor, {super.key, this.solo, required this.quitarSolo, this.oir, this.lista = const [], this.alGrabar});

  /// Ya está puesto de acompañamiento: se pasa a la grabadora.
  final VoidCallback? alGrabar;

  final Abridor abridor;

  /// La que suena nada más abrir.
  final Elemento? oir;

  /// Los de la carpeta de la que viene [oir], si no es la de las grabaciones.
  final List<Elemento> lista;

  /// Solo las de esta partitura.
  final Reciente? solo;
  final VoidCallback quitarSolo;

  @override
  State<PanelReproductor> createState() => _PanelReproductorState();
}

class _PanelReproductorState extends State<PanelReproductor> {
  Abridor get _ab => widget.abridor;
  Ajustes get a => _ab.ajustes;
  Oidor get o => _ab.oidor;
  List<Elemento>? _l;
  Object? _fallo;
  String? _de;

  /// En el móvil no cabe todo: o la lista o el aparato.
  late bool _enLista = widget.oir == null && o.id == null;
  Elemento? _cargando;
  Elemento? get _este => _cargando ?? o.elemento;

  @override
  void initState() {
    super.initState();
    unawaited(_leer());
    if (widget.oir case final e?) {
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? unawaited(_tocar(e)) : null);
    }
  }

  /// Tapado por otra pantalla tampoco se ve: entonces sale la barrita.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ver(TickerMode.of(context));
  }

  // Después: aquí se está dibujando, y avisar haría dibujar otra vez.
  void _ver(bool si) {
    final o = this.o;
    scheduleMicrotask(() => o.seMira = si);
  }

  @override
  void dispose() {
    _ver(false);
    // Lo que suena sigue con su barrita; en pausa, no hay por qué dejarlo ahí.
    final ab = _ab;
    if (!o.suena) scheduleMicrotask(() => unawaited(callarOidor(ab)));
    super.dispose();
  }

  Future<void> _leer() async {
    final c = _de = a.grabaciones?.id;
    if (c == null) return setState(() => _l = null);
    try {
      final l = [for (final e in await _ab.archivos.listar(c)) if (!e.carpeta && (esAudio(e.nombre) || esVideo(e.nombre))) e]
        ..sort((x, y) => (y.fecha ?? DateTime(0)).compareTo(x.fecha ?? DateTime(0)));
      if (mounted && _de == c) {
        setState(() {
          _l = l;
          _fallo = null;
        });
        // Si ha empezado a sonar antes de saber qué hay en la carpeta.
        if (o.id case final id?) o.lista = _listaDe(id);
      }
    } catch (e) {
      if (mounted) setState(() => _fallo = e);
    }
  }

  Future<void> _elegir() async {
    if (await elegirCarpetaGrabaciones(Navigator.of(context), _ab) && mounted) await _leer();
  }

  /// [otra]: desde el principio, aunque ya sea la que hay.
  /// [oir]: de un vídeo, solo el sonido.
  Future<void> _tocar(Elemento e, {bool otra = false, bool oir = false}) async {
    final nav = Navigator.of(context);
    if (esVideo(e.nombre) && !oir) {
      final x = await verVideo(nav, _ab, e, lista: [for (final y in _visibles) if (esVideo(y.nombre)) y]);
      if (x != null && mounted) await _tocar(x, oir: true);
      return;
    }
    if (_ab.grabadora.activa) return avisoCorto(nav, 'Se está grabando: para la grabación para escuchar otra.');
    try {
      if (o.id == e.id && !otra) return await o.pausa(o.suena);
      setState(() {
        _cargando = e;
        _enLista = false;
      });
      o.lista = _listaDe(e.id);
      await _ab.oir(e);
    } catch (x) {
      if (mounted && o.id != e.id) {
        setState(() {
          _cargando = null;
          _enLista = true;
        });
        await callarOidor(_ab);
      }
      avisar(nav, 'No se puede escuchar «${e.nombre}»', x);
    } finally {
      if (mounted && _cargando == e) setState(() => _cargando = null);
    }
  }

  Future<void> _hacer(Elemento e, String que) async {
    final nav = Navigator.of(context);
    try {
      switch (que) {
        case 'sonido':
          await _tocar(e, oir: true);
        case 'nombre':
          if (_ab.oidor.id == e.id) await callarOidor(_ab);
          if (await renombrarArchivo(nav, _ab, e.id, e.nombre) && mounted) await _leer();
        case 'compartir':
          await _ab.archivos.enviar([await _ab.archivos.preparar(e.id)]);
        case 'grabar':
          if (await ponerFondo(nav, _ab, e)) widget.alGrabar?.call();
        case 'partitura':
          final r = a.partituraDe(e.id);
          if (r != null) await _ab.abrir(nav, Reciente([...r.ids], r.nombre), seguir: true);
        case 'unir':
          await unirA(nav, _ab, a.partituraDe(e.id), esto: 'El audio', abrir: () => _hacer(e, 'partitura'), poner: (r) => a.unirAudio(e.id, r));
          if (mounted) setState(() {});
        case 'formato':
          final midi = esMidi(e.nombre);
          await elegirCalidad(context, a, (x) => a.comoGrabar = x);
          if (!mounted) return;
          final si = await dialogo<bool>(
            context: context,
            builder: (d) => AlertDialog(
              title: Text(midi ? '¿Guardarlo como audio?' : '¿Guardarla en otro formato?'),
              content: Text('Se crea otro archivo, en ${a.comoGrabar.texto}${midi ? ', con el tono, la velocidad y los volúmenes que tenga puestos' : ''}. «${e.nombre}» se queda como está.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
                FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Guardar')),
              ],
            ),
          );
          if (si != true || !mounted) return;
          final sale = await convertirYGuardar(
              nav, _ab, await _ab.archivos.preparar(e.id), partir(e.nombre).$1.replaceFirst(RegExp(r' \(original\)$'), ''), a.comoGrabar,
              como: midi ? a.comoTocar(e.id).trozo(null, null) : null);
          if (sale == null) return;
          if (a.partituraDe(e.id) case final r?) a.unirAudio(sale.id, r);
          if (mounted) await _leer();
        case 'eliminar':
          final si = await dialogo<bool>(
            context: context,
            builder: (d) => AlertDialog(
              title: const Text('¿Eliminar esta grabación?'),
              content: Text('«${e.nombre}» se elimina de tu carpeta y no se podrá recuperar.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
                FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Eliminar')),
              ],
            ),
          );
          if (si != true) return;
          if (_ab.oidor.id == e.id) await callarOidor(_ab);
          await _ab.archivos.borrar(e.id);
          a.unirAudio(e.id, null);
          a.ponerComoTocar(e.id, const ComoTocar());
          a.ponerMarcadores(e.id, const []);
          if (a.ficha(e.id) case final f?) a.ponerFicha(e.id, f..favorita = false);
          if (mounted) await _leer();
      }
    } catch (x) {
      avisar(nav, 'No se ha podido hacer', x);
    }
  }

  Widget _fila(Elemento e) {
    final t = Theme.of(context), esta = _ab.oidor.id == e.id, de = a.partituraDe(e.id), f = e.fecha;
    final ext = partir(e.nombre).$2.replaceFirst('.', '').toUpperCase(), k = a.comoTocar(e.id);
    return ListTile(
      selected: esta,
      selectedTileColor: t.colorScheme.secondaryContainer.withValues(alpha: 0.5),
      leading: Icon(esta && _ab.oidor.suena ? Icons.pause_circle_filled : esVideo(e.nombre) ? Icons.smart_display : Icons.play_circle_fill, size: 36, color: t.colorScheme.primary),
      title: Text(partir(e.nombre).$1, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
          [ext, tamanoTexto(e.tamano), if (f != null) '${f.day}/${f.month}/${f.year}', if (k.semitonos != 0) k.textoTono, if (k.velocidad != 1) _Mando.velocidad.texto(k), if (de != null) 'con «${nombreObra(de.nombre)}»'].join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis),
      onTap: () => _tocar(e),
      trailing: BotonMenu<String>(
        tooltip: 'Opciones de ${e.nombre}',
        onSelected: (v) => unawaited(_hacer(e, v)),
        itemBuilder: (_) => [
          for (final (v, i, x) in [
            ('nombre', Icons.drive_file_rename_outline, 'Cambiar el nombre…'),
            if (_ab.archivos.puedeCompartir) ('compartir', Icons.share, 'Compartir…'),
            if (de != null) ('partitura', Icons.menu_book, 'Abrir su partitura'),
            ('unir', Icons.library_music_outlined, de == null ? 'Unir a una partitura…' : 'Su partitura…'),
            if (widget.alGrabar != null) ('grabar', Icons.mic_none, 'Grabarme tocando con él…'),
            if (esVideo(e.nombre)) ('sonido', Icons.headphones, 'Oír solo el sonido'),
            if (ext == 'WAV') ('formato', Icons.transform, 'Guardar en otro formato…'),
            if (esMidi(e.nombre)) ('formato', Icons.transform, 'Guardar como audio…'),
            ('eliminar', Icons.delete_outline, 'Eliminar…'),
          ])
            PopupMenuItem(value: v, height: 44, child: Row(children: [Icon(i), const SizedBox(width: 12), Expanded(child: Text(x))])),
        ],
        child: const SizedBox(width: 40, height: 40, child: Icon(Icons.more_vert)),
      ),
    );
  }

  /// La carpeta y sus audios. [solo]: ocupa toda la pantalla.
  Widget _listado({bool solo = false}) {
    final c = a.grabaciones, de = widget.solo, l = _visibles, t = Theme.of(context).colorScheme;
    Widget mensaje(String x, String boton, VoidCallback f) => Center(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(mainAxisSize: MainAxisSize.min, children: [Text(x, textAlign: TextAlign.center), const SizedBox(height: 12), FilledButton(onPressed: f, child: Text(boton))]),
          ),
        );
    final dentro = Column(children: [
      if (c != null)
        Row(children: [
          const SizedBox(width: 10),
          const Dibujo('open_file_folder', tamano: 24),
          const SizedBox(width: 8),
          Expanded(child: Text(c.nombre, maxLines: 2, overflow: TextOverflow.ellipsis)),
          IconButton(tooltip: 'Cambiar de carpeta', onPressed: _elegir, icon: const Icon(Icons.drive_file_move_outline)),
          IconButton(tooltip: 'Abrir de la red o de internet', onPressed: () => unawaited(abrirDeRed(Navigator.of(context), _ab)), icon: const Icon(Icons.lan_outlined)),
          IconButton(tooltip: 'Volver a mirar', onPressed: _leer, icon: const Icon(Icons.refresh)),
        ]),
      if (de != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: InputChip(label: Text('Solo las de «${nombreObra(de.nombre)}»'), onDeleted: widget.quitarSolo, deleteButtonTooltipMessage: 'Ver todas'),
        ),
      Expanded(
        child: c == null
            ? mensaje('Elige la carpeta donde están o donde quieres guardar tus grabaciones.', 'Elegir la carpeta', _elegir)
            : _fallo != null
                ? mensaje('No se puede ver esa carpeta. ${motivo(_fallo!)}', 'Elegir otra', _elegir)
                : _l == null
                    ? const Center(child: CircularProgressIndicator())
                    : l.isEmpty
                        ? Center(child: Padding(padding: const EdgeInsets.all(12), child: Text(de == null ? 'Aún no hay audios en esta carpeta.' : 'Esta partitura no tiene grabaciones.', textAlign: TextAlign.center)))
                        : Material(type: MaterialType.transparency, child: Scrollbar(child: ListView.builder(padding: EdgeInsets.zero, itemCount: l.length, itemBuilder: (_, i) => _fila(l[i])))),
      ),
    ]);
    if (solo) return dentro;
    return DecoratedBox(
      decoration: BoxDecoration(color: t.surface.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(14), border: Border.all(color: t.outlineVariant)),
      child: ClipRRect(borderRadius: BorderRadius.circular(14), child: dentro),
    );
  }

  /// En el móvil, con la lista delante: lo que suena, y tocando se vuelve al aparato.
  Widget _barra() {
    final t = Theme.of(context);
    return Material(
      color: t.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() => _enLista = false),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
          child: Row(children: [
            IconButton.filled(tooltip: o.suena ? 'Pausa' : 'Escuchar', iconSize: 30, onPressed: _pausa, icon: Icon(o.suena ? Icons.pause : Icons.play_arrow)),
            const SizedBox(width: 8),
            Expanded(child: Text(_titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall)),
            const SizedBox(width: 8),
            Text('${duracion(o.va)} de ${duracion(o.dura)}', style: t.textTheme.bodySmall),
            const SizedBox(width: 4),
            const Icon(Icons.expand_less),
          ]),
        ),
      ),
    );
  }

  // ---- Los mandos ----

  /// Cambia lo que se oye y lo recuerda para la próxima vez.
  void _poner(ComoTocar c) {
    if (o.id == null) return;
    o.cambiar(c);
    _apuntar();
  }

  /// Al arrastrar cambia muchas veces por segundo: se guarda al soltar.
  void _apuntar() {
    if (o.id case final id?) a.ponerComoTocar(id, o.como);
  }

  List<Elemento> get _visibles => [
        for (final e in _l ?? const <Elemento>[])
          if (widget.solo == null || a.partituraDe(e.id)?.clave == widget.solo!.clave) e,
      ];

  /// Sin los vídeos: esos se ven, no se oyen uno detrás de otro.
  List<Elemento> get _paraOir => [for (final e in _visibles) if (!esVideo(e.nombre)) e];

  /// Entre cuáles está: los de aquí o, si viene de otra carpeta, los de esa.
  List<Elemento> _listaDe(String? id) => [_paraOir, widget.lista, o.lista].firstWhere((l) => l.any((e) => e.id == id), orElse: () => _paraOir);

  /// La anterior o la siguiente de la lista.
  Elemento? _vecina(int s, {bool vuelta = false}) {
    if (a.alAzar && o.lista.isNotEmpty) return _ab.vecino(s);
    final l = _listaDe(o.id), i = l.indexWhere((e) => e.id == o.id);
    if (l.isEmpty) return null;
    final j = i + s;
    return j >= 0 && j < l.length ? l[j] : vuelta ? l[j % l.length] : null;
  }

  void _anterior() {
    // Como en todos: si ya ha empezado, primero vuelve al principio.
    final e = _vecina(-1);
    e == null || o.va > const Duration(seconds: 3) ? unawaited(o.ir(Duration.zero)) : unawaited(_tocar(e));
  }

  void _siguiente() {
    if (_vecina(1) case final e?) unawaited(_tocar(e));
  }

  void _saltar(int s) => unawaited(o.ir(o.va + Duration(seconds: s)));

  void _marcar() {
    final sin = o.como.a != null && o.como.b == null && (o.va - o.como.a!).abs() < Oidor.minTrozo;
    if (sin) return avisoCorto(Navigator.of(context), 'Deja que suene un poco más antes de marcar el final.');
    o.marcar();
    _apuntar();
  }

  Future<void> _irAMomento() async {
    final m = TextEditingController(text: duracion(o.va));
    final r = await dialogo<Duration>(
      context: context,
      builder: (d) {
        void vale() {
          final l = m.text.trim().split(RegExp('[:.,]')).map(int.tryParse).toList();
          if (l.isEmpty || l.length > 3 || l.contains(null)) return;
          Navigator.pop(d, Duration(seconds: l.fold(0, (s, x) => s * 60 + x!)));
        }

        return AlertDialog(
          title: const Text('Ir a un momento'),
          content: TextField(
            controller: m,
            autofocus: true,
            keyboardType: TextInputType.datetime,
            decoration: InputDecoration(labelText: 'Minutos y segundos', helperText: 'Dura ${duracion(o.dura)}. Por ejemplo, 1:25'),
            onTap: () => m.selection = TextSelection(baseOffset: 0, extentOffset: m.text.length),
            onSubmitted: (_) => vale(),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
            FilledButton(onPressed: vale, child: const Text('Ir')),
          ],
        );
      },
    );
    if (r != null && mounted) await o.ir(r);
  }

  /// Un archivo nuevo con lo que se oye. El original se queda como está.
  Future<void> _guardarAsi() async {
    final e = _este, c = o.como, nav = Navigator.of(context), ruta = o.ruta;
    if (e == null || ruta == null) return;
    final ef = a.efectos;
    if (!c.cambiado && !c.repiteTrozo && o.partes.isEmpty && !ef.hay) return avisoCorto(nav, 'Cambia antes el tono, la velocidad o el sonido, o marca un trozo.');
    if (a.grabaciones == null && !await elegirCarpetaGrabaciones(nav, _ab)) return;
    if (!mounted) return;
    final nombre = [
      partir(e.nombre).$1,
      if (c.semitonos != 0) 'tono ${_Mando.tono.corto(c)}',
      if (c.velocidad != 1) 'velocidad ${(c.velocidad * 100).round()}',
      if (c.partes.isNotEmpty) 'mezcla',
      if (ef.hay) 'sonido cambiado',
      if (c.repiteTrozo) 'trozo',
    ].join(', ');
    final si = await dialogo<bool>(
      context: context,
      builder: (d) => ListenableBuilder(
        listenable: a,
        builder: (d, _) => AlertDialog(
          title: const Text('Guardar una copia así'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('«$nombre», en ${a.comoGrabar.texto}, en la carpeta «${a.grabaciones!.nombre}».'),
            const SizedBox(height: 8),
            Text('${ef.hay ? 'Lleva también lo que has cambiado en «Sonido». ' : ''}El archivo original se queda como está.'),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: () => unawaited(elegirCalidad(d, a, (x) => a.comoGrabar = x)), child: const Text('Cambiar el formato…')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Guardar')),
          ],
        ),
      ),
    );
    if (si != true || !mounted) return;
    try {
      final n = await convertirYGuardar(nav, _ab, ruta, nombre, a.comoGrabar, como: c, efectos: ef);
      if (n == null) return;
      if (a.partituraDe(e.id) case final r?) a.unirAudio(n.id, r);
      avisoCorto(nav, 'Guardada: ${n.nombre}');
      if (mounted) await _leer();
    } catch (x) {
      avisar(nav, 'No se ha podido guardar', x);
    }
  }

  void _mas() {
    final con = _este == null ? null : a.partituraDe(_este!.id);
    unawaited(masOpciones(context, _ab, sonido: [
      if (o.partes.isNotEmpty) (Icons.piano, 'Instrumentos…', _mezcla),
    ], tocar: [
      (Icons.schedule, 'Ir a un momento…', () => unawaited(_irAMomento())),
      (Icons.settings_backup_restore, 'Mandos y trozo, a lo normal', o.como.deFabrica ? null : () => _poner(const ComoTocar())),
    ], archivo: [
      (Icons.save_alt, 'Guardar una copia así…', () => unawaited(_guardarAsi())),
      (Icons.menu_book, con == null ? 'Unir a una partitura…' : 'Con «${nombreObra(con.nombre)}»…', _este == null ? null : () => unawaited(_hacer(_este!, 'unir'))),
      (Icons.tune, 'Aspecto del reproductor…', () => unawaited(opcionesReproductor(context, _ab))),
    ]));
  }

  void _mezcla() => unawaited(mezclaMidi(context, o, alSoltar: _apuntar));

  // ---- Las piezas ----

  bool get _hay => o.id != null;
  String get _titulo => _este == null ? 'Elige un audio de la lista' : partir(_este!.nombre).$1;

  Widget _redondo(IconData i, String x, VoidCallback? f, {double t = 46, bool fuerte = false}) {
    final c = Theme.of(context).colorScheme;
    return Tooltip(
      message: x,
      child: Material(
        shape: const CircleBorder(),
        elevation: f == null ? 0 : 2,
        color: fuerte ? c.primary : c.secondaryContainer,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: f,
          child: SizedBox(width: t, height: t, child: Icon(i, size: t * 0.55, color: (fuerte ? c.onPrimary : c.onSecondaryContainer).withValues(alpha: f == null ? 0.38 : 1))),
        ),
      ),
    );
  }

  VoidCallback? _si(VoidCallback f) => _hay ? f : null;
  void _pausa() => unawaited(o.pausa(o.suena));

  Widget _transporte({double t = 46}) => Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        _redondo(Icons.skip_previous, 'Anterior', _si(_anterior), t: t),
        _redondo(Icons.replay_10, '10 segundos atrás', _si(() => _saltar(-10)), t: t),
        _redondo(o.suena ? Icons.pause : Icons.play_arrow, o.suena ? 'Pausa' : 'Escuchar', _si(_pausa), t: t * 1.4, fuerte: true),
        _redondo(Icons.forward_10, '10 segundos adelante', _si(() => _saltar(10)), t: t),
        _redondo(Icons.skip_next, 'Siguiente', _vecina(1) == null ? null : _siguiente, t: t),
      ]);

  Widget _extras(bool conLista) {
    final c = Theme.of(context).colorScheme, k = o.como;
    Widget p(IconData i, String n, String ayuda, VoidCallback? f, [bool si = false]) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Tooltip(
              message: ayuda,
              child: Material(
                color: si ? c.secondaryContainer : c.surfaceContainerLow,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: si ? c.primary : c.outlineVariant)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: f,
                  child: SizedBox(
                    height: 44,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(children: [
                          Icon(i, size: 20, color: f == null ? c.onSurface.withValues(alpha: 0.38) : c.onSurface),
                          const SizedBox(width: 5),
                          Text(n, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: f == null ? c.onSurface.withValues(alpha: 0.38) : null)),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
    final con = _este == null ? null : a.partituraDe(_este!.id);
    return Row(children: [
      p(Icons.repeat_one, k.a == null ? 'A‑B' : k.b == null ? 'A‑…' : 'A‑B', k.a == null ? 'Marcar dónde empieza el trozo' : k.b == null ? 'Marcar dónde acaba el trozo' : 'Dejar de repetir el trozo', _si(_marcar), k.a != null),
      p(a.alFinal == AlFinal.uno ? Icons.repeat_one_on_outlined : Icons.repeat, 'Repetir', a.alFinal.nombre,
          () => a.alFinal = AlFinal.values[(a.alFinal.index + 1) % AlFinal.values.length], a.alFinal != AlFinal.parar),
      conLista
          ? p(Icons.queue_music, 'Lista', 'Ver la lista', () => setState(() => _enLista = true))
          : p(Icons.library_music_outlined, 'Partitura', 'Abrir su partitura', con == null ? null : () => unawaited(_hacer(_este!, 'partitura'))),
      if (o.partes.isNotEmpty) p(Icons.piano, 'Partes', 'Volumen de cada instrumento', _mezcla, k.partes.isNotEmpty),
      p(Icons.more_horiz, 'Más', 'Más opciones', _si(_mas), a.efectos.hay || o.apagaEn != null || o.apagaAlFinal),
    ]);
  }

  /// Un mando en forma de barra.
  Widget _barraMando(_Mando m, {bool baja = false}) {
    final t = Theme.of(context), c = t.colorScheme, k = o.como, pasado = m.pasado(k);
    final valor = Text(m.texto(k), style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: pasado ? const Color(0xffc25f00) : c.primary));
    final regla = _Arrastre(
      sitio: () => m.sitio(o.como),
      poner: _si2((x) => o.cambiar(m.desde(o.como, x))),
      soltar: _apuntar,
      etiqueta: m.nombre,
      valores: m.textos(k),
      mas: () => _poner(m.paso(o.como, 1)),
      menos: () => _poner(m.paso(o.como, -1)),
      child: CustomPaint(size: Size.infinite, painter: _Regla(m, m.sitio(k), pasado, c.primary, c.outlineVariant, c.onSurfaceVariant, _hay, baja)),
    );
    return Container(
      padding: baja ? const EdgeInsets.fromLTRB(8, 2, 8, 2) : const EdgeInsets.fromLTRB(10, 4, 10, 5),
      decoration: BoxDecoration(color: c.surfaceContainerLow, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.outlineVariant)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          height: baja ? 22 : 26,
          child: Row(children: [
            Expanded(child: Align(alignment: Alignment.centerLeft, child: FittedBox(fit: BoxFit.scaleDown, child: Text(m.nombre, style: t.textTheme.titleSmall)))),
            Expanded(flex: 2, child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: valor))),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: Tooltip(
                  message: '${m.nombre}: volver a lo normal',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: _hay && !m.esNormal(k) ? () => _poner(m.normal(o.como)) : null,
                    child: Opacity(
                      opacity: _hay && !m.esNormal(k) ? 1 : 0.38,
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(children: [Icon(Icons.settings_backup_restore, size: 20, color: c.onSurfaceVariant), const SizedBox(width: 3), Text('Normal', style: t.textTheme.labelMedium)])),
                    ),
                  ),
                ),
              ),
            ),
          ]),
        ),
        SizedBox(
          height: baja ? 34 : 42,
          child: Row(children: [
            _redondo(Icons.remove, '${m.nombre}: menos', _si(() => _poner(m.paso(o.como, -1))), t: baja ? 32 : 40),
            const SizedBox(width: 6),
            Expanded(child: regla),
            const SizedBox(width: 6),
            _redondo(Icons.add, '${m.nombre}: más', _si(() => _poner(m.paso(o.como, 1))), t: baja ? 32 : 40),
          ]),
        ),
      ]),
    );
  }

  void Function(double)? _si2(void Function(double) f) => _hay ? f : null;

  Widget _barras(bool bajas) => Column(mainAxisSize: MainAxisSize.min, children: [
        for (final (i, m) in _Mando.values.indexed) ...[if (i > 0) SizedBox(height: bajas ? 4 : 6), _barraMando(m, baja: bajas)],
      ]);

  /// Los tres mandos en forma de rueda.
  Widget _ruedas() {
    Widget paso(IconData i, String x, VoidCallback f) => Tooltip(
          message: x,
          child: InkResponse(
            onTap: _si(f),
            radius: 24,
            child: Container(
              width: 36,
              height: 36,
              decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xff5b656f), Color(0xff2b3238)])),
              child: Icon(i, size: 22, color: Colors.white),
            ),
          ),
        );
    return Row(children: [
      for (final m in _Mando.values)
        Expanded(
          child: Column(children: [
            SizedBox(
                height: 18,
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(m.nombre.toUpperCase(), style: const TextStyle(color: Color(0xffe8edf2), fontWeight: FontWeight.w700, fontSize: 13, letterSpacing: 0.6)))),
            Expanded(
              child: _Arrastre(
                rueda: true,
                sitio: () => m.sitio(o.como),
                poner: _si2((x) => o.cambiar(m.desde(o.como, x))),
                soltar: _apuntar,
                normal: () => _poner(m.normal(o.como)),
                etiqueta: m.nombre,
                valores: m.textos(o.como),
                mas: () => _poner(m.paso(o.como, 1)),
                menos: () => _poner(m.paso(o.como, -1)),
                child: CustomPaint(size: Size.infinite, painter: _Rueda(m, m.sitio(o.como), m.pasado(o.como))),
              ),
            ),
            SizedBox(
              height: 38,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  paso(Icons.remove, '${m.nombre}: menos', () => _poner(m.paso(o.como, -1))),
                  SizedBox(
                      width: 58,
                      child: Center(
                          child: FittedBox(
                              child: Text(m.corto(o.como), style: TextStyle(color: m.pasado(o.como) ? const Color(0xffffa04a) : Colors.white, fontSize: 17, fontWeight: FontWeight.w800))))),
                  paso(Icons.add, '${m.nombre}: más', () => _poner(m.paso(o.como, 1))),
                ]),
              ),
            ),
          ]),
        ),
    ]);
  }

  Widget _onda({required Color tocada, required Color resto, required Color zona, required Color marca}) => _Onda(
        o,
        o.id == null ? const [] : a.marcadores(o.id!),
        tocada: tocada,
        resto: resto,
        zona: zona,
        marca: marca,
        soltar: _apuntar,
      );
  Widget get _ondaLcd => _onda(tocada: Lcd.tinta, resto: Lcd.tinta.withValues(alpha: 0.38), zona: Lcd.tinta.withValues(alpha: 0.13), marca: Lcd.tinta);

  String get _trozo => switch (o.como) {
        ComoTocar(:final a?, :final b?) => 'Repite de ${duracion(a)} a ${duracion(b)}',
        ComoTocar(:final a?) => 'Desde ${duracion(a)}: marca el final',
        _ => '',
      };

  Widget _pantalla() {
    final k = o.como;
    // Encoge entero con la caja: la letra grande del sistema no debe cortarlo.
    Text t(String x) => Text(x, maxLines: 1, textScaler: TextScaler.noScaling, style: const TextStyle(color: Lcd.tinta, fontSize: 13, fontWeight: FontWeight.w700));
    return Lcd(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(_titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Lcd.tinta, fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Expanded(flex: 5, child: _ondaLcd),
        const SizedBox(height: 5),
        Expanded(
          flex: 3,
          child: Row(children: [
            Expanded(
                flex: 3,
                child: FittedBox(alignment: Alignment.centerLeft, child: Segmentos(duracion(o.va), alto: 40, cifras: math.max(4, duracion(o.dura).length)))),
            const SizedBox(width: 10),
            Expanded(
              flex: 5,
              child: FittedBox(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: 214,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    t('TONO ${_Mando.tono.corto(k)} · VELOCIDAD ${_Mando.velocidad.texto(k)}'),
                    t(_trozo.isEmpty ? 'SIN TROZO MARCADO' : _trozo.toUpperCase()),
                    t('DURA ${duracion(o.dura)}${o.ligero ? ' · SONIDO LIGERO' : ''}'),
                  ]),
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _tarjetaOnda() => Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16), gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xff17324f), Color(0xff0b1a2b)])),
        child: Column(children: [
          Row(children: [
            const Dibujo('audio', tamano: 26),
            const SizedBox(width: 8),
            Expanded(child: Text(_titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700))),
            if (o.ligero) const Text('Sonido ligero', style: TextStyle(color: Color(0xffa9c1da), fontSize: 12)),
          ]),
          const SizedBox(height: 4),
          Expanded(child: _onda(tocada: _ambar, resto: const Color(0xff5f86ad), zona: const Color(0x3364b5f6), marca: const Color(0xff1e88e5))),
          const SizedBox(height: 4),
          Row(children: [
            Text(duracion(o.va), style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
            Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: FittedBox(fit: BoxFit.scaleDown, child: Text(_trozo.isEmpty ? ' ' : _trozo, style: const TextStyle(color: Color(0xffa9c1da), fontSize: 13))))),
            Text(duracion(o.dura), style: const TextStyle(color: Color(0xffa9c1da), fontSize: 16)),
          ]),
        ]),
      );

  Widget _teclas() {
    Widget t(IconData i, String n, String ayuda, VoidCallback? f, {bool hundida = false}) => Expanded(
          child: Padding(
            padding: EdgeInsets.fromLTRB(2, hundida ? 4 : 0, 2, hundida ? 0 : 4),
            child: Tooltip(
              message: ayuda,
              child: GestureDetector(
                onTap: f,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(4), bottom: Radius.circular(9)),
                    gradient: LinearGradient(
                        begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: hundida ? const [Color(0xff9ba5ae), Color(0xffc3cad0)] : const [Color(0xfff4f6f8), Color(0xffaab3bb)]),
                    boxShadow: hundida ? null : const [BoxShadow(color: Colors.black54, offset: Offset(0, 3), blurRadius: 3)],
                  ),
                  child: Opacity(
                    opacity: f == null ? 0.45 : 1,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Flexible(child: FittedBox(child: Icon(i, color: hundida ? const Color(0xffb3261e) : const Color(0xff20262c), size: 26))),
                      FittedBox(fit: BoxFit.scaleDown, child: Text(n, textScaler: TextScaler.noScaling, style: const TextStyle(color: Color(0xff20262c), fontSize: 11, fontWeight: FontWeight.w700))),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        );
    // Siempre las mismas seis: ninguna cambia de sitio al sonar.
    return SizedBox(
      height: 60,
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        t(Icons.skip_previous, 'Anterior', 'Anterior', _si(_anterior)),
        t(Icons.fast_rewind, '10 s', '10 segundos atrás', _si(() => _saltar(-10))),
        t(Icons.play_arrow, 'Tocar', 'Escuchar', _si(() => o.suena ? null : _pausa()), hundida: o.suena),
        t(Icons.pause, 'Pausa', 'Pausa', _si(() => o.suena ? _pausa() : null), hundida: _hay && !o.suena && o.va > Duration.zero),
        t(Icons.fast_forward, '10 s', '10 segundos adelante', _si(() => _saltar(10))),
        t(Icons.skip_next, 'Siguiente', 'Siguiente', _vecina(1) == null ? null : _siguiente),
      ]),
    );
  }

  Widget _casete() {
    final k = o.como, ext = _este == null ? '' : partir(_este!.nombre).$2.replaceFirst('.', '').toUpperCase();
    return _Cinta(
      gira: o.suena,
      velocidad: k.velocidad,
      va: o.dura > Duration.zero ? o.va.inMilliseconds / o.dura.inMilliseconds : 0,
      titulo: _titulo,
      izq: k.cambiado ? '${_Mando.velocidad.texto(k)}   ${k.textoTono}' : 'Como el original',
      der: _hay ? '$ext · ${duracion(o.dura)}' : '',
    );
  }

  Widget _tira() => SizedBox(
        height: 58,
        child: Lcd(
          child: Row(children: [
            SizedBox(width: 74, child: FittedBox(child: Segmentos(duracion(o.va), alto: 34, cifras: math.max(4, duracion(o.dura).length)))),
            const SizedBox(width: 10),
            Expanded(child: _ondaLcd),
            const SizedBox(width: 8),
            Text(duracion(o.dura), textScaler: TextScaler.noScaling, style: const TextStyle(color: Lcd.tinta, fontWeight: FontWeight.w800, fontSize: 15)),
          ]),
        ),
      );

  Widget _caja(Widget w) => Carcasa(material: Material3D.metal, titulo: 'Reproductor', luces: [(const Color(0xff22c55e), o.suena), (const Color(0xfff0a000), o.como.repiteTrozo)], child: w);

  /// El aparato, que ocupa lo que haya, y lo que va debajo.
  (Widget, List<Widget>) _partes(bool conLista, bool bajas, bool tumbado) => switch (a.aspectoReproductor) {
        AspectoReproductor.aparato => tumbado
            ? (_caja(_pantalla()), [Expanded(child: Carcasa(material: Material3D.metal, titulo: 'Mandos', child: _ruedas())), const SizedBox(height: 6), _transporte(t: 38), const SizedBox(height: 6), _extras(conLista)])
            : (
                _caja(Column(children: [Expanded(flex: 11, child: _pantalla()), const SizedBox(height: 8), Expanded(flex: 10, child: _ruedas())])),
                [_transporte(t: bajas ? 40 : 46), const SizedBox(height: 8), _extras(conLista)]
              ),
        AspectoReproductor.ondas => (_tarjetaOnda(), [_transporte(t: bajas ? 38 : 46), SizedBox(height: bajas ? 6 : 10), _barras(bajas), SizedBox(height: bajas ? 6 : 8), _extras(conLista)]),
        AspectoReproductor.casete => (
            _caja(Column(children: [Expanded(child: _casete()), const SizedBox(height: 6), _tira(), const SizedBox(height: 6), _teclas()])),
            [_barras(bajas), SizedBox(height: bajas ? 6 : 8), _extras(conLista)]
          ),
      };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([a, o]),
        builder: (context, _) => LayoutBuilder(builder: (context, z) {
          final w = z.maxWidth, h = z.maxHeight;
          Widget columna(Widget a, List<Widget> b) => Column(children: [Expanded(child: a), const SizedBox(height: 8), ...b]);
          if (math.min(w, h) < 560) {
            if (_enLista) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                child: Column(children: [Expanded(child: _listado(solo: true)), if (_hay) _barra()]),
              );
            }
            final tumbado = w > h, bajas = h < (tumbado ? 340 : 560);
            final (a1, b1) = _partes(true, bajas, tumbado);
            const borde = EdgeInsets.fromLTRB(12, 4, 12, 8);
            if (!tumbado) return Padding(padding: borde, child: columna(a1, b1));
            final llena = b1.first is Expanded;
            return Padding(
              padding: borde,
              child: Row(children: [
                Expanded(flex: 11, child: a1),
                const SizedBox(width: 12),
                Expanded(
                    flex: 10,
                    child: llena ? Column(children: b1) : Center(child: FittedBox(fit: BoxFit.scaleDown, child: SizedBox(width: math.max(320, (w - 36) * 10 / 21), child: Column(mainAxisSize: MainAxisSize.min, children: b1))))),
              ]),
            );
          }
          final (a1, b1) = _partes(false, false, false);
          if (w > h) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: Row(children: [
                SizedBox(width: (w * 0.28).clamp(260, 380), child: _listado()),
                const SizedBox(width: 14),
                Expanded(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 780), child: columna(a1, b1)))),
              ]),
            );
          }
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
            child: Column(children: [Expanded(flex: 7, child: a1), const SizedBox(height: 10), ...b1, const SizedBox(height: 12), Expanded(flex: 4, child: _listado())]),
          );
        }),
      );
}

// ---- Lo que se toca con el dedo ----------------------------------------------

/// Arrastrar una barra o una rueda. La rueda sube hacia arriba y hacia la derecha; con dos toques, vuelve a lo normal.
class _Arrastre extends StatefulWidget {
  const _Arrastre({required this.sitio, required this.poner, required this.soltar, required this.child, required this.etiqueta, required this.valores, required this.mas, required this.menos, this.rueda = false, this.normal});
  final double Function() sitio;
  final void Function(double)? poner;
  final VoidCallback soltar, mas, menos;
  final VoidCallback? normal;
  final bool rueda;
  final String etiqueta;

  /// Lo que pone, y lo que pondría con uno más y con uno menos.
  final (String, String, String) valores;
  final Widget child;

  @override
  State<_Arrastre> createState() => _ArrastreState();
}

class _ArrastreState extends State<_Arrastre> {
  double _x = 0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, z) {
        final f = widget.poner, util = z.maxWidth - 2 * _Regla.margen;
        void barra(Offset p) => f?.call(_x = (p.dx - _Regla.margen) / util);
        return Semantics(
          slider: true,
          enabled: f != null,
          label: widget.etiqueta,
          value: widget.valores.$1,
          increasedValue: f == null ? null : widget.valores.$2,
          decreasedValue: f == null ? null : widget.valores.$3,
          onIncrease: f == null ? null : widget.mas,
          onDecrease: f == null ? null : widget.menos,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: f == null || widget.rueda ? null : (d) => barra(d.localPosition),
            onTapUp: f == null || widget.rueda ? null : (_) => widget.soltar(),
            onDoubleTap: f == null ? null : widget.normal,
            onPanStart: f == null ? null : (d) => widget.rueda ? _x = widget.sitio() : barra(d.localPosition),
            onPanUpdate: f == null
                ? null
                : (d) {
                    if (!widget.rueda) return barra(d.localPosition);
                    _x = (_x + (d.delta.dx - d.delta.dy) / 260).clamp(0.0, 1.0);
                    f(_x);
                  },
            onPanEnd: f == null ? null : (_) => widget.soltar(),
            child: widget.child,
          ),
        );
      });
}

/// El dibujo del sonido. Tocando se va a ese punto; las marcas A y B se arrastran.
class _Onda extends StatefulWidget {
  const _Onda(this.o, this.marcas, {required this.tocada, required this.resto, required this.zona, required this.marca, required this.soltar});
  final Oidor o;
  final List<Marcador> marcas;
  final Color tocada, resto, zona, marca;
  final VoidCallback soltar;

  @override
  State<_Onda> createState() => _OndaState();
}

class _OndaState extends State<_Onda> {
  /// Lo que se arrastra: la marca A, la B o por dónde va (null).
  bool? _marca;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, z) {
        final o = widget.o, d = o.dura.inMilliseconds, hay = o.id != null && d > 0;
        double parte(Duration? x) => x == null ? -1 : x.inMilliseconds / math.max(1, d);
        Duration en(double x) => Duration(milliseconds: (x / z.maxWidth * d).round().clamp(0, d));
        void mover(double x) => _marca == null ? unawaited(o.ir(en(x))) : o.moverMarca(_marca!, en(x));
        void coger(double x) {
          final lejos = [for (final m in [o.como.a, o.como.b]) m == null ? double.infinity : (parte(m) * z.maxWidth - x).abs()];
          _marca = math.min(lejos[0], lejos[1]) > 20 ? null : lejos[0] <= lejos[1];
        }

        return Semantics(
          slider: true,
          label: 'Por dónde va',
          value: duracion(o.va),
          increasedValue: hay ? duracion(o.va + const Duration(seconds: 5)) : null,
          decreasedValue: hay ? duracion(o.va < const Duration(seconds: 5) ? Duration.zero : o.va - const Duration(seconds: 5)) : null,
          onIncrease: hay ? () => unawaited(o.ir(o.va + const Duration(seconds: 5))) : null,
          onDecrease: hay ? () => unawaited(o.ir(o.va - const Duration(seconds: 5))) : null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: hay ? (e) => unawaited(o.ir(en(e.localPosition.dx))) : null,
            onHorizontalDragDown: hay ? (e) => coger(e.localPosition.dx) : null,
            onHorizontalDragUpdate: hay ? (e) => mover(e.localPosition.dx) : null,
            onHorizontalDragEnd: hay ? (_) => widget.soltar() : null,
            child: CustomPaint(size: Size.infinite, painter: _PintaOnda([for (final m in widget.marcas) parte(m.en)], o.onda, parte(o.va), parte(o.como.a), parte(o.como.b), widget.tocada, widget.resto, widget.zona, widget.marca)),
          ),
        );
      });
}

// ---- Los dibujos -------------------------------------------------------------

TextPainter _letras(String t, double tam, Color c, {String? fuente, FontWeight peso = FontWeight.w700, double ancho = double.infinity}) => TextPainter(
    text: TextSpan(text: t, style: TextStyle(fontSize: tam, color: c, fontFamily: fuente ?? 'Roboto', fontWeight: peso)), textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '…')
  ..layout(maxWidth: ancho);

class _PintaOnda extends CustomPainter {
  _PintaOnda(this.marcas, this.onda, this.va, this.a, this.b, this.tocada, this.resto, this.zona, this.marca);
  final List<double> marcas, onda;
  final double va, a, b;
  final Color tocada, resto, zona, marca;

  @override
  void paint(Canvas k, Size z) {
    // Con muy poco alto (el casete en un móvil), las letras se quedan dentro.
    final cab = z.height > 46 ? 15.0 : 0.0, h = z.height - cab, m = cab + h / 2, w = z.width;
    if (w < 8 || h < 4) return;
    if (a >= 0 && b >= 0) k.drawRect(Rect.fromLTRB(a * w, cab, b * w, z.height), Paint()..color = zona);
    final paso = w > 700 ? 5.0 : 4.0, n = (w / paso).floor(), pt = Paint()..color = tocada, pr = Paint()..color = resto;
    for (var i = 0; i < n; i++) {
      var e = 0.0;
      final de = i * onda.length ~/ n, hasta = math.max(de + 1, (i + 1) * onda.length ~/ n);
      for (var j = de; j < hasta && j < onda.length; j++) {
        e = math.max(e, onda[j]);
      }
      // Mientras se prepara, una línea de puntos.
      final alto = math.max(1.0, math.min(1.0, e) * h * 0.47), x = i * paso;
      k.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(x, m - alto, x + paso * 0.62, m + alto), const Radius.circular(1)), x / w < va ? pt : pr);
    }
    // Los marcadores, una banderita arriba.
    for (final p in marcas) {
      final x = p * w;
      k.drawLine(Offset(x, 0), Offset(x, z.height), Paint()..color = marca.withValues(alpha: 0.55)..strokeWidth = 1);
      k.drawPath(Path()..addPolygon([Offset(x, 0), Offset(x + 8, 4), Offset(x, 8)], true), Paint()..color = const Color(0xffe07a00));
    }
    for (final (n, p) in [('A', a), ('B', b)]) {
      if (p < 0) continue;
      final x = p * w, cx = x.clamp(9.0, w - 9);
      k.drawLine(Offset(x, cab), Offset(x, z.height), Paint()..color = marca..strokeWidth = 2);
      k.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx, 8), width: 18, height: 16), const Radius.circular(4)), Paint()..color = marca);
      final t = _letras(n, 12, Colors.white, peso: FontWeight.w800);
      t.paint(k, Offset(cx - t.width / 2, 8 - t.height / 2));
    }
    if (va >= 0) k.drawLine(Offset(va * w, cab), Offset(va * w, z.height), Paint()..color = const Color(0xffe53935)..strokeWidth = 2.5);
  }

  @override
  bool shouldRepaint(_PintaOnda o) => !listEquals(o.marcas, marcas) || o.va != va || o.a != a || o.b != b || !identical(o.onda, onda) || o.tocada != tocada;
}

class _Regla extends CustomPainter {
  _Regla(this.m, this.v, this.pasado, this.color, this.base, this.letra, this.viva, this.baja);
  final _Mando m;
  final double v;
  final bool pasado, viva, baja;
  final Color color, base, letra;
  static const margen = 12.0;

  @override
  void paint(Canvas k, Size z) {
    final y = baja ? z.height / 2 : 15.0;
    double en(double x) => margen + x * (z.width - 2 * margen);
    void raya(double a, double b, Color c, double g) => k.drawLine(Offset(en(a), y), Offset(en(b), y), Paint()..color = c..strokeWidth = g..strokeCap = StrokeCap.round);
    raya(0, 1, base, 5);
    if (m == _Mando.volumen) raya(0.5, 1, const Color(0x55ff8f1f), 5);
    final c = viva ? color : letra.withValues(alpha: 0.38);
    raya(math.min(m.centro, v), pasado ? 0.5 : math.max(m.centro, v), c, 6);
    if (pasado) raya(0.5, v, _naranja, 6);
    k.drawLine(Offset(en(0.5), y - 9), Offset(en(0.5), y + 9), Paint()..color = letra..strokeWidth = 1.6);
    k.drawCircle(Offset(en(v), y), 10, Paint()..color = pasado ? _naranja : c);
    if (baja) return;
    for (final (s, x) in [(m.izq, 0.0), (m.medio, 0.5), (m.der, 1.0)]) {
      final t = _letras(s, 11, letra, peso: FontWeight.w600);
      t.paint(k, Offset((en(x) - t.width / 2).clamp(0, math.max(0, z.width - t.width)), 27));
    }
  }

  @override
  bool shouldRepaint(_Regla o) => o.v != v || o.color != color || o.viva != viva || o.pasado != pasado || o.baja != baja || o.letra != letra;
}

class _Rueda extends CustomPainter {
  _Rueda(this.m, this.v, this.pasada);
  final _Mando m;
  final double v;
  final bool pasada;

  @override
  void paint(Canvas k, Size z) {
    final c = Offset(z.width / 2, z.height * 0.54), r = math.min(z.width * 0.36, z.height * 0.34);
    if (r < 6) return;
    double g(double x) => math.pi * 0.75 + x * math.pi * 1.5;
    Offset en(double x, double q) => c + Offset(math.cos(g(x)), math.sin(g(x))) * q;
    final arco = Rect.fromCircle(center: c, radius: r * 1.2);
    void tramo(double a, double b, Color x, [StrokeCap f = StrokeCap.round]) => k.drawArc(
        arco, g(a), (b - a) * math.pi * 1.5, false, Paint()..style = PaintingStyle.stroke..strokeWidth = r * 0.1..strokeCap = f..color = x);
    tramo(0, 1, const Color(0xff11161b), StrokeCap.butt);
    if (m == _Mando.volumen) {
      tramo(0, math.min(v, 0.5), const Color(0xff39c46b));
      if (pasada) tramo(0.5, v, _naranja);
    } else {
      tramo(math.min(0.5, v), math.max(0.5, v), const Color(0xff39a0ff));
    }
    for (final (n, x) in [(m.izq, 0.0), (m.medio, 0.5), (m.der, 1.0)]) {
      final t = _letras(n, math.max(9, r * 0.27), const Color(0xffe8edf2)), p = en(x, r * 1.52);
      t.paint(k, Offset((p.dx - t.width / 2).clamp(0, math.max(0, z.width - t.width)), p.dy - t.height / 2));
    }
    k.drawCircle(c + Offset(0, r * 0.12), r * 1.02, Paint()..color = Colors.black54..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.1));
    final todo = Rect.fromCircle(center: c, radius: r);
    k.drawCircle(c, r, Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xff59636d), Color(0xff14181c)]).createShader(todo));
    for (var i = 0; i < 28; i++) {
      final a = g(v) + i / 28 * math.pi * 2, u = Offset(math.cos(a), math.sin(a));
      k.drawLine(c + u * r * 0.86, c + u * r * 0.98, Paint()..color = Colors.black45..strokeWidth = r * 0.05);
    }
    k.drawCircle(c, r * 0.8, Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xff3a424a), Color(0xff1f252a)]).createShader(todo));
    k.drawLine(en(v, r * 0.35), en(v, r * 0.76), Paint()..color = _ambar..strokeWidth = r * 0.12..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_Rueda o) => o.v != v || o.pasada != pasada;
}

/// La cinta: las bobinas giran mientras suena, más despacio o más deprisa, y la cinta pasa de una a otra.
class _Cinta extends StatefulWidget {
  const _Cinta({required this.gira, required this.velocidad, required this.va, required this.titulo, required this.izq, required this.der});
  final bool gira;
  final double velocidad, va;
  final String titulo, izq, der;

  @override
  State<_Cinta> createState() => _CintaState();
}

class _CintaState extends State<_Cinta> with SingleTickerProviderStateMixin {
  late final _c = AnimationController.unbounded(vsync: this);

  void _poner() {
    _c.stop();
    // Una vuelta de las seis púas cada segundo y medio, más o menos lo de una pletina.
    if (widget.gira) unawaited(_c.repeat(min: 0, max: 1, period: Duration(milliseconds: (3000 / widget.velocidad).round())));
  }

  @override
  void initState() {
    super.initState();
    _poner();
  }

  @override
  void didUpdateWidget(_Cinta v) {
    super.didUpdateWidget(v);
    if (v.gira != widget.gira || v.velocidad != widget.velocidad) _poner();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: Semantics(label: widget.titulo, child: CustomPaint(size: Size.infinite, painter: _PintaCinta(_c, widget.va, widget.titulo, widget.izq, widget.der))));
}

class _PintaCinta extends CustomPainter {
  _PintaCinta(this.c, this.va, this.titulo, this.izq, this.der) : super(repaint: c);
  final Animation<double> c;
  final double va;
  final String titulo, izq, der;

  @override
  void paint(Canvas k, Size z) {
    final w = math.min(z.width, z.height * 1.56), h = w / 1.56;
    k.translate((z.width - w) / 2, (z.height - h) / 2);
    k.scale(w / 340);
    RRect r(double a, double b, double c, double d, double q) => RRect.fromLTRBR(a, b, c, d, Radius.circular(q));
    k.drawRRect(r(3, 5, 339, 217, 12), Paint()..color = Colors.black38..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
    k.drawRRect(r(0, 0, 340, 214, 12),
        Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xff3c454e), Color(0xff20262c)]).createShader(const Rect.fromLTWH(0, 0, 340, 214)));
    for (final p in const [Offset(12, 12), Offset(328, 12), Offset(12, 202), Offset(328, 202)]) {
      k.drawCircle(p, 4.5, Paint()..color = const Color(0xff9aa4ad));
      k.drawLine(p - const Offset(3, 2), p + const Offset(3, 2), Paint()..color = const Color(0xff39414a)..strokeWidth = 1.3);
    }
    k.drawRRect(r(24, 16, 316, 160, 8), Paint()..color = const Color(0xfffbf4e2));
    k.drawRect(const Rect.fromLTRB(24, 70, 316, 84), Paint()..color = const Color(0xffe2574c));
    k.drawRect(const Rect.fromLTRB(24, 84, 316, 98), Paint()..color = _ambar);
    k.drawRect(const Rect.fromLTRB(24, 98, 316, 112), Paint()..color = const Color(0xff0f8f86));
    k.drawLine(const Offset(58, 58), const Offset(306, 58), Paint()..color = const Color(0xffb9ad92));
    _letras('A', 24, const Color(0xffc0392b)).paint(k, const Offset(34, 28));
    final t = _letras(titulo, 23, const Color(0xff1c2a5e), fuente: 'TA mano', ancho: 246);
    t.paint(k, Offset(62, 57 - t.height));
    final d = _letras(der, 13, const Color(0xff5b5342));
    d.paint(k, Offset(306 - d.width, 136));
    _letras(izq, 13, const Color(0xff5b5342), ancho: 264 - d.width).paint(k, const Offset(34, 136));
    k.drawRRect(r(66, 66, 274, 130, 32), Paint()..color = const Color(0xff161b20));
    k.save();
    k.clipRRect(r(126, 74, 214, 122, 5));
    k.drawColor(const Color(0xff4a3a30), BlendMode.src);
    // La que se vacía y la que se llena: juntas, siempre la misma cinta.
    double radio(double llena) => math.sqrt(30 * 30 + llena * (60 * 60 - 30 * 30));
    k.drawCircle(const Offset(98, 98), radio(1 - va), Paint()..color = const Color(0xff241a15));
    k.drawCircle(const Offset(242, 98), radio(va), Paint()..color = const Color(0xff241a15));
    k.restore();
    for (final x in const [98.0, 242.0]) {
      final o = Offset(x, 98);
      k.drawCircle(o, 25, Paint()..color = const Color(0xfff3f5f7));
      k.drawCircle(o, 16, Paint()..color = const Color(0xff161b20));
      for (var i = 0; i < 6; i++) {
        final a = -c.value * 2 * math.pi + x + i * math.pi / 3, u = Offset(math.cos(a), math.sin(a));
        k.drawLine(o + u * 10, o + u * 19, Paint()..color = const Color(0xfff3f5f7)..strokeWidth = 5);
      }
    }
    k.drawPath(Path()..addPolygon(const [Offset(70, 214), Offset(82, 170), Offset(258, 170), Offset(270, 214)], true), Paint()..color = const Color(0xff2b333a));
    for (final x in const [104.0, 140.0, 200.0, 236.0]) {
      k.drawCircle(Offset(x, 196), 7, Paint()..color = const Color(0xff0d1013));
    }
  }

  @override
  bool shouldRepaint(_PintaCinta o) => o.va != va || o.titulo != titulo || o.izq != izq || o.der != der;
}
