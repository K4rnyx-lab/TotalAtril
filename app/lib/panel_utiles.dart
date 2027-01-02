// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'barra.dart';
import 'dibujo.dart';
import 'figuras.dart';
import 'letra.dart';
import 'sellos.dart';
import 'utiles.dart';
import 'movible.dart';

/// Lo que se puede cambiar de una herramienta, o de lo que está seleccionado.
enum TipoPanel { lapiz, marcador, figura, sello, texto, goma, varios }

/// Cada valor a null no se enseña.
class PanelUtiles extends StatelessWidget {
  const PanelUtiles({
    super.key,
    required this.titulo,
    required this.tipo,
    required this.color,
    required this.grosor,
    required this.propios,
    required this.alColor,
    required this.alPropio,
    required this.alGrosor,
    this.recto,
    this.alRecto,
    this.forma,
    this.alForma,
    this.relleno,
    this.alRelleno,
    this.proporcion,
    this.alProporcion,
    this.sello,
    this.sellosUsados = const [],
    this.alSello,
    this.alSalto,
    this.fuente = 'normal',
    this.negrita = false,
    this.cursiva = false,
    this.alFuente,
    this.alNegrita,
    this.alCursiva,
    this.preparados,
    this.alPreparado,
    this.alGuardarPreparado,
    this.gomaFina,
    this.gomaZona = false,
    this.alGoma,
    this.limpiar,
    this.conMarco,
    this.colorMarco = const Color(0xff1565c0),
    this.grosorMarco = 1.2,
    this.alMarco,
    this.marcoOval = false,
  });

  final String titulo;
  final TipoPanel tipo;
  final Color color;
  final double grosor;
  final List<Color> propios;
  final ValueChanged<Color> alColor, alPropio;
  final ValueChanged<double> alGrosor;
  final bool? recto, proporcion;
  final ValueChanged<bool>? alRecto, alProporcion, alNegrita, alCursiva;
  final Forma? forma;
  final ValueChanged<Forma>? alForma;
  final int? relleno;
  final String? sello;
  final List<String> sellosUsados;
  final ValueChanged<String>? alSello;
  final VoidCallback? alSalto;
  final ValueChanged<int>? alRelleno;
  final String fuente;
  final bool negrita, cursiva;
  final ValueChanged<String>? alFuente;
  final List<Preparado>? preparados;
  final ValueChanged<Preparado>? alPreparado;
  final ValueChanged<int>? alGuardarPreparado;
  final bool? gomaFina;
  final bool gomaZona;
  final void Function(bool fina, bool zona)? alGoma;

  /// El recuadro alrededor. null: eso no lo admite.
  final bool? conMarco;
  final Color colorMarco;
  final double grosorMarco;
  final bool marcoOval;
  final void Function(bool si, Color color, double grosor, bool oval)? alMarco;

  /// Quitar todo lo anotado, preguntando qué. null si no hay nada que quitar.
  final VoidCallback? limpiar;

  static bool _igual(Color a, Color b) => a.toARGB32() & 0xffffff == b.toARGB32() & 0xffffff;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final base = tipo == TipoPanel.marcador ? coloresMarcador : coloresEscritura;
    final (min, max) = switch (tipo) {
      TipoPanel.marcador => (4.0, 40.0),
      TipoPanel.texto => (6.0, 72.0),
      TipoPanel.sello => (3.0, 24.0),
      TipoPanel.goma => (4.0, 60.0),
      _ => (0.4, 12.0),
    };
    // Lo que se elige, y cómo sale. En una pantalla baja, uno al lado del otro: todo a la vista, sin desplazarse.
    final elegir = <Widget>[
            if (preparados case final l?) _Preparados(l, color, grosor, tipo == TipoPanel.marcador, alPreparado!, alGuardarPreparado!),
            if (forma case final f?)
              Wrap(children: [
                for (final x in Forma.dibujables)
                  Tooltip(
                    message: x.nombre,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => alForma!(x),
                      child: Container(
                        width: 36,
                        height: 34,
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 8),
                        decoration: x == f
                            ? BoxDecoration(
                                color: tema.colorScheme.primaryContainer, borderRadius: BorderRadius.circular(8))
                            : null,
                        child: CustomPaint(painter: IconoForma(x, tema.colorScheme.onSurface)),
                      ),
                    ),
                  ),
              ]),
            if (sello case final s?) _Sellos(elegido: s, usados: sellosUsados, alElegir: alSello!),
            if (alSalto case final f?)
              TextButton.icon(
                  onPressed: f, icon: const Icon(Icons.repeat), label: const Text('Crear un salto (repetición, coda…)')),
            if (tipo == TipoPanel.texto) ...[
              Wrap(spacing: 6, runSpacing: 2, children: [
                for (final (id, n) in fuentes)
                  ChoiceChip(
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    label: Text(n, style: estilo(id, id == 'mano' ? 19 : 15, tema.colorScheme.onSurface).copyWith(height: 1)),
                    selected: fuente == id,
                    onSelected: (_) => alFuente!(id),
                  ),
              ]),
              Row(children: [
                IconButton(
                    icon: const Icon(Icons.format_bold),
                    tooltip: 'Negrita',
                    style: _marcado(tema, negrita),
                    onPressed: () => alNegrita!(!negrita)),
                const SizedBox(width: 6),
                IconButton(
                    icon: const Icon(Icons.format_italic),
                    tooltip: 'Cursiva',
                    style: _marcado(tema, cursiva && tieneCursiva(fuente)),
                    onPressed: tieneCursiva(fuente) ? () => alCursiva!(!cursiva) : null),
              ]),
            ],
            if (gomaFina case final g?) ...[
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final (n, fina, zona) in const [('Trazo entero', false, false), ('Por donde pasa', true, false), ('Una zona', false, true)])
                  ChoiceChip(
                      label: Text(n),
                      visualDensity: VisualDensity.compact,
                      selected: zona ? gomaZona : !gomaZona && fina == g,
                      onSelected: (_) => alGoma!(fina, zona)),
              ]),
              const SizedBox(height: 4),
              Text(
                  gomaZona
                      ? 'Marca un recuadro con el dedo o el lápiz: se borra lo que quede dentro.'
                      : g
                          ? 'Parte los trazos. Los textos, los signos y lo relleno se quitan enteros.'
                          : 'Quita entero cada trazo que toca.',
                  style: tema.textTheme.bodySmall),
              const SizedBox(height: 8),
              OutlinedButton.icon(onPressed: limpiar, icon: const Icon(Icons.delete_sweep_outlined, size: 20), label: const Text('Limpiar anotaciones…')),
            ],
            if (recto case final r?)
              Wrap(spacing: 6, children: [
                ChoiceChip(label: const Text('A mano'), selected: !r, onSelected: (_) => alRecto!(false)),
                ChoiceChip(label: const Text('Línea recta'), selected: r, onSelected: (_) => alRecto!(true)),
              ]),
            if (relleno case final r? when forma?.cerrada ?? false) ...[
              const Text('Relleno'),
              const SizedBox(height: 4),
              Wrap(spacing: 6, children: [
                for (final (i, t) in const [(0, 'Sin'), (1, 'Suave'), (2, 'Entero')])
                  ChoiceChip(label: Text(t), selected: r == i, onSelected: (_) => alRelleno!(i)),
              ]),
            ],
            if (proporcion case final p? when !(forma?.esLinea ?? true))
              FilterChip(
                  avatar: Marca(p),
                  label: const Text('Mismo ancho y alto'), selected: p, onSelected: (v) => alProporcion!(v)),
    ];
    final aspecto = <Widget>[
            if (tipo != TipoPanel.goma)
            Wrap(children: [
              for (final c in [...base, ...propios.where((p) => !base.any((b) => _igual(b, p)))])
                Tooltip(
                  message: 'Color',
                  child: InkResponse(
                    radius: 20,
                    onTap: () => alColor(c),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Container(
                        key: ValueKey('color ${c.toARGB32().toRadixString(16)}'),
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: _igual(c, color) ? tema.colorScheme.primary : tema.colorScheme.outlineVariant,
                              width: _igual(c, color) ? 3 : 1),
                        ),
                        child: _igual(c, color)
                            ? Icon(Icons.check, size: 16, color: c.computeLuminance() > 0.5 ? Colors.black : Colors.white)
                            : null,
                      ),
                    ),
                  ),
                ),
              Tooltip(
                message: 'Otro color…',
                child: InkResponse(
                  radius: 20,
                  onTap: () async {
                    final c = await elegirColor(context, color);
                    if (c != null) alPropio(c);
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: SweepGradient(colors: [
                          Colors.red, Colors.yellow, Colors.green, Colors.cyan, Colors.blue, Colors.purple, Colors.red, //
                        ]),
                      ),
                      child: const Icon(Icons.add, size: 18, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ]),
            if (tipo != TipoPanel.varios && (gomaFina ?? true) && !gomaZona)
            _Deslizador(
              key: ValueKey(tipo),
              titulo: tipo == TipoPanel.texto || tipo == TipoPanel.sello || tipo == TipoPanel.goma ? 'Tamaño' : 'Grosor',
              sello: sello,
              valor: grosor.clamp(min, max),
              min: min,
              max: max,
              color: tipo == TipoPanel.marcador ? fosforito(color) : color,
              letra: tipo == TipoPanel.texto,
              alSoltar: alGrosor,
            ),
            if (conMarco case final si?) ...[
              Row(children: [
                FilterChip(
                    avatar: Marca(si),
                    label: const Text('Marco'),
                    visualDensity: VisualDensity.compact,
                    showCheckmark: false,
                    selected: si,
                    onSelected: (v) => alMarco!(v, colorMarco, grosorMarco, marcoOval)),
                const SizedBox(width: 10),
                for (final (oval, n) in const [(false, 'Recuadro'), (true, 'Óvalo')])
                  Expanded(
                    child: Tooltip(
                      message: 'Marco: ${n.toLowerCase()}',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => alMarco!(true, colorMarco, grosorMarco, oval),
                        child: Container(
                          height: 34,
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                          decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  width: 1.5, color: si && oval == marcoOval ? tema.colorScheme.primary : tema.colorScheme.outlineVariant)),
                          child: CustomPaint(painter: IconoForma(oval ? Forma.elipse : Forma.rectangulo, si ? colorMarco : tema.colorScheme.outline)),
                        ),
                      ),
                    ),
                  ),
              ]),
              _Deslizador(
                key: const ValueKey('marco'),
                titulo: 'Grosor del marco',
                valor: grosorMarco.clamp(0.4, 6),
                min: 0.4,
                max: 6,
                color: colorMarco,
                letra: false,
                sello: null,
                seguido: true,
                alSoltar: (g) => alMarco!(true, colorMarco, g, marcoOval),
              ),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                for (final c in [for (final i in const [0, 1, 3, 6, 7, 9, 12, 13, 15]) coloresEscritura[i]])
                  Tooltip(
                    message: 'Color del marco',
                    child: InkResponse(
                      radius: 18,
                      onTap: () => alMarco!(true, c, grosorMarco, marcoOval),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Container(
                          width: 26,
                          height: 22,
                          decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: c, width: 3),
                              color: si && _igual(c, colorMarco) ? c.withValues(alpha: 0.35) : null),
                          child: si && _igual(c, colorMarco) ? Icon(Icons.check, size: 14, color: tema.colorScheme.onSurface) : null,
                        ),
                      ),
                    ),
                  ),
              ]),
            ],
    ];
    return LayoutBuilder(builder: (context, c) {
      final dos = elegir.isNotEmpty && c.maxWidth >= 660 && c.maxHeight < 520;
      Widget columna(List<Widget> l) => SizedBox(
          width: 292, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: l));
      return Card(
        elevation: 6,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: tema.textTheme.titleMedium),
              const SizedBox(height: 6),
              if (dos)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [columna(elegir), const SizedBox(width: 20), columna(aspecto)])
              else
                columna([...elegir, if (elegir.isNotEmpty) const SizedBox(height: 6), ...aspecto]),
            ]),
          ),
        ),
      );
    });
  }

  static ButtonStyle? _marcado(ThemeData t, bool si) =>
      IconButton.styleFrom(
          // Marcado, la letra tiene que leerse sobre su fondo.
          backgroundColor: si ? t.colorScheme.primary : t.colorScheme.surfaceContainerHighest,
          foregroundColor: si ? t.colorScheme.onPrimary : t.colorScheme.onSurface);
}

/// Cuatro huecos con lo que más se usa. Se toca uno y ya está puesto.
class _Preparados extends StatefulWidget {
  const _Preparados(this.l, this.color, this.grosor, this.marcador, this.alUsar, this.alGuardar);
  final List<Preparado> l;
  final Color color;
  final double grosor;
  final bool marcador;
  final ValueChanged<Preparado> alUsar;
  final ValueChanged<int> alGuardar;

  @override
  State<_Preparados> createState() => _PreparadosState();
}

class _PreparadosState extends State<_Preparados> {
  bool _guardando = false;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(_guardando ? '¿En qué hueco guardo el de ahora?' : 'Preparados')),
        TextButton(
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            onPressed: () => setState(() => _guardando = !_guardando),
            child: Text(_guardando ? 'Cancelar' : 'Guardar este')),
      ]),
      Row(children: [
        for (final (i, p) in widget.l.indexed)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(left: i == 0 ? 0 : 6),
              child: Tooltip(
                message: 'Preparado ${i + 1}',
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    if (!_guardando) return widget.alUsar(p);
                    setState(() => _guardando = false);
                    widget.alGuardar(i);
                  },
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: _guardando || PanelUtiles._igual(p.color, widget.color) && p.grosor == widget.grosor ? c.primary : c.outlineVariant,
                          width: _guardando || PanelUtiles._igual(p.color, widget.color) && p.grosor == widget.grosor ? 2.5 : 1),
                    ),
                    child: Container(
                      height: p.grosor.clamp(1, 26),
                      decoration: BoxDecoration(
                          color: widget.marcador ? fosforito(p.color) : p.color, borderRadius: BorderRadius.circular(p.grosor / 2)),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ]),
      const SizedBox(height: 8),
    ]);
  }
}

/// Enseña cómo va quedando y avisa al soltar.
class _Deslizador extends StatefulWidget {
  const _Deslizador({
    super.key,
    required this.titulo,
    required this.valor,
    required this.min,
    required this.max,
    required this.color,
    required this.letra,
    this.sello,
    required this.alSoltar,
    this.seguido = false,
  });
  final String titulo;
  final double valor, min, max;
  final Color color;
  final bool letra;
  final String? sello;
  final ValueChanged<double> alSoltar;

  /// En una sola fila.
  final bool seguido;

  @override
  State<_Deslizador> createState() => _DeslizadorState();
}

class _DeslizadorState extends State<_Deslizador> {
  late double _v = widget.valor;

  @override
  void didUpdateWidget(_Deslizador o) {
    super.didUpdateWidget(o);
    if (o.valor != widget.valor) _v = widget.valor;
  }

  @override
  Widget build(BuildContext context) => widget.seguido
      ? Row(children: [Tooltip(message: widget.titulo, child: SizedBox(width: 34, child: Text(_v.toStringAsFixed(1).replaceAll('.', ',')))), Expanded(child: _barra())])
      : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('${widget.titulo}: ${widget.letra || _v > 12 ? _v.round() : _v.toStringAsFixed(1).replaceAll('.', ',')}'),
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              height: 40,
              alignment: Alignment.centerLeft,
              child: widget.sello != null
                  ? SizedBox(
                      width: math.min(120, sellos[widget.sello]!.ancho * _v),
                      height: math.min(40, sellos[widget.sello]!.alto * _v),
                      child: CustomPaint(painter: IconoSello(sellos[widget.sello]!, widget.color)))
                  : widget.letra
                  ? ClipRect(child: Text('Aa', style: TextStyle(fontSize: _v.clamp(6, 34), color: widget.color, height: 1)))
                  : Container(
                      height: _v,
                      decoration: BoxDecoration(color: widget.color, borderRadius: BorderRadius.circular(_v / 2))),
            ),
          ),
        ]),
        _barra(),
      ]);

  Widget _barra() => Barra(
          nombre: widget.titulo,
          texto: (v) => v.toStringAsFixed(1).replaceAll('.', ','),
          valor: _v,
          min: widget.min,
          max: widget.max,
          // Lo fino, de dos en dos décimas; lo grande, de uno en uno.
          paso: widget.letra || widget.max > 12 ? 1 : 0.2,
          alCambiar: (v) => setState(() => _v = v),
          alSoltar: widget.alSoltar,
      );
}

/// Los signos por familias, con los últimos usados delante.
class _Sellos extends StatefulWidget {
  const _Sellos({required this.elegido, required this.usados, required this.alElegir});
  final String elegido;
  final List<String> usados;
  final ValueChanged<String> alElegir;

  @override
  State<_Sellos> createState() => _SellosState();
}

class _SellosState extends State<_Sellos> {
  late int _grupo = gruposSellos.indexWhere((g) => g.$2.any((s) => s.id == widget.elegido));

  /// Los usados se quedan quietos mientras el panel está abierto.
  late final _usados = List.of(widget.usados);

  Widget _uno(Sello s, ColorScheme c) => Tooltip(
        message: s.nombre,
        child: InkWell(
          key: ValueKey('sello ${s.id}'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => widget.alElegir(s.id),
          child: Container(
            width: 41,
            height: 38,
            padding: const EdgeInsets.all(6),
            decoration: s.id == widget.elegido ? BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(8)) : null,
            child: CustomPaint(painter: IconoSello(s, s.id == widget.elegido ? c.onPrimaryContainer : c.onSurface)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (_usados.isNotEmpty) ...[
        Wrap(children: [for (final u in _usados) _uno(sellos[u]!, c)]),
        const Divider(height: 8),
      ],
      DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: _grupo,
          isExpanded: true,
          isDense: true,
          items: [for (final (i, g) in gruposSellos.indexed) DropdownMenuItem(value: i, child: Text(g.$1))],
          onChanged: (i) => setState(() => _grupo = i!),
        ),
      ),
      const SizedBox(height: 4),
      Wrap(children: [for (final s in gruposSellos[_grupo].$2) _uno(s, c)]),
      const Divider(height: 8),
    ]);
  }
}

class IconoSello extends CustomPainter {
  IconoSello(this.s, this.color);
  final Sello s;
  final Color color;

  @override
  void paint(Canvas c, Size z) {
    // Los pequeños se ven más pequeños, pero no tanto como en la partitura.
    final e = math.min(math.min(z.width / s.ancho, z.height / s.alto), z.shortestSide / 1.1);
    final r = s.en(z.center(Offset.zero), e), p = Path();
    for (final x in s.contornos(r.topLeft, r.bottomRight)) {
      x.enPath(p);
    }
    c.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(IconoSello o) => o.s != s || o.color != color;
}

class IconoForma extends CustomPainter {
  IconoForma(this.forma, this.color);
  final Forma forma;
  final Color color;

  @override
  void paint(Canvas c, Size s) {
    final p = Path();
    final recta = forma == Forma.linea || forma == Forma.flecha || forma == Forma.flechaDoble;
    final alta = forma == Forma.llave || forma == Forma.corchete;
    final chata = forma == Forma.ligadura || forma == Forma.crescendo || forma == Forma.diminuendo;
    final r = alta
        ? Rect.fromCenter(center: s.center(Offset.zero), width: 8, height: s.height)
        : chata
            ? Rect.fromCenter(center: s.center(Offset.zero), width: s.width, height: s.height * 0.55)
            : Offset.zero & s;
    for (final x in contorno(forma, recta ? r.bottomLeft : r.topLeft, recta ? r.topRight : r.bottomRight, 1.6)) {
      x.enPath(p);
    }
    c.drawPath(
        p,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(IconoForma o) => o.forma != forma || o.color != color;
}

/// Un color a medida. null si se cancela.
Future<Color?> elegirColor(BuildContext context, Color inicial) {
  var h = HSVColor.fromColor(inicial.withAlpha(255));
  return dialogo<Color>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, pon) {
      Widget barra(String t, double v, double max, List<Color> l, ValueChanged<double> f) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t),
              Barra(
                nombre: t,
                valor: v,
                max: max,
                paso: max / (max > 1 ? 360 : 100),
                alCambiar: (x) => pon(() => f(x)),
                entre: (b) => Stack(alignment: Alignment.center, children: [
                  Container(
                      height: 12,
                      margin: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), gradient: LinearGradient(colors: l))),
                  SliderTheme(
                      data: SliderThemeData(activeTrackColor: Colors.transparent, inactiveTrackColor: Colors.transparent, thumbColor: h.toColor()), child: b),
                ]),
              ),
            ],
          );
      return AlertDialog(
        title: const Text('Otro color'),
        content: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(width: 280, child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
                height: 40, decoration: BoxDecoration(color: h.toColor(), borderRadius: BorderRadius.circular(8))),
            const SizedBox(height: 12),
            barra('Tono', h.hue, 360, [for (var i = 0; i <= 6; i++) HSVColor.fromAHSV(1, i * 60, 1, 1).toColor()],
                (x) => h = h.withHue(x)),
            barra('Viveza', h.saturation, 1, [h.withSaturation(0).toColor(), h.withSaturation(1).toColor()],
                (x) => h = h.withSaturation(x)),
            barra('Luz', h.value, 1, [Colors.black, h.withValue(1).toColor()], (x) => h = h.withValue(x)),
          ])),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, h.toColor()), child: const Text('Usar')),
        ],
      );
    }),
  );
}
