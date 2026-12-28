import 'package:flutter/material.dart';

import 'abridor.dart';
import 'ajustes.dart';
import 'archivos.dart';
import 'dibujo.dart';

/// Las partituras y subcarpetas de una carpeta.
class PantallaCarpeta extends StatefulWidget {
  const PantallaCarpeta({super.key, required this.abridor, required this.raiz});
  final Abridor abridor;
  final Elemento raiz;

  @override
  State<PantallaCarpeta> createState() => _PantallaCarpetaState();
}

class _PantallaCarpetaState extends State<PantallaCarpeta> {
  late final List<Elemento> _camino = [widget.raiz];
  final _filtro = TextEditingController();
  List<Elemento>? _lista;
  Object? _error;
  int _turno = 0;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _filtro.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    final turno = ++_turno;
    setState(() {
      _lista = null;
      _error = null;
    });
    try {
      final l = [
        for (final e in await widget.abridor.archivos.listar(_camino.last.id))
          if (!e.nombre.startsWith('.') && (e.carpeta || esPartitura(e.nombre))) e,
      ]..sort((a, b) => a.carpeta != b.carpeta ? (a.carpeta ? -1 : 1) : compararNombres(a.nombre, b.nombre));
      if (mounted && turno == _turno) setState(() => _lista = l);
    } catch (e) {
      if (mounted && turno == _turno) setState(() => _error = e);
    }
  }

  void _ir(void Function() cambio) {
    cambio();
    _filtro.clear();
    _cargar();
  }

  void _tocar(Elemento e) => e.carpeta
      ? _ir(() => _camino.add(e))
      : widget.abridor.abrir(
          Navigator.of(context), Reciente([e.id], e.nombre, sub: [for (final c in _camino.skip(1)) c.nombre]));

  @override
  Widget build(BuildContext context) {
    final l = _lista?.where((e) => coincide(e.nombre, _filtro.text)).toList();
    final esquema = Theme.of(context).colorScheme;
    return PopScope(
      canPop: _camino.length == 1,
      onPopInvokedWithResult: (salio, _) {
        if (!salio) _ir(_camino.removeLast);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_camino.map((e) => e.nombre).join(' › '), style: Theme.of(context).textTheme.titleMedium, maxLines: 2),
          actions: [
            IconButton(
              tooltip: 'Volver a Inicio',
              icon: const Icon(Icons.home),
              onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
            ),
          ],
        ),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _filtro,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.search),
                hintText: 'Buscar en esta carpeta',
                suffixIcon: _filtro.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Quitar la búsqueda',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(_filtro.clear),
                      ),
              ),
            ),
          ),
          Expanded(
            child: _error != null
                ? _mensaje('No se puede leer esta carpeta. Si está en un pendrive o una tarjeta, comprueba que está '
                    'conectado.', reintentar: true)
                : l == null
                    ? const Center(child: CircularProgressIndicator())
                    : l.isEmpty
                        ? _mensaje(_lista!.isEmpty
                            ? 'Aquí no hay partituras: ni PDF, ni imágenes, ni otras carpetas.'
                            : 'Nada coincide con «${_filtro.text}».')
                        : ListView.builder(
                            itemCount: l.length,
                            itemBuilder: (_, i) {
                              final e = l[i];
                              final f = e.fecha;
                              return ListTile(
                                leading: Dibujo(e.carpeta ? 'file_folder' : dibujoDe(e.nombre), tamano: 28),
                                title: Text(e.nombre),
                                subtitle: e.carpeta
                                    ? null
                                    : Text([
                                        if (e.tamano > 0) tamanoTexto(e.tamano),
                                        if (f != null)
                                          '${'${f.day}'.padLeft(2, '0')}/${'${f.month}'.padLeft(2, '0')}/${f.year}',
                                      ].join(' · ')),
                                trailing: e.carpeta ? Icon(Icons.chevron_right, color: esquema.outline) : null,
                                onTap: () => _tocar(e),
                              );
                            },
                          ),
          ),
        ]),
      ),
    );
  }

  Widget _mensaje(String t, {bool reintentar = false}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(t, textAlign: TextAlign.center),
            if (reintentar) ...[
              const SizedBox(height: 12),
              FilledButton(onPressed: _cargar, child: const Text('Volver a intentarlo')),
            ],
          ]),
        ),
      );
}
