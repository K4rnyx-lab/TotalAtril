// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'abridor.dart';
import 'acompanar_ui.dart';
import 'ajustes.dart';
import 'aparatos.dart';
import 'archivos.dart';
import 'efectos.dart';
import 'grabacion.dart';
import 'mesa.dart';
import 'movible.dart';
import 'renombrar.dart';
import 'sesion.dart' show nombreObra;
import 'tocar.dart';

/// Las dos caras de Audio.
enum VistaAudio { grabadora, reproductor }

/// La aguja o las luces.
enum VistaGrabar {
  aguja('Aguja'),
  luces('Luces');

  const VistaGrabar(this.nombre);
  final String nombre;
}

Future<void> callarOidor(Abridor a) => a.oidor.callar().catchError((Object e) => debugPrint('No se calla: $e'));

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
///
/// Con [como], se guarda como se oye, con su tono, su velocidad y su trozo.
Future<Elemento?> convertirYGuardar(NavigatorState nav, Abridor a, String original, String nombre, ComoGrabar c, {ComoTocar? como, Efectos? efectos}) async {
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
    var de = original;
    if (esMidi(original)) await a.bancos.poner();
    if (como != null) {
      de = '${tmp.path}${Platform.pathSeparator}cambiado.wav';
      await MotorTocar.actual.guardar(original, de, como, efectos: efectos, van: (v) => van.value = v * 0.7, dejar: () => dejar);
    }
    final ya = como == null ? 0.0 : 0.7;
    await MotorGrabar.actual.convertir(de, sale, c, van: (v) => van.value = ya + v * (1 - ya), dejar: () => dejar);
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
    // Lo que se estuviera oyendo del reproductor sigue.
    final ab = widget.abridor;
    if (ab.oidor.elemento == null) scheduleMicrotask(() => unawaited(callarOidor(ab)));
    super.dispose();
  }

  void _poner(ComoGrabar c) {
    a.comoGrabar = c;
    unawaited(g.cambiar(c));
  }

  Future<void> _empezar() async {
    await callarOidor(widget.abridor);
    if (!mounted) return;
    g.fondo == null ? await g.empezar(a.comoGrabar) : await grabarConFondo(Navigator.of(context), widget.abridor);
    if (mounted && g.fallo != null) avisar(Navigator.of(context), 'No se puede grabar', g.fallo!);
  }

  Future<void> _guardar() async {
    final t = g.toma, nav = Navigator.of(context);
    if (t == null || _guardando) return;
    final r = await dialogo<_ParaGuardar>(context: context, barrierDismissible: false, builder: (_) => _DialogoGuardar(widget.abridor));
    if (r == null || !mounted || a.grabaciones == null) return;
    await callarOidor(widget.abridor);
    _guardando = true;
    try {
      final c = a.comoGrabar, con = g.con;
      final e = con == null
          ? await convertirYGuardar(nav, widget.abridor, t.path, r.nombre, c)
          : await convertirYGuardar(nav, widget.abridor, r.que == _Que.sola ? con.sola : con.mezcla, r.nombre, c, como: const ComoTocar());
      if (e == null || !nav.mounted) return;
      if (con != null && r.que == _Que.dos) {
        final s = await convertirYGuardar(nav, widget.abridor, con.sola, '${r.nombre} (solo la toma)', c, como: const ComoTocar());
        if (s == null) return;
        if (r.conPartitura) a.unirAudio(s.id, Reciente(g.partitura!.$1, g.partitura!.$2));
      }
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
    await callarOidor(widget.abridor);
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
                                  PasoGrabar.grabando => g.faltan > 0 ? 'ENTRADA: ${g.faltan}' : 'GRABANDO',
                                  PasoGrabar.pausada => 'EN PAUSA',
                                  PasoGrabar.parando => 'ACABANDO…',
                                  PasoGrabar.quieta => g.midiendo ? 'MIDIENDO' : g.probando ? 'PROBANDO' : toma ? 'SIN GUARDAR' : g.abierta ? 'PREPARADA' : 'MICRÓFONO APAGADO',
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
              _BotonOir(widget.abridor, g.toma!.path, g.con?.mezcla),
              _Boton(Icons.save, 'Guardar', _guardar, fuerte: true),
            ] else ...[
              _Boton(pausada ? Icons.play_arrow : Icons.pause, pausada ? 'Seguir' : 'Pausa', g.activa && g.suenaCon == null ? () => g.pausar(!pausada) : null),
              _Boton(Icons.fiber_manual_record, 'Grabar', !g.activa && g.paso != PasoGrabar.parando && !g.midiendo ? _empezar : null, rojo: true),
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
                            : g.suenaCon != null
                                ? 'Con «${nombreObra(g.suenaCon!.elemento.nombre)}». Se para solo al acabar la música.'
                            : g.activa
                                ? 'Puedes ir a la partitura o a otra herramienta: sigue grabando.'
                                : 'Que la aguja se mueva sin llegar casi nunca al rojo.',
                    style: t.bodyMedium),
              ),
            ),
            const SizedBox(height: 8),
            if (toma && g.con != null)
              SizedBox(height: 168, child: Center(child: MezclaToma(widget.abridor)))
            else
              IgnorePointer(
              ignoring: !libre,
              child: Opacity(
                opacity: libre ? 1 : 0.45,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  CampoFondo(widget.abridor),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: Campo('Calidad', c.preparado ?? c.texto, () => unawaited(elegirCalidad(context, a, _poner)))),
                    const SizedBox(width: 8),
                    Expanded(child: Elegir<int>('Micrófono', g.microfono, l, (v) => unawaited(g.elegirMicrofono(v, c)), texto: g.microfono < 0 ? 'Automático' : null)),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                        child: Campo('Se guardan en', a.grabaciones?.nombre ?? 'Elegir la carpeta…',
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
  const _BotonOir(this.a, this.ruta, this.mezcla);
  final Abridor a;
  final String ruta;

  /// Con acompañamiento, lo que se oye son las dos cosas.
  final String? mezcla;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: a.oidor,
        builder: (context, _) {
          final o = a.oidor, esta = o.id == ruta, suena = esta && o.suena;
          return _Boton(suena ? Icons.pause : Icons.play_arrow, suena ? 'Pausa' : 'Escuchar', () async {
            try {
              esta ? await o.pausa(suena) : await o.tocar(ruta, mezcla ?? ruta);
            } catch (e) {
              if (context.mounted) avisar(Navigator.of(context), 'No se puede escuchar', e);
            }
          });
        },
      );
}

/// Como [Elegir], pero abre lo que se diga.
class Campo extends StatelessWidget {
  const Campo(this.titulo, this.texto, this.f, {super.key});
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

/// Lo que se guarda de una toma con acompañamiento.
enum _Que {
  mezcla('La mezcla'),
  sola('Solo lo tuyo'),
  dos('Las dos');

  const _Que(this.nombre);
  final String nombre;
}

class _ParaGuardar {
  const _ParaGuardar(this.nombre, {required this.original, required this.conPartitura, required this.que});
  final _Que que;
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
  _Que _que = _Que.mezcla;

  String _propuesto() {
    final t = DateTime.now();
    final dia = '${t.day}-${t.month}-${t.year}';
    if (widget.abridor.grabadora.con case final c? when _de == null) return '${partir(nombreObra(c.nombre)).$1} $dia';
    return _de == null ? 'Grabación $dia' : '${partir(nombreObra(_de.$2)).$1} $dia';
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
    nav.pop(_ParaGuardar(n, original: a.comoGrabar.guardarOriginal, conPartitura: _conPartitura, que: _que));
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
                if (widget.abridor.grabadora.con != null) ...[
                  fichas(_que, [for (final q in _Que.values) (q, q.nombre)], (q) => setState(() => _que = q)),
                  const SizedBox(height: 12),
                ],
                Campo('Calidad', c.preparado == null ? c.texto : '${c.preparado} (${c.texto})', () => unawaited(elegirCalidad(context, a, (x) => a.comoGrabar = x))),
                const SizedBox(height: 12),
                Campo('Se guarda en', a.grabaciones?.nombre ?? 'Elegir la carpeta…',
                    () => unawaited(elegirCarpetaGrabaciones(Navigator.of(context), widget.abridor))),
                const SizedBox(height: 4),
                if (_de != null) casilla('Unirla a «${nombreObra(_de.$2)}»', _conPartitura, (v) => setState(() => _conPartitura = v)),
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
  const Vumetros(this.estado, {super.key, required this.canales, required this.vista, this.numeros = true});

  /// Los decibelios debajo de las luces.
  final bool numeros;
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
      return CustomPaint(size: Size.infinite, painter: _Luces(List.of(_v.take(n)), List.of(_pico.take(n)), widget.numeros));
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
  const _Luces(this.v, this.pico, this.numeros);
  final List<double> v, pico;
  final bool numeros;

  @override
  void paint(Canvas k, Size z) {
    k.drawRRect(RRect.fromRectAndRadius(Offset.zero & z, const Radius.circular(12)), Paint()..color = const Color(0xff0b1016));
    const n = 25; // de 2 en 2 dB, desde −50
    final pie = !numeros ? 0.0 : math.min(26.0, z.height * 0.16), w = (z.width - 24) / n, alto = math.min((z.height - pie - 16) / v.length - 8, 90.0);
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
    if (!numeros) return;
    for (final d in const [-50, -40, -30, -20, -12, -6, 0]) {
      _letra(k, '${d.abs()}', Offset((12 + (d + 50) / 2 * w).clamp(12, z.width - 12), z.height - pie / 2 - 2), math.min(13, pie * 0.55), d >= -3 ? const Color(0xffff8a80) : const Color(0xffaab6c2));
    }
  }

  @override
  bool shouldRepaint(_Luces o) => true;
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

/// Suena un audio y se mira otra cosa, como la partitura: pausa, diez segundos atrás y cerrar. Se aparta con el dedo.
class PastillaOir extends StatefulWidget {
  const PastillaOir(this.abridor, {super.key});
  final Abridor abridor;

  @override
  State<PastillaOir> createState() => _PastillaOirState();
}

class _PastillaOirState extends State<PastillaOir> {
  Offset? _p;
  static const _fila = 46.0;

  /// Se cierra la aplicación entera, o vuelve a empezar tras recuperar una copia.
  @override
  void dispose() {
    final a = widget.abridor;
    scheduleMicrotask(() => unawaited(callarOidor(a)));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.abridor, o = a.oidor;
    return ListenableBuilder(
      listenable: Listenable.merge([o, a.concierto, a.ajustes]),
      builder: (context, _) {
        final e = o.elemento;
        if (e == null || o.seMira) return const SizedBox.shrink();
        final m = MediaQuery.of(context), z = m.size, ancho = math.min(340.0, z.width - 8), entera = a.ajustes.oirEntera, alto = entera ? _fila * 2 : _fila;
        final k = o.como;
        void como(ComoTocar n) {
          o.cambiar(n);
          if (o.id case final id?) a.ajustes.ponerComoTocar(id, o.como);
        }

        final p = _p ?? Offset((z.width - ancho) / 2, z.height - m.padding.bottom - 84 - alto);
        final sitio = Offset(p.dx.clamp(4, math.max(4, z.width - ancho - 4)), p.dy.clamp(m.padding.top + 4, math.max(m.padding.top + 4, z.height - alto - 4)));
        Widget boton(IconData i, String x, VoidCallback? f, {double w = 40, bool si = false}) => Semantics(
            button: true,
            enabled: f != null,
            label: x,
            child: InkResponse(
                onTap: f, radius: 22, child: SizedBox(width: w, height: _fila, child: Icon(i, color: si ? const Color(0xffffb300) : Colors.white.withValues(alpha: f == null ? 0.35 : 1), size: 25))));
        return Stack(children: [
          Positioned(
            left: sitio.dx,
            top: sitio.dy,
            // Con el bloqueo de concierto, ningún toque hace nada, salvo que se elija lo contrario.
            child: IgnorePointer(
              ignoring: a.concierto.value && !a.ajustes.concierto.audio,
              child: GestureDetector(
                onPanUpdate: (d) => setState(() => _p = sitio + d.delta),
                child: Material(
                  color: const Color(0xe6202427),
                  elevation: 4,
                  borderRadius: BorderRadius.circular(23),
                  clipBehavior: Clip.antiAlias,
                  child: SizedBox(
                    width: ancho,
                    height: alto,
                    child: Stack(children: [
                      // Por dónde va, en una raya al pie.
                      Positioned(
                          left: 0,
                          bottom: 0,
                          width: ancho * (o.dura > Duration.zero ? (o.va.inMilliseconds / o.dura.inMilliseconds).clamp(0.0, 1.0) : 0),
                          height: 3,
                          child: const ColoredBox(color: Color(0xffffb300))),
                      Column(children: [SizedBox(height: _fila, child: Row(children: [
                        const SizedBox(width: 4),
                        if (!entera) boton(Icons.skip_previous, 'Anterior', () => a.oirVecino(-1), w: 36),
                        boton(o.suena ? Icons.pause : Icons.play_arrow, o.suena ? 'Pausa' : 'Seguir escuchando', () => unawaited(o.pausa(o.suena))),
                        if (!entera) boton(Icons.skip_next, 'Siguiente', a.vecino(1) == null ? null : () => a.oirVecino(1), w: 36) else const SizedBox(width: 4),
                        Expanded(
                          child: Semantics(
                            button: true,
                            label: 'Volver al reproductor',
                            child: InkWell(
                              onTap: () {
                                if (a.navegador.currentState case final n?) unawaited(a.audio(n, vista: VistaAudio.reproductor));
                              },
                              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                Text(partir(e.nombre).$1,
                                    maxLines: 1, overflow: TextOverflow.ellipsis, textScaler: TextScaler.noScaling, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
                                Text('${duracion(o.va)} de ${duracion(o.dura)}',
                                    maxLines: 1, textScaler: TextScaler.noScaling, style: const TextStyle(color: Color(0xffc4cad0), fontSize: 12, fontFeatures: [FontFeature.tabularFigures()])),
                              ]),
                            ),
                          ),
                        ),
                        boton(entera ? Icons.expand_less : Icons.expand_more, entera ? 'Menos mandos' : 'Más mandos', () => a.ajustes.oirEntera = !entera, w: 38),
                        boton(Icons.close, 'Dejar de escuchar', () => unawaited(callarOidor(a)), w: 38),
                        const SizedBox(width: 6),
                      ])),
                      if (entera)
                        SizedBox(
                          height: _fila,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                              boton(Icons.skip_previous, 'Anterior', () => a.oirVecino(-1), w: 38),
                              boton(Icons.replay_10, '10 segundos atrás', () => unawaited(o.ir(o.va - const Duration(seconds: 10))), w: 38),
                              boton(Icons.forward_10, '10 segundos adelante', () => unawaited(o.ir(o.va + const Duration(seconds: 10))), w: 38),
                              boton(Icons.skip_next, 'Siguiente', a.vecino(1) == null ? null : () => a.oirVecino(1), w: 38),
                              boton(
                                  Icons.repeat,
                                  k.b != null
                                      ? 'Quitar el trozo que se repite'
                                      : k.a != null
                                          ? 'Marcar el final del trozo'
                                          : 'Repetir un trozo: marcar el principio', () {
                                o.marcar();
                                como(o.como);
                              }, w: 38, si: k.a != null),
                              const SizedBox(width: 4),
                              boton(Icons.remove, 'Más lento', k.velocidad <= 0.25 ? null : () => como(k.con(velocidad: ((k.velocidad * 100).round() - 5) / 100)), w: 34),
                              Semantics(
                                button: true,
                                label: 'Velocidad normal',
                                child: InkResponse(
                                  onTap: k.velocidad == 1 ? null : () => como(k.con(velocidad: 1)),
                                  child: SizedBox(
                                    width: 50,
                                    height: _fila,
                                    child: Center(
                                      child: Text('${(k.velocidad * 100).round()} %',
                                          maxLines: 1,
                                          textScaler: TextScaler.noScaling,
                                          style: TextStyle(color: k.velocidad == 1 ? Colors.white : const Color(0xffffb300), fontSize: 14, fontWeight: FontWeight.w700)),
                                    ),
                                  ),
                                ),
                              ),
                              boton(Icons.add, 'Más rápido', k.velocidad >= 2 ? null : () => como(k.con(velocidad: ((k.velocidad * 100).round() + 5) / 100)), w: 34),
                            ]),
                          ),
                        ),
                      ]),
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
