import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'abridor.dart';
import 'afinacion.dart';
import 'aparatos.dart';
import 'ajustes.dart';
import 'archivos.dart' show coincide;
import 'dibujo.dart';
import 'esfera.dart';
import 'instrumentos.dart';
import 'panel_metronomo.dart';
import 'sonido.dart';

part 'instrumentos_ui.dart';

enum Util {
  metronomo('Metrónomo', Icons.av_timer),
  afinador('Afinador', Icons.speed),
  notas('Notas', Icons.piano),
  decibelios('Decibelios', Icons.graphic_eq);

  const Util(this.nombre, this.icono);
  final String nombre;
  final IconData icono;
}

/// Metrónomo, afinador, notas de referencia y medidor de decibelios.
class PantallaMusica extends StatefulWidget {
  const PantallaMusica({super.key, required this.abridor, this.inicial = Util.metronomo});
  final Abridor abridor;
  final Util inicial;

  @override
  State<PantallaMusica> createState() => _PantallaMusicaState();
}

class _PantallaMusicaState extends State<PantallaMusica> {
  late Util _util = widget.inicial;

  /// El afinador ocupa toda la pantalla. La clave conserva el micrófono al cambiar.
  bool _entera = false;
  final _claveAfinador = GlobalKey();

  void _ponerEntera(bool si) {
    unawaited(SystemChrome.setEnabledSystemUIMode(si ? SystemUiMode.immersiveSticky : SystemUiMode.manual,
        overlays: si ? null : SystemUiOverlay.values));
    if (!si) unawaited(SystemChrome.setPreferredOrientations(const []));
    setState(() => _entera = si);
  }

  @override
  void initState() {
    super.initState();
    widget.abridor.mirando(true);
  }

  @override
  void dispose() {
    if (_entera) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: SystemUiOverlay.values));
      unawaited(SystemChrome.setPreferredOrientations(const []));
    }
    widget.abridor.mirando(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.abridor;
    final afinador = _Afinador(a.ajustes, key: _claveAfinador, entera: _entera, alCambiar: _ponerEntera);
    if (_entera) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (salio, _) {
          if (!salio) _ponerEntera(false);
        },
        child: Scaffold(backgroundColor: Colors.black, body: SafeArea(child: afinador)),
      );
    }
    return LayoutBuilder(builder: (context, c) {
      // Con poca altura, los botones van a un lado.
      final alLado = c.maxHeight < 560 && c.maxWidth > c.maxHeight;
      final cuerpo = LayoutBuilder(
        builder: (context, c) => SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: math.max(0, c.maxHeight - 24), minWidth: double.infinity),
            child: Center(
              child: switch (_util) {
                Util.metronomo => PanelMetronomo(a.metronomo, columnas: c.maxWidth >= 660 ? 2 : 1, aparato: a.ajustes.musica.aparatos),
                Util.afinador => afinador,
                Util.notas => _Notas(a.ajustes, key: const ValueKey('notas')),
                Util.decibelios => _Decibelios(a.ajustes, key: const ValueKey('decibelios')),
              },
            ),
          ),
        ),
      );
      return Scaffold(
        appBar: AppBar(title: Text(_util.nombre), toolbarHeight: alLado ? 44 : null, actions: [
          IconButton(
            tooltip: a.ajustes.musica.aparatos ? 'Ver sencillo' : 'Ver como aparatos',
            icon: Icon(a.ajustes.musica.aparatos ? Icons.view_agenda_outlined : Icons.theater_comedy_outlined),
            onPressed: () => setState(() {
              a.ajustes.musica.aparatos = !a.ajustes.musica.aparatos;
              a.ajustes.musicaCambiada();
            }),
          ),
        ]),
        body: SafeArea(
          child: !alLado
              ? cuerpo
              : Row(children: [
                  NavigationRail(
                    selectedIndex: _util.index,
                    onDestinationSelected: (i) => setState(() => _util = Util.values[i]),
                    labelType: NavigationRailLabelType.none,
                    destinations: [
                      for (final u in Util.values)
                        NavigationRailDestination(icon: Tooltip(message: u.nombre, child: Icon(u.icono)), label: Text(u.nombre)),
                    ],
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: cuerpo),
                ]),
        ),
        bottomNavigationBar: alLado
            ? null
            : NavigationBar(
                selectedIndex: _util.index,
                onDestinationSelected: (i) => setState(() => _util = Util.values[i]),
                destinations: [for (final u in Util.values) NavigationDestination(icon: Icon(u.icono), label: u.nombre)],
              ),
      );
    });
  }
}

String numero(double x, [int decimales = 1]) => x.toStringAsFixed(decimales).replaceAll('.', ',');

// ---- Micrófono --------------------------------------------------------------

/// Escucha mientras se ve la pantalla, y deja el micrófono al esconderla.
mixin _Escucha<T extends StatefulWidget> on State<T> {
  Timer? _reloj;
  int hz = 0, _van = 0;
  Object? fallo;
  bool sinPermiso = false, _pidiendo = false, _fuera = false;
  AppLifecycleListener? _vida;

  /// Cada cuánto se mira y con cuántas muestras. [nuevas]: las que han llegado desde la última vez.
  Duration get cada;
  void empieza(int hz);
  void mirar(int nuevas);

  @override
  void initState() {
    super.initState();
    _vida = AppLifecycleListener(onHide: () {
      _callar();
      _dejar();
      alEsconder();
    }, onShow: () => sinPermiso ? null : unawaited(escuchar()));
    unawaited(escuchar());
  }

  /// Al esconder la app, la nota de referencia se ha callado.
  void alEsconder() {}
  bool _referenciando = false;

  /// Hace sonar una nota para afinar de oído, sin escuchar mientras. null la calla y vuelve a escuchar.
  void _referencia(Toca? n, AjustesMusica m, {bool seguir = true}) {
    if (n == null) {
      _callar();
      if (seguir) unawaited(escuchar());
      return;
    }
    _dejar();
    try {
      Sonido.actual.nota(si: true, hz: n.hz(m.la), timbre: m.timbreNota, volumen: m.volumenNota);
      _referenciando = true;
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No suena la nota: ${motivo(e)}')));
    }
  }

  void _callar() {
    if (_referenciando) Sonido.actual.nota(si: false, hz: 440, timbre: 0, volumen: 0);
    _referenciando = false;
  }

  void _dejar() {
    _reloj?.cancel();
    _reloj = null;
    if (hz > 0) Sonido.actual.noEscuchar();
    hz = 0;
  }

  Future<void> escuchar() async {
    if (_pidiendo || hz > 0) return;
    _pidiendo = true;
    try {
      final r = await Sonido.actual.escuchar();
      if (_fuera) {
        if (r != null) Sonido.actual.noEscuchar();
        return;
      }
      fallo = null;
      sinPermiso = r == null;
      if (r != null) {
        hz = r;
        empieza(r);
        _van = Sonido.actual.oido(1).$1;
        _reloj = Timer.periodic(cada, (_) {
          final van = Sonido.actual.oido(1).$1;
          if (van == _van) return;
          final n = van - _van;
          _van = van;
          if (mounted) mirar(n);
        });
      }
    } catch (e) {
      fallo = e;
    } finally {
      _pidiendo = false;
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    _fuera = true;
    _vida?.dispose();
    _callar();
    _dejar();
    super.dispose();
  }

  /// Lo que se enseña si no se puede escuchar. null si todo va bien.
  Widget? aviso() => !sinPermiso && fallo == null
      ? null
      : Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
                sinPermiso
                    ? 'Para oír tu instrumento hace falta permiso para usar el micrófono. No se graba nada.\n'
                        'Si no aparece la pregunta, dale el permiso en los ajustes de Android, en Aplicaciones › TotalAtril.'
                    : 'No se puede usar el micrófono: ${motivo(fallo!)}',
                textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: escuchar, child: const Text('Permitir el micrófono')),
          ]),
        );
}

// ---- La de referencia y nombres ---------------------------------------------

/// La nota en grande: en castellano con su índice, y en cifrado americano debajo.
class _NombreNota extends StatelessWidget {
  const _NombreNota(this.nota, this.indice, {this.color});
  final NotaMusical? nota;
  final IndiceAcustico indice;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme, n = nota;
    final sub = TextStyle(fontSize: 26, color: color, fontWeight: FontWeight.w400);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      FittedBox(
        child: Text.rich(
          TextSpan(children: [
            TextSpan(text: n?.castellano ?? '–'),
            if (n != null) TextSpan(text: ' ${n.indice(indice)}', style: sub),
          ]),
          style: t.displayLarge?.copyWith(color: color, fontWeight: FontWeight.w600, height: 1.1),
        ),
      ),
      Text(
          n == null
              ? ' '
              : '${n.cifrado}${n.octava}${n.alterada ? '   (${n.otroCastellano} · ${n.otroCifrado}${n.octava})' : ''}',
          style: t.titleMedium),
    ]);
  }
}

class _Referencia extends StatelessWidget {
  const _Referencia(this.ajustes);
  final Ajustes ajustes;

  void _poner(double la) {
    ajustes.musica.la = (la * 10).round() / 10;
    ajustes.musica.la = ajustes.musica.la.clamp(AjustesMusica.laMinimo, AjustesMusica.laMaximo);
    ajustes.musicaCambiada();
  }

  @override
  Widget build(BuildContext context) {
    final la = ajustes.musica.la;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton.filledTonal(
          tooltip: 'La más bajo', onPressed: () => _poner(la.ceilToDouble() - 1), icon: const Icon(Icons.remove)),
      PopupMenuButton<double>(
        tooltip: 'Elegir el La de referencia',
        onSelected: _poner,
        itemBuilder: (_) => [
          for (final (v, t) in const [
            (415.0, 'barroco'),
            (430.0, 'clásico'),
            (432.0, ''),
            (435.0, 'diapasón antiguo'),
            (440.0, 'normal'),
            (441.0, ''),
            (442.0, 'orquesta'),
            (443.0, ''),
            (444.0, ''),
            (466.0, 'coro antiguo'),
          ])
            PopupMenuItem(value: v, height: 40, child: Text('${v.round()} Hz${t.isEmpty ? '' : ' · $t'}')),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text('La = ${numero(la, la == la.roundToDouble() ? 0 : 1)} Hz', style: Theme.of(context).textTheme.titleMedium),
        ),
      ),
      IconButton.filledTonal(
          tooltip: 'La más alto', onPressed: () => _poner(la.floorToDouble() + 1), icon: const Icon(Icons.add)),
    ]);
  }
}

class _Indice extends StatelessWidget {
  const _Indice(this.ajustes);
  final Ajustes ajustes;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Índice acústico'),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 4, alignment: WrapAlignment.center, children: [
          for (final i in IndiceAcustico.values)
            ChoiceChip(
              label: Text(i.nombre),
              selected: ajustes.musica.indice == i,
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              onSelected: (_) {
                ajustes.musica.indice = i;
                ajustes.musicaCambiada();
              },
            ),
        ]),
      ]);
}

/// El instrumento elegido, con sus cuerdas o sus notas.
class _Cuerdas extends StatelessWidget {
  const _Cuerdas(this.ajustes, {required this.encendida, this.alTocar, this.alElegir});
  final Ajustes ajustes;
  final int? encendida;
  final void Function(Toca)? alTocar;

  /// Rodea al elegir: el afinador deja el micrófono mientras tanto.
  final Future<void> Function(Future<void> Function())? alElegir;

  @override
  Widget build(BuildContext context) {
    final m = ajustes.musica, l = m.actual;
    Future<void> elegir() => showDialog<void>(context: context, builder: (_) => _Elegir(ajustes));
    return Column(mainAxisSize: MainAxisSize.min, children: [
      OutlinedButton.icon(
          onPressed: () => unawaited(alElegir == null ? elegir() : alElegir!(elegir)),
          icon: const Icon(Icons.expand_more),
          label: Text(l?.nombre ?? 'Elegir instrumento', textAlign: TextAlign.center)),
      if (l != null) ...[
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 4, alignment: WrapAlignment.center, children: [
          for (final (i, c) in l.notas.indexed)
            ChoiceChip(
              label: Text([l.etiqueta(i), c.nota.castellano, '${c.nota.indice(m.indice)}'].where((x) => x.isNotEmpty).join(' ')),
              selected: encendida == i,
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              onSelected: alTocar == null ? (_) {} : (_) => alTocar!(c),
            ),
        ]),
        const SizedBox(height: 4),
        Text('Toca una para oírla y afinar de oído; otra vez, para callarla.',
            textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
      ],
    ]);
  }
}

// ---- Afinador ---------------------------------------------------------------

class _Afinador extends StatefulWidget {
  const _Afinador(this.ajustes, {super.key, required this.entera, required this.alCambiar});
  final Ajustes ajustes;
  final bool entera;
  final ValueChanged<bool> alCambiar;

  @override
  State<_Afinador> createState() => _AfinadorState();
}

class _AfinadorState extends State<_Afinador> with _Escucha {
  Oido? _oido;
  var _aguja = Aguja();
  double? _hz;

  @override
  Duration get cada => const Duration(milliseconds: 60);

  @override
  void empieza(int hz) {
    if (_oido?.hz != hz) _oido = Oido(hz);
    _aguja = Aguja();
    _hz = null;
  }

  @override
  void mirar(int nuevas) {
    final o = _oido!;
    final x = _aguja.poner(o.escuchar(Sonido.actual.oido(o.muestras).$2)?.hz);
    if (x != _hz) setState(() => _hz = x);
  }

  /// La nota del instrumento que suena de referencia.
  Toca? _suena, _ultima;
  void _oir(Toca? n) {
    setState(() {
      _suena = n == _suena ? null : n;
      _ultima = _suena ?? _ultima;
      _hz = null;
    });
    _referencia(_suena, widget.ajustes.musica);
  }

  @override
  void alEsconder() => _suena = null;

  /// La última que se ha oído, o la que toca ahora el usuario; si no, la 1ª cuerda o la tónica.
  Toca _porOir() {
    final a = widget.ajustes.musica, i = a.actual;
    if (_ultima case final u? when i?.notas.contains(u) ?? false) return u;
    if (i == null || i.notas.isEmpty) return const Toca(69);
    if (_hz case final f?) {
      if (i.cerca(f, a.la) case (final n, _)?) return i.notas[n];
    }
    return i.notas.where((n) => n.nombre == 'Tónica').firstOrNull ?? i.notas.last;
  }

  /// Las dos formas de afinar, siempre a la vista: una calla a la otra.
  Widget _modo(bool oscuro) => SegmentedButton<bool>(
        showSelectedIcon: false,
        style: oscuro
            ? SegmentedButton.styleFrom(
                foregroundColor: Colors.white70,
                selectedForegroundColor: Colors.black,
                selectedBackgroundColor: Colors.white,
                side: const BorderSide(color: Colors.white38))
            : null,
        segments: const [
          ButtonSegment(value: false, icon: Icon(Icons.mic), label: Text('Escuchar')),
          ButtonSegment(value: true, icon: Icon(Icons.volume_up), label: Text('Sonar')),
        ],
        selected: {_suena != null},
        onSelectionChanged: (x) => _oir(x.single ? _porOir() : null),
      );

  @override
  Widget build(BuildContext context) {
    if (aviso() case final w? when _suena == null) return w;
    final m = widget.ajustes.musica;
    return ListenableBuilder(
      listenable: widget.ajustes,
      builder: (context, _) {
        final f = _hz, suena = _suena;
        final cerca = f == null ? null : m.actual?.cerca(f, m.la);
        final suya = cerca == null ? null : m.actual!.notas[cerca.$1];
        // Una nota guardada con su altura exacta manda sobre la temperada.
        final r = f == null
            ? null
            : suya != null && suya.cents != 0
                ? (nota: suya.nota, cents: cerca!.$2)
                : notaDe(f, m.la);
        final cents = r?.cents ?? 0;
        // El La que habría que poner para que esta nota estuviera justa.
        final suLa = f == null ? null : f / r!.nota.hz(1);
        final escrita = r == null || m.transpositor == Transpositor.enDo ? null : NotaMusical(r.nota.midi + m.transpositor.semitonos);
        final pantalla = PantallaAfinador(
              llena: widget.entera,
              nota: suena?.nota ?? r?.nota,
              cents: r?.cents,
              margen: m.margen,
              vista: m.vista,
              indice: m.indice,
              pie: suena != null ? 'Suena a ${numero(suena.hz(m.la), 2)} Hz: iguálala de oído' : switch (zonaDe(r?.cents, m.margen)) {
                Zona.nada => 'Toca una nota',
                Zona.justa => suya != null && suya.cents != 0 ? 'Afinada, como la guardaste' : 'Afinada',
                _ => cents > 0 ? 'Está alta: bájala' : 'Está baja: súbela',
              },
            );
        final zona = zonaDe(r?.cents, m.margen), alta = cents > 0;
        final aparato = !m.aparatos
            ? pantalla
            : Carcasa(
                material: Material3D.metal,
                titulo: m.actual?.nombre ?? 'Afinador',
                luces: [
                  (const Color(0xffff4338), zona != Zona.nada && zona != Zona.justa && !alta),
                  (const Color(0xff2bff7a), zona == Zona.justa),
                  (const Color(0xff2bff7a), zona == Zona.justa),
                  (const Color(0xffff4338), zona != Zona.nada && zona != Zona.justa && alta),
                ],
                child: pantalla);
        if (widget.entera) return _completa(pantalla, suena == null ? cerca?.$1 : m.actual?.notas.indexOf(suena));
        // Con el móvil tumbado, la pantalla a un lado y lo demás al otro.
        final z = MediaQuery.sizeOf(context), tumbado = z.height < 560 && z.width > 640;
        final mandos = SizedBox(
          width: 620,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (!tumbado) ...[
              aparato,
              const SizedBox(height: 10),
            ],
            _modo(false),
            const SizedBox(height: 8),
            _Cuerdas(widget.ajustes, encendida: suena == null ? cerca?.$1 : m.actual?.notas.indexOf(suena), alTocar: _oir, alElegir: (f) async {
              if (_suena != null) _oir(null);
              _dejar();
              await f();
              if (mounted) await escuchar();
            }),
            const Divider(height: 24),
            Wrap(spacing: 16, runSpacing: 8, alignment: WrapAlignment.center, children: [
              SegmentedButton<VistaAfinador>(
                showSelectedIcon: false,
                segments: [for (final v in VistaAfinador.values) ButtonSegment(value: v, label: Text(v.nombre))],
                selected: {m.vista},
                onSelectionChanged: (v) {
                  m.vista = v.single;
                  widget.ajustes.musicaCambiada();
                },
              ),
              FilledButton.icon(
                  onPressed: () => widget.alCambiar(true), icon: const Icon(Icons.fullscreen), label: const Text('Pantalla completa')),
              SizedBox(
                width: 250,
                child: listaConTitulo<double>('Verde hasta', m.margen, const [
                  (1.0, '±1 cent (muy exacto)'),
                  (3.0, '±3 cents (normal)'),
                  (5.0, '±5 cents (fácil)'),
                ], (v) {
                  m.margen = v;
                  widget.ajustes.musicaCambiada();
                }),
              ),
            ]),
            const SizedBox(height: 4),
            Text(r == null ? ' ' : '${numero(f!, 2)} Hz. Con el La a ${numero(suLa!)} estaría justa.', textAlign: TextAlign.center),
            if (escrita != null) Text('En tu partitura se lee ${escrita.castellano} (${escrita.cifrado}).'),
            const Divider(height: 24),
            Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, alignment: WrapAlignment.center, children: [
              _Referencia(widget.ajustes),
              TextButton(
                onPressed: r == null || suLa! < AjustesMusica.laMinimo || suLa > AjustesMusica.laMaximo
                    ? null
                    : () {
                        m.la = (suLa * 10).round() / 10;
                        widget.ajustes.musicaCambiada();
                      },
                child: const Text('Usar lo que suena'),
              ),
            ]),
            const SizedBox(height: 8),
            SizedBox(
              width: 340,
              child: listaConTitulo<Transpositor>(
                  'Tu instrumento está en', m.transpositor, [for (final x in Transpositor.values) (x, x.nombre)], (x) {
                m.transpositor = x;
                widget.ajustes.musicaCambiada();
              }),
            ),
            const SizedBox(height: 8),
            _Indice(widget.ajustes),
          ]),
        );
        if (!tumbado) return mandos;
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 6,
            child: SizedBox(
              height: math.max(160, z.height - MediaQuery.paddingOf(context).vertical - 80),
              child: FittedBox(child: SizedBox(width: 400, child: Padding(padding: const EdgeInsets.all(8), child: aparato))),
            ),
          ),
          Expanded(flex: 5, child: mandos),
        ]);
      },
    );
  }

  Widget _completa(Widget pantalla, int? suena) {
    final m = widget.ajustes.musica, tumbada = MediaQuery.orientationOf(context) == Orientation.landscape;
    const blanco = Colors.white70;
    final l = m.actual;
    return Column(children: [
      Row(children: [
        IconButton(
            tooltip: 'Salir de pantalla completa',
            color: blanco,
            onPressed: () => widget.alCambiar(false),
            icon: const Icon(Icons.fullscreen_exit)),
        Expanded(
          child: Wrap(alignment: WrapAlignment.center, spacing: 10, children: [
            // Las cuerdas o notas de tu instrumento: se enciende la que suena.
            for (final (i, c) in (l?.notas ?? const <Toca>[]).indexed)
              InkWell(
                onTap: () => _oir(c),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text([l!.etiqueta(i), c.nota.castellano, '${c.nota.indice(m.indice)}'].where((x) => x.isNotEmpty).join(' '),
                      style: TextStyle(
                          color: i == suena ? Colors.white : Colors.white54, fontSize: 15, fontWeight: i == suena ? FontWeight.bold : null)),
                ),
              ),
          ]),
        ),
        IconButton(
          tooltip: 'Cambiar de vista',
          color: blanco,
          onPressed: () {
            m.vista = VistaAfinador.values[(m.vista.index + 1) % VistaAfinador.values.length];
            widget.ajustes.musicaCambiada();
          },
          icon: const Icon(Icons.speed),
        ),
        if (!Platform.isWindows)
          IconButton(
            tooltip: tumbada ? 'Poner en vertical' : 'Poner en horizontal',
            color: blanco,
            onPressed: () => unawaited(SystemChrome.setPreferredOrientations(tumbada
                ? const [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]
                : const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight])),
            icon: const Icon(Icons.screen_rotation),
          ),
      ]),
      Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(10, 2, 10, 8), child: pantalla)),
      Padding(padding: const EdgeInsets.only(bottom: 8), child: _modo(true)),
    ]);
  }
}

// ---- Notas de referencia ----------------------------------------------------

class _Notas extends StatefulWidget {
  const _Notas(this.ajustes, {super.key});
  final Ajustes ajustes;

  @override
  State<_Notas> createState() => _NotasState();
}

class _NotasState extends State<_Notas> {
  int? _suena;

  /// Lo que se aparta de la temperada, si es una nota guardada así.
  double _cents = 0;
  AppLifecycleListener? _vida;
  Ajustes get a => widget.ajustes;
  AjustesMusica get m => a.musica;

  /// Del Do 0 al Si 8 del índice internacional.
  static const _grave = 12, _aguda = 119;

  @override
  void initState() {
    super.initState();
    _vida = AppLifecycleListener(onHide: () => _tocar(null));
    a.addListener(_aplicar);
  }

  @override
  void dispose() {
    a.removeListener(_aplicar);
    _vida?.dispose();
    _suena = null;
    _aplicar();
    super.dispose();
  }

  void _aplicar() =>
      Sonido.actual.nota(si: _suena != null, hz: Toca(_suena ?? 69, '', _cents).hz(m.la), timbre: m.timbreNota, volumen: m.volumenNota);

  /// La misma nota la calla.
  void _tocar(int? n, [double cents = 0]) {
    if (n != null && (n < _grave || n > _aguda)) return;
    setState(() {
      _suena = n == _suena && cents == _cents ? null : n;
      _cents = cents;
    });
    try {
      _aplicar();
    } catch (e) {
      _suena = null;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No suena la nota: ${motivo(e)}')));
    }
  }

  void _cambio(VoidCallback f) {
    f();
    a.musicaCambiada();
  }

  void _octava(int o) {
    if (o < 0 || o > 8) return;
    // La nota que suena sube o baja con ella.
    if (_suena case final n?) _suena = n + (o - m.octava) * 12;
    _cambio(() => m.octava = o);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: a,
        builder: (context, _) {
          final t = Theme.of(context);
          final base = 12 * (m.octava + 1);
          final n = _suena;
          final nombre = Column(mainAxisSize: MainAxisSize.min, children: [
            _NombreNota(n == null ? null : NotaMusical(n), m.indice, color: m.aparatos ? Lcd.tinta : n == null ? null : t.colorScheme.primary),
            Text(n == null ? 'Toca una tecla para oírla' : '${numero(Toca(n, '', _cents).hz(m.la), 2)} Hz'),
          ]);
          final teclado = SizedBox(height: 170, child: _Teclado(base, encendida: n, alTocar: _tocar));
          return SizedBox(
            width: 560,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (!m.aparatos) ...[
                nombre,
                const SizedBox(height: 10),
              ],
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton.filledTonal(
                    tooltip: 'Octava más grave', onPressed: m.octava > 0 ? () => _octava(m.octava - 1) : null, icon: const Icon(Icons.chevron_left)),
                SizedBox(
                  width: 170,
                  child: Text('Índice ${NotaMusical(base).indice(m.indice)}'
                      '${m.octava == 4 ? ' (central)' : ''}', textAlign: TextAlign.center, style: t.textTheme.titleMedium),
                ),
                IconButton.filledTonal(
                    tooltip: 'Octava más aguda', onPressed: m.octava < 8 ? () => _octava(m.octava + 1) : null, icon: const Icon(Icons.chevron_right)),
              ]),
              const SizedBox(height: 8),
              if (!m.aparatos)
                teclado
              else
                Carcasa(
                  material: Material3D.lacado,
                  titulo: 'TotalAtril',
                  child: Column(children: [
                    SizedBox(width: double.infinity, child: Lcd(fondo: const Color(0xff9fc3e6), child: nombre)),
                    const SizedBox(height: 10),
                    // El fieltro rojo de los pianos.
                    Container(height: 5, color: const Color(0xff8c1d26)),
                    teclado,
                  ]),
                ),
              const SizedBox(height: 10),
              Wrap(spacing: 6, runSpacing: 4, alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
                for (final (i, x) in const ['Puro', 'Lleno', 'Órgano'].indexed)
                  ChoiceChip(
                      label: Text(x),
                      selected: m.timbreNota == i,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => _cambio(() => m.timbreNota = i)),
                SizedBox(
                  width: 200,
                  child: Row(children: [
                    const Icon(Icons.volume_down, size: 20),
                    Expanded(child: Slider(value: m.volumenNota, onChanged: (v) => _cambio(() => m.volumenNota = v))),
                    const Icon(Icons.volume_up, size: 20),
                  ]),
                ),
                FilledButton.tonalIcon(
                    onPressed: n == null ? null : () => _tocar(null), icon: const Icon(Icons.stop), label: const Text('Callar')),
              ]),
              const Divider(height: 20),
              _Referencia(a),
              const SizedBox(height: 12),
              _Cuerdas(a,
                  encendida: switch (m.actual?.notas.indexWhere((x) => x.midi == n && x.cents == _cents)) { final int i when i >= 0 => i, _ => null },
                  alTocar: (x) => _tocar(x.midi, x.cents)),
              const SizedBox(height: 8),
              _Indice(a),
            ]),
          );
        },
      );
}

/// Una octava de piano.
class _Teclado extends StatelessWidget {
  const _Teclado(this.base, {required this.encendida, required this.alTocar});
  final int base;
  final int? encendida;
  final void Function(int) alTocar;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth / 7, p = Theme.of(context).colorScheme.primary;
        Widget tecla(int tono, double x, double ancho, double alto, Color fondo, Color letra) {
          final n = NotaMusical(base + tono), si = encendida == base + tono;
          return Positioned(
            left: x,
            top: 0,
            width: ancho,
            height: alto,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: Semantics(
                button: true,
                label: n.castellano,
                excludeSemantics: true,
                child: Material(
                  key: ValueKey('tecla $tono'),
                  color: si ? p : fondo,
                  shape: RoundedRectangleBorder(
                      side: const BorderSide(color: Color(0xff50565c)),
                      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(6))),
                  child: InkWell(
                    onTap: () => alTocar(base + tono),
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: FittedBox(
                          child: Text('${n.castellano}\n${n.cifrado}',
                              textAlign: TextAlign.center,
                              textScaler: TextScaler.noScaling,
                              style: TextStyle(fontSize: 13, height: 1.25, color: si ? Colors.white : letra)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return Stack(children: [
          for (final (i, t) in const [0, 2, 4, 5, 7, 9, 11].indexed)
            tecla(t, w * i, w, c.maxHeight, const Color(0xfffbfbf8), const Color(0xff23282d)),
          for (final (i, t) in const [(1, 1), (2, 3), (4, 6), (5, 8), (6, 10)])
            tecla(t, w * i - w * 0.32, w * 0.64, c.maxHeight * 0.6, const Color(0xff23282d), Colors.white),
        ]);
      });
}

// ---- Decibelios -------------------------------------------------------------

class _Decibelios extends StatefulWidget {
  const _Decibelios(this.ajustes, {super.key});
  final Ajustes ajustes;

  @override
  State<_Decibelios> createState() => _DecibeliosState();
}

class _DecibeliosState extends State<_Decibelios> with _Escucha {
  Sonometro? _s;
  final _historia = <double>[];
  int _pasos = 0;

  /// Lo que se escribe en grande cambia despacio, para poder leerlo.
  double _enGrande = 0;

  @override
  Duration get cada => const Duration(milliseconds: 100);

  @override
  void empieza(int hz) {
    _s = Sonometro(hz)..correccion = widget.ajustes.musica.correccionDb;
    _historia.clear();
  }

  @override
  void mirar(int nuevas) {
    final s = _s!..oir(Sonido.actual.oido(math.min(nuevas, 32768)).$2);
    setState(() {
      if (_pasos++ % 3 == 0) _enGrande = s.actual;
      _historia.add(s.actual);
      if (_historia.length > 600) _historia.removeAt(0);
    });
  }

  static String _comoQue(double d) => switch (d) {
        < 35 => 'Silencio de una habitación tranquila',
        < 50 => 'Ambiente tranquilo',
        < 65 => 'Conversación',
        < 78 => 'Instrumento suave, calle con tráfico',
        < 85 => 'Instrumento fuerte de cerca',
        < 95 => 'Fuerte: varias horas al día cansan el oído',
        < 105 => 'Muy fuerte: conviene protegerse el oído',
        _ => 'Peligroso para el oído aunque sea poco rato',
      };

  /// Un sonómetro de mano.
  List<Widget> _aparato(Sonometro? s) {
    const letra = TextStyle(color: Lcd.tinta, fontSize: 13, fontWeight: FontWeight.w600);
    Widget dato(String n, double? v) => Column(children: [
          Text(n, style: letra),
          const SizedBox(height: 4),
          Segmentos(v == null || !v.isFinite ? '---' : '${v.round()}', alto: 26),
        ]);
    return [
      const Espuma(),
      Carcasa(
        material: Material3D.amarillo,
        titulo: 'Sonómetro',
        luces: [(const Color(0xff2bff7a), s != null && _enGrande < 85), (const Color(0xffff4338), _enGrande >= 85)],
        child: Lcd(
          child: Column(children: [
            FittedBox(
              child: Semantics(
                label: '${_enGrande.round()} dB(A)',
                excludeSemantics: true,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Segmentos(s == null ? '---' : '${_enGrande.round()}', alto: 96),
                  const SizedBox(width: 10),
                  const Text('dB(A)', style: TextStyle(color: Lcd.tinta, fontSize: 24, fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
            const SizedBox(height: 10),
            BarraLcd(s == null ? 0 : (s.actual - 20) / 100),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              for (final x in const ['20', '40', '60', '80', '100', '120']) Text(x, style: letra),
            ]),
            const SizedBox(height: 6),
            Text(s == null ? 'Escuchando…' : _comoQue(_enGrande), style: letra, textAlign: TextAlign.center),
            const SizedBox(height: 10),
            Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [dato('MÍN', s?.minimo), dato('MEDIO', s?.medio), dato('MÁX', s?.maximo)]),
            const SizedBox(height: 10),
            SizedBox(
              height: 90,
              width: double.infinity,
              child: CustomPaint(painter: _Historia(List.of(_historia), linea: Lcd.tinta, tenue: const Color(0x331c2617), letra: letra.copyWith(fontSize: 9, fontFamily: 'TA normal'))),
            ),
            const Text('Último minuto', style: letra),
          ]),
        ),
      ),
      const SizedBox(height: 14),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (aviso() case final w?) return w;
    final t = Theme.of(context), c = t.colorScheme, s = _s;
    final color = _enGrande < 78 ? c.primary : _enGrande < 90 ? const Color(0xffd97706) : c.error;
    Widget dato(String n, double? v) => Expanded(
          child: Column(children: [
            Text(v == null || !v.isFinite ? '–' : '${v.round()}', style: t.textTheme.headlineSmall),
            Text(n, style: t.textTheme.bodySmall),
          ]),
        );
    return SizedBox(
      width: 520,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (widget.ajustes.musica.aparatos)
          ..._aparato(s)
        else ...[
        Text.rich(
          TextSpan(children: [
            TextSpan(text: s == null ? '–' : '${_enGrande.round()}'),
            TextSpan(text: ' dB(A)', style: TextStyle(fontSize: 22, color: c.onSurfaceVariant, fontWeight: FontWeight.w400)),
          ]),
          style: t.textTheme.displayLarge?.copyWith(color: color, fontWeight: FontWeight.w600),
        ),
        Text(s == null ? 'Escuchando…' : _comoQue(_enGrande), textAlign: TextAlign.center),
        const SizedBox(height: 12),
        SizedBox(
          height: 140,
          width: double.infinity,
          child: CustomPaint(painter: _Historia(List.of(_historia), linea: c.primary, tenue: c.outlineVariant, letra: t.textTheme.labelSmall!)),
        ),
        Text('Último minuto', style: t.textTheme.bodySmall),
        const SizedBox(height: 12),
        Row(children: [dato('Mínimo', s?.minimo), dato('Medio', s?.medio), dato('Máximo', s?.maximo)]),
        ],
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: s == null
              ? null
              : () => setState(() {
                    s.empezar();
                    _historia.clear();
                  }),
          icon: const Icon(Icons.restart_alt),
          label: const Text('Empezar de nuevo'),
        ),
        const Divider(height: 24),
        Text('Es una medida orientativa: cada micrófono oye distinto. Si tienes un sonómetro, iguálalo aquí.',
            style: t.textTheme.bodySmall, textAlign: TextAlign.center),
        ListenableBuilder(
          listenable: widget.ajustes,
          builder: (context, _) {
            final v = widget.ajustes.musica.correccionDb;
            return Row(children: [
              SizedBox(width: 118, child: Text('Corrección ${v > 0 ? '+' : v < 0 ? '−' : ''}${v.abs().round()} dB')),
              Expanded(
                child: Slider(
                  value: v,
                  min: -30,
                  max: 30,
                  divisions: 60,
                  onChanged: (x) {
                    widget.ajustes.musica.correccionDb = x;
                    s?.correccion = x;
                    s?.empezar();
                    widget.ajustes.musicaCambiada();
                  },
                ),
              ),
            ]);
          },
        ),
      ]),
    );
  }
}

class _Historia extends CustomPainter {
  _Historia(this.l, {required this.linea, required this.tenue, required this.letra});
  final List<double> l;
  final Color linea, tenue;
  final TextStyle letra;

  @override
  void paint(Canvas canvas, Size s) {
    const izquierda = 30.0, de = 20.0, a = 120.0;
    double y(double d) => s.height - (d.clamp(de, a) - de) / (a - de) * s.height;
    for (var d = 20; d <= 120; d += 20) {
      canvas.drawLine(Offset(izquierda, y(d.toDouble())), Offset(s.width, y(d.toDouble())), Paint()..color = tenue);
      final t = TextPainter(text: TextSpan(text: '$d', style: letra), textDirection: TextDirection.ltr)..layout();
      t.paint(canvas, Offset(izquierda - 6 - t.width, y(d.toDouble()) - t.height / 2));
    }
    if (l.length < 2) return;
    final p = Path();
    for (final (i, d) in l.indexed) {
      final x = s.width - (l.length - 1 - i) / 599 * (s.width - izquierda);
      i == 0 ? p.moveTo(x, y(d)) : p.lineTo(x, y(d));
    }
    canvas.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..color = linea);
  }

  @override
  bool shouldRepaint(_Historia o) => true;
}
