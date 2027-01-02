// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'barra.dart';
import 'ajustes.dart';
import 'encima.dart';
import 'movible.dart';

/// Cómo se ve el número de página que pone la aplicación.
class EstiloNumero {
  const EstiloNumero({this.sitio = 5, this.tamano = 14, this.color = 0xffffffff, this.fondo = true, this.total = true, this.letras = false, this.apartar = true});

  /// De izquierda a derecha: 0 a 2 arriba, 3 a 5 abajo.
  final int sitio;
  final double tamano;
  final int color;
  final bool fondo;

  /// Con cuántas hay: «3 / 8» o solo «3».
  final bool total;

  /// Las mitades, «1A, 1B, 2A…», en lugar de contar cada una: «1, 2, 3…».
  final bool letras;

  /// Si en ese sitio tapa la música, se busca otro: junto a la cámara o el hueco más cercano.
  final bool apartar;

  static const menor = 10.0, mayor = 40.0;

  EstiloNumero con({int? sitio, double? tamano, int? color, bool? fondo, bool? total, bool? letras, bool? apartar}) => EstiloNumero(
      sitio: sitio ?? this.sitio,
      tamano: tamano ?? this.tamano,
      color: color ?? this.color,
      fondo: fondo ?? this.fondo,
      total: total ?? this.total,
      letras: letras ?? this.letras,
      apartar: apartar ?? this.apartar);

  /// [mitad]: 0 la hoja entera, 1 la de arriba, 2 la de abajo. Con [junto], sin espacios, para la barra.
  String texto(int pagina, int paginas, int mitad, {bool junto = false, bool? conTotal}) {
    final (n, de) = switch (mitad) {
      0 => ('${pagina + 1}', paginas),
      _ when letras => ('${pagina + 1}${mitad == 1 ? 'A' : 'B'}', paginas),
      _ => ('${pagina * 2 + mitad}', paginas * 2),
    };
    return !(conTotal ?? total) ? n : junto ? '$n/$de' : '$n / $de';
  }

  static EstiloNumero leer(Object? j) => j is! Map
      ? const EstiloNumero()
      : EstiloNumero(
          sitio: switch (j['sitio']) { final int n when n >= 0 && n < 6 => n, _ => 5 },
          tamano: switch (j['tamano']) { final num n => n.toDouble().clamp(menor, mayor), _ => 14 },
          color: switch (j['color']) { final int n => n | 0xff000000, _ => 0xffffffff },
          fondo: j['fondo'] != false,
          total: j['total'] != false,
          letras: j['letras'] == true,
          apartar: j['apartar'] != false);
  Map<String, Object?> get json => {'sitio': sitio, 'tamano': tamano, 'color': color, 'fondo': fondo, 'total': total, 'letras': letras, 'apartar': apartar};

  Alignment get lugar => Alignment(sitio % 3 - 1.0, sitio < 3 ? -1 : 1);
}

class NumeroPagina extends StatelessWidget {
  const NumeroPagina(this.texto, this.estilo, {super.key, this.escala = 1, this.apilado = false});
  final String texto;
  final EstiloNumero estilo;
  final double escala;

  /// Uno encima del otro, para la franja estrecha de la cámara con la pantalla tumbada.
  final bool apilado;

  TextStyle _estilo(double t) => TextStyle(fontSize: t, fontWeight: FontWeight.w600);

  /// Lo que ocupa.
  Size medida(BuildContext context) {
    final t = estilo.tamano * escala, s = medirTexto(context, texto, _estilo(t));
    return Size(s.width + t * 1.28 + 1, s.height + t * 0.4 + 1);
  }

  @override
  Widget build(BuildContext context) {
    final color = Color(estilo.color), claro = color.computeLuminance() > 0.4, t = estilo.tamano * escala;
    // El fondo y el borde, al contrario que el número: se lee sobre cualquier papel.
    final contra = claro ? const Color(0xff202423) : Colors.white;
    final letra = _estilo(t).copyWith(
        color: color,
        shadows: estilo.fondo ? null : [for (final d in const [Offset(1, 1), Offset(-1, -1), Offset(1, -1), Offset(-1, 1)]) Shadow(color: contra, offset: d, blurRadius: 1.5)]);
    Text linea(String x) => Text(x, softWrap: false, textScaler: TextScaler.noScaling, style: letra);
    final partes = apilado ? texto.split(' / ') : const <String>[];
    return DecoratedBox(
      decoration: BoxDecoration(color: estilo.fondo ? contra.withValues(alpha: 0.6) : null, borderRadius: BorderRadius.circular(t * 0.7)),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: apilado ? t * 0.3 : t * 0.64, vertical: t * 0.2),
        child: partes.length < 2
            ? linea(texto)
            : IntrinsicWidth(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  linea(partes.first),
                  Container(height: 1.5, color: color),
                  linea(partes.last),
                ]),
              ),
      ),
    );
  }
}

const _colores = [
  (0xffffffff, 'Blanco'), (0xff000000, 'Negro'), (0xffd32f2f, 'Rojo'), (0xffef6c00, 'Naranja'), //
  (0xfff9a825, 'Amarillo'), (0xff2e7d32, 'Verde'), (0xff1565c0, 'Azul'), (0xff7b1fa2, 'Morado'),
];
const _sitios = ['Arriba, a la izquierda', 'Arriba, en el centro', 'Arriba, a la derecha', 'Abajo, a la izquierda', 'Abajo, en el centro', 'Abajo, a la derecha'];

/// El sitio, el tamaño, el color… del número. Cambia al momento.
Future<void> configurarNumero(BuildContext context, Ajustes ajustes, VoidCallback alCambiar) => dialogo<void>(
      context: context,
      sombra: Colors.black26,
      builder: (context) => StatefulBuilder(builder: (context, pon) {
        final e = ajustes.estiloNumero, t = Theme.of(context), c = t.colorScheme;
        void cambia(EstiloNumero n) {
          pon(() => ajustes.estiloNumero = n);
          alCambiar();
        }

        Widget apartado(String titulo, List<(String, bool, EstiloNumero)> l) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo),
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final (n, si, x) in l)
                  ChoiceChip(label: Text(n), selected: si, showCheckmark: false, visualDensity: VisualDensity.compact, onSelected: (_) => cambia(x)),
              ]),
            ]);

        final sitio = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Sitio: tócalo en la hoja'),
          const SizedBox(height: 4),
          Container(
            height: 118,
            decoration: BoxDecoration(color: const Color(0xfff6efdc), border: Border.all(color: c.outline), borderRadius: BorderRadius.circular(8)),
            child: Stack(children: [
              Column(children: [
                for (final f in const [0, 3])
                  Expanded(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      for (var i = f; i < f + 3; i++)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: e.sitio == i,
                            child: Tooltip(
                              message: _sitios[i],
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => cambia(e.con(sitio: i)),
                                child: Align(
                                  alignment: Alignment(i % 3 - 1.0, i < 3 ? -1 : 1),
                                  child: Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: e.sitio == i ? null : const Icon(Icons.radio_button_unchecked, size: 18, color: Color(0xff8a8371)),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ]),
                  ),
              ]),
              IgnorePointer(
                child: Align(
                  alignment: e.lugar,
                  child: Padding(padding: const EdgeInsets.all(5), child: NumeroPagina(e.texto(1, 4, 0), e)),
                ),
              ),
            ]),
          ),
        ]);
        final tamano = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Tamaño: ${e.tamano.round()}'),
          SizedBox(
            height: 36,
            child: Barra(
                nombre: 'Tamaño', texto: (v) => '${v.round()}', valor: e.tamano, min: EstiloNumero.menor, max: EstiloNumero.mayor, paso: 1, alCambiar: (v) => cambia(e.con(tamano: v))),
          ),
        ]);
        final color = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Color'),
          const SizedBox(height: 4),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            for (final (x, n) in _colores)
              Semantics(
                button: true,
                selected: e.color == x,
                child: Tooltip(
                  message: n,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => cambia(e.con(color: x)),
                    child: Container(
                      width: 34,
                      height: 34,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(width: 2.5, color: e.color == x ? c.primary : Colors.transparent)),
                      child: DecoratedBox(
                          decoration: BoxDecoration(shape: BoxShape.circle, color: Color(x), border: Border.all(color: c.outline))),
                    ),
                  ),
                ),
              ),
          ]),
        ]);
        final fondo = apartado('Detrás del número', [('Con fondo', e.fondo, e.con(fondo: true)), ('Sin fondo', !e.fondo, e.con(fondo: false))]);
        final total = apartado('Qué pone', [('2 / 4', e.total, e.con(total: true)), ('2', !e.total, e.con(total: false))]);
        final tapa = apartado('Si ahí tapa la música', [('Que se aparte', e.apartar, e.con(apartar: true)), ('Dejarlo', !e.apartar, e.con(apartar: false))]);
        final mitades = apartado('En medias hojas, cada mitad', [('1, 2, 3, 4…', !e.letras, e.con(letras: false)), ('1A, 1B, 2A…', e.letras, e.con(letras: true))]);

        Widget columna(List<Widget> l) => SizedBox(
            width: 300,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              for (final (i, w) in l.indexed) ...[if (i > 0) const SizedBox(height: 10), w],
            ]));
        final z = MediaQuery.sizeOf(context), dos = z.width > z.height && z.width >= 660;
        final normal = TextButton(
            onPressed: '${e.json}' == '${const EstiloNumero().json}' ? null : () => cambia(const EstiloNumero()), child: const Text('Lo normal'));
        final listo = FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Listo'));
        return Dialog(
          insetPadding: const EdgeInsets.all(12),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: math.max(0, z.height - 24)),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('Número de página', style: t.textTheme.titleLarge),
                  const SizedBox(height: 10),
                  dos
                      ? Row(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                          columna([sitio, tamano]),
                          const SizedBox(width: 24),
                          columna([color, fondo, total, mitades, tapa]),
                        ])
                      : columna([sitio, tamano, color, fondo, total, mitades, tapa]),
                  const SizedBox(height: 12),
                  Row(mainAxisSize: MainAxisSize.min, children: [normal, const SizedBox(width: 16), listo]),
                ]),
              ),
            ),
          ),
        );
      }),
    );
