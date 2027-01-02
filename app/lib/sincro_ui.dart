// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'abridor.dart';
import 'apuntes.dart';
import 'apuntes_ui.dart' show abrirApunte, cuandoFue;
import 'movible.dart';
import 'nube.dart';
import 'dibujo.dart' show confirmar;
import 'red.dart';
import 'sincro.dart';

IconData _icono(Sincro s) => !s.conectada
    ? Icons.cloud_off_outlined
    : s.trabajando
        ? Icons.cloud_sync_outlined
        : s.fallo == null
            ? Icons.cloud_done_outlined
            : s.fallo!.pasajero
                ? Icons.cloud_queue
                : Icons.sync_problem;

/// En la pantalla de Notas: dice cómo está y abre la ventana.
class BotonNube extends StatelessWidget {
  const BotonNube(this.abridor, {super.key});
  final Abridor abridor;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: abridor.sincro,
        builder: (context, _) {
          final s = abridor.sincro, mal = s.fallo != null && !s.fallo!.pasajero;
          return IconButton(
            tooltip: 'Notas en todos tus aparatos',
            color: mal ? Theme.of(context).colorScheme.error : null,
            icon: Icon(_icono(s)),
            onPressed: () => unawaited(dialogo<void>(context: context, builder: (_) => VentanaNube(abridor: abridor))),
          );
        },
      );
}

class VentanaNube extends StatefulWidget {
  const VentanaNube({super.key, required this.abridor});
  final Abridor abridor;

  @override
  State<VentanaNube> createState() => _VentanaNubeState();
}

class _VentanaNubeState extends State<VentanaNube> {
  Sincro get _s => widget.abridor.sincro;
  Codigo? _codigo;
  bool _pidiendo = false;
  String? _mal;

  String _error(Object e) => e is FalloNube ? e.texto : 'No se ha podido. Prueba otra vez.';

  Future<void> _entrar() async {
    setState(() {
      _pidiendo = true;
      _mal = null;
      _codigo = null;
    });
    try {
      await _s.entrar((c) => setState(() => _codigo = c), () => mounted);
    } catch (e) {
      _mal = _error(e);
    }
    if (!mounted) return;
    setState(() {
      _pidiendo = false;
      _codigo = null;
    });
  }

  Future<void> _identificar() async {
    try {
      final e = (await widget.abridor.archivos.elegirArchivos())?.firstOrNull;
      if (e == null) return;
      await _s.identificar(await widget.abridor.archivos.preparar(e.id));
      _mal = null;
    } catch (e) {
      _mal = _error(e);
    }
    if (mounted) setState(() {});
  }

  Future<void> _salir() async {
    if (await confirmar(context, '¿Dejar de sincronizar?', 'Este aparato deja de mandar y recibir notas. No se borra ninguna: ni aquí, ni en tu cuenta, ni en los demás aparatos.', 'Dejar')) {
      await _s.salir();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _s,
        builder: (context, _) {
          final t = Theme.of(context), cerrar = TextButton(onPressed: () => Navigator.pop(context), child: Text(_pidiendo ? 'Cancelar' : 'Cerrar'));
          Widget p(String x, {TextStyle? estilo}) => Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(x, style: estilo));
          final c = _codigo;
          final (List<Widget> hijos, List<Widget> botones) = switch (null) {
            _ when c != null => (
                [
                  p('En el móvil o en el ordenador, abre esta página, entra con tu cuenta y escribe el código:'),
                  Center(child: SelectableText(c.pagina.replaceFirst(RegExp(r'^https?://(www\.)?'), ''), style: t.textTheme.titleMedium?.copyWith(color: t.colorScheme.primary))),
                  const SizedBox(height: 8),
                  Center(child: FittedBox(child: Text(c.codigo, style: t.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 2)))),
                  const SizedBox(height: 12),
                  const Row(children: [SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)), SizedBox(width: 12), Expanded(child: Text('Esperando a que des permiso…'))]),
                ],
                [
                  cerrar,
                  FilledButton(
                    onPressed: () async {
                      final m = ScaffoldMessenger.maybeOf(context);
                      await Clipboard.setData(ClipboardData(text: c.codigo));
                      if (!await const RedPropia().web(c.pagina)) m?.showSnackBar(const SnackBar(content: Text('No se ha podido abrir el navegador. Hazlo desde otro aparato.')));
                    },
                    child: const Text('Copiar y abrir aquí'),
                  ),
                ],
              ),
            _ when !_s.conIdentificacion => (
                [p('Para llevar tus notas a tu cuenta de Google falta la identificación de la aplicación: el archivo «client_secret_….json» que da Google al registrarla.')],
                [cerrar, FilledButton(onPressed: () => unawaited(_identificar()), child: const Text('Elegir el archivo…'))],
              ),
            _ when !_s.conectada || (_s.fallo?.entrar ?? false) => (
                [
                  if (_s.conectada) p(_s.fallo!.texto, estilo: TextStyle(color: t.colorScheme.error)),
                  p('Lo que escribas aquí aparecerá en tus otros aparatos, y al revés. Sin internet se sigue escribiendo, y se pone al día después.'),
                  p('Las notas y sus fotos se guardan en tu Google Drive, en la carpeta «Notas de TotalAtril»: no la toques. La aplicación no ve nada más de tu Drive.'),
                ],
                [
                  cerrar,
                  FilledButton(
                      onPressed: _pidiendo ? null : () => unawaited(_entrar()),
                      child: Text(_pidiendo ? 'Un momento…' : 'Entrar con Google')),
                ],
              ),
            _ => (
                [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(_icono(_s), color: _s.fallo == null || _s.fallo!.pasajero ? t.colorScheme.primary : t.colorScheme.error),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Text(_s.trabajando
                            ? 'Poniendo al día…'
                            : _s.fallo?.texto ?? (_s.ultima == null ? 'Aún no se ha puesto al día.' : 'Todo al día · ${cuandoFue(_s.ultima!)}'))),
                  ]),
                  const SizedBox(height: 12),
                  if (_s.cuenta case final x?) p('Cuenta: $x'),
                  if (_s.pendientes case final n when n > 0 && !_s.trabajando) p(n == 1 ? 'Hay 1 cambio por subir.' : 'Hay $n cambios por subir.'),
                  p('Se hace solo, también al abrir la aplicación. Si cambias la misma nota en dos aparatos sin internet, se guardan las dos.', estilo: t.textTheme.bodySmall),
                ],
                [
                  TextButton(onPressed: () => unawaited(_salir()), child: const Text('Dejar…')),
                  cerrar,
                  FilledButton(onPressed: _s.trabajando ? null : () => unawaited(_s.ahora()), child: const Text('Ahora')),
                ],
              ),
          };
          return AlertDialog(
            title: const Text('Notas en tus aparatos'),
            content: SizedBox(
              width: 400,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (_mal case final x?) p(x, estilo: TextStyle(color: t.colorScheme.error)),
                ...hijos,
              ]),
            ),
            actions: botones,
          );
        },
      );
}

/// Alrededor de una nota abierta. Mientras lo está, lo que llega de otro aparato espera, y se avisa arriba.
class NotaAbierta extends StatefulWidget {
  const NotaAbierta({super.key, required this.abridor, required this.apunte, required this.child});
  final Abridor abridor;
  final Apunte apunte;
  final Widget child;

  @override
  State<NotaAbierta> createState() => _NotaAbiertaState();
}

class _NotaAbiertaState extends State<NotaAbierta> {
  static final _cuantas = <Apunte, int>{};
  Apunte get _a => widget.apunte;
  Sincro get _s => widget.abridor.sincro;

  @override
  void initState() {
    super.initState();
    _cuantas[_a] = (_cuantas[_a] ?? 0) + 1;
    _s.notas.enUso.add(_a);
  }

  @override
  void dispose() {
    // De la nota a su hoja y al revés hay un momento con las dos.
    final n = _cuantas[_a]! - 1;
    if (n > 0) {
      _cuantas[_a] = n;
    } else {
      _cuantas.remove(_a);
      _s.notas.enUso.remove(_a);
      if (_s.esperan.contains(_a.id)) scheduleMicrotask(() => unawaited(_s.ahora()));
    }
    super.dispose();
  }

  Future<void> _ver() async {
    final nav = Navigator.of(context), s = _s, ab = widget.abridor, id = _a.id;
    FocusScope.of(context).unfocus();
    nav.popUntil((r) => r.settings.name != 'apunte');
    s.notas.enUso.remove(_a);
    // Si ya estaba en ello, puede que esta se la haya saltado.
    await s.ahora();
    if (s.esperan.contains(id)) await s.ahora();
    final b = s.notas.todos.where((x) => x.id == id && x.tirado == null).firstOrNull;
    if (!nav.mounted) return;
    b == null ? avisoCorto(nav, 'Esa nota se ha quitado en otro aparato.') : unawaited(abrirApunte(nav, ab, b));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _s,
        builder: (context, hijo) {
          final c = Theme.of(context).colorScheme, si = _s.esperan.contains(_a.id);
          return Column(children: [
            if (si)
              Material(
                color: c.tertiaryContainer,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                    child: Row(children: [
                      Expanded(child: Text('Esta nota ha cambiado en otro aparato.', style: TextStyle(color: c.onTertiaryContainer))),
                      TextButton(onPressed: () => unawaited(_ver()), child: const Text('Verla')),
                    ]),
                  ),
                ),
              ),
            Expanded(child: MediaQuery.removePadding(context: context, removeTop: si, child: hijo!)),
          ]);
        },
        child: widget.child,
      );
}
