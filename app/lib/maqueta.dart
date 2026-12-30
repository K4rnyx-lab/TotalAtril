// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'acordes.dart';
import 'escrito.dart';
import 'ttf.dart';
import 'versos.dart';

/// Una imagen lista para el PDF: un JPEG tal cual, o los colores RGB comprimidos.
typedef ImagenLista = ({int ancho, int alto, bool jpeg, bool gris, Uint8List datos});

/// Reparte un escrito en hojas y hace con ellas un PDF, con sus fuentes dentro. [fuentes]: «calibri-R»…, y «simbolos-R» para lo
/// que les falta a las demás.
Uint8List escritoAPdf(Escrito e, Map<String, Uint8List> fuentes, Map<String, ImagenLista> imagenes) {
  final m = _Maqueta(e, {for (final MapEntry(:key, :value) in fuentes.entries) key: Ttf(value)}, imagenes)..hacer();
  return _Pdf(m).hacer();
}

/// La letra, renglón a renglón, para enseñarla sin hojas.
List<Verso> escritoAVersos(Escrito e, Map<String, Uint8List> fuentes) {
  final m = _Maqueta(e, {for (final MapEntry(:key, :value) in fuentes.entries) key: Ttf(value)}, const {});
  final l = <RenglonLeido>[], parrafos = <(int, double)>[]; // cuántos renglones, y el hueco que dejan
  void de(List<Bloque> b, double w) {
    for (final x in b) {
      if (x is Tabla) {
        for (final c in x.filas.expand((f) => f)) {
          de(c.bloques, math.max(40, c.ancho - 2 * x.margen));
        }
      }
      if (x is! Parrafo) continue;
      final desde = l.length;
      var sigue = false;
      for (final r in m.renglones(x, w, 0)) {
        final s = <(String, double, Estilo)>[];
        var fin = 0.0;
        for (final a in r.atomos.where((a) => a.foto == null)) {
          // Un tabulador: sin esto se juntarían las dos palabras.
          if (s.isNotEmpty && a.x > fin + 1) s.add((' ', fin, a.estilo));
          var x = a.x;
          final f = fuentes[a.fuente] == null ? null : m.fuentes[a.fuente];
          for (final c in a.s.runes) {
            s.add((String.fromCharCode(c), x, a.estilo));
            x += (f?.ancho(f.letra(c)) ?? 0) * a.estilo.cuerpo;
          }
          fin = a.x + a.ancho;
        }
        l.add(RenglonLeido(s, sigue: sigue, centrado: x.formato.alineacion == Alineacion.centro));
        sigue = r.salto == null;
      }
      final f = x.formato;
      if (l.length > desde && x.texto.trim().isNotEmpty) parrafos.add((desde, math.max(f.antes, parrafos.isEmpty ? 0 : _despues)));
      _despues = f.despues;
    }
  }

  _despues = 0;
  final p = e.secciones.first;
  de(p.arribaPrimera ?? p.arribaTodas, p.ancho - p.izquierda - p.derecha);
  for (final s in e.secciones) {
    de(s.bloques, (s.ancho - s.izquierda - s.derecha - s.espacio * (s.columnas - 1)) / s.columnas);
  }
  // En unos cada párrafo es una estrofa, y el hueco las separa. En otros es un verso, y no dice nada.
  final escritos = l.where((x) => x.texto.trim().isNotEmpty && !x.sigue).length;
  final porVersos = escritos < parrafos.length * 1.7;
  final huecos = {for (final (i, h) in parrafos) if (h >= 5 && !porVersos) i};
  return versosDe([
    for (final (i, x) in l.indexed)
      huecos.contains(i) ? RenglonLeido(x.letras, sigue: x.sigue, centrado: x.centrado, hueco: true) : x,
  ]);
}

double _despues = 0;

/// Lo que se dibuja en una hoja, desde arriba.
sealed class _Cosa {}

class _Letras extends _Cosa {
  _Letras(this.x, this.y, this.fuente, this.tamano, this.color, this.s);
  final double x, y, tamano;
  final String fuente, s;
  final int color;
}

class _Caja extends _Cosa {
  _Caja(this.x, this.y, this.w, this.h, this.color);
  final double x, y, w, h;
  final int color;
}

class _Foto extends _Cosa {
  _Foto(this.x, this.y, this.w, this.h, this.cual);
  final double x, y, w, h;
  final String cual;
}

class _Hoja {
  _Hoja(this.seccion, this.primera);
  final Seccion seccion;

  /// La primera de su sección.
  final bool primera;

  /// Los fondos van debajo de todo.
  final fondos = <_Cosa>[], cosas = <_Cosa>[];
}

/// Un trozo de renglón que no se parte: con una sola fuente.
class _Atomo {
  _Atomo(this.s, this.estilo, this.fuente, this.ancho, this.sube, this.baja, {this.espacio = false, this.foto});
  final String s, fuente;
  final Estilo estilo;
  final double sube, baja;
  final bool espacio;
  final ImagenEscrita? foto;
  double ancho, x = 0;
}

class _Renglon {
  final atomos = <_Atomo>[];
  double sube = 0, baja = 0;

  /// Lo que hay tras él.
  TipoSalto? salto;
  bool ultimo = false;
}

class _Maqueta {
  _Maqueta(this.e, this.fuentes, this.imagenes);
  final Escrito e;
  final Map<String, Ttf> fuentes;
  final Map<String, ImagenLista> imagenes;
  final hojas = <_Hoja>[];

  void hacer() {
    _Flujo? f;
    for (final s in e.secciones) {
      final sigue = s.seguida && f != null;
      if (!sigue) hojas.add(_Hoja(s, true));
      final hueco = (s.ancho - s.izquierda - s.derecha - s.espacio * (s.columnas - 1)) / s.columnas;
      final ancho = math.max(30.0, hueco);
      f = _Flujo(this, s, hojas.length - 1, sigue ? f.masBajo : _arriba(s, true), [
        for (var i = 0; i < s.columnas; i++) s.izquierda + i * (ancho + s.espacio),
      ], ancho);
      f.poner(s.bloques);
    }
    // Lo de arriba y lo de abajo, cuando ya se sabe cuántas hojas hay.
    final cuantas = hojas.length;
    for (var i = 0; i < cuantas; i++) {
      final h = hojas[i], s = h.seccion, w = s.ancho - s.izquierda - s.derecha;
      final arriba = h.primera ? s.arribaPrimera ?? s.arribaTodas : s.arribaTodas;
      final abajo = h.primera ? s.abajoPrimera ?? s.abajoTodas : s.abajoTodas;
      if (arriba.isNotEmpty) _Flujo(this, s, i, s.cabecera, [s.izquierda], w, suelto: true).poner(arriba);
      if (abajo.isNotEmpty) _Flujo(this, s, i, s.alto - s.pie - _alto(abajo, w), [s.izquierda], w, suelto: true).poner(abajo);
    }
  }

  double _alto(List<Bloque> l, double w) {
    final f = _Flujo(this, Seccion(), -1, 0, [0], w, suelto: true, medir: true)..poner(l);
    return f.masBajo;
  }

  /// Una cabecera alta empuja el texto.
  double _arriba(Seccion s, bool primera) {
    final l = primera ? s.arribaPrimera ?? s.arribaTodas : s.arribaTodas;
    return l.isEmpty ? s.arriba : math.max(s.arriba, s.cabecera + _alto(l, s.ancho - s.izquierda - s.derecha));
  }

  double _abajo(Seccion s) =>
      s.alto - (s.abajoTodas.isEmpty ? s.abajo : math.max(s.abajo, s.pie + _alto(s.abajoTodas, s.ancho - s.izquierda - s.derecha)));

  // ---- Medir ----------------------------------------------------------------

  /// Un texto en trozos: cada palabra y cada grupo de espacios, y aparte lo que sale de otra fuente.
  Iterable<_Atomo> atomos(String s, Estilo estilo) sync* {
    final propia = fuentes[estilo.archivo]!, otra = fuentes['simbolos-R']!;
    final b = StringBuffer();
    var ancho = 0.0, tipo = -1; // 0: letras, 1: espacios, 2: símbolos
    _Atomo sale() {
      final f = tipo == 2 ? otra : propia, t = estilo.cuerpo;
      return _Atomo(b.toString(), estilo, tipo == 2 ? 'simbolos-R' : estilo.archivo, ancho, (f.sube + f.hueco / 2) * t, (f.baja + f.hueco / 2) * t,
          espacio: tipo == 1);
    }

    for (var c in s.runes) {
      if (c == 0xa0 && propia.letra(c) == 0) c = 0x20;
      if (c < 0x20 || c == 0xad || c == 0x200b || c == 0xfeff) continue;
      final g = propia.letra(c), g2 = g != 0 ? 0 : otra.letra(c);
      // Lo que no está en ninguna no se puede enseñar, pero se tiene que notar.
      final u = g == 0 && g2 == 0 ? 0x25a0 : c;
      final suya = propia.letra(u) != 0, k = u == 0x20 ? 1 : suya ? 0 : 2;
      if (k != tipo && b.isNotEmpty) {
        yield sale();
        b.clear();
        ancho = 0;
      }
      tipo = k;
      b.writeCharCode(u);
      ancho += (suya ? propia.ancho(propia.letra(u)) : otra.ancho(otra.letra(u))) * estilo.cuerpo;
    }
    if (b.isNotEmpty) yield sale();
  }

  List<_Renglon> renglones(Parrafo p, double w, int hoja) {
    final f = p.formato, l = <_Renglon>[];
    var r = _Renglon();
    double desde() => f.izquierda + (l.isEmpty ? f.primera : 0);
    final hasta = math.max(f.izquierda + 10, w - f.derecha);
    var x = desde();
    void cerrar(TipoSalto? s) {
      r.salto = s;
      _medir(r, p);
      l.add(r);
      r = _Renglon();
      x = desde();
    }

    void meter(_Atomo a) {
      r.atomos.add(a..x = x);
      x += a.ancho;
    }

    // La palabra que se está juntando: puede llevar varios estilos.
    var palabra = <_Atomo>[];
    void soltar() {
      if (palabra.isEmpty) return;
      final ancho = palabra.fold(0.0, (a, b) => a + b.ancho);
      if (x + ancho > hasta + 0.01 && r.atomos.isNotEmpty) cerrar(null);
      for (final a in palabra) {
        if (x + a.ancho <= hasta + 0.01 || a.foto != null) {
          meter(a);
          continue;
        }
        // No cabe ni sola: se parte.
        var trozo = '';
        for (final c in a.s.runes) {
          final mas = trozo + String.fromCharCode(c);
          final m = atomos(mas, a.estilo).fold(0.0, (n, y) => n + y.ancho);
          if (x + m > hasta && trozo.isNotEmpty) {
            atomos(trozo, a.estilo).forEach(meter);
            cerrar(null);
            trozo = String.fromCharCode(c);
          } else {
            trozo = mas;
          }
        }
        atomos(trozo, a.estilo).forEach(meter);
      }
      palabra = [];
    }

    void tabular(int i) {
      soltar();
      Parada? a;
      for (final y in [...f.paradas, if (f.primera < 0) (f.izquierda, Alineacion.izquierda)]..sort((a, b) => a.$1.compareTo(b.$1))) {
        if (y.$1 > x + 0.1) {
          a = y;
          break;
        }
      }
      a ??= (((x + 0.1) / e.tabulador).floor() * e.tabulador + e.tabulador, Alineacion.izquierda);
      if (a.$1 > hasta + 0.1 && a.$2 == Alineacion.izquierda) {
        if (r.atomos.isNotEmpty) cerrar(null);
        return;
      }
      var destino = math.min(a.$1, hasta);
      if (a.$2 == Alineacion.centro || a.$2 == Alineacion.derecha) {
        // Lo que viene hasta el siguiente tabulador.
        var ancho = 0.0;
        for (final q in p.piezas.skip(i + 1)) {
          if (q is Tabulador || q is Salto) break;
          if (q is Texto) ancho += atomos(q.s, q.estilo).fold(0.0, (n, y) => n + y.ancho);
          if (q is ImagenEscrita) ancho += q.ancho;
        }
        destino -= a.$2 == Alineacion.centro ? ancho / 2 : ancho;
      }
      if (destino > x) x = destino;
    }

    if (p.vineta case final v?) {
      atomos(v.s, v.estilo).forEach(meter);
      tabular(-1);
    }
    for (final (i, q) in p.piezas.indexed) {
      switch (q) {
        case Texto():
          for (final a in atomos(q.s, q.estilo)) {
            if (a.espacio) {
              soltar();
              meter(a);
            } else {
              palabra.add(a);
            }
          }
        case NumeroPagina():
          palabra.addAll(atomos('${hoja + 1}', q.estilo));
        case Tabulador():
          tabular(i);
        case Salto(:final tipo):
          soltar();
          // Un salto de página al final del párrafo no deja otro renglón vacío.
          cerrar(tipo);
        case ImagenEscrita():
          soltar();
          final k = math.min(1.0, hasta / q.ancho);
          palabra.add(_Atomo('', p.base, '', q.ancho * k, q.alto * k, 0, foto: ImagenEscrita(q.archivo, q.ancho * k, q.alto * k)));
      }
    }
    soltar();
    if (r.atomos.isNotEmpty || l.isEmpty || l.last.salto == TipoSalto.linea) cerrar(null);
    l.last.ultimo = true;
    _alinear(l, f, hasta);
    return l;
  }

  void _medir(_Renglon r, Parrafo p) {
    // Solo manda el tamaño del párrafo si no hay nada escrito.
    final de = r.atomos.isEmpty ? atomos('x', p.base) : r.atomos;
    for (final a in de) {
      final alza = a.estilo.sube == 1 ? a.estilo.tamano * 0.33 : a.estilo.sube == -1 ? -a.estilo.tamano * 0.14 : 0.0;
      r
        ..sube = math.max(r.sube, a.sube + alza)
        ..baja = math.max(r.baja, a.baja - alza);
    }
    final f = p.formato, alto = r.sube + r.baja;
    final nuevo = f.exacto > 0 ? f.exacto : math.max(f.minimo, alto * f.interlineado);
    // Una imagen no se recorta aunque el renglón sea fijo.
    final fotos = r.atomos.any((a) => a.foto != null);
    r.sube += fotos ? math.max(0, nuevo - alto) : nuevo - alto;
  }

  void _alinear(List<_Renglon> l, Formato f, double hasta) {
    for (final r in l) {
      final letras = r.atomos.toList();
      while (letras.isNotEmpty && letras.last.espacio) {
        letras.removeLast();
      }
      if (letras.isEmpty) continue;
      final sobra = hasta - letras.last.x - letras.last.ancho;
      if (sobra <= 0) continue;
      if (f.alineacion == Alineacion.centro || f.alineacion == Alineacion.derecha) {
        for (final a in r.atomos) {
          a.x += f.alineacion == Alineacion.centro ? sobra / 2 : sobra;
        }
      } else if (f.alineacion == Alineacion.justificado && !r.ultimo && r.salto == null) {
        final huecos = letras.where((a) => a.espacio).length;
        if (huecos == 0) continue;
        var mas = 0.0;
        for (final a in letras) {
          a.x += mas;
          if (a.espacio) mas += sobra / huecos;
        }
      }
    }
  }
}

/// Va poniendo bloques de arriba abajo, y al acabarse el sitio sigue en la columna o la hoja siguiente.
class _Flujo {
  _Flujo(this.m, this.s, this.hoja, this.y, this.columnas, this.ancho, {this.suelto = false, this.medir = false})
      : _techo = y, _inicio = hoja, masBajo = y;
  final _Maqueta m;
  final Seccion s;
  int hoja, col = 0;
  double y, masBajo;
  final List<double> columnas;
  final double ancho;

  /// Arriba y abajo de la hoja: no pasa a otra.
  final bool suelto, medir;
  double _techo;
  final int _inicio;
  bool _vacio = true;

  late final double _suelo = m._abajo(s);

  void _saltar(TipoSalto t) {
    if (suelto) return;
    if (t == TipoSalto.columna && col + 1 < columnas.length) {
      col++;
    } else {
      col = 0;
      hoja++;
      if (hoja == m.hojas.length) m.hojas.add(_Hoja(s, false));
      _techo = m._arriba(s, false);
      masBajo = _techo;
    }
    y = _techo;
    _vacio = true;
  }

  void _bajar(double d) {
    y += d;
    masBajo = math.max(masBajo, y);
  }

  void poner(List<Bloque> l) {
    for (final (i, b) in l.indexed) {
      switch (b) {
        case Parrafo():
          _parrafo(b, i > 0 ? l[i - 1] : null, i + 1 < l.length ? l[i + 1] : null);
        case Tabla():
          _tabla(b);
      }
    }
  }

  void _parrafo(Parrafo p, Bloque? antes, Bloque? despues) {
    final f = p.formato;
    bool igual(Bloque? b) => f.juntoAIguales && b is Parrafo && b.formato.estilo == f.estilo;
    if (f.saltoAntes && !_vacio) _saltar(TipoSalto.pagina);
    final l = m.renglones(p, ancho, hoja);
    // Al empezar una hoja que no es la primera, el hueco de antes sobra.
    if (!igual(antes) && !(_vacio && hoja > _inicio)) _bajar(f.antes);
    // Los acordes no se quedan solos al final de una hoja sin su letra.
    if ((f.conSiguiente || esLineaDeAcordes(p.texto)) && despues != null && !_vacio) {
      final alto = l.fold(0.0, (a, r) => a + r.sube + r.baja) + l.last.sube + l.last.baja;
      if (y + alto > _suelo && alto < (_suelo - _techo) / 2) _saltar(TipoSalto.columna);
    }
    // Ni el primer renglón ni el último se quedan solos en una hoja.
    var corte = -1;
    if (!suelto && f.sinSueltos && l.length > 1) {
      var h = y, n = 0;
      while (n < l.length && h + l[n].sube + l[n].baja <= _suelo + 0.5) {
        h += l[n].sube + l[n].baja;
        n++;
      }
      if (n > 0 && n < l.length) {
        corte = n == l.length - 1 ? n - 1 : n;
        if (corte == 1) corte = 0;
      }
    }
    for (final (i, r) in l.indexed) {
      final alto = r.sube + r.baja;
      if (!suelto && (y + alto > _suelo + 0.5 || i == corte) && !_vacio) _saltar(TipoSalto.columna);
      if (!medir) _dibujar(r, columnas[col], y + r.sube, alto);
      _bajar(alto);
      _vacio = false;
      if (r.salto case final t? when t != TipoSalto.linea) _saltar(t);
    }
    if (!igual(despues)) _bajar(f.despues);
  }

  void _dibujar(_Renglon r, double x0, double base, double alto) {
    final h = m.hojas[hoja];
    for (final (i, a) in r.atomos.indexed) {
      final x = x0 + a.x, e = a.estilo;
      if (a.foto case final foto?) {
        h.cosas.add(_Foto(x, base - foto.alto, foto.ancho, foto.alto, foto.archivo));
        continue;
      }
      final yb = base - (e.sube == 1 ? e.tamano * 0.33 : e.sube == -1 ? -e.tamano * 0.14 : 0);
      if (!a.espacio || i > 0) h.cosas.add(_Letras(x, yb, a.fuente, e.cuerpo, e.color, a.s));
      // Justificado, el espacio llega hasta la palabra siguiente.
      final hasta = i + 1 < r.atomos.length && a.espacio ? math.max(a.ancho, r.atomos[i + 1].x - a.x) : a.ancho;
      if (e.fondo case final c?) h.fondos.add(_Caja(x, base - r.sube, hasta, alto, c));
      if (e.subrayado) h.cosas.add(_Caja(x, yb + e.cuerpo * 0.1, hasta, math.max(0.5, e.cuerpo * 0.05), e.color));
      if (e.tachado) h.cosas.add(_Caja(x, yb - e.cuerpo * 0.27, hasta, math.max(0.5, e.cuerpo * 0.05), e.color));
    }
  }

  void _tabla(Tabla t) {
    if (t.filas.isEmpty) return;
    var total = 0.0;
    for (final f in t.filas) {
      total = math.max(total, f.fold(0.0, (a, c) => a + c.ancho));
    }
    final k = total > 0 && t.x + total > ancho + 12 ? math.max(0.2, (ancho - math.max(0, t.x)) / total) : 1.0;
    for (final fila in t.filas) {
      // Una fila que cabe en una hoja no se parte; si no cabe, sigue en la siguiente.
      double alto(Celda c) => m._alto(c.bloques, math.max(12, c.ancho * k - 2 * t.margen));
      final necesita = fila.fold(12.0, (a, c) => math.max(a, alto(c)));
      if (!suelto && !_vacio && y + necesita > _suelo && necesita <= _suelo - _techo) _saltar(TipoSalto.columna);
      final desde = y, enHoja = hoja;
      var x = columnas[col] + t.x - (t.x == 0 && columnas.length == 1 ? t.margen : 0);
      var finHoja = hoja, fin = y + necesita;
      for (final c in fila) {
        final w = c.ancho * k;
        final f = _Flujo(m, s, hoja, y, [x + t.margen], math.max(12, w - 2 * t.margen), suelto: suelto, medir: medir)
          .._techo = _techo
          ..poner(c.bloques);
        if (f.hoja > finHoja) {
          finHoja = f.hoja;
          fin = f.y;
        } else if (f.hoja == finHoja) {
          fin = math.max(fin, f.y);
        }
        x += w;
      }
      if (finHoja > enHoja && fin > _suelo) fin = _suelo;
      if (!medir) {
        for (var h = enHoja; h <= finHoja; h++) {
          final a = h == enHoja ? desde : m._arriba(s, false), b = h == finHoja ? fin : _suelo;
          var x = columnas[col] + t.x - (t.x == 0 && columnas.length == 1 ? t.margen : 0);
          for (final c in fila) {
            final w = c.ancho * k, hoja = m.hojas[h];
            if (c.fondo case final color? when color != 0xffffff) hoja.fondos.insert(0, _Caja(x, a, w, b - a, color));
            if (c.borde) {
              hoja.cosas.addAll([
                _Caja(x, a, w, 0.5, 0), _Caja(x, b, w + 0.5, 0.5, 0), _Caja(x, a, 0.5, b - a, 0), _Caja(x + w, a, 0.5, b - a, 0), //
              ]);
            }
            x += w;
          }
        }
      }
      hoja = finHoja;
      y = fin;
      if (finHoja > enHoja) _techo = m._arriba(s, false);
      masBajo = finHoja > enHoja ? y : math.max(masBajo, y);
      _vacio = false;
    }
  }
}

/// Escribe el PDF: el texto va como texto, para poder buscarlo.
class _Pdf {
  _Pdf(this.m);
  final _Maqueta m;
  final _b = BytesBuilder(copy: false);
  final _sitios = <int>[];
  final _usadas = <String, Map<int, int>>{}; // de cada fuente, letra → carácter

  void _texto(String s) => _b.add(latin1.encode(s));
  int _reservar() {
    _sitios.add(0);
    return _sitios.length;
  }

  void _objeto(int n, String dic, [Uint8List? datos]) {
    _sitios[n - 1] = _b.length;
    if (datos == null) {
      _texto('$n 0 obj\n<<$dic>>\nendobj\n');
    } else {
      _texto('$n 0 obj\n<<$dic/Length ${datos.length}>>\nstream\n');
      _b.add(datos);
      _texto('\nendstream\nendobj\n');
    }
  }

  static Uint8List _apretar(List<int> b) => Uint8List.fromList(zlib.encode(b));
  static String _n(double v) => v.toStringAsFixed(3);
  static String _rgb(int c) => '${_n((c >> 16 & 255) / 255)} ${_n((c >> 8 & 255) / 255)} ${_n((c & 255) / 255)} rg';
  static String _h(int v) => v.toRadixString(16).padLeft(4, '0');

  Uint8List hacer() {
    _texto('%PDF-1.5\n%');
    _b.add(const [226, 227, 207, 211, 10]);
    final catalogo = _reservar(), hojas = _reservar(), recursos = _reservar();
    final nombres = m.fuentes.keys.toList(), fotos = m.imagenes.keys.toList();
    final paginas = <int>[];
    for (final h in m.hojas) {
      final alto = h.seccion.alto, c = StringBuffer();
      for (final x in [...h.fondos, ...h.cosas]) {
        switch (x) {
          case _Caja():
            c.writeln('${_rgb(x.color)} ${_n(x.x)} ${_n(alto - x.y - x.h)} ${_n(x.w)} ${_n(x.h)} re f');
          case _Foto():
            final i = fotos.indexOf(x.cual);
            if (i >= 0) c.writeln('q ${_n(x.w)} 0 0 ${_n(x.h)} ${_n(x.x)} ${_n(alto - x.y - x.h)} cm /I$i Do Q');
          case _Letras():
            final f = m.fuentes[x.fuente]!, u = _usadas[x.fuente] ??= {};
            final s = StringBuffer();
            for (final r in x.s.runes) {
              final g = f.letra(r);
              u[g] = r;
              s.write(_h(g));
            }
            c.writeln('BT ${_rgb(x.color)} /F${nombres.indexOf(x.fuente)} ${_n(x.tamano)} Tf ${_n(x.x)} ${_n(alto - x.y)} Td <$s> Tj ET');
        }
      }
      final contenido = _reservar(), hoja = _reservar();
      _objeto(contenido, '/Filter/FlateDecode', _apretar(latin1.encode(c.toString())));
      _objeto(hoja, '/Type/Page/Parent $hojas 0 R/MediaBox[0 0 ${_n(h.seccion.ancho)} ${_n(alto)}]/Resources $recursos 0 R/Contents $contenido 0 R');
      paginas.add(hoja);
    }
    final f = StringBuffer(), i = StringBuffer();
    for (final MapEntry(:key, :value) in _usadas.entries) {
      f.write('/F${nombres.indexOf(key)} ${_fuente(key, m.fuentes[key]!, value)} 0 R');
    }
    for (final (n, k) in fotos.indexed) {
      final x = m.imagenes[k]!, o = _reservar();
      _objeto(o, '/Type/XObject/Subtype/Image/Width ${x.ancho}/Height ${x.alto}/BitsPerComponent 8'
          '/ColorSpace/${x.gris ? 'DeviceGray' : 'DeviceRGB'}/Filter/${x.jpeg ? 'DCTDecode' : 'FlateDecode'}', x.datos);
      i.write('/I$n $o 0 R');
    }
    _objeto(recursos, '/Font<<$f>>/XObject<<$i>>');
    _objeto(hojas, '/Type/Pages/Count ${paginas.length}/Kids[${paginas.map((p) => '$p 0 R').join(' ')}]');
    _objeto(catalogo, '/Type/Catalog/Pages $hojas 0 R');
    final x = _b.length;
    _texto('xref\n0 ${_sitios.length + 1}\n0000000000 65535 f \n${_sitios.map((s) => '${'$s'.padLeft(10, '0')} 00000 n \n').join()}'
        'trailer\n<</Size ${_sitios.length + 1}/Root $catalogo 0 R>>\nstartxref\n$x\n%%EOF\n');
    return _b.takeBytes();
  }

  int _fuente(String nombre, Ttf t, Map<int, int> usadas) {
    final archivo = _reservar(), aspecto = _reservar(), letras = _reservar(), mapa = _reservar(), fuente = _reservar();
    final n = 'TAtril+${nombre[0].toUpperCase()}${nombre.substring(1)}', g = usadas.keys.toList()..sort();
    _objeto(archivo, '/Filter/FlateDecode/Length1 ${t.datos.length}', _apretar(t.datos));
    _objeto(aspecto, '/Type/FontDescriptor/FontName/$n/Flags ${nombre.contains('I') ? 68 : 4}/FontBBox[${t.caja.join(' ')}]'
        '/ItalicAngle ${nombre.contains('I') ? -12 : 0}/Ascent ${(t.sube * 1000).round()}/Descent ${(-t.baja * 1000).round()}/CapHeight 700'
        '/StemV ${nombre.contains('B') ? 140 : 80}/FontFile2 $archivo 0 R');
    _objeto(letras, '/Type/Font/Subtype/CIDFontType2/BaseFont/$n/CIDSystemInfo<</Registry(Adobe)/Ordering(Identity)/Supplement 0>>'
        '/FontDescriptor $aspecto 0 R/CIDToGIDMap/Identity/DW 0/W[${[for (final x in g) '$x[${_n(t.ancho(x) * 1000)}]'].join()}]');
    final c = StringBuffer('/CIDInit/ProcSet findresource begin 12 dict begin begincmap/CMapName/A def/CMapType 2 def\n'
        '1 begincodespacerange<0000><FFFF>endcodespacerange\n');
    for (var i = 0; i < g.length; i += 100) {
      final l = g.skip(i).take(100).toList();
      c.write('${l.length} beginbfchar\n${[for (final x in l) '<${_h(x)}><${_h(usadas[x]!)}>\n'].join()}endbfchar\n');
    }
    c.write('endcmap end end');
    _objeto(mapa, '/Filter/FlateDecode', _apretar(latin1.encode(c.toString())));
    _objeto(fuente, '/Type/Font/Subtype/Type0/BaseFont/$n/Encoding/Identity-H/DescendantFonts[$letras 0 R]/ToUnicode $mapa 0 R');
    return fuente;
  }
}
