// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

part of 'musica.dart';

/// Elegir el instrumento, corregirlo o crear uno.
class _Elegir extends StatefulWidget {
  const _Elegir(this.ajustes);
  final Ajustes ajustes;

  @override
  State<_Elegir> createState() => _ElegirState();
}

class _ElegirState extends State<_Elegir> {
  String _busca = '';

  void _usar(String? n) {
    widget.ajustes.musica.instrumento = n;
    widget.ajustes.musicaCambiada();
    Navigator.pop(context);
  }

  Future<void> _editar(Instrumento? i) async {
    final n = await Navigator.of(context)
        .push(MaterialPageRoute<String>(builder: (_) => PantallaInstrumento(ajustes: widget.ajustes, de: i)));
    if (!mounted) return;
    n == null ? setState(() {}) : _usar(n);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), m = widget.ajustes.musica;
    final todos = m.instrumentos.where((i) => coincide(i.nombre, _busca)).toList();
    Widget fila(Instrumento i) => ListTile(
          dense: true,
          selected: i.nombre == m.instrumento,
          title: Text(i.nombre, style: t.textTheme.bodyLarge),
          subtitle: Text([
            if (i.porComprobar) 'Por comprobar',
            // En los de viento basta con los bordones, la sensible y la tónica.
            [for (final x in i.notas) if (i.familia == Familia.cuerda || x.nombre.isNotEmpty) x.nota.castellano].join(' '),
          ].join(' · ')),
          onTap: () => _usar(i.nombre),
          trailing: IconButton(tooltip: 'Cambiar ${i.nombre}', icon: const Icon(Icons.edit_outlined), onPressed: () => _editar(i)),
        );
    return AlertDialog(
      title: const Text('Elige el instrumento'),
      contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      insetPadding: const EdgeInsets.all(16),
      content: SizedBox(
        width: 520,
        height: 620,
        child: Column(children: [
          TextField(
            onChanged: (x) => setState(() => _busca = x),
            decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), hintText: 'Buscar: gaita, ukelele…', prefixIcon: Icon(Icons.search)),
          ),
          Expanded(
            child: Material(
              type: MaterialType.transparency,
              child: ListView(children: [
                for (final (titulo, vale) in <(String, bool Function(Instrumento))>[
                  ('Los tuyos', (i) => i.propio),
                  ('Tradicionales de cuerda', (i) => !i.propio && i.tradicional && i.familia == Familia.cuerda),
                  ('Tradicionales de viento', (i) => !i.propio && i.tradicional && i.familia == Familia.viento),
                  ('Otros de cuerda', (i) => !i.propio && !i.tradicional && i.familia == Familia.cuerda),
                  ('Otros de viento', (i) => !i.propio && !i.tradicional && i.familia == Familia.viento),
                ])
                  if (todos.where(vale).toList() case final l when l.isNotEmpty) ...[
                    Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
                        child: Text(titulo, style: t.textTheme.titleSmall?.copyWith(color: t.colorScheme.primary))),
                    for (final i in l) fila(i),
                  ],
                if (todos.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('No lo tengo. Puedes crearlo tú.', textAlign: TextAlign.center)),
              ]),
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => _usar(null), child: const Text('Ninguno')),
        FilledButton.icon(onPressed: () => _editar(null), icon: const Icon(Icons.add), label: const Text('Crear otro')),
      ],
    );
  }
}

/// Las cuerdas, bordones y notas de un instrumento: a mano o tocándolas.
class PantallaInstrumento extends StatefulWidget {
  const PantallaInstrumento({super.key, required this.ajustes, this.de});
  final Ajustes ajustes;

  /// null: uno nuevo.
  final Instrumento? de;

  @override
  State<PantallaInstrumento> createState() => _PantallaInstrumentoState();
}

class _PantallaInstrumentoState extends State<PantallaInstrumento> with _Escucha {
  late final _nombre = TextEditingController(text: widget.de?.nombre);
  late Familia _familia = widget.de?.familia ?? Familia.cuerda;
  late final List<_Fila> _filas = [for (final n in widget.de?.notas ?? const <Toca>[]) _Fila(n)];
  late bool _exacta = widget.de?.notas.any((n) => n.cents != 0) ?? false;
  bool _cambiado = false;
  Oido? _oido;
  var _aguja = Aguja();
  double? _hz;
  @override
  Ajustes get susAjustes => widget.ajustes;
  AjustesMusica get m => widget.ajustes.musica;

  @override
  Duration get cada => const Duration(milliseconds: 60);
  @override
  void empieza(int hz) {
    _oido = Oido(hz);
    _aguja = Aguja();
    _hz = null;
  }

  @override
  void mirar(int nuevas) {
    final x = _aguja.poner(_oido!.escuchar(subido(Sonido.actual.oido(_oido!.muestras).$2))?.hz);
    if (x != _hz) setState(() => _hz = x);
  }

  /// La nota que suena de referencia. Mientras, no se escucha: se oiría a sí misma.
  _Fila? _sonando;
  void _oir(_Fila? f) {
    setState(() => _sonando = f == _sonando ? null : f);
    _referencia(_sonando == null ? null : Toca(_sonando!.midi, '', _sonando!.cents), m);
    _hz = null;
  }

  @override
  void alEsconder() => _sonando = null;

  @override
  void dispose() {
    if (_sonando != null) _referencia(null, m, seguir: false);
    _nombre.dispose();
    for (final f in _filas) {
      f.nombre.dispose();
    }
    super.dispose();
  }

  void _cambio(VoidCallback f) => setState(() {
        f();
        _cambiado = true;
      });

  /// Lo que suena, como nota de la lista.
  (int, double)? get _suena {
    if (_hz case final h?) {
      final r = notaDe(h, m.la);
      return (r.nota.midi, _exacta ? (r.cents * 10).round() / 10 : 0);
    }
    return null;
  }

  void _anadir(String nombre, {bool delante = false}) {
    final s = _suena;
    final f = _Fila(Toca(s?.$1 ?? _filas.lastOrNull?.midi ?? 69, nombre, s?.$2 ?? 0));
    // Los bordones, juntos y delante de la escala.
    final i = delante ? _filas.lastIndexWhere((x) => x.nombre.text.toLowerCase().startsWith('bord')) + 1 : _filas.length;
    _cambio(() => _filas.insert(i, f));
  }

  void _guardar() {
    final n = _nombre.text.trim();
    String? falta;
    if (n.isEmpty) falta = 'Ponle un nombre.';
    if (_filas.isEmpty) falta = 'Añade al menos una nota.';
    if (n != widget.de?.nombre && m.instrumentos.any((i) => i.nombre == n)) falta = 'Ya hay uno que se llama «$n».';
    if (falta != null) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(falta)));
      return;
    }
    // Cambiarle el nombre a uno tuyo lo sustituye; el de fábrica se conserva aparte.
    m.propios.removeWhere((i) => i.nombre == widget.de?.nombre || i.nombre == n);
    m.propios.add(Instrumento(
        n, _familia, [for (final f in _filas) Toca(f.midi, f.nombre.text.trim(), f.cents)],
        propio: true));
    widget.ajustes.musicaCambiada();
    _cambiado = false;
    Navigator.pop(context, n);
  }

  Future<void> _quitar() async {
    final de = widget.de!, fabrica = instrumentosDeFabrica.any((i) => i.nombre == de.nombre);
    if (!await confirmar(context, fabrica ? 'Volver al de fábrica' : 'Quitar «${de.nombre}»',
        fabrica ? 'Se pierden tus cambios en «${de.nombre}».' : 'Se borra de tus instrumentos.', fabrica ? 'Volver' : 'Quitar')) {
      return;
    }
    m.propios.removeWhere((i) => i.nombre == de.nombre);
    if (m.instrumento == de.nombre && !fabrica) m.instrumento = null;
    widget.ajustes.musicaCambiada();
    _cambiado = false;
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), viento = _familia == Familia.viento, s = _suena;
    final n = _hz == null ? null : notaDe(_hz!, m.la);
    return PopScope(
      canPop: !_cambiado,
      onPopInvokedWithResult: (salio, _) async {
        // Se deja el micrófono ya: la pantalla de detrás lo vuelve a coger.
        if (salio) {
          if (_sonando != null) _referencia(null, m, seguir: false);
          _sonando = null;
          return _dejar();
        }
        if (await confirmar(context, 'Salir sin guardar', 'Se pierde lo que has cambiado en este instrumento.', 'Salir') && context.mounted) {
          setState(() => _cambiado = false);
          WidgetsBinding.instance.addPostFrameCallback((_) => Navigator.pop(context));
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.de == null ? 'Instrumento nuevo' : 'Cambiar instrumento'),
          actions: [
            if (widget.de?.propio ?? false) IconButton(tooltip: 'Quitar o volver al de fábrica', icon: const Icon(Icons.delete_outline), onPressed: _quitar),
            Padding(padding: const EdgeInsets.only(right: 8), child: FilledButton(onPressed: _guardar, child: const Text('Guardar'))),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: SizedBox(
              width: 640,
              child: ReorderableListView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                buildDefaultDragHandles: false,
                onReorder: (a, b) => _cambio(() => _filas.insert(b > a ? b - 1 : b, _filas.removeAt(a))),
                header: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (widget.de?.porComprobar ?? false)
                    const Padding(
                        padding: EdgeInsets.only(bottom: 12),
                        child: Text('Por comprobar: no he encontrado una afinación segura para este instrumento. Toca cada nota y '
                            'pulsa su micrófono para ponerla como la tuya.')),
                  TextField(
                      controller: _nombre,
                      onChanged: (_) => _cambio(() {}),
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), labelText: 'Nombre')),
                  const SizedBox(height: 8),
                  SegmentedButton<Familia>(
                      showSelectedIcon: false,
                      segments: [for (final f in Familia.values) ButtonSegment(value: f, label: Text(f.nombre))],
                      selected: {_familia},
                      onSelectionChanged: (x) => _cambio(() => _familia = x.single)),
                  const SizedBox(height: 8),
                  aviso() ??
                      Card(
                        margin: EdgeInsets.zero,
                        color: n == null ? null : t.colorScheme.secondaryContainer,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(children: [
                            const Icon(Icons.mic),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                  n == null
                                      ? 'Toca una nota: la oigo y la puedes añadir.'
                                      : '${n.nota.castellano} ${n.nota.indice(m.indice)} · ${centsTexto(n.cents)} · ${numero(_hz!, 1)} Hz',
                                  style: t.textTheme.titleMedium),
                            ),
                          ]),
                        ),
                      ),
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text('Guardar la altura exacta'),
                    subtitle: const Text('Con sus cents, para los que no van a la afinación de hoy. Si no, se redondea a la nota.'),
                    value: _exacta,
                    onChanged: (v) => setState(() => _exacta = v!),
                  ),
                  if (viento) const Text('Si suena la gaita entera no distingo cada nota: tapa los otros bordones y afina uno cada vez.'),
                ]),
                footer: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Wrap(spacing: 8, runSpacing: 6, children: [
                    FilledButton.tonalIcon(
                        onPressed: () => _anadir(''),
                        icon: Icon(s == null ? Icons.add : Icons.mic),
                        label: Text('${s == null ? 'Añadir' : 'Añadir lo que suena como'} ${viento ? 'nota' : 'cuerda'}')),
                    FilledButton.tonalIcon(
                        onPressed: () {
                          final k = _filas.where((f) => f.nombre.text.toLowerCase().startsWith('bord')).length;
                          _anadir(k == 0 ? 'Bordón' : 'Bordón ${k + 1}', delante: true);
                        },
                        icon: Icon(s == null ? Icons.add : Icons.mic),
                        label: const Text('Añadir bordón o nota pedal')),
                  ]),
                ),
                children: [
                  for (final (i, f) in _filas.indexed)
                    Material(
                      key: ObjectKey(f),
                      color: i.isOdd ? t.colorScheme.surfaceContainerLow : t.colorScheme.surface,
                      child: Row(children: [
                        ReorderableDragStartListener(
                            index: i, child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_handle, size: 20))),
                        Expanded(
                          child: Wrap(alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.center, children: [
                            // En el móvil, el nombre va en su propia línea.
                            SizedBox(
                              width: 270,
                              child: TextField(
                            controller: f.nombre,
                            onChanged: (_) => _cambiado = true,
                            decoration: InputDecoration(isDense: true, border: InputBorder.none, hintText: viento ? 'Nota' : '${_filas.length - i}ª cuerda'),
                          ),
                            ),
                            Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(tooltip: 'Más grave', visualDensity: VisualDensity.compact, onPressed: f.midi > 12 ? () => _cambio(() => f.midi--) : null, icon: const Icon(Icons.remove)),
                        SizedBox(
                          width: 62,
                          child: Column(children: [
                            Text('${NotaMusical(f.midi).castellano} ${NotaMusical(f.midi).indice(m.indice)}', style: t.textTheme.titleSmall),
                            if (f.cents != 0) Text(centsTexto(f.cents).replaceAll('cents', 'c'), style: t.textTheme.bodySmall),
                          ]),
                        ),
                        IconButton(tooltip: 'Más aguda', visualDensity: VisualDensity.compact, onPressed: f.midi < 119 ? () => _cambio(() => f.midi++) : null, icon: const Icon(Icons.add)),
                        IconButton(
                            tooltip: _sonando == f ? 'Callar' : 'Oírla',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _oir(f),
                            icon: Icon(_sonando == f ? Icons.stop : Icons.volume_up)),
                        IconButton(
                            tooltip: 'Poner lo que suena',
                            visualDensity: VisualDensity.compact,
                            onPressed: s == null
                                ? null
                                : () => _cambio(() {
                                      f
                                        ..midi = s.$1
                                        ..cents = s.$2;
                                    }),
                            icon: const Icon(Icons.mic)),
                        IconButton(
                            tooltip: 'Quitar esta nota', visualDensity: VisualDensity.compact, onPressed: () {
                              if (_sonando == f) _oir(null);
                              _cambio(() => _filas.removeAt(i));
                            }, icon: const Icon(Icons.close)),
                            ]),
                          ]),
                        ),
                      ]),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Fila {
  _Fila(Toca t)
      : nombre = TextEditingController(text: t.nombre),
        midi = t.midi,
        cents = t.cents;
  final TextEditingController nombre;
  int midi;
  double cents;
}
