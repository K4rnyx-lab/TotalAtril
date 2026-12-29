import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';

/// Algo que se puede apartar arrastrándolo por donde no haya un mando.
class Movible extends StatefulWidget {
  const Movible({super.key, required this.child, this.asa = false});
  final Widget child;

  /// La rayita de arriba que dice que se puede mover.
  final bool asa;

  @override
  State<Movible> createState() => _MovibleState();
}

class _MovibleState extends State<Movible> {
  final _caja = GlobalKey();
  Offset _d = Offset.zero;
  Rect _sitio = Rect.zero; // donde está sin mover
  bool _entera = false;

  void _empieza(DragStartDetails _) {
    final r = _caja.currentContext!.findRenderObject()! as RenderBox;
    _sitio = r.localToGlobal(-_d) & r.size;
    final z = MediaQuery.sizeOf(context);
    // Una ventana se mide como la pantalla: no se sabe dónde acaba la suya.
    _entera = r.size.width >= z.width - 1;
  }

  void _mueve(DragUpdateDetails u) {
    final z = MediaQuery.sizeOf(context), n = _d + u.delta;
    double tope(double v, double desde, double hasta) => v.clamp(math.min(0, desde), math.max(0, hasta)).toDouble();
    setState(() => _d = _entera
        ? Offset(tope(n.dx, -z.width * 0.45, z.width * 0.45), tope(n.dy, -z.height * 0.45, z.height * 0.45))
        // Se puede sacar un poco, pero siempre queda de dónde cogerlo.
        : Offset(tope(n.dx, 70 - _sitio.right, z.width - 70 - _sitio.left), tope(n.dy, -_sitio.top, z.height - 60 - _sitio.top)));
  }

  @override
  Widget build(BuildContext context) => Transform.translate(
        offset: _d,
        child: GestureDetector(
          onPanStart: _empieza,
          onPanUpdate: _mueve,
          child: KeyedSubtree(
            key: _caja,
            child: !widget.asa
                ? widget.child
                : Stack(alignment: Alignment.topCenter, children: [
                    widget.child,
                    Positioned(
                      top: 8,
                      child: IgnorePointer(
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.outlineVariant, borderRadius: BorderRadius.circular(2)),
                        ),
                      ),
                    ),
                  ]),
          ),
        ),
      );
}

/// Como showDialog, pero la ventana se puede apartar para ver lo de detrás.
Future<T?> dialogo<T>({required BuildContext context, required WidgetBuilder builder, bool barrierDismissible = true}) =>
    showDialog<T>(context: context, barrierDismissible: barrierDismissible, builder: (c) => Movible(child: Builder(builder: builder)));

/// Un menú que sale junto a [junto], con todo a la vista: en las columnas que hagan falta, sin desplazarse.
Future<T?> desplegar<T>(BuildContext context, Rect junto, List<PopupMenuEntry<T>> l) => showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Cerrar el menú',
      barrierColor: Colors.black12,
      transitionDuration: const Duration(milliseconds: 120),
      transitionBuilder: (_, a, __, w) => FadeTransition(opacity: a, child: w),
      pageBuilder: (_, __, ___) => SafeArea(
        child: Builder(builder: (context) {
          // El margen de las barras del aparato ya está descontado aquí.
          final z = MediaQuery.sizeOf(context), p = MediaQuery.paddingOf(context);
          return CustomSingleChildLayout(
            delegate: _Junto(junto.shift(Offset(-p.left, -p.top))),
            child: _Desplegado<T>(l, z),
          );
        }),
      ),
    );

class _Desplegado<T> extends StatelessWidget {
  const _Desplegado(this.l, this.pantalla);
  final List<PopupMenuEntry<T>> l;
  final Size pantalla;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final alto = l.fold(0.0, (n, e) => n + e.height);
        final caben = (alto / math.max(1, c.maxHeight - 28)).ceil().clamp(1, c.maxWidth >= 700 ? 3 : c.maxWidth >= 480 ? 2 : 1);
        final porColumna = (l.length / caben).ceil();
        return Movible(
          asa: true,
          child: Material(
            elevation: 8,
            color: Theme.of(context).colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: c.maxWidth),
                child: Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 6),
                  child: IntrinsicHeight(
                    child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      for (var i = 0; i < l.length; i += porColumna)
                        Flexible(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minWidth: 180),
                            child: IntrinsicWidth(
                              child: Semantics(
                                role: SemanticsRole.menu,
                                explicitChildNodes: true,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: l.sublist(i, math.min(l.length, i + porColumna)),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        );
      });
}

/// Debajo de lo que lo abre y alineado con su lado; si no cabe, donde quepa.
class _Junto extends SingleChildLayoutDelegate {
  _Junto(this.junto);
  final Rect junto;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => BoxConstraints.loose(Size(c.maxWidth - 16, c.maxHeight - 16));

  @override
  Offset getPositionForChild(Size z, Size h) {
    final x = junto.center.dx > z.width / 2 ? junto.right - h.width : junto.left;
    final y = junto.bottom + 4;
    return Offset(x.clamp(8, math.max(8, z.width - h.width - 8)), y.clamp(8, math.max(8, z.height - h.height - 8)));
  }

  @override
  bool shouldRelayout(_Junto o) => o.junto != junto;
}

/// Un botón con su menú. Se usa como PopupMenuButton.
class BotonMenu<T> extends StatelessWidget {
  const BotonMenu({
    super.key,
    required this.tooltip,
    required this.itemBuilder,
    required this.onSelected,
    this.onOpened,
    this.child,
    this.padding = const EdgeInsets.all(8),
    this.compacto = false,
  });
  final String tooltip;
  final List<PopupMenuEntry<T>> Function(BuildContext) itemBuilder;
  final ValueChanged<T> onSelected;
  final VoidCallback? onOpened;
  final Widget? child;
  final EdgeInsetsGeometry padding;
  final bool compacto;

  Future<void> _abrir(BuildContext context) async {
    final r = context.findRenderObject()! as RenderBox;
    final nav = Navigator.of(context).context.findRenderObject()! as RenderBox;
    onOpened?.call();
    final v = await desplegar<T>(context, r.localToGlobal(Offset.zero, ancestor: nav) & r.size, itemBuilder(context));
    if (v != null) onSelected(v);
  }

  @override
  Widget build(BuildContext context) => child != null
      ? Tooltip(
          message: tooltip,
          child: InkWell(borderRadius: BorderRadius.circular(8), onTap: () => _abrir(context), child: child),
        )
      : IconButton(
          tooltip: tooltip,
          padding: padding,
          visualDensity: compacto ? VisualDensity.compact : null,
          onPressed: () => _abrir(context),
          icon: const Icon(Icons.more_vert),
        );
}
