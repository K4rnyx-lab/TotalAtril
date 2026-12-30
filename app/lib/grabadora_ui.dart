// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'abridor.dart';
import 'ajustes.dart';
import 'aparatos.dart';
import 'archivos.dart';
import 'dibujo.dart';
import 'grabacion.dart';
import 'mesa.dart';
import 'movible.dart';
import 'renombrar.dart';
import 'sesion.dart' show nombreObra;

/// Las dos caras de Audio.
enum VistaAudio { grabadora, reproductor }

/// La aguja o las luces.
enum VistaGrabar {
  aguja('Aguja'),
  luces('Luces');

  const VistaGrabar(this.nombre);
  final String nombre;
}

Future<void> _callarOidor(Abridor a) => a.oidor.callar().catchError((Object e) => debugPrint('No se calla: $e'));

/// Elige dónde se guardan las grabaciones. false si se cancela.
Future<bool> elegirCarpetaGrabaciones(NavigatorState nav, Abridor a) async {
  try {
    final c = await a.archivos.elegirCarpeta(desde: a.ajustes.grabaciones?.id, escribir: true);
    if (c == null) return false;
    final l = lugarDe(c.id);
    a.ajustes.grabaciones = Ubicacion(c.id, !c.id.startsWith('content:') ? c.id : l.isEmpty ? c.nombre : l, carpeta: true);
    return true;
  } catch (e) {
    avisar(nav, 'No se ha podido elegir la carpeta', e);
    return false;
  }
}

/// Convierte [original] y lo deja en la carpeta de las grabaciones. null si se cancela.
Future<Elemento?> _convertirYGuardar(NavigatorState nav, Abridor a, String original, String nombre, ComoGrabar c) async {
  final tmp = await Directory.systemTemp.createTemp('atril-audio');
  if (!nav.mounted) return null;
  final van = ValueNotifier(0.0);
  var dejar = false, abierto = true;
  final d = DialogRoute<void>(
    context: nav.context,
    barrierDismissible: false,
    builder: (x) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Guardando…'),
        content: ValueListenableBuilder(
            valueListenable: van,
            builder: (_, v, __) => Column(mainAxisSize: MainAxisSize.min, children: [
                  LinearProgressIndicator(value: v == 0 ? null : v),
                  const SizedBox(height: 10),
                  Text('$nombre.${c.formato.extension}', maxLines: 2, overflow: TextOverflow.ellipsis),
                ])),
        actions: [TextButton(onPressed: () => dejar = true, child: const Text('Cancelar'))],
      ),
    ),
  );
  unawaited(nav.push(d).then((_) => abierto = false));
  try {
    final sale = '${tmp.path}${Platform.pathSeparator}$nombre.${c.formato.extension}';
    await MotorGrabar.actual.convertir(original, sale, c, van: (v) => van.value = v, dejar: () => dejar);
    if (dejar) return null;
    return await a.archivos.guardarEn(sale, a.ajustes.grabaciones!.id, '$nombre.${c.formato.extension}');
  } on Dejado {
    return null;
  } finally {
    if (abierto && nav.mounted) nav.removeRoute(d);
    unawaited(tmp.delete(recursive: true).then((_) {}, onError: (Object e) => debugPrint('$e')));
  }
}

// ---- Grabar -----------------------------------------------------------------

class PanelGrabadora extends StatefulWidget {
  const PanelGrabadora(this.abridor, {super.key, required this.entera, required this.alGuardar});
  final Abridor abridor;
  final bool entera;
  final VoidCallback alGuardar;

  @override
  State<PanelGrabadora> createState() => _PanelGrabadoraState();
}

class _PanelGrabadoraState extends State<PanelGrabadora> {
  Grabadora get g => widget.abridor.grabadora;
  Ajustes get a => widget.abridor.ajustes;
  late final AppLifecycleListener _vida;
  bool _mira = false, _guardando = false;

  void _mirar(bool si) {
    if (_mira == si) return;
    _mira = si;
    si ? unawaited(g.mirar(a.comoGrabar)) : g.noMirar();
  }

  @override
  void initState() {
    super.initState();
    g.recuperar();
    _vida = AppLifecycleListener(onHide: () => _mirar(false), onShow: () => _mirar(true));
    _mirar(true);
  }

  @override
  void dispose() {
    _vida.dispose();
    _mirar(false);
    unawaited(_callarOidor(widget.abridor));
    super.dispose();
  }

  void _poner(ComoGrabar c) {
    a.comoGrabar = c;
    unawaited(g.cambiar(c));
  }

  Future<void> _empezar() async {
    await _callarOidor(widget.abridor);
    await g.empezar(a.comoGrabar);
    if (mounted && g.fallo != null) avisar(Navigator.of(context), 'No se puede grabar', g.fallo!);
  }

  Future<void> _guardar() async {
    final t = g.toma, nav = Navigator.of(context);
    if (t == null || _guardando) return;
    final r = await dialogo<_ParaGuardar>(context: context, barrierDismissible: false, builder: (_) => _DialogoGuardar(widget.abridor));
    if (r == null || !mounted || a.grabaciones == null) return;
    await _callarOidor(widget.abridor);
    _guardando = true;
    try {
      final c = a.comoGrabar;
      final e = await _convertirYGuardar(nav, widget.abridor, t.path, r.nombre, c);
      if (e == null) return;
      if (r.original && c.formato != FormatoAudio.wav) {
        await widget.abridor.archivos.guardarEn(t.path, a.grabaciones!.id, '${r.nombre} (original).wav');
      }
      if (r.conPartitura) a.unirAudio(e.id, Reciente(g.partitura!.$1, g.partitura!.$2));
      await g.quitarToma();
      if (nav.mounted) avisoCorto(nav, 'Guardada como «${e.nombre}»');
      if (mounted) widget.alGuardar();
    } catch (e) {
      avisar(nav, 'No se ha podido guardar. La grabación sigue aquí', e);
    } finally {
      _guardando = false;
    }
  }

  Future<void> _descartar() async {
    final si = await dialogo<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Eliminar esta grabación?'),
        content: Text('Dura ${duracion(g.dura)} y no está guardada. No se podrá recuperar.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Eliminar')),
        ],
      ),
    );
    if (si != true) return;
    await _callarOidor(widget.abridor);
    await g.quitarToma();
  }

  Widget _aparato() => ListenableBuilder(
        listenable: Listenable.merge([g, a]),
        builder: (context, _) {
          final c = a.comoGrabar, toma = !g.activa && g.toma != null, parpadea = g.paso == PasoGrabar.pausada;
          return ValueListenableBuilder(
            valueListenable: g.nivel,
            builder: (context, e, _) => Carcasa(
              material: Material3D.metal,
              titulo: 'Grabadora',
              luces: [
                (const Color(0xffff3b30), g.paso == PasoGrabar.grabando || parpadea && DateTime.now().millisecond < 500),
                (const Color(0xfff0a000), e.satura),
              ],
              child: Column(children: [
                Expanded(child: Vumetros(e, canales: c.canalesOriginal, vista: a.vistaGrabar)),
                const SizedBox(height: 6),
                SizedBox(
                  height: 84,
                  width: double.infinity,
                  child: Lcd(
                    child: FittedBox(
                      child: SizedBox(
                        width: 330,
                        child: Row(children: [
                          Semantics(
                              label: duracion(toma ? g.dura : g.van),
                              excludeSemantics: true,
                              child: Segmentos(_reloj(toma ? g.dura : g.van), alto: 44, cifras: 7)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              for (final (i, x) in [
                                switch (g.paso) {
                                  PasoGrabar.grabando => 'GRABANDO',
                                  PasoGrabar.pausada => 'EN PAUSA',
                                  PasoGrabar.parando => 'ACABANDO…',
                                  PasoGrabar.quieta => toma ? 'SIN GUARDAR' : g.abierta ? 'PREPARADA' : 'MICRÓFONO APAGADO',
                                },
                                c.texto,
                                g.cabeAun == null ? '' : 'Caben ${cabe(g.cabeAun!)}',
                              ].indexed)
                                FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(x,
                                        softWrap: false,
                                        style: TextStyle(color: Lcd.tinta, fontSize: i == 0 ? 14 : 12, height: 1.25, fontWeight: i == 0 ? FontWeight.w800 : FontWeight.w600))),
                            ]),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          );
        },
      );

  static String _reloj(Duration d) {
    String dos(int x) => '$x'.padLeft(2, '0');
    return '${d.inHours}:${dos(d.inMinutes % 60)}:${dos(d.inSeconds % 60)}';
  }

  /// Siempre en el mismo sitio y del mismo tamaño, se esté grabando o no.
  Widget _botones() => ListenableBuilder(
        listenable: g,
        builder: (context, _) {
          final toma = !g.activa && g.toma != null, pausada = g.paso == PasoGrabar.pausada;
          return Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            if (toma) ...[
              _Boton(Icons.delete_outline, 'Eliminar', _descartar),
              _BotonOir(widget.abridor, g.toma!.path),
              _Boton(Icons.save, 'Guardar', _guardar, fuerte: true),
            ] else ...[
              _Boton(pausada ? Icons.play_arrow : Icons.pause, pausada ? 'Seguir' : 'Pausa', g.activa ? () => g.pausar(!pausada) : null),
              _Boton(Icons.fiber_manual_record, 'Grabar', !g.activa && g.paso != PasoGrabar.parando ? _empezar : null, rojo: true),
              _Boton(Icons.stop, 'Parar', g.activa ? () => unawaited(g.parar()) : null),
            ],
          ]);
        },
      );

  Widget _mandos() => ListenableBuilder(
        listenable: Listenable.merge([g, a]),
        builder: (context, _) {
          final c = a.comoGrabar, libre = !g.activa, t = Theme.of(context).textTheme;
          final l = [(-1, 'El que elija el aparato'), for (final m in g.microfonos) (m.id, m.nombre)];
          final toma = libre && g.toma != null;
          return Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: 6),
            _botones(),
            const SizedBox(height: 4),
            SizedBox(
              height: 22,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                    g.motivoFin != null
                        ? '${g.motivoFin} Lo grabado está a salvo.'
                        : toma
                            ? 'Grabación de ${duracion(g.dura)}${g.partitura == null ? '' : ' con «${nombreObra(g.partitura!.$2)}»'}'
                            : g.activa
                                ? 'Puedes ir a la partitura o a otra herramienta: sigue grabando.'
                                : 'Que la aguja se mueva sin llegar casi nunca al rojo.',
                    style: t.bodyMedium),
              ),
            ),
            const SizedBox(height: 8),
            IgnorePointer(
              ignoring: !libre,
              child: Opacity(
                opacity: libre ? 1 : 0.45,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(children: [
                    Expanded(child: _Campo('Calidad', c.preparado ?? c.texto, () => unawaited(elegirCalidad(context, a, _poner)))),
                    const SizedBox(width: 8),
                    Expanded(child: Elegir<int>('Micrófono', g.microfono, l, (v) => unawaited(g.elegirMicrofono(v, c)), texto: g.microfono < 0 ? 'Automático' : null)),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                        child: _Campo('Se guardan en', a.grabaciones?.nombre ?? 'Elegir la carpeta…',
                            () => unawaited(elegirCarpetaGrabaciones(Navigator.of(context), widget.abridor)))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SegmentedButton<VistaGrabar>(
                        showSelectedIcon: false,
                        style: const ButtonStyle(visualDensity: VisualDensity.compact, padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 6))),
                        segments: [for (final v in VistaGrabar.values) ButtonSegment(value: v, label: rotulo(v.nombre))],
                        selected: {a.vistaGrabar},
                        onSelectionChanged: (v) => a.vistaGrabar = v.single,
                      ),
                    ),
                  ]),
                ]),
              ),
            ),
          ]);
        },
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: g,
        builder: (context, _) {
          // Sin micrófono, lo que ya se grabó se puede seguir guardando.
          if ((g.sinPermiso || g.fallo != null) && !g.activa && g.toma == null) {
            return Center(
              child: Mesa.encajar(
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(
                        g.sinPermiso
                            ? 'Para grabar hace falta permiso para usar el micrófono.\n'
                                'Si no aparece la pregunta, dale el permiso en los ajustes de Android, en Aplicaciones › TotalAtril.'
                            : 'No se puede usar el micrófono: ${motivo(g.fallo!)}',
                        textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: () => g.cambiar(a.comoGrabar), child: Text(g.sinPermiso ? 'Permitir el micrófono' : 'Probar otra vez')),
                  ]),
                ),
                400,
              ),
            );
          }
          if (widget.entera) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: Column(children: [
                Expanded(child: _aparato()),
                const SizedBox(height: 8),
                Center(child: Mesa.encajar(_botones(), 336)),
              ]),
            );
          }
          return Mesa(aparato: _aparato(), mandos: _mandos());
        },
      );
}

class _Boton extends StatelessWidget {
  const _Boton(this.i, this.nombre, this.f, {this.rojo = false, this.fuerte = false});
  final IconData i;
  final String nombre;
  final VoidCallback? f;
  final bool rojo, fuerte;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      IconButton.filledTonal(
        tooltip: nombre,
        onPressed: f,
        iconSize: 32,
        style: IconButton.styleFrom(
          fixedSize: const Size(60, 60),
          backgroundColor: rojo ? const Color(0xffd32f2f) : fuerte ? c.primary : null,
          foregroundColor: rojo ? Colors.white : fuerte ? c.onPrimary : null,
        ),
        icon: Icon(i),
      ),
      const SizedBox(height: 2),
      Text(nombre, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: f == null ? c.onSurface.withValues(alpha: 0.38) : null)),
    ]);
  }
}

/// Escuchar un archivo que se puede leer directamente.
class _BotonOir extends StatelessWidget {
  const _BotonOir(this.a, this.ruta);
  final Abridor a;
  final String ruta;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: a.oidor,
        builder: (context, _) {
          final o = a.oidor, esta = o.id == ruta, suena = esta && o.suena;
          return _Boton(suena ? Icons.pause : Icons.play_arrow, suena ? 'Pausa' : 'Escuchar', () async {
            try {
              esta ? await o.pausa(suena) : await o.tocar(ruta, ruta);
            } catch (e) {
              if (context.mounted) avisar(Navigator.of(context), 'No se puede escuchar', e);
            }
          });
        },
      );
}

/// Como [Elegir], pero abre lo que se diga.
class _Campo extends StatelessWidget {
  const _Campo(this.titulo, this.texto, this.f);
  final String titulo, texto;
  final VoidCallback f;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: f,
        child: InputDecorator(
          decoration: InputDecoration(
              labelText: titulo, border: const OutlineInputBorder(), isDense: true, contentPadding: const EdgeInsets.fromLTRB(10, 9, 4, 9)),
          child: Row(children: [
            // La calidad se lee entera; una carpeta puede ser muy larga.
            Expanded(
                child: texto.length < 34
                    ? FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(texto, softWrap: false))
                    : Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis)),
            const Icon(Icons.arrow_drop_down, size: 20),
          ]),
        ),
      );
}

/// Los preparados y, debajo, cada cosa por separado.
Future<void> elegirCalidad(BuildContext context, Ajustes a, void Function(ComoGrabar) poner) => ventana<void>(
      context,
      'Calidad de la grabación',
      ancho: 440,
      (context) => ListenableBuilder(
        listenable: a,
        builder: (context, _) {
          final c = a.comoGrabar, f = c.formato, t = Theme.of(context).textTheme;
          Widget grupo(String x, Widget w) => Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(children: [Text(x, style: t.labelLarge), const SizedBox(height: 2), w]),
              );
          final mb = c.bytesPorSegundo * 60 / 1000000;
          return Column(mainAxisSize: MainAxisSize.min, children: [
            fichas<String?>(c.preparado, [for (final (n, _) in ComoGrabar.preparados) (n, n), (null, 'Personalizada')], (v) {
              if (ComoGrabar.preparados.where((p) => p.$1 == v).firstOrNull case final p?) poner(c.como(p.$2));
            }),
            const Divider(height: 16),
            Text('Formato', style: t.labelLarge),
            const SizedBox(height: 2),
            fichas(f, [for (final x in FormatoAudio.values) (x, x.nombre)], (v) => poner(c.con(formato: v))),
            Text(f.para, style: t.bodySmall),
            if (!f.sinPerdida) ...[
              grupo('Tasa de bits', fichas(c.variable, const [(true, 'Variable'), (false, 'Constante')], (v) => poner(c.con(variable: v)))),
              if (f == FormatoAudio.opus)
                grupo('Kbps', fichas(c.kbpsOpus, [for (final x in ComoGrabar.opus) (x, '$x')], (v) => poner(c.con(kbpsOpus: v))))
              else if (c.variable)
                grupo('Calidad', fichas(c.v, const [(0, 'V0 la mejor'), (2, 'V2 muy buena'), (4, 'V4 buena'), (6, 'V6 pequeña')], (v) => poner(c.con(v: v))))
              else
                grupo('Kbps', fichas(c.kbps, [for (final x in ComoGrabar.constantes) (x, '$x')], (v) => poner(c.con(kbps: v)))),
            ] else
              grupo('Detalle', fichas(c.bits, const [(16, '16 bits, como un CD'), (24, '24 bits, más fino')], (v) => poner(c.con(bits: v)))),
            grupo('Frecuencia', fichas(c.hz, const [(48000, '48 kHz'), (44100, '44,1 kHz')], (v) => poner(c.con(hz: v)))),
            grupo('Canales', fichas(c.canales, [for (final x in CanalesAudio.values) (x, x.nombre)], (v) => poner(c.con(canales: v)))),
            const SizedBox(height: 8),
            Text('Ocupa ${mb < 1 ? '${(mb * 1000 / 100).round() * 100} KB' : '${mb.toStringAsFixed(1).replaceAll('.', ',')} MB'} por minuto, más o menos.',
                style: t.titleSmall),
            TextButton(onPressed: () => poner(const ComoGrabar().con(ganancia: c.ganancia)), child: const Text('Dejarla como de fábrica')),
          ]);
        },
      ),
    );

/// Lo que se toca una vez: el volumen del micrófono y si se guarda el original.
class OpcionesGrabar extends StatelessWidget {
  const OpcionesGrabar(this.abridor, {super.key});
  final Abridor abridor;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([abridor.ajustes, abridor.grabadora]),
        builder: (context, _) {
          final a = abridor.ajustes, c = a.comoGrabar, t = Theme.of(context).textTheme;
          void poner(ComoGrabar x) {
            a.comoGrabar = x;
            unawaited(abridor.grabadora.cambiar(x));
          }

          return IgnorePointer(
            ignoring: abridor.grabadora.activa,
            child: Opacity(
              opacity: abridor.grabadora.activa ? 0.45 : 1,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('Volumen del micrófono'),
                const SizedBox(height: 4),
                fichas(c.ganancia, const [(0, 'Como llega'), (6, '+6 dB'), (12, '+12 dB'), (18, '+18 dB')], (v) => poner(c.con(ganancia: v))),
                Text('Súbelo si la aguja casi no se mueve. Si se enciende la luz ámbar, bájalo.', style: t.bodySmall, textAlign: TextAlign.center),
                const SizedBox(height: 6),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: c.guardarOriginal,
                  onChanged: (v) => poner(c.con(guardarOriginal: v)),
                  title: const Text('Guardar también el original sin comprimir'),
                  subtitle: const Text('Sirve para pasarlo después a otro formato. Ocupa bastante.'),
                ),
              ]),
            ),
          );
        },
      );
}

class _ParaGuardar {
  const _ParaGuardar(this.nombre, {required this.original, required this.conPartitura});
  final String nombre;
  final bool original, conPartitura;
}

class _DialogoGuardar extends StatefulWidget {
  const _DialogoGuardar(this.abridor);
  final Abridor abridor;

  @override
  State<_DialogoGuardar> createState() => _DialogoGuardarState();
}

class _DialogoGuardarState extends State<_DialogoGuardar> {
  Ajustes get a => widget.abridor.ajustes;
  late final _de = widget.abridor.grabadora.partitura;
  late final _c = TextEditingController(text: _propuesto());
  late bool _conPartitura = _de != null;

  String _propuesto() {
    final t = DateTime.now();
    final dia = '${t.day}-${t.month}-${t.year}';
    return _de == null ? 'Grabación $dia' : '${partir(nombreObra(_de!.$2)).$1} $dia';
  }

  @override
  void initState() {
    super.initState();
    _c.selection = TextSelection(baseOffset: 0, extentOffset: _c.text.length);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _aceptar() async {
    final n = Mayusculas.primera.poner(nombreValido(_c.text));
    if (n.isEmpty) return;
    final nav = Navigator.of(context);
    if (a.grabaciones == null && !await elegirCarpetaGrabaciones(nav, widget.abridor) || !mounted) return;
    nav.pop(_ParaGuardar(n, original: a.comoGrabar.guardarOriginal, conPartitura: _conPartitura));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: a,
        builder: (context, _) {
          final c = a.comoGrabar;
          Widget casilla(String x, bool v, void Function(bool) f) => CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              visualDensity: VisualDensity.compact,
              controlAffinity: ListTileControlAffinity.leading,
              value: v,
              onChanged: (v) => f(v!),
              title: Text(x, maxLines: 2, overflow: TextOverflow.ellipsis));
          return AlertDialog(
            scrollable: true,
            title: const Text('Guardar la grabación'),
            content: SizedBox(
              width: 420,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                  controller: _c,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(labelText: 'Nombre', border: const OutlineInputBorder(), suffixText: '.${c.formato.extension}'),
                  onSubmitted: (_) => unawaited(_aceptar()),
                ),
                const SizedBox(height: 12),
                _Campo('Calidad', c.preparado == null ? c.texto : '${c.preparado} (${c.texto})', () => unawaited(elegirCalidad(context, a, (x) => a.comoGrabar = x))),
                const SizedBox(height: 12),
                _Campo('Se guarda en', a.grabaciones?.nombre ?? 'Elegir la carpeta…',
                    () => unawaited(elegirCarpetaGrabaciones(Navigator.of(context), widget.abridor))),
                const SizedBox(height: 4),
                if (_de != null) casilla('Unirla a «${nombreObra(_de!.$2)}»', _conPartitura, (v) => setState(() => _conPartitura = v)),
                if (c.formato != FormatoAudio.wav) casilla('Guardar también el original sin comprimir', c.guardarOriginal, (v) => a.comoGrabar = c.con(guardarOriginal: v)),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
              FilledButton(onPressed: () => unawaited(_aceptar()), child: const Text('Guardar')),
            ],
          );
        },
      );
}

// ---- Los vúmetros -----------------------------------------------------------

/// De −50 a 0 dB, uno por canal. Suben de golpe y bajan despacio, como los de verdad.
class Vumetros extends StatefulWidget {
  const Vumetros(this.estado, {super.key, required this.canales, required this.vista});
  final EstadoGrabar estado;
  final int canales;
  final VistaGrabar vista;

  @override
  State<Vumetros> createState() => _VumetrosState();
}

class _VumetrosState extends State<Vumetros> {
  final _v = [-60.0, -60.0], _pico = [-60.0, -60.0];
  final _espera = [0, 0];

  static double db(double x) => x < 0.001 ? -60 : 20 * math.log(x) / math.ln10;

  @override
  void didUpdateWidget(Vumetros o) {
    super.didUpdateWidget(o);
    if (identical(o.estado, widget.estado)) return;
    for (final (i, x) in [widget.estado.izquierda, widget.estado.derecha].indexed) {
      final d = db(x);
      _v[i] = math.max(d, _v[i] - 1.6);
      if (d >= _pico[i]) {
        _pico[i] = d;
        _espera[i] = 30;
      } else if (--_espera[i] < 0) {
        _pico[i] = math.max(-60, _pico[i] - 0.8);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.canales;
    if (widget.vista == VistaGrabar.luces) {
      return CustomPaint(size: Size.infinite, painter: _Luces(List.of(_v.take(n)), List.of(_pico.take(n))));
    }
    Widget aguja(int i) => ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: CustomPaint(size: Size.infinite, painter: _Aguja(_v[i], n == 1 ? '' : i == 0 ? 'IZQUIERDO' : 'DERECHO')),
        );
    if (n == 1) return aguja(0);
    return LayoutBuilder(
      builder: (context, c) => Flex(direction: c.maxWidth > c.maxHeight * 1.25 ? Axis.horizontal : Axis.vertical, children: [
        Expanded(child: aguja(0)),
        const SizedBox(width: 6, height: 6),
        Expanded(child: aguja(1)),
      ]),
    );
  }
}

/// Hasta −12 dB, bien; hasta −3, fuerte; de ahí al 0, a punto de saturar.
Color _colorNivel(double d) => d < -12 ? const Color(0xff22a559) : d < -3 ? const Color(0xfff0a000) : const Color(0xffdd3327);

void _letra(Canvas k, String x, Offset centro, double tam, Color color) {
  final t = TextPainter(
      text: TextSpan(text: x, style: TextStyle(color: color, fontSize: tam, fontFamily: 'TA normal', fontWeight: FontWeight.w700)), textDirection: TextDirection.ltr)
    ..layout();
  t.paint(k, centro - Offset(t.width / 2, t.height / 2));
  t.dispose();
}

class _Aguja extends CustomPainter {
  const _Aguja(this.valor, this.lado);
  final double valor;
  final String lado;

  /// Como en los vúmetros, la parte alta ocupa más.
  static double _donde(double d) => math.pow((d.clamp(-52.0, 2.0) + 52) / 52, 1.5).toDouble();

  @override
  void paint(Canvas k, Size z) {
    const tinta = Color(0xff26211a), abre = 0.86;
    k.drawRect(Offset.zero & z,
        Paint()..shader = const RadialGradient(center: Alignment(0, -0.2), radius: 1.1, colors: [Color(0xfffffaea), Color(0xffe9d9ae)]).createShader(Offset.zero & z));
    final e = math.max(0.55, math.min(z.width / 300, z.height / 160));
    final radio = math.min((z.width / 2 - 14 * e) / math.sin(abre), z.height * 1.02);
    final centro = Offset(z.width / 2, math.max(radio + 12 * e, (z.height + radio) / 2));
    double ang(double d) => -math.pi / 2 + (_donde(d) * 2 - 1) * abre;
    Offset en(double d, double r) => centro + Offset(math.cos(ang(d)), math.sin(ang(d))) * r;
    for (final (de, a) in const [(-50.0, -12.0), (-12.0, -3.0), (-3.0, 1.0)]) {
      k.drawArc(Rect.fromCircle(center: centro, radius: radio - 4 * e), ang(de), ang(a) - ang(de), false,
          Paint()..style = PaintingStyle.stroke..strokeWidth = 7 * e..color = _colorNivel(de));
    }
    for (final d in const [-40, -30, -24, -18, -12, -9, -6, -3, 0]) {
      k.drawLine(en(d * 1.0, radio - 9 * e), en(d * 1.0, radio - 20 * e), Paint()..color = tinta..strokeWidth = 1.8 * e);
      if (d != -9 && d != -24) _letra(k, '${d.abs()}', en(d * 1.0, radio - 31 * e), 12 * e, d >= -3 ? const Color(0xffb3261e) : tinta);
    }
    _letra(k, 'dB', Offset(z.width / 2, centro.dy - radio * 0.55), 14 * e, tinta);
    if (lado.isNotEmpty) _letra(k, lado, Offset(z.width / 2, math.min(z.height - 9 * e, centro.dy - radio * 0.55 + 18 * e)), 9.5 * e, tinta);
    final cola = centro.dy < z.height ? centro : en(valor, centro.dy - z.height), punta = en(valor, radio - 7 * e);
    k.drawLine(cola + Offset(2 * e, 2 * e), punta + Offset(2 * e, 2 * e), Paint()..color = const Color(0x33000000)..strokeWidth = 3 * e);
    k.drawLine(cola, punta, Paint()..color = const Color(0xffb3261e)..strokeWidth = 2.4 * e..strokeCap = StrokeCap.round);
    if (centro.dy < z.height) k.drawCircle(centro, 9 * e, Paint()..color = const Color(0xff2a2723));
  }

  @override
  bool shouldRepaint(_Aguja o) => o.valor != valor || o.lado != lado;
}

class _Luces extends CustomPainter {
  const _Luces(this.v, this.pico);
  final List<double> v, pico;

  @override
  void paint(Canvas k, Size z) {
    k.drawRRect(RRect.fromRectAndRadius(Offset.zero & z, const Radius.circular(12)), Paint()..color = const Color(0xff0b1016));
    const n = 25; // de 2 en 2 dB, desde −50
    final pie = math.min(26.0, z.height * 0.16), w = (z.width - 24) / n, alto = math.min((z.height - pie - 16) / v.length - 8, 90.0);
    final y0 = (z.height - pie - v.length * (alto + 8) + 8) / 2;
    for (final (c, x) in v.indexed) {
      for (var i = 0; i < n; i++) {
        final d = -50.0 + i * 2, si = x >= d + 1, color = _colorNivel(d);
        final r = RRect.fromRectAndRadius(Rect.fromLTWH(12 + i * w + w * 0.1, y0 + c * (alto + 8), w * 0.8, alto), Radius.circular(w * 0.18));
        if (si) k.drawRRect(r.inflate(1.2), Paint()..color = color.withValues(alpha: 0.45)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
        final p = pico[c] >= d && pico[c] < d + 2 && pico[c] > -50;
        k.drawRRect(r, Paint()..color = si || p ? Color.lerp(color, Colors.white, 0.12)! : Color.lerp(const Color(0xff1b232c), color, 0.16)!);
      }
    }
    for (final d in const [-50, -40, -30, -20, -12, -6, 0]) {
      _letra(k, '${d.abs()}', Offset((12 + (d + 50) / 2 * w).clamp(12, z.width - 12), z.height - pie / 2 - 2), math.min(13, pie * 0.55), d >= -3 ? const Color(0xffff8a80) : const Color(0xffaab6c2));
    }
  }

  @override
  bool shouldRepaint(_Luces o) => true;
}

// ---- Escuchar las grabaciones -----------------------------------------------

class PanelReproductor extends StatefulWidget {
  const PanelReproductor(this.abridor, {super.key, this.solo, required this.quitarSolo, this.oir});
  final Abridor abridor;

  /// La que suena nada más abrir.
  final Elemento? oir;

  /// Solo las de esta partitura.
  final Reciente? solo;
  final VoidCallback quitarSolo;

  @override
  State<PanelReproductor> createState() => _PanelReproductorState();
}

class _PanelReproductorState extends State<PanelReproductor> {
  Abridor get _ab => widget.abridor;
  Ajustes get a => _ab.ajustes;
  List<Elemento>? _l;
  Object? _fallo;
  String? _de;

  @override
  void initState() {
    super.initState();
    unawaited(_leer());
    if (widget.oir case final e?) {
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? unawaited(_tocar(e)) : null);
    }
  }

  @override
  void dispose() {
    unawaited(_callarOidor(_ab));
    super.dispose();
  }

  Future<void> _leer() async {
    final c = _de = a.grabaciones?.id;
    if (c == null) return setState(() => _l = null);
    try {
      final l = [for (final e in await _ab.archivos.listar(c)) if (!e.carpeta && esAudio(e.nombre)) e]
        ..sort((x, y) => (y.fecha ?? DateTime(0)).compareTo(x.fecha ?? DateTime(0)));
      if (mounted && _de == c) {
        setState(() {
          _l = l;
          _fallo = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _fallo = e);
    }
  }

  Future<void> _elegir() async {
    if (await elegirCarpetaGrabaciones(Navigator.of(context), _ab) && mounted) await _leer();
  }

  Future<void> _tocar(Elemento e) async {
    final nav = Navigator.of(context), o = _ab.oidor;
    if (_ab.grabadora.activa) return avisoCorto(nav, 'Se está grabando: para la grabación para escuchar otra.');
    try {
      if (o.id == e.id) return await o.pausa(o.suena);
      final r = await _ab.archivos.preparar(e.id);
      if (mounted) await o.tocar(e.id, r);
    } catch (x) {
      avisar(nav, 'No se puede escuchar «${e.nombre}»', x);
    }
  }

  Future<void> _hacer(Elemento e, String que) async {
    final nav = Navigator.of(context);
    try {
      switch (que) {
        case 'nombre':
          if (_ab.oidor.id == e.id) await _callarOidor(_ab);
          if (await renombrarArchivo(nav, _ab, e.id, e.nombre) && mounted) await _leer();
        case 'compartir':
          await _ab.archivos.enviar([await _ab.archivos.preparar(e.id)]);
        case 'partitura':
          final r = a.partituraDe(e.id);
          if (r != null) await _ab.abrir(nav, Reciente([...r.ids], r.nombre), seguir: true);
        case 'separar':
          a.unirAudio(e.id, null);
          setState(() {});
        case 'formato':
          await elegirCalidad(context, a, (x) => a.comoGrabar = x);
          if (!mounted) return;
          final si = await dialogo<bool>(
            context: context,
            builder: (d) => AlertDialog(
              title: const Text('¿Guardarla en otro formato?'),
              content: Text('Se crea otro archivo, en ${a.comoGrabar.texto}. «${e.nombre}» se queda como está.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
                FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Guardar')),
              ],
            ),
          );
          if (si != true || !mounted) return;
          final sale = await _convertirYGuardar(
              nav, _ab, await _ab.archivos.preparar(e.id), partir(e.nombre).$1.replaceFirst(RegExp(r' \(original\)$'), ''), a.comoGrabar);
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
          if (_ab.oidor.id == e.id) await _callarOidor(_ab);
          await _ab.archivos.borrar(e.id);
          a.unirAudio(e.id, null);
          if (a.ficha(e.id) case final f?) a.ponerFicha(e.id, f..favorita = false);
          if (mounted) await _leer();
      }
    } catch (x) {
      avisar(nav, 'No se ha podido hacer', x);
    }
  }

  Widget _fila(Elemento e) {
    final t = Theme.of(context), esta = _ab.oidor.id == e.id, de = a.partituraDe(e.id), f = e.fecha;
    final ext = partir(e.nombre).$2.replaceFirst('.', '').toUpperCase();
    return ListTile(
      selected: esta,
      selectedTileColor: t.colorScheme.secondaryContainer.withValues(alpha: 0.5),
      leading: Icon(esta && _ab.oidor.suena ? Icons.pause_circle_filled : Icons.play_circle_fill, size: 36, color: t.colorScheme.primary),
      title: Text(partir(e.nombre).$1, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
          [ext, tamanoTexto(e.tamano), if (f != null) '${f.day}/${f.month}/${f.year}', if (de != null) 'con «${nombreObra(de.nombre)}»'].join(' · '),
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
            if (de != null) ('separar', Icons.link_off, 'Separar de la partitura'),
            if (ext == 'WAV') ('formato', Icons.transform, 'Guardar en otro formato…'),
            ('eliminar', Icons.delete_outline, 'Eliminar…'),
          ])
            PopupMenuItem(value: v, height: 44, child: Row(children: [Icon(i), const SizedBox(width: 12), Expanded(child: Text(x))])),
        ],
        child: const SizedBox(width: 40, height: 40, child: Icon(Icons.more_vert)),
      ),
    );
  }

  /// Lo que suena, siempre abajo y del mismo tamaño.
  Widget _barra(List<Elemento> l) {
    final o = _ab.oidor, t = Theme.of(context), e = [...l, ?widget.oir].where((x) => x.id == o.id).firstOrNull;
    final ms = o.dura.inMilliseconds.toDouble();
    return Material(
      color: t.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
        child: Row(children: [
          IconButton.filled(
              tooltip: o.suena ? 'Pausa' : 'Escuchar', iconSize: 30, onPressed: e == null ? null : () => _tocar(e), icon: Icon(o.suena ? Icons.pause : Icons.play_arrow)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e == null ? 'Toca una grabación para escucharla' : partir(e.nombre).$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall),
              SizedBox(
                height: 28,
                child: Slider(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  value: ms <= 0 ? 0 : o.va.inMilliseconds.clamp(0, ms).toDouble(),
                  max: ms <= 0 ? 1 : ms,
                  onChanged: e == null ? null : (v) => unawaited(o.ir(Duration(milliseconds: v.round()))),
                ),
              ),
            ]),
          ),
          const SizedBox(width: 8),
          Text('${duracion(o.va)}\n${duracion(o.dura)}', textAlign: TextAlign.right, style: t.textTheme.bodySmall),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([a, _ab.oidor]),
        builder: (context, _) {
          final c = a.grabaciones, solo = widget.solo;
          final l = [
            for (final e in _l ?? const <Elemento>[])
              if (solo == null || a.partituraDe(e.id)?.clave == solo.clave) e,
          ];
          Widget mensaje(String x, String boton, VoidCallback f) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(x, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: f, child: Text(boton)),
                  ]),
                ),
              );
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Column(children: [
              if (c != null)
                Row(children: [
                  const Dibujo('open_file_folder', tamano: 24),
                  const SizedBox(width: 8),
                  Expanded(child: Text(c.nombre, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  TextButton(onPressed: _elegir, child: const Text('Cambiar')),
                  IconButton(tooltip: 'Volver a mirar', onPressed: _leer, icon: const Icon(Icons.refresh)),
                ]),
              if (solo != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: InputChip(label: Text('Solo las de «${nombreObra(solo.nombre)}»'), onDeleted: widget.quitarSolo, deleteButtonTooltipMessage: 'Ver todas'),
                ),
              Expanded(
                child: c == null
                    ? mensaje('Elige la carpeta donde están o donde quieres guardar tus grabaciones.', 'Elegir la carpeta', _elegir)
                    : _fallo != null
                        ? mensaje('No se puede ver esa carpeta. ${motivo(_fallo!)}', 'Elegir otra', _elegir)
                        : _l == null
                            ? const Center(child: CircularProgressIndicator())
                            : l.isEmpty
                                ? Center(child: Text(solo == null ? 'Aún no hay grabaciones en esta carpeta.' : 'Esta partitura no tiene grabaciones.', textAlign: TextAlign.center))
                                : Material(type: MaterialType.transparency, child: Scrollbar(child: ListView.builder(itemCount: l.length, itemBuilder: (_, i) => _fila(l[i])))),
              ),
              if (l.isNotEmpty || widget.oir != null) _barra(l),
            ]),
          );
        },
      );
}

// ---- La pastilla ------------------------------------------------------------

/// Se está grabando y se mira otra cosa: el tiempo, pausa y parar. Se puede apartar con el dedo.
class PastillaGrabar extends StatefulWidget {
  const PastillaGrabar(this.abridor, {super.key});
  final Abridor abridor;

  @override
  State<PastillaGrabar> createState() => _PastillaGrabarState();
}

class _PastillaGrabarState extends State<PastillaGrabar> {
  Offset? _p;
  static const _tam = Size(196, 46);

  @override
  Widget build(BuildContext context) {
    final g = widget.abridor.grabadora;
    return ListenableBuilder(
      listenable: Listenable.merge([g, widget.abridor.concierto]),
      builder: (context, _) {
        if (!g.activa || g.seMira) return const SizedBox.shrink();
        final m = MediaQuery.of(context), z = m.size;
        final p = _p ?? Offset((z.width - _tam.width) / 2, z.height - m.padding.bottom - 84 - _tam.height);
        final sitio = Offset(p.dx.clamp(4, math.max(4, z.width - _tam.width - 4)), p.dy.clamp(m.padding.top + 4, math.max(m.padding.top + 4, z.height - _tam.height - 4)));
        Widget boton(IconData i, String x, VoidCallback f) => Semantics(
            button: true, label: x, child: InkResponse(onTap: f, radius: 22, child: SizedBox(width: 42, height: 46, child: Icon(i, color: Colors.white, size: 26))));
        final pausada = g.paso == PasoGrabar.pausada;
        return Stack(children: [
          Positioned(
            left: sitio.dx,
            top: sitio.dy,
            // Con el bloqueo de concierto, ningún toque hace nada.
            child: IgnorePointer(
              ignoring: widget.abridor.concierto.value,
              child: GestureDetector(
                onPanUpdate: (d) => setState(() => _p = sitio + d.delta),
                child: Material(
                  color: const Color(0xe6202427),
                  elevation: 4,
                  borderRadius: BorderRadius.circular(23),
                  child: SizedBox.fromSize(
                    size: _tam,
                    child: Row(children: [
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(23),
                          onTap: () => unawaited(widget.abridor.irAGrabar()),
                          child: Row(children: [
                            const SizedBox(width: 14),
                            Icon(Icons.fiber_manual_record, color: pausada ? const Color(0xff8a8f94) : const Color(0xffff3b30), size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                                child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(duracion(g.van),
                                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])))),
                          ]),
                        ),
                      ),
                      boton(pausada ? Icons.play_arrow : Icons.pause, pausada ? 'Seguir grabando' : 'Pausar la grabación', () => g.pausar(!pausada)),
                      boton(Icons.stop, 'Parar la grabación', () => unawaited(widget.abridor.pararYAvisar())),
                      const SizedBox(width: 6),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ]);
      },
    );
  }
}
