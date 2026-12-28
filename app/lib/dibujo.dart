import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Icono de color, los mismos de TotalTeca (ver assets/emoji/LICENSE).
class Dibujo extends StatelessWidget {
  const Dibujo(this.nombre, {super.key, this.tamano = 24});
  final String nombre;
  final double tamano;

  @override
  Widget build(BuildContext context) =>
      SvgPicture.asset('assets/emoji/$nombre.svg', width: tamano, height: tamano, excludeFromSemantics: true);
}

/// El dibujo de un archivo según su nombre.
String dibujoDe(String nombre) => nombre.toLowerCase().endsWith('.pdf') ? 'closed_book' : 'framed_picture';

Future<bool> confirmar(BuildContext context, String titulo, String texto, String si) async =>
    await showDialog<bool>(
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
