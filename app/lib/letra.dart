// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

import 'cobertura.dart';
import 'trazos.dart';

/// Las fuentes de las cajas de texto. Van dentro de la app, y en cada PDF, para que se vea igual en todas partes.
const fuentes = <(String id, String nombre)>[
  ('normal', 'Normal'),
  ('estrecha', 'Estrecha'),
  ('clasica', 'Clásica'),
  ('infantil', 'Infantil'),
  ('maquina', 'Máquina'),
  ('mano', 'A mano'),
];

/// La escrita a mano no tiene cursiva.
bool tieneCursiva(String id) => id != 'mano';

const interlineado = 1.2;

TextStyle estilo(String fuente, double tamano, Color color, {bool negrita = false, bool cursiva = false}) => TextStyle(
      fontFamily: 'TA $fuente',
      fontFamilyFallback: const ['TA simbolos'],
      fontSize: tamano,
      height: interlineado,
      leadingDistribution: TextLeadingDistribution.even,
      letterSpacing: 0,
      color: color,
      fontWeight: negrita ? FontWeight.w700 : FontWeight.w400,
      fontStyle: cursiva && tieneCursiva(fuente) ? FontStyle.italic : FontStyle.normal,
      // En el PDF cada letra va con su ancho normal: aquí también.
      fontFeatures: const [FontFeature.disable('kern'), FontFeature.disable('liga'), FontFeature.disable('clig')],
    );

TextStyle estiloDe(Trazo t) =>
    estilo(t.fuente, t.grosor, t.color, negrita: t.negrita, cursiva: t.cursiva);

/// El texto ya repartido en renglones, en puntos de la página.
TextPainter componer(Trazo t) => TextPainter(
      text: TextSpan(text: t.texto, style: estiloDe(t)),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
      strutStyle: StrutStyle.fromTextStyle(estiloDe(t), forceStrutHeight: true),
    )..layout(minWidth: t.ancho, maxWidth: t.ancho);

/// Le pone el alto que ocupa.
Trazo medir(Trazo t) {
  if (t.texto == null) return t;
  final p = componer(t);
  final r = t.copia(alto: p.height, id: t.id);
  p.dispose();
  return r;
}

bool _sinPartir(TextPainter p, String s) => p.computeLineMetrics().length <= '\n'.allMatches(s).length + 1;

/// La caja, justa para lo escrito: así se gira y se coge por donde se ve. Si hay renglones partidos, se queda como está.
Trazo cenir(Trazo t) {
  final p = componer(t), ancho = p.maxIntrinsicWidth + t.grosor * 0.15, si = _sinPartir(p, t.texto!) && ancho < t.ancho;
  p.dispose();
  return si ? t.copia(ancho: ancho, id: t.id) : t;
}

/// Para seguir escribiendo en una caja que se ha ceñido: vuelve a tener sitio.
Trazo ensanchar(Trazo t, double ancho) {
  final p = componer(t), si = _sinPartir(p, t.texto!) && ancho > t.ancho;
  p.dispose();
  return si ? t.copia(ancho: ancho, id: t.id) : t;
}

/// Trozos de un renglón con la misma fuente: texto, archivo de la fuente y dónde empieza su línea base.
List<(String texto, String archivo, double x, double y)> renglones(Trazo t) {
  final p = componer(t);
  final l = <(String, String, double, double)>[];
  final s = t.texto!;
  final propia = 'assets/fuentes/${t.fuente}-${switch ((t.negrita, t.cursiva && tieneCursiva(t.fuente))) {
    (true, true) => 'BI',
    (true, false) => 'B',
    (false, true) => 'I',
    _ => 'R',
  }}.ttf';
  final no = faltan[t.fuente] ?? const <int>{};
  final m = p.computeLineMetrics();
  int inicio(int i) => i >= m.length
      ? s.length
      : p.getPositionForOffset(Offset(0, m[i].baseline - m[i].ascent + m[i].height / 2)).offset;
  for (var i = 0; i < m.length; i++) {
    var a = inicio(i);
    final fin = inicio(i + 1);
    while (a < fin) {
      final simbolo = no.contains(s.codeUnitAt(a));
      var b = a + 1;
      while (b < fin && no.contains(s.codeUnitAt(b)) == simbolo && s[b] != '\n') {
        b++;
      }
      final trozo = s.substring(a, b).replaceAll('\n', '');
      if (trozo.trim().isNotEmpty) {
        final x = p.getOffsetForCaret(TextPosition(offset: a), Rect.zero).dx;
        l.add((trozo, simbolo ? 'assets/fuentes/simbolos-R.ttf' : propia, x, m[i].baseline));
      }
      a = b;
    }
  }
  p.dispose();
  return l;
}

/// Solo deja escribir lo que luego se verá en el PDF.
class SoloEscribibles extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue antes, TextEditingValue v) {
    bool vale(int c) => c == 10 || escribibles.contains(c);
    if (v.text.codeUnits.every(vale)) return v;
    String limpio(String s) => String.fromCharCodes(s.codeUnits.where(vale));
    int en(int i) => i < 0 ? i : limpio(v.text.substring(0, i)).length;
    return TextEditingValue(
      text: limpio(v.text),
      selection: TextSelection(baseOffset: en(v.selection.baseOffset), extentOffset: en(v.selection.extentOffset)),
    );
  }
}
