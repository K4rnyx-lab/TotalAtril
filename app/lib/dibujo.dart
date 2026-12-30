// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'archivos.dart';
import 'grabacion.dart' show esAudio;
import 'movible.dart';

/// Los iconos de colores, o los clásicos de una sola tinta. Va encima de toda la aplicación.
class EstiloIconos extends InheritedWidget {
  const EstiloIconos({super.key, required this.colores, required super.child});
  final bool colores;

  static bool deColores(BuildContext c) => c.dependOnInheritedWidgetOfExactType<EstiloIconos>()?.colores ?? true;

  @override
  bool updateShouldNotify(EstiloIconos o) => o.colores != colores;
}

/// Icono de color, los mismos de TotalTeca (ver assets/emoji/LICENSE), o su clásico.
/// La ✓ de un botón de marcar, siempre en su hueco: transparente si no está marcado.
class Marca extends StatelessWidget {
  const Marca(this.si, {super.key});
  final bool si;

  @override
  Widget build(BuildContext context) =>
      Icon(Icons.check, size: 18, color: si ? Theme.of(context).colorScheme.onSecondaryContainer : Colors.transparent);
}

class Dibujo extends StatelessWidget {
  const Dibujo(this.nombre, {super.key, this.tamano = 24});
  final String nombre;
  final double tamano;

  static const clasicos = {
    'afinador': Icons.speed,
    'artist_palette': Icons.palette_outlined,
    'books': Icons.library_books_outlined,
    'card_index_dividers': Icons.collections_bookmark_outlined,
    'clipboard': Icons.content_paste,
    'closed_book': Icons.picture_as_pdf_outlined,
    'disco_duro': Icons.storage,
    'dos_hojas': Icons.file_copy_outlined,
    'eject_button': Icons.eject,
    'file_folder': Icons.folder_outlined,
    'framed_picture': Icons.image_outlined,
    'gear': Icons.settings_outlined,
    'house': Icons.home_outlined,
    'magnifying_glass_tilted_left': Icons.search,
    'mantelpiece_clock': Icons.history,
    'memo': Icons.edit_note,
    'metronomo': Icons.av_timer,
    'musical_keyboard': Icons.piano,
    'guitar': Icons.music_note,
    'diapason': Icons.music_note,
    'de_oido': Icons.hearing,
    'audio': Icons.library_music,
    'nube': Icons.cloud,
    'seguir': Icons.bookmark_outline,
    'partitura': Icons.file_open_outlined,
    'escanear': Icons.document_scanner_outlined,
    'notas': Icons.sticky_note_2_outlined,
    'atril': Icons.queue_music,
    'musical_score': Icons.queue_music,
    'open_book': Icons.menu_book,
    'open_file_folder': Icons.folder_open_outlined,
    'outbox_tray': Icons.share,
    'page_facing_up': Icons.article_outlined,
    'pencil': Icons.edit_outlined,
    'pendrive': Icons.usb,
    'printer': Icons.print_outlined,
    'up_arrow': Icons.arrow_upward,
    'down_arrow': Icons.arrow_downward,
    'counterclockwise_arrows_button': Icons.refresh,
    'camera': Icons.photo_camera_outlined,
    'plus': Icons.add,
    'input_numbers': Icons.pin_outlined,
    'round_pushpin': Icons.place_outlined,
    'star': Icons.star_outline,
    'studio_microphone': Icons.graphic_eq,
    'red_question_mark': Icons.help_outline,
    'grabar': Icons.fiber_manual_record,
    'mas': Icons.more_horiz,
    'wastebasket': Icons.delete_outline,
  };

  @override
  Widget build(BuildContext context) => EstiloIconos.deColores(context)
      ? SvgPicture.asset('assets/emoji/$nombre.svg', width: tamano, height: tamano, excludeFromSemantics: true)
      : Icon(clasicos[nombre], size: tamano);
}

/// El dibujo de un archivo según su nombre.
String dibujoDe(String nombre) =>
    nombre.toLowerCase().endsWith('.pdf') ? 'closed_book' : esAudio(nombre) ? 'audio' : esLetra(nombre) ? 'page_facing_up' : 'framed_picture';

Future<bool> confirmar(BuildContext context, String titulo, String texto, String si) async =>
    await dialogo<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(titulo),
        content: Text(texto),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(si)),
        ],
      ),
    ) ??
    false;
