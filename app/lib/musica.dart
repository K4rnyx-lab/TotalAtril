import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'abridor.dart';
import 'afinacion.dart';
import 'ajustes.dart';
import 'panel_metronomo.dart';
import 'sonido.dart';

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

  @override
  void initState() {
    super.initState();
    widget.abridor.mirando(true);
  }

  @override
  void dispose() {
    widget.abridor.mirando(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.abridor;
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
                Util.metronomo => PanelMetronomo(a.metronomo, columnas: c.maxWidth >= 660 ? 2 : 1),
                Util.afinador => _Afinador(a.ajustes, key: const ValueKey('afinador')),
                Util.notas => _Notas(a.ajustes, key: const ValueKey('notas')),
                Util.decibelios => _Decibelios(a.ajustes, key: const ValueKey('decibelios')),
              },
            ),
          ),
        ),
      );
      return Scaffold(
        appBar: AppBar(title: Text(_util.nombre), toolbarHeight: alLado ? 44 : null),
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
    _vida = AppLifecycleListener(onHide: _dejar, onShow: () => sinPermiso ? null : unawaited(escuchar()));
    unawaited(escuchar());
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

/// Un instrumento de cuerda y sus cuerdas al aire.
class _Cuerdas extends StatelessWidget {
  const _Cuerdas(this.ajustes, {required this.encendida, this.alTocar});
  final Ajustes ajustes;
  final int? encendida;
  final void Function(NotaMusical)? alTocar;

  @override
  Widget build(BuildContext context) {
    final m = ajustes.musica;
    final l = cuerdas.where((c) => c.$1 == m.instrumento).firstOrNull;
    return Wrap(
        spacing: 6,
        runSpacing: 4,
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 250,
            child: listaConTitulo<String?>('Cuerdas al aire', m.instrumento, [(null, 'Ninguna'), for (final (n, _) in cuerdas) (n, n)], (v) {
              m.instrumento = v;
              ajustes.musicaCambiada();
            }),
          ),
          for (final c in l?.$2 ?? const <int>[])
            ChoiceChip(
              label: Text('${NotaMusical(c).castellano} ${NotaMusical(c).indice(m.indice)}'),
              selected: encendida == c,
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              onSelected: alTocar == null ? (_) {} : (_) => alTocar!(NotaMusical(c)),
            ),
        ]);
  }
}

// ---- Afinador ---------------------------------------------------------------

class _Afinador extends StatefulWidget {
  const _Afinador(this.ajustes, {super.key});
  final Ajustes ajustes;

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

  @override
  Widget build(BuildContext context) {
    if (aviso() case final w?) return w;
    final m = widget.ajustes.musica, t = Theme.of(context), c = t.colorScheme;
    return ListenableBuilder(
      listenable: widget.ajustes,
      builder: (context, _) {
        final f = _hz;
        final r = f == null ? null : notaDe(f, m.la);
        final cents = r?.cents ?? 0;
        final justa = r != null && cents.abs() <= 5;
        final verde = t.brightness == Brightness.dark ? const Color(0xff6fd08c) : const Color(0xff1b7f3b);
        // El La que habría que poner para que esta nota estuviera justa.
        final suLa = f == null ? null : f / r!.nota.hz(1);
        final escrita = r == null || m.transpositor == Transpositor.enDo ? null : NotaMusical(r.nota.midi + m.transpositor.semitonos);
        return SizedBox(
          width: 520,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _NombreNota(r?.nota, m.indice, color: justa ? verde : null),
            const SizedBox(height: 8),
            SizedBox(
              height: 130,
              width: 340,
              child: CustomPaint(
                painter: _Esfera(r == null ? null : cents, letra: t.textTheme.bodySmall!, linea: c.onSurface, tenue: c.outline, justa: verde, aguja: justa ? verde : c.primary),
              ),
            ),
            Text(
              r == null
                  ? 'Toca una nota'
                  : justa
                      ? 'Afinada (${_signo(cents)})'
                      : '${_signo(cents)}: ${cents > 0 ? 'está alta, bájala' : 'está baja, súbela'}',
              style: t.textTheme.titleMedium?.copyWith(color: justa ? verde : null),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(r == null ? ' ' : '${numero(f!)} Hz. Con el La a ${numero(suLa!)} estaría justa.', textAlign: TextAlign.center),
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
            _Cuerdas(widget.ajustes, encendida: r?.nota.midi),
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
      },
    );
  }

  static String _signo(double c) {
    final n = c.round();
    return '${n > 0 ? '+' : n < 0 ? '−' : ''}${n.abs()} ${n.abs() == 1 ? 'centésima' : 'centésimas'}';
  }
}

/// La esfera, de -50 a +50 centésimas de semitono.
class _Esfera extends CustomPainter {
  _Esfera(this.cents, {required this.letra, required this.linea, required this.tenue, required this.justa, required this.aguja});
  final double? cents;
  final TextStyle letra;
  final Color linea, tenue, justa, aguja;

  @override
  void paint(Canvas canvas, Size s) {
    final centro = Offset(s.width / 2, s.height + 34), radio = s.height + 14;
    Offset en(double c, double r) {
      final a = -math.pi / 2 + c / 50 * 0.92;
      return centro + Offset(math.cos(a), math.sin(a)) * r;
    }

    canvas.drawArc(Rect.fromCircle(center: centro, radius: radio - 7), -math.pi / 2 - 0.092, 0.184, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14
          ..color = justa.withValues(alpha: 0.35));
    for (var c = -50; c <= 50; c += 5) {
      final grande = c % 10 == 0;
      canvas.drawLine(en(c.toDouble(), radio), en(c.toDouble(), radio - (grande ? 14 : 8)),
          Paint()
            ..strokeWidth = grande ? 2 : 1.2
            ..color = grande ? linea : tenue);
      if (c % 25 == 0 || c == 0) {
        final t = TextPainter(
            text: TextSpan(text: c > 0 ? '+$c' : '$c'.replaceAll('-', '−'), style: letra),
            textDirection: TextDirection.ltr)
          ..layout();
        t.paint(canvas, en(c.toDouble(), radio - 27) - Offset(t.width / 2, t.height / 2));
      }
    }
    if (cents case final c?) {
      canvas.drawLine(en(c, 46), en(c, radio - 2),
          Paint()
            ..strokeWidth = 4
            ..strokeCap = StrokeCap.round
            ..color = aguja);
    }
  }

  @override
  bool shouldRepaint(_Esfera o) => o.cents != cents || o.aguja != aguja || o.linea != linea;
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
      Sonido.actual.nota(si: _suena != null, hz: NotaMusical(_suena ?? 69).hz(m.la), timbre: m.timbreNota, volumen: m.volumenNota);

  /// La misma nota la calla.
  void _tocar(int? n) {
    if (n != null && (n < _grave || n > _aguda)) return;
    setState(() => _suena = n == _suena ? null : n);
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
          return SizedBox(
            width: 560,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _NombreNota(n == null ? null : NotaMusical(n), m.indice, color: n == null ? null : t.colorScheme.primary),
              Text(n == null ? 'Toca una tecla para oírla' : '${numero(NotaMusical(n).hz(m.la), 2)} Hz'),
              const SizedBox(height: 10),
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
              SizedBox(height: 170, child: _Teclado(base, encendida: n, alTocar: _tocar)),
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
                    onPressed: n == null ? null : () => _tocar(n), icon: const Icon(Icons.stop), label: const Text('Callar')),
              ]),
              const Divider(height: 20),
              _Referencia(a),
              const SizedBox(height: 12),
              _Cuerdas(a, encendida: n, alTocar: (x) => _tocar(x.midi)),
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
