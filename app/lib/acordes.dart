// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

/// Acordes escritos en español (LAm, Re7, Sol/Si) o en inglés (Am, D7, G/B), y cambiarlos de tono.
final _acorde = RegExp(
    r'^[(\[|]*(do|re|mi|fa|sol|la|si|[a-g])(#|♯|b|♭)?'
    r'((?:maj|min|dim|aug|sus|add|omit\d|no\d|m|M|º|°|ø|Δ|\+|-|#|♯|b|♭|\(|\)|,|/?\d+)*)'
    r'(?:/(do|re|mi|fa|sol|la|si|[a-g])(#|♯|b|♭)?)?[)\]|*,.]*$',
    caseSensitive: false);
final _adorno = RegExp(r'^(?:[|:\-–—/.,()\[\]%~*]+|x\d+|\(?x?\d+x?\)?|\(?bis\)?|n\.?c\.?|intro:?|riff:?|solo:?|estribillo:?|final:?|coda:?)$', caseSensitive: false);

/// Con la primera en mayúscula: «la» y «si» también son palabras.
bool esAcorde(String s) {
  final raiz = _acorde.firstMatch(s)?[1];
  return raiz != null && raiz[0] == raiz[0].toUpperCase();
}

/// Solo lleva acordes (y barras, repeticiones o «Intro:»).
bool esLineaDeAcordes(String s) {
  final l = s.trim().split(RegExp(r'\s+'));
  final acordes = l.where(esAcorde).toList();
  if (acordes.isEmpty || l.any((x) => !esAcorde(x) && !_adorno.hasMatch(x))) return false;
  // «¡Sol!», «La, La, La»: es letra.
  if (RegExp(r'[,!?…]$').hasMatch(s.trim())) return false;
  return !(acordes.length > 1 && acordes.every((x) => x.replaceAll(',', '') == 'La'));
}

const _latinas = ['Do', 'Do#', 'Re', 'Mib', 'Mi', 'Fa', 'Fa#', 'Sol', 'Lab', 'La', 'Sib', 'Si'];
const _letras = ['C', 'C#', 'D', 'Eb', 'E', 'F', 'F#', 'G', 'Ab', 'A', 'Bb', 'B'];
const _valor = {'do': 0, 're': 2, 'mi': 4, 'fa': 5, 'sol': 7, 'la': 9, 'si': 11, 'c': 0, 'd': 2, 'e': 4, 'f': 5, 'g': 7, 'a': 9, 'b': 11};

/// El mismo acorde, [n] semitonos más arriba o más abajo, escrito igual (LAm → SIm, Am → Bm).
String transportar(String acorde, int n) {
  if (n % 12 == 0) return acorde;
  final m = _acorde.firstMatch(acorde);
  if (m == null || !esAcorde(acorde)) return acorde;
  String nota(String raiz, String? alt) {
    final v = _valor[raiz.toLowerCase()]! + switch (alt) { '#' || '♯' => 1, 'b' || '♭' => -1, _ => 0 };
    final latina = raiz.length > 1;
    var r = (latina ? _latinas : _letras)[(v + n) % 12];
    if (latina && raiz == raiz.toUpperCase()) {
      r = r.replaceFirstMapped(RegExp('[A-Za-z]+?(?=[#b]?\$)'), (x) => x[0]!.toUpperCase());
    }
    return r;
  }

  // Lo de delante (paréntesis) y lo de detrás se quedan como están.
  final i = acorde.indexOf(RegExp('[A-Za-z]'));
  final b = StringBuffer(acorde.substring(0, i))..write(nota(m[1]!, m[2]));
  var p = i + m[1]!.length + (m[2]?.length ?? 0);
  b.write(m[3]);
  p += m[3]!.length;
  if (m[4] case final bajo?) {
    b.write('/${nota(bajo, m[5])}');
    p += 1 + bajo.length + (m[5]?.length ?? 0);
  }
  return (b..write(acorde.substring(p))).toString();
}
