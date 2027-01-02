// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'abridor.dart';
import 'apuntes.dart';
import 'dibujo.dart';
import 'movible.dart';

enum DeFoto { camara, galeria, archivos }

/// De dónde sale la foto. En los aparatos sin cámara ni galería, solo se eligen.
Future<DeFoto?> dondeFoto(BuildContext boton, Abridor ab) async {
  if (!ab.archivos.puedeFoto) return DeFoto.archivos;
  final r = boton.findRenderObject()! as RenderBox;
  return desplegar<DeFoto>(boton, r.localToGlobal(Offset.zero) & r.size, const [
    PopupMenuItem(value: DeFoto.camara, height: 44, child: Row(children: [Dibujo('camera'), SizedBox(width: 12), Text('Hacer una foto')])),
    PopupMenuItem(value: DeFoto.galeria, height: 44, child: Row(children: [Dibujo('framed_picture'), SizedBox(width: 12), Text('Elegir de la galería')])),
    PopupMenuItem(value: DeFoto.archivos, height: 44, child: Row(children: [Dibujo('open_file_folder'), SizedBox(width: 12), Text('Elegir de los archivos')])),
  ]);
}

bool _pidiendo = false;

/// Las guarda con las notas: aunque la original se borre, sigue aquí. false si no se añade ninguna.
Future<bool> anadirFotos(NavigatorState nav, Abridor ab, Apunte a, DeFoto de) async {
  if (_pidiendo) return false;
  _pidiendo = true;
  final n = ab.ajustes.apuntes, l = <String>[];
  try {
    if (de == DeFoto.camara) {
      final f = await n.fotoNueva();
      if (await ab.archivos.foto(n.rutaFoto(f))) l.add(f);
    } else {
      for (final e in await (de == DeFoto.galeria ? ab.archivos.elegirFotos() : ab.archivos.elegirArchivos(imagenes: true)) ?? const []) {
        final f = await n.fotoNueva();
        await File(await ab.archivos.preparar(e.id)).copy(n.rutaFoto(f));
        l.add(f);
      }
    }
  } catch (e) {
    avisar(nav, 'No se ha podido añadir la foto', e);
  } finally {
    _pidiendo = false;
  }
  if (l.isNotEmpty) n.cambiar(a, () => a.fotos.addAll(l), true);
  return l.isNotEmpty;
}

/// Las fotos ya leídas, para pintarlas en la hoja. Avisa según llegan.
class FotosVistas extends ChangeNotifier {
  FotosVistas(this.ruta);
  final String Function(String) ruta;
  final _leidas = <String, ui.Image?>{};
  final _leyendo = <String, Future<void>>{};
  bool _fin = false;

  /// null mientras llega, o si no se puede leer.
  ui.Image? operator [](String f) {
    if (!_leidas.containsKey(f)) unawaited(leer(f));
    return _leidas[f];
  }

  Future<void> leer(String f) => _leyendo[f] ??= () async {
        ui.Image? i;
        try {
          final c = await ui.instantiateImageCodecWithSize(await ui.ImmutableBuffer.fromFilePath(ruta(f)), getTargetSize: (w, h) {
            final e = math.min(1.0, 1600 / math.max(w, h));
            return ui.TargetImageSize(width: math.max(1, (w * e).round()), height: math.max(1, (h * e).round()));
          });
          i = (await c.getNextFrame()).image;
          c.dispose();
        } catch (e) {
          debugPrint('No se ha podido leer la foto: $e');
        }
        if (_fin) return i?.dispose();
        _leidas[f] = i;
        notifyListeners();
      }();

  @override
  void dispose() {
    _fin = true;
    for (final i in _leidas.values) {
      i?.dispose();
    }
    super.dispose();
  }
}

/// [i] null: aún no ha llegado o no se puede leer.
void pintarFoto(Canvas c, ui.Image? i, Rect en) => i == null
    ? c.drawRect(en, Paint()..color = const Color(0x33808080))
    : c.drawImageRect(i, Offset.zero & Size(i.width.toDouble(), i.height.toDouble()), en, Paint()..filterQuality = FilterQuality.medium);

/// Una foto de una nota, leída al tamaño al que se ve.
class FotoNota extends StatelessWidget {
  const FotoNota(this.ruta, {super.key, this.entera = false});
  final String ruta;
  final bool entera;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, z) => Image.file(
          File(ruta),
          width: z.hasBoundedWidth ? z.maxWidth : null,
          height: z.hasBoundedHeight ? z.maxHeight : null,
          fit: entera ? BoxFit.contain : BoxFit.cover,
          cacheWidth: entera ? 2400 : ((z.hasBoundedWidth ? z.maxWidth : 400) * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(1, 2400),
          semanticLabel: 'Foto de la nota',
          errorBuilder: (_, _, _) => const Center(child: Padding(padding: EdgeInsets.all(16), child: Icon(Icons.broken_image_outlined))),
        ),
      );
}

/// Las fotos a toda la pantalla, para ampliarlas, mandarlas o quitarlas.
class PantallaFotos extends StatefulWidget {
  const PantallaFotos({super.key, required this.abridor, required this.apunte, this.primera = 0});
  final Abridor abridor;
  final Apunte apunte;
  final int primera;

  @override
  State<PantallaFotos> createState() => _PantallaFotosState();
}

class _PantallaFotosState extends State<PantallaFotos> {
  late int _i = widget.primera;
  late final _hojas = PageController(initialPage: _i);
  bool _ampliada = false;
  Apunte get _a => widget.apunte;
  Apuntes get _n => widget.abridor.ajustes.apuntes;

  @override
  void dispose() {
    _hojas.dispose();
    super.dispose();
  }

  Future<void> _quitar() async {
    if (!await confirmar(context, '¿Quitar esta foto?', 'Se elimina de la nota y no se podrá recuperar. Si la elegiste de tus fotos, la original no se toca.', 'Quitar')) return;
    if (!mounted) return;
    _n.quitarFoto(_a, _a.fotos[_i]);
    if (_a.fotos.isEmpty) return Navigator.pop(context);
    setState(() => _i = _i.clamp(0, _a.fotos.length - 1));
  }

  Future<void> _mandar() async {
    final nav = Navigator.of(context);
    try {
      await widget.abridor.archivos.enviar([_n.rutaFoto(_a.fotos[_i])]);
    } catch (e) {
      avisar(nav, 'No se ha podido compartir', e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text('${_i + 1} de ${_a.fotos.length}'),
          actions: [
            if (widget.abridor.archivos.puedeCompartir) IconButton(tooltip: 'Compartir la foto', icon: const Icon(Icons.share_outlined), onPressed: () => unawaited(_mandar())),
            IconButton(tooltip: 'Quitar la foto', icon: const Icon(Icons.delete_outline), onPressed: () => unawaited(_quitar())),
          ],
        ),
        body: PageView(
          controller: _hojas,
          physics: _ampliada ? const NeverScrollableScrollPhysics() : null,
          onPageChanged: (i) => setState(() => _i = i),
          children: [for (final f in _a.fotos) Ampliable(key: ValueKey(f), alAmpliar: (si) => si == _ampliada ? null : setState(() => _ampliada = si), child: FotoNota(_n.rutaFoto(f), entera: true))],
        ),
      );
}

/// Se amplía con dos dedos, con la rueda o con dos toques.
class Ampliable extends StatefulWidget {
  const Ampliable({super.key, required this.child, required this.alAmpliar});
  final Widget child;
  final ValueChanged<bool> alAmpliar;
  @override
  State<Ampliable> createState() => _AmpliableState();
}

class _AmpliableState extends State<Ampliable> {
  final _t = TransformationController();
  Offset _toque = Offset.zero;
  bool get _grande => _t.value.getMaxScaleOnAxis() > 1.02;

  void _dosToques() {
    const k = 2.5;
    _t.value = _grande ? Matrix4.identity() : (Matrix4.diagonal3Values(k, k, 1)..setTranslationRaw(_toque.dx * (1 - k), _toque.dy * (1 - k), 0));
    widget.alAmpliar(_grande);
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onDoubleTapDown: (d) => _toque = d.localPosition,
        onDoubleTap: _dosToques,
        child: InteractiveViewer(
            transformationController: _t, maxScale: 8, onInteractionEnd: (_) => widget.alAmpliar(_grande), child: SizedBox.expand(child: widget.child)),
      );
}
