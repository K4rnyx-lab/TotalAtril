// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'package:flutter/material.dart';

import 'abridor.dart';
import 'sesion.dart';
import 'movible.dart';

/// Preguntas y avisos del guardado.
enum _Donde { alLado, otro, luego }

/// Ofrece crear la carpeta de las anotadas. false si no queda elegida.
Future<bool> proponerCarpeta(BuildContext context, Sesion s) async {
  final nav = Navigator.of(context);
  final android = s.reciente.ids.first.startsWith('content:');
  final d = await dialogo<_Donde>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('¿Dónde guardo las partituras anotadas?'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Tus originales no se tocan nunca: las anotaciones van en una copia con la fecha.'),
        const SizedBox(height: 12),
        _opcion(c, _Donde.alLado, 'Al lado de los originales', 'Crea la carpeta «${s.nombreCarpetaPropuesta}».'
            '${android ? ' Elige la carpeta que contiene la de tus partituras. Si Android no te deja usarla, crea ahí una nueva y elígela.' : ''}'),
        _opcion(c, _Donde.otro, 'En otra carpeta', 'La que tú elijas.'),
        _opcion(c, _Donde.luego, 'Más tarde', 'Te lo preguntaré al guardar.'),
      ]),
    ),
  );
  s.ajustes.ofrecida();
  try {
    return switch (d) {
      _Donde.alLado => await s.crearCarpetaAlLado(),
      _Donde.otro => await elegirCarpetaAnotadas(s.archivos, s.ajustes, (n) => preguntarDentro(nav, n)),
      _ => false,
    };
  } catch (e) {
    avisar(nav, 'No se ha podido preparar la carpeta', e);
    return false;
  }
}

/// Dentro de la carpeta elegida, ¿una aparte para las anotadas?
Future<bool?> preguntarDentro(NavigatorState nav, String nombre) => dialogo<bool>(
      context: nav.context,
      builder: (c) => AlertDialog(
        title: Text('Has elegido «$nombre»'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          _opcion(c, true, 'Crear dentro «$carpetaAnotadas»', 'Las copias quedan aparte de los originales. Si ya existe, se usa esa.'),
          _opcion(c, false, 'Guardar aquí mismo', 'Junto a lo que ya hay. Las copias llevan la fecha en el nombre.'),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar'))],
      ),
    );

Widget _opcion(BuildContext c, Object d, String titulo, String texto) => ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(titulo, style: Theme.of(c).textTheme.titleMedium),
      subtitle: Text(texto),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.pop(c, d),
    );

/// true si ha quedado guardado.
Future<bool> guardar(BuildContext context, Sesion s, {bool como = false}) async {
  final nav = Navigator.of(context);
  if (!como && s.necesitaCarpeta && !await proponerCarpeta(context, s)) return false;
  if (!nav.mounted) return false;
  // Mientras se escribe no se puede seguir anotando: lo guardado es justo lo que se ve.
  final espera = DialogRoute<void>(
    context: nav.context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(children: [CircularProgressIndicator(), SizedBox(width: 20), Expanded(child: Text('Guardando…'))]),
      ),
    ),
  );
  final fin = nav.push(espera);
  try {
    final c = como ? await s.guardarComo() : await s.guardar();
    if (c != null && nav.mounted) {
      ScaffoldMessenger.of(nav.context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text('Guardada como «${c.nombre}»'), duration: const Duration(seconds: 2)));
    }
    return c != null;
  } catch (e) {
    avisar(nav, 'No se ha podido guardar. Tus anotaciones siguen aquí', e);
    return false;
  } finally {
    if (nav.mounted) nav.removeRoute(espera);
    fin.ignore();
  }
}

enum _Salida { guardar, como, no }

/// Con cambios sin guardar. true si se puede salir.
Future<bool> preguntarAlSalir(BuildContext context, Sesion s) async {
  final carpeta = s.ajustes.anotadas;
  final r = await dialogo<_Salida>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('¿Guardar las anotaciones?'),
      content: Text('Se guardarán en «${s.nombreAlGuardar}»'
          '${s.necesitaCarpeta || carpeta == null ? '' : ', en ${carpeta.nombre}'}. El original no cambia.'),
      actionsOverflowButtonSpacing: 4,
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
        TextButton(onPressed: () => Navigator.pop(c, _Salida.no), child: const Text('No guardar')),
        TextButton(onPressed: () => Navigator.pop(c, _Salida.como), child: const Text('Guardar como…')),
        FilledButton(onPressed: () => Navigator.pop(c, _Salida.guardar), child: const Text('Guardar')),
      ],
    ),
  );
  if (r == null || !context.mounted) return false;
  if (r == _Salida.no) {
    await s.descartar();
    return true;
  }
  return guardar(context, s, como: r == _Salida.como);
}
