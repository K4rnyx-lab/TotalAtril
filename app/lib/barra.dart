// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Una barra para elegir un valor, con − y + en los extremos: cada toque, un [paso]; dejándolos pulsados, sigue solo.
/// [alSoltar]: al acabar de mover, para lo que solo se guarda o se hace entonces.
class Barra extends StatefulWidget {
  const Barra(
      {super.key, required this.valor, this.min = 0, this.max = 1, required this.paso, required this.alCambiar, this.alSoltar, this.nombre = '', this.texto, this.entre});
  final double valor, min, max, paso;
  final ValueChanged<double>? alCambiar;
  final ValueChanged<double>? alSoltar;

  /// De qué es, para los botones.
  final String nombre;

  /// El valor, para leerlo una persona.
  final String Function(double)? texto;

  /// Otro dibujo para la barra, en lugar del de siempre.
  final Widget Function(Widget barra)? entre;

  @override
  State<Barra> createState() => _BarraState();
}

class _BarraState extends State<Barra> {
  Timer? _sigue;
  late double _va = widget.valor;

  /// Al valor exacto de su paso: sumando y sumando acabaría en 0,7999.
  double _justo(double v) => (widget.min + ((v - widget.min) / widget.paso).round() * widget.paso).clamp(widget.min, widget.max).toDouble();

  @override
  void dispose() {
    _sigue?.cancel();
    super.dispose();
  }

  void _pon(int s) {
    final n = _justo(_va + s * widget.paso);
    if (n == _va) return;
    _va = n;
    widget.alCambiar?.call(n);
  }

  void _empieza(int s) {
    _va = widget.valor;
    _sigue?.cancel();
    _sigue = Timer.periodic(const Duration(milliseconds: 90), (_) => mounted ? _pon(s) : null);
  }

  void _acaba() {
    if (_sigue == null) return;
    _sigue!.cancel();
    _sigue = null;
    widget.alSoltar?.call(_va);
  }

  Widget _boton(int s) {
    final c = Theme.of(context).colorScheme, si = widget.alCambiar != null && (s < 0 ? widget.valor > widget.min : widget.valor < widget.max);
    return Semantics(
      button: true,
      enabled: si,
      label: '${widget.nombre.isEmpty ? '' : '${widget.nombre}: '}${s < 0 ? 'menos' : 'más'}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: !si
            ? null
            : () {
                _va = widget.valor;
                _pon(s);
                widget.alSoltar?.call(_va);
              },
        onLongPressStart: si ? (_) => _empieza(s) : null,
        onLongPressEnd: (_) => _acaba(),
        onLongPressCancel: _acaba,
        child: SizedBox(
          width: 38,
          height: 36,
          child: Center(
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(shape: BoxShape.circle, color: c.secondaryContainer.withValues(alpha: si ? 1 : 0.4)),
              child: Icon(s < 0 ? Icons.remove : Icons.add, size: 20, color: c.onSecondaryContainer.withValues(alpha: si ? 1 : 0.38)),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.valor.clamp(widget.min, widget.max).toDouble();
    final Widget barra = Slider(
      value: v,
      min: widget.min,
      max: math.max(widget.max, widget.min + widget.paso),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      semanticFormatterCallback: widget.texto == null ? null : (x) => '${widget.nombre.isEmpty ? '' : '${widget.nombre}, '}${widget.texto!(x)}',
      onChanged: widget.alCambiar == null ? null : (x) => widget.alCambiar!(_justo(x)),
      onChangeEnd: widget.alSoltar == null ? null : (x) => widget.alSoltar!(_justo(x)),
    );
    return Row(children: [_boton(-1), Expanded(child: widget.entre?.call(barra) ?? barra), _boton(1)]);
  }
}
