/// Acordes escritos en español (LAm, Re7, Sol/Si) o en inglés (Am, D7, G/B), y cambiarlos de tono.
final _acorde = RegExp(
    r'^[(\[|]*(do|re|mi|fa|sol|la|si|[a-g])(#|♯|b|♭)?'
    r'((?:maj|min|dim|aug|sus|add|omit|no|m|M|º|°|ø|Δ|\+|-|#|♯|b|♭|\(|\)|,|/?\d+)*)'
    r'(?:/(do|re|mi|fa|sol|la|si|[a-g])(#|♯|b|♭)?)?[)\]|*,.]*$',
    caseSensitive: false);
final _adorno = RegExp(r'^(?:[|:\-–—/.,()\[\]%~*]+|x\d+|\(?x?\d+x?\)?|\(?bis\)?|n\.?c\.?|intro:?|riff:?|solo:?|estribillo:?|final:?|coda:?)$', caseSensitive: false);

/// «La» y «Si» también son palabras: con minúscula no son acordes.
bool esAcorde(String s) {
  final m = _acorde.firstMatch(s);
  if (m == null) return false;
  final raiz = m[1]!;
  if (raiz[0] != raiz[0].toUpperCase()) return false;
  // «DO» o «Do», no «dO»; en inglés una sola letra, y lo que sigue no puede formar una palabra («Dame», «Cada»).
  return true;
}

/// Solo lleva acordes (y barras, repeticiones o «Intro:»).
bool esLineaDeAcordes(String s) {
  final l = s.trim().split(RegExp(r'\s+'));
  if (l.first.isEmpty) return false;
  var n = 0, dudas = 0;
  for (final x in l) {
    if (esAcorde(x)) {
      n++;
      // «La», «Si», «Sol», «A»… solos pueden ser letra.
      if (const ['La', 'Si', 'Mi', 'Sol', 'Re', 'Fa', 'Do', 'A', 'E'].contains(x)) dudas++;
    } else if (!_adorno.hasMatch(x)) {
      return false;
    }
  }
  if (n == 0) return false;
  // «Si» o «La» sueltos y pegados al margen, sin nada que diga que es un acorde.
  return !(n == 1 && dudas == 1 && l.length == 1 && !s.startsWith(' ') && x_(s));
}

/// Una palabra sola con coma, admiración… es letra.
bool x_(String s) => RegExp(r'[,.!?…]$').hasMatch(s.trim());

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
