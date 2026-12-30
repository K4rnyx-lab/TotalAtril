// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'acordes.dart';
import 'escrito.dart';

/// Un trozo de palabra con el acorde que lleva encima. [letra] puede ir vacía: el acorde cae donde no se canta.
class Silaba {
  Silaba(this.acorde);
  final String? acorde;
  final letra = <(String, Estilo)>[];
  String get texto => [for (final (s, _) in letra) s].join();
}

typedef Palabra = List<Silaba>;

/// Un renglón de la letra, para enseñarlo del tamaño que se quiera sin que el acorde se vaya de su sílaba.
class Verso {
  Verso({this.palabras = const [], this.escala = 1, this.centrado = false, this.hueco = false, this.fijo});
  final List<Palabra> palabras;

  /// Frente al tamaño de la letra: los títulos, más grandes.
  final double escala;
  final bool centrado, hueco;

  /// Una tablatura: se enseña tal cual, con las letras igual de anchas.
  final String? fijo;

  bool get vacio => palabras.isEmpty && fijo == null;
  bool get conAcordes => palabras.any((p) => p.any((s) => s.acorde != null));
  String get texto => fijo ?? palabras.map((p) => p.map((s) => s.texto).join()).join(' ');
}

/// Un renglón tal como sale en la hoja, con el sitio de cada letra.
class RenglonLeido {
  RenglonLeido(this.letras, {this.sigue = false, this.centrado = false, this.hueco = false});
  final List<(String, double, Estilo)> letras;

  /// Es la misma frase que el anterior, que no cabía.
  final bool sigue;
  final bool centrado, hueco;
  late final String texto = [for (final (s, _, _) in letras) s].join();
  late final bool acordes = esLineaDeAcordes(texto);
}

final _tablatura = RegExp(r'^\s*[A-Ga-g]?[#b]?\s*[|:‖]?[^ ]*-{3,}.*-{2,}');

List<Verso> versosDe(List<RenglonLeido> l) {
  // El tamaño más usado es el de la letra.
  final cuantos = <double, int>{};
  for (final (_, _, e) in l.expand((r) => r.letras)) {
    cuantos[e.tamano] = (cuantos[e.tamano] ?? 0) + 1;
  }
  final normal = cuantos.isEmpty ? 11.0 : (cuantos.entries.toList()..sort((a, b) => b.value - a.value)).first.key;
  final r = <Verso>[];
  void hueco() {
    if (r.isNotEmpty && !r.last.vacio) r.add(Verso(hueco: true));
  }

  double escala(RenglonLeido x) => (x.letras.firstWhere((c) => c.$1 != ' ').$3.tamano / normal).clamp(0.8, 1.7);
  for (var i = 0; i < l.length; i++) {
    final x = l[i];
    if (x.hueco) hueco();
    if (x.texto.trim().isEmpty) {
      hueco();
      continue;
    }
    if (_tablatura.hasMatch(x.texto)) {
      r.add(Verso(fijo: x.texto));
      continue;
    }
    if (x.acordes) {
      final debajo = i + 1 < l.length ? l[i + 1] : null;
      final junto = debajo != null && !debajo.acordes && debajo.texto.trim().isNotEmpty && !_tablatura.hasMatch(debajo.texto);
      r.add(Verso(palabras: _juntar(x, junto ? debajo : null), escala: junto ? escala(debajo) : 1, centrado: x.centrado));
      if (junto) i++;
      continue;
    }
    final p = _juntar(null, x);
    if (x.sigue && r.isNotEmpty && r.last.fijo == null && !r.last.vacio) {
      r.last.palabras.addAll(p);
    } else {
      r.add(Verso(palabras: p, escala: escala(x), centrado: x.centrado));
    }
  }
  while (r.isNotEmpty && r.last.vacio) {
    r.removeLast();
  }
  return r;
}

List<Palabra> _juntar(RenglonLeido? acordes, RenglonLeido? letra) {
  // Cada acorde, con el sitio en el que empieza.
  final a = <(String, double)>[];
  var antes = ' ';
  for (final (s, x, _) in acordes?.letras ?? const <(String, double, Estilo)>[]) {
    if (s != ' ') antes == ' ' ? a.add((s, x)) : a.last = (a.last.$1 + s, a.last.$2);
    antes = s;
  }
  final c = letra?.letras ?? const <(String, double, Estilo)>[];
  // Sobre qué letra cae cada uno: la más cercana, y si es un espacio, la siguiente.
  final sobre = <int, List<String>>{};
  for (final (s, x) in a) {
    var k = 0;
    while (k + 1 < c.length && (c[k + 1].$2 - x).abs() <= (c[k].$2 - x).abs()) {
      k++;
    }
    final ultima = c.isEmpty || k == c.length - 1 && x > c.last.$2 + c.last.$3.cuerpo * 0.6;
    if (ultima) k = c.length;
    while (k < c.length && c[k].$1 == ' ') {
      k++;
    }
    (sobre[k] ??= []).add(s);
  }
  final r = <Palabra>[];
  var palabra = <Silaba>[];
  void soltar() {
    if (palabra.isNotEmpty) r.add(palabra);
    palabra = [];
  }

  for (var k = 0; k <= c.length; k++) {
    final l = sobre[k] ?? const <String>[];
    if (l.length > 1 || k == c.length && l.isNotEmpty) {
      // Los que no tienen letra debajo van sueltos.
      soltar();
      for (final s in k == c.length ? l : l.take(l.length - 1)) {
        r.add([Silaba(s)]);
      }
    }
    if (k == c.length) break;
    final (s, _, e) = c[k];
    if (s == ' ') {
      soltar();
      continue;
    }
    if (l.isNotEmpty || palabra.isEmpty) palabra.add(Silaba(l.lastOrNull));
    final t = palabra.last.letra;
    t.isNotEmpty && identical(t.last.$2, e) ? t.last = (t.last.$1 + s, e) : t.add((s, e));
  }
  soltar();
  return r;
}
