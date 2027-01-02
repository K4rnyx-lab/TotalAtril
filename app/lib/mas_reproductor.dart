// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'abridor.dart';
import 'ajustes.dart';
import 'archivos.dart';
import 'barra.dart';
import 'datos_audio.dart';
import 'efectos.dart';
import 'grabacion.dart';
import 'mesa.dart';
import 'movible.dart';
import 'renombrar.dart';
import 'tocar.dart';

// Todo lo que no está a la vista en el reproductor, por grupos.

enum GrupoMas {
  sonido('Sonido', Icons.graphic_eq),
  tocar('Reproducción', Icons.playlist_play),
  archivo('Archivo', Icons.audio_file_outlined);

  const GrupoMas(this.nombre, this.icono);
  final String nombre;
  final IconData icono;
}

/// Una opción que se hace fuera de la ventana.
typedef Orden = (IconData, String, VoidCallback?);

/// Se abre por donde se dejó.
GrupoMas _grupo = GrupoMas.sonido;

Future<void> masOpciones(BuildContext context, Abridor ab, {required List<Orden> sonido, required List<Orden> tocar, required List<Orden> archivo}) =>
    ventana<void>(context, 'Más opciones', (_) => _Mas(ab, sonido, tocar, archivo), ancho: anchoMas(context));

/// Con la pantalla tumbada, en dos columnas.
bool tumbada(BuildContext c) => MediaQuery.sizeOf(c).width > MediaQuery.sizeOf(c).height * 1.15;
double anchoMas(BuildContext c) => tumbada(c) ? 720 : 440;

class _Mas extends StatefulWidget {
  const _Mas(this.ab, this.sonido, this.tocar, this.archivo);
  final Abridor ab;
  final List<Orden> sonido, tocar, archivo;

  @override
  State<_Mas> createState() => _MasState();
}

class _MasState extends State<_Mas> {
  Ajustes get a => widget.ab.ajustes;
  Oidor get o => widget.ab.oidor;

  void _efectos(Efectos e) => ponerEfectos(widget.ab, e);

  Widget _orden(Orden x) => FilaMas(x.$1, x.$2, x.$3 == null
      ? null
      : () {
          Navigator.pop(context);
          x.$3!();
        });

  Widget _sonido() {
    final e = a.efectos;
    String lado(double v) => v == 0 ? 'Centro' : '${(v.abs() * 100).round()} % ${v < 0 ? 'izquierda' : 'derecha'}';
    String cien(double v) => v == 0 ? 'No' : '${(v * 100).round()} %';
    return enColumnas(context, [
      FilaMas(Icons.equalizer, 'Ecualizador…', () => unawaited(ecualizador(context, widget.ab)), valor: !e.ecualiza ? 'Apagado' : e.preparado ?? 'A mi gusto', si: e.ecualiza),
      SiMas('Igualar el volumen de todos los audios', e.iguala, (v) => _efectos(a.efectos.con(iguala: v))),
      Elegir<Canales>('Canales', e.canales, [for (final c in Canales.values) (c, c.nombre)], (v) => _efectos(a.efectos.con(canales: v))),
      for (final x in widget.sonido) _orden(x),
      LineaMas('Balance', lado(e.balance), e.balance, -1, 1, 0.05, (v) => _efectos(a.efectos.con(balance: v)), lado),
      LineaMas('Anchura del estéreo', '${(e.ancho * 100).round()} %', e.ancho, 0, 2, 0.05, (v) => _efectos(a.efectos.con(ancho: v)), (v) => '${(v * 100).round()} %'),
      LineaMas('Eco de sala', cien(e.sala), e.sala, 0, 1, 0.05, (v) => _efectos(a.efectos.con(sala: v)), cien),
      LineaMas('Acercar lo flojo y lo fuerte', cien(e.compresor), e.compresor, 0, 1, 0.05, (v) => _efectos(a.efectos.con(compresor: v)), cien),
      FilaMas(Icons.settings_backup_restore, 'Sonido normal', e == const Efectos() ? null : () => _efectos(const Efectos())),
    ], corte: 4 + widget.sonido.length);
  }

  Widget _tocar() {
    final t = Theme.of(context).textTheme, n = o.id == null ? 0 : a.marcadores(o.id!).length;
    return enColumnas(context, [
      Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Al llegar al final', style: t.labelLarge),
        const SizedBox(height: 4),
        fichas(a.alFinal, [for (final x in AlFinal.values) (x, x.nombre)], (v) => a.alFinal = v),
      ]),
      SiMas('La lista, en cualquier orden', a.alAzar, (v) {
        a.alAzar = v;
        if (v) a.alFinal = AlFinal.lista;
      }),
      SiMas('Seguir cada audio por donde lo dejé', a.seguirAudio, (v) => a.seguirAudio = v),
      FilaMas(Icons.bedtime_outlined, 'Apagar solo…', () => unawaited(apagarSolo(context, o)), valor: textoApagar(o), si: o.apagaEn != null || o.apagaAlFinal),
      FilaMas(Icons.bookmark_outline, 'Marcadores…', o.elemento == null ? null : () => unawaited(marcadores(context, a, o.id!, o, () => o.va, o.ir)), valor: n == 0 ? 'Ninguno' : '$n', si: n > 0),
      for (final x in widget.tocar) _orden(x),
    ], corte: 3);
  }

  Widget _archivo() => enColumnas(context, [
        FilaMas(Icons.info_outline, 'Datos del archivo…', o.elemento == null ? null : () => unawaited(_datos(context, widget.ab))),
        for (final x in widget.archivo) _orden(x),
      ]);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([a, o]),
        builder: (context, _) => pestanasMas(
          _grupo.index,
          [for (final (g, w) in [(GrupoMas.sonido, _sonido()), (GrupoMas.tocar, _tocar()), (GrupoMas.archivo, _archivo())]) (g.nombre, g.icono, w)],
          (i) => setState(() => _grupo = GrupoMas.values[i]),
        ),
      );
}

/// Una debajo de otra; con la pantalla tumbada, en dos columnas partidas por [corte].
Widget enColumnas(BuildContext context, List<Widget> l, {int? corte}) {
  Widget col(List<Widget> x) => Column(mainAxisSize: MainAxisSize.min, children: [for (final w in x) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: w)]);
  if (!tumbada(context)) return col(l);
  final n = math.min(l.length, corte ?? (l.length / 2).ceil());
  return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: col(l.sublist(0, n))), const SizedBox(width: 18), Expanded(child: col(l.sublist(n)))]);
}

/// Los grupos, arriba, y debajo el elegido. Todos del alto del mayor: al cambiar de uno a otro, la ventana no se mueve.
Widget pestanasMas(int va, List<(String, IconData, Widget)> l, ValueChanged<int> alElegir) => Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        width: double.infinity,
        child: SegmentedButton<int>(
          showSelectedIcon: false,
          style: const ButtonStyle(padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 6))),
          segments: [
            for (final (i, (n, icono, _)) in l.indexed)
              ButtonSegment(value: i, label: FittedBox(fit: BoxFit.scaleDown, child: Row(children: [Icon(icono, size: 20), const SizedBox(width: 5), Text(n, softWrap: false)]))),
          ],
          selected: {va},
          onSelectionChanged: (s) => alElegir(s.first),
        ),
      ),
      const SizedBox(height: 10),
      IndexedStack(index: va, alignment: Alignment.topCenter, children: [for (final (_, _, w) in l) w]),
    ]);

void ponerEfectos(Abridor ab, Efectos e) {
  ab.ajustes.efectos = e;
  ab.oidor.efectos = e;
}

class FilaMas extends StatelessWidget {
  const FilaMas(this.icono, this.texto, this.alTocar, {super.key, this.valor, this.si = false});
  final IconData icono;
  final String texto;
  final String? valor;
  final bool si;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), c = t.colorScheme, tinta = c.onSurface.withValues(alpha: alTocar == null ? 0.38 : 1);
    Widget encaja(String x, TextStyle? e, Alignment d) => FittedBox(fit: BoxFit.scaleDown, alignment: d, child: Text(x, softWrap: false, style: e));
    return Material(
      color: si ? c.secondaryContainer : c.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: si ? c.primary : c.outlineVariant)),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: alTocar,
        child: SizedBox(
          height: 42,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(children: [
              Icon(icono, size: 22, color: tinta),
              const SizedBox(width: 10),
              // Un nombre de partitura larguísimo se corta: encogido no se leería.
              Expanded(
                  flex: 3,
                  child: texto.length > 42
                      ? Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.bodyLarge?.copyWith(color: tinta))
                      : encaja(texto, t.textTheme.bodyLarge?.copyWith(color: tinta), Alignment.centerLeft)),
              if (valor case final v?) ...[
                const SizedBox(width: 8),
                Expanded(flex: 2, child: encaja(v, t.textTheme.labelLarge?.copyWith(color: alTocar == null ? tinta : c.primary), Alignment.centerRight)),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

class SiMas extends StatelessWidget {
  const SiMas(this.texto, this.valor, this.alCambiar, {super.key});
  final String texto;
  final bool valor;
  final ValueChanged<bool> alCambiar;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => alCambiar(!valor),
          child: SizedBox(
            height: 40,
            child: Row(children: [
              const SizedBox(width: 4),
              Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(texto, softWrap: false, style: Theme.of(context).textTheme.bodyLarge))),
              const SizedBox(width: 8),
              Switch(value: valor, onChanged: alCambiar, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap),
            ]),
          ),
        ),
      );
}

/// Un nombre, su valor y su barra.
class LineaMas extends StatelessWidget {
  const LineaMas(this.nombre, this.valor, this.v, this.min, this.max, this.paso, this.poner, this.texto, {super.key});
  final String nombre, valor;
  final double v, min, max, paso;
  final ValueChanged<double> poner;
  final String Function(double) texto;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Expanded(flex: 3, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(nombre, softWrap: false, style: t.labelLarge))),
        Expanded(flex: 2, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: Text(valor, softWrap: false, style: t.labelLarge))),
      ]),
      Barra(valor: v, min: min, max: max, paso: paso, nombre: nombre, texto: texto, alCambiar: poner),
    ]);
  }
}

// ---- Ecualizador -------------------------------------------------------------

/// [alCambiar]: para quien no suena por el reproductor, como los vídeos.
Future<void> ecualizador(BuildContext context, Abridor ab, {void Function(Efectos)? alCambiar}) => ventana<void>(context, 'Ecualizador', (_) => _Ecualizador(ab, alCambiar), ancho: anchoMas(context));

String _db(int v) => '${v > 0 ? '+' : v < 0 ? '−' : ''}${v.abs()} dB';

class _Ecualizador extends StatefulWidget {
  const _Ecualizador(this.ab, this.alCambiar);
  final Abridor ab;
  final void Function(Efectos)? alCambiar;

  @override
  State<_Ecualizador> createState() => _EcualizadorState();
}

class _EcualizadorState extends State<_Ecualizador> {
  /// La columna que se toca: 0, todo; de 1 a 10, las bandas.
  int _cual = 1;
  Efectos get e => widget.ab.ajustes.efectos;
  void _efectos(Efectos x) {
    ponerEfectos(widget.ab, x);
    widget.alCambiar?.call(x);
  }

  int _valor(int i) => i == 0 ? e.previo : e.bandas[i - 1];
  void _poner(int i, int v) => _efectos(i == 0 ? e.con(ecualiza: true, previo: v) : e.banda(i - 1, v));
  static String _nombre(int i) => i == 0 ? 'Todo' : '${Efectos.frecuencias[i - 1].replaceFirst('k', ' k')}Hz'.replaceFirstMapped(RegExp(r'(\d)Hz'), (m) => '${m[1]} Hz');

  Widget _mesa(ThemeData t) => LayoutBuilder(builder: (context, z) {
        const alto = 190.0, n = Efectos.maxDb, k = Efectos.frecuencias;
        final c = t.colorScheme, ancho = z.maxWidth / (k.length + 1);
        int cual(Offset p) => (p.dx / ancho).floor().clamp(0, k.length);
        void mover(Offset p) => _poner(_cual, (n - (p.dy - _PintaMesa.borde) / (alto - 2 * _PintaMesa.borde) * 2 * n).round().clamp(-n, n));
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => setState(() => _cual = cual(d.localPosition)),
          onVerticalDragStart: (d) => setState(() => _cual = cual(d.localPosition)),
          onVerticalDragUpdate: (d) => mover(d.localPosition),
          child: Column(children: [
            Stack(children: [
              CustomPaint(size: Size(z.maxWidth, alto), painter: _PintaMesa(e.previo, e.bandas, _cual, e.ecualiza, c)),
              Positioned.fill(
                child: Row(children: [
                  for (var i = 0; i <= k.length; i++)
                    Expanded(
                      child: Semantics(
                        slider: true,
                        label: _nombre(i),
                        value: _db(_valor(i)),
                        increasedValue: _db(math.min(n, _valor(i) + 1)),
                        decreasedValue: _db(math.max(-n, _valor(i) - 1)),
                        onIncrease: () => _poner(i, _valor(i) + 1),
                        onDecrease: () => _poner(i, _valor(i) - 1),
                        child: const SizedBox.expand(),
                      ),
                    ),
                ]),
              ),
            ]),
            const SizedBox(height: 2),
            SizedBox(
              height: 18,
              child: Row(children: [
                for (var i = 0; i <= k.length; i++)
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(i == 0 ? 'Todo' : k[i - 1], softWrap: false, style: t.textTheme.labelMedium?.copyWith(fontWeight: i == _cual ? FontWeight.w900 : null, color: i == _cual ? c.primary : null)),
                    ),
                  ),
              ]),
            ),
          ]),
        );
      });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.ab.ajustes,
        builder: (context, _) {
          final t = Theme.of(context), p = e.preparado, v = _valor(_cual);
          final arriba = Row(children: [
            Expanded(
              child: Elegir<String?>('Preparados', p, [for (final x in Efectos.preparados) (x.$1, x.$1)], (n) {
                final x = Efectos.preparados.firstWhere((x) => x.$1 == n);
                _efectos(e.con(ecualiza: true, previo: x.$2, bandas: x.$3));
              }, texto: p ?? 'A mi gusto'),
            ),
            const SizedBox(width: 10),
            Semantics(label: 'Ecualizador puesto', child: Switch(value: e.ecualiza, onChanged: (v) => _efectos(e.con(ecualiza: v)))),
          ]);
          final abajo = Column(mainAxisSize: MainAxisSize.min, children: [
            Text('${_nombre(_cual)}: ${_db(v)}', style: t.textTheme.titleMedium),
            Barra(
                valor: v.toDouble(),
                min: -Efectos.maxDb.toDouble(),
                max: Efectos.maxDb.toDouble(),
                paso: 1,
                nombre: _nombre(_cual),
                texto: (x) => _db(x.round()),
                alCambiar: (x) => _poner(_cual, x.round())),
            const SizedBox(height: 4),
            Text('Toca una columna y súbela o bájala. A la izquierda están los graves y a la derecha, los agudos. Vale para todos los audios.',
                textAlign: TextAlign.center, style: t.textTheme.bodySmall),
          ]);
          if (tumbada(context)) {
            return Row(children: [
              Expanded(flex: 3, child: _mesa(t)),
              const SizedBox(width: 18),
              Expanded(flex: 2, child: Column(mainAxisSize: MainAxisSize.min, children: [arriba, const SizedBox(height: 16), abajo])),
            ]);
          }
          return Column(mainAxisSize: MainAxisSize.min, children: [const SizedBox(height: 6), arriba, const SizedBox(height: 14), _mesa(t), const SizedBox(height: 10), abajo]);
        },
      );
}

class _PintaMesa extends CustomPainter {
  _PintaMesa(this.previo, this.bandas, this.cual, this.puesto, this.c);
  final int previo, cual;
  final List<int> bandas;
  final bool puesto;
  final ColorScheme c;
  static const borde = 14.0;

  @override
  void paint(Canvas k, Size z) {
    final n = bandas.length + 1, w = z.width / n;
    double y(num v) => borde + (1 - (v / Efectos.maxDb + 1) / 2) * (z.height - 2 * borde);
    k.drawRRect(RRect.fromRectAndRadius(Offset.zero & z, const Radius.circular(10)), Paint()..color = c.surfaceContainerHighest.withValues(alpha: 0.5));
    k.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(cual * w + 1, 1, w - 2, z.height - 2), const Radius.circular(9)), Paint()..color = c.secondaryContainer);
    for (final v in [-10, 0, 10]) {
      k.drawLine(Offset(4, y(v)), Offset(z.width - 4, y(v)), Paint()..color = c.outline.withValues(alpha: v == 0 ? 0.7 : 0.25));
    }
    k.drawLine(Offset(w, 8), Offset(w, z.height - 8), Paint()..color = c.outline.withValues(alpha: 0.5));
    for (var i = 0; i < n; i++) {
      final v = i == 0 ? previo : bandas[i - 1], x = (i + 0.5) * w, color = puesto ? c.primary : c.outline;
      final g = Paint()..strokeWidth = 5..strokeCap = StrokeCap.round;
      k.drawLine(Offset(x, borde), Offset(x, z.height - borde), g..color = c.outlineVariant);
      k.drawLine(Offset(x, y(0)), Offset(x, y(v)), g..color = color);
      k.drawCircle(Offset(x, y(v)), math.min(9, w * 0.38), Paint()..color = color);
      k.drawCircle(Offset(x, y(v)), math.min(9, w * 0.38) * 0.4, Paint()..color = c.surface);
    }
  }

  @override
  bool shouldRepaint(_PintaMesa o) => true;
}

// ---- Apagar solo -------------------------------------------------------------

String textoApagar(ApagaSolo o) {
  if (o.apagaAlFinal) return 'Al acabar este';
  final q = o.apagaEn;
  return q == null ? 'No' : 'En ${q.inMinutes >= 1 ? '${(q.inSeconds / 60).ceil()} min' : 'menos de 1 min'}';
}

Future<void> apagarSolo(BuildContext context, ApagaSolo o) {
  var min = 30.0;
  return ventana<void>(
    context,
    'Apagar solo',
    (d) => ListenableBuilder(
      listenable: o,
      builder: (d, _) => StatefulBuilder(builder: (d, pinta) {
        void poner(Duration? en, {bool fin = false}) {
          o.apagar(en: en, alFinal: fin);
          Navigator.pop(d);
        }

        final t = Theme.of(d).textTheme;
        return Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Ahora: ${textoApagar(o)}', style: t.titleMedium),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, alignment: WrapAlignment.center, children: [
            for (final m in const [15, 30, 45, 60, 90]) OutlinedButton(onPressed: () => poner(Duration(minutes: m)), child: Text('$m min')),
            OutlinedButton(onPressed: () => poner(null, fin: true), child: const Text('Al acabar este')),
            OutlinedButton(onPressed: o.apagaEn == null && !o.apagaAlFinal ? null : () => poner(null), child: const Text('No apagar')),
          ]),
          const SizedBox(height: 10),
          Barra(valor: min, min: 1, max: 180, paso: 1, nombre: 'Minutos', texto: (v) => '${v.round()} minutos', alCambiar: (v) => pinta(() => min = v)),
          FilledButton(onPressed: () => poner(Duration(minutes: min.round())), child: Text('Apagar en ${min.round()} min')),
          const SizedBox(height: 8),
          Text('Los últimos segundos baja el volumen poco a poco. En pausa, el tiempo no corre.', textAlign: TextAlign.center, style: t.bodySmall),
        ]);
      }),
    ),
  );
}

// ---- Marcadores --------------------------------------------------------------

/// Los de [id]. [oye] avisa de que ha cambiado [va], por dónde se está.
Future<void> marcadores(BuildContext context, Ajustes a, String id, Listenable oye, Duration Function() va, Future<void> Function(Duration) ir) =>
    ventana<void>(context, 'Marcadores', (_) => _Marcadores(a, id, oye, va, ir));

class _Marcadores extends StatelessWidget {
  const _Marcadores(this.a, this.id, this.oye, this.va, this.ir);
  final Ajustes a;
  final String id;
  final Listenable oye;
  final Duration Function() va;
  final Future<void> Function(Duration) ir;

  Future<String?> _nombre(BuildContext context, String titulo, String antes) => dialogo<String>(
        context: context,
        builder: (d) {
          final m = TextEditingController(text: antes)..selection = TextSelection(baseOffset: 0, extentOffset: antes.length);
          void vale() => Navigator.pop(d, m.text.trim());
          return AlertDialog(
            title: Text(titulo),
            content: TextField(controller: m, autofocus: true, maxLength: 60, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Nombre'), onSubmitted: (_) => vale()),
            actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')), FilledButton(onPressed: vale, child: const Text('Guardar'))],
          );
        },
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([a, oye]),
        builder: (context, _) {
          final l = a.marcadores(id), va = this.va(), t = Theme.of(context).textTheme;
          void poner(List<Marcador> x) => a.ponerMarcadores(id, x);

          Future<void> cambiar(Marcador m) async {
            final n = await _nombre(context, 'Cambiar el nombre', m.nombre);
            if (n != null && n.isNotEmpty) poner([for (final x in a.marcadores(id)) identical(x, m) ? Marcador(m.en, n) : x]);
          }

          Future<void> quitar(Marcador m) async {
            final si = await dialogo<bool>(
              context: context,
              builder: (d) => AlertDialog(
                title: const Text('¿Quitar este marcador?'),
                content: Text('«${m.nombre}», en ${duracion(m.en)}. El archivo no cambia.'),
                actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Quitar'))],
              ),
            );
            if (si == true) poner([for (final x in a.marcadores(id)) if (!identical(x, m)) x]);
          }

          return Column(mainAxisSize: MainAxisSize.min, children: [
            FilledButton.icon(
              icon: const Icon(Icons.bookmark_add_outlined),
              label: Text('Marcar aquí, en ${duracion(va)}'),
              onPressed: () {
                final usados = {for (final m in l) m.nombre};
                var n = l.length + 1;
                while (usados.contains('Marca $n')) {
                  n++;
                }
                poner([...l, Marcador(va, 'Marca $n')]);
              },
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: tumbada(context) ? 200 : 290,
              child: l.isEmpty
                  ? Center(child: Text('Marca los sitios a los que quieras volver: una entrada, un pasaje difícil… Cada archivo tiene los suyos.', textAlign: TextAlign.center, style: t.bodyMedium))
                  : Material(
                      type: MaterialType.transparency,
                      child: Scrollbar(
                        child: ListView(padding: EdgeInsets.zero, children: [
                          for (final m in l)
                            ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.only(left: 8),
                              leading: SizedBox(width: 54, child: FittedBox(fit: BoxFit.scaleDown, child: Text(duracion(m.en), style: t.titleMedium))),
                              title: Text(m.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodyLarge),
                              onTap: () => unawaited(ir(m.en)),
                              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                                IconButton(tooltip: 'Cambiar el nombre de ${m.nombre}', onPressed: () => unawaited(cambiar(m)), icon: const Icon(Icons.drive_file_rename_outline)),
                                IconButton(tooltip: 'Quitar ${m.nombre}', onPressed: () => unawaited(quitar(m)), icon: const Icon(Icons.delete_outline)),
                              ]),
                            ),
                        ]),
                      ),
                    ),
            ),
          ]);
        },
      );
}

// ---- Datos -------------------------------------------------------------------

Future<void> _datos(BuildContext context, Abridor ab) async {
  final o = ab.oidor, e = o.elemento, ruta = o.ruta;
  if (e == null || ruta == null) return;
  final son = o.datosSonido();
  var dentro = const <String, String>{};
  try {
    dentro = await datosDentro(ruta);
  } catch (_) {
    // Sin ellos también vale: lo demás se sabe.
  }
  if (!context.mounted) return;
  final s = o.dura.inMilliseconds / 1000, f = e.fecha, midi = esMidi(e.nombre);
  final l = <(String, String)>[
    for (final MapEntry(:key, :value) in dentro.entries) (key, value.length > 90 ? '${value.substring(0, 90)}…' : value),
    ('Archivo', e.nombre),
    ('Formato', midi ? 'MIDI' : partir(e.nombre).$2.replaceFirst('.', '').toUpperCase()),
    ('Dura', duracion(o.dura)),
    if (e.tamano > 0) ('Ocupa', tamanoTexto(e.tamano)),
    if (e.tamano > 0 && s > 1 && !midi) ('Calidad', '${(e.tamano * 8 / s / 1000).round()} kbps de media'),
    if (!midi)
      if (son case (final hz, final n)) ...[
        ('Muestras', '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1).replaceFirst('.', ',')} kHz'),
        ('Canales', n == 1 ? 'Uno (mono)' : n == 2 ? 'Dos (estéreo)' : '$n'),
      ],
    if (midi) ('Instrumentos', '${o.partes.length}'),
    if (f != null) ('Cambiado', '${f.day}/${f.month}/${f.year}'),
  ];
  await ventana<void>(
    context,
    'Datos del archivo',
    (d) {
      final t = Theme.of(d).textTheme;
      return Table(
        columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth()},
        children: [
          for (final (n, v) in l)
            TableRow(children: [
              Padding(padding: const EdgeInsets.fromLTRB(0, 4, 14, 4), child: Text(n, style: t.labelLarge)),
              Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(v, style: t.bodyMedium)),
            ]),
        ],
      );
    },
  );
}
