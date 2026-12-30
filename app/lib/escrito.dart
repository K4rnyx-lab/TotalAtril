// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:typed_data';

/// Un escrito (Word o texto) ya leído: lo que hace falta para hacer sus hojas. Las medidas, en puntos.

/// Las fuentes incluidas, y a cuál se parece la que pide el documento. Las de Word más corrientes tienen los mismos anchos
/// que las suyas: los acordes puestos con espacios no se mueven de su sílaba.
String fuenteParecida(String? n) {
  final s = (n ?? '').toLowerCase();
  bool es(List<String> l) => l.any(s.contains);
  if (es(['courier', 'consol', 'mono', 'typewriter', 'cousine'])) return 'maquina';
  if (es(['comic', 'chalk', 'kristen'])) return 'infantil';
  if (es(['script', 'hand', 'caveat', 'print', 'brush', 'pristina'])) return 'mano';
  if (es(['narrow', 'condensed'])) return 'estrecha';
  if (es(['arial', 'helvet', 'liberation sans', 'arimo', 'verdana', 'tahoma', 'sans-serif', 'trebuchet', 'franklin'])) return 'arial';
  if (es(['roboto'])) return 'normal';
  if (es(['times', 'georgia', 'cambria', 'garamond', 'bookman', 'palatino', 'liberation serif', 'tinos', 'book antiqua', 'century', 'baskerville', 'goudy'])) {
    return 'clasica';
  }
  return 'calibri';
}

class Estilo {
  const Estilo(
      {this.fuente = 'calibri', this.tamano = 11, this.negrita = false, this.cursiva = false, this.subrayado = false, this.tachado = false,
      this.color = 0, this.fondo, this.sube = 0});
  final String fuente;
  final double tamano;
  final bool negrita, cursiva, subrayado, tachado;

  /// 0xRRGGBB.
  final int color;
  final int? fondo;

  /// 1: superíndice; -1: subíndice.
  final int sube;

  double get cuerpo => sube == 0 ? tamano : tamano * 0.65;
  String get archivo => '$fuente-${negrita ? 'B' : ''}${cursiva && fuente != 'mano' ? 'I' : ''}${!negrita && (!cursiva || fuente == 'mano') ? 'R' : ''}';
}

sealed class Pieza {
  const Pieza();
}

class Texto extends Pieza {
  const Texto(this.s, this.estilo);
  final String s;
  final Estilo estilo;
}

class Tabulador extends Pieza {
  const Tabulador(this.estilo);
  final Estilo estilo;
}

class NumeroPagina extends Pieza {
  const NumeroPagina(this.estilo);
  final Estilo estilo;
}

enum TipoSalto { linea, columna, pagina }

class Salto extends Pieza {
  const Salto(this.tipo);
  final TipoSalto tipo;
}

class ImagenEscrita extends Pieza {
  const ImagenEscrita(this.archivo, this.ancho, this.alto);

  /// La clave de [Escrito.imagenes].
  final String archivo;
  final double ancho, alto;
}

enum Alineacion { izquierda, centro, derecha, justificado }

/// Dónde para un tabulador.
typedef Parada = (double x, Alineacion a);

class Formato {
  const Formato(
      {this.alineacion = Alineacion.izquierda, this.izquierda = 0, this.derecha = 0, this.primera = 0, this.antes = 0, this.despues = 0,
      this.interlineado = 1, this.exacto = 0, this.minimo = 0, this.paradas = const [], this.saltoAntes = false, this.conSiguiente = false, this.sinSueltos = true,
      this.juntoAIguales = false, this.estilo = ''});
  final Alineacion alineacion;

  /// [primera]: lo que se mete la primera línea; negativo, lo que sobresale.
  final double izquierda, derecha, primera, antes, despues;

  /// Veces la altura normal; si [exacto] o [minimo] no son 0, mandan ellos.
  final double interlineado, exacto, minimo;
  final List<Parada> paradas;
  final bool saltoAntes, conSiguiente, juntoAIguales, sinSueltos;
  final String estilo;
}

sealed class Bloque {
  const Bloque();
}

class Parrafo extends Bloque {
  const Parrafo(this.piezas, {this.formato = const Formato(), this.base = const Estilo(), this.vineta});
  final List<Pieza> piezas;
  final Formato formato;

  /// Para saber lo alto que es si está vacío.
  final Estilo base;
  final Texto? vineta;

  String get texto => [
        if (vineta != null) '${vineta!.s} ',
        for (final p in piezas)
          switch (p) { Texto(:final s) => s, Tabulador() => '\t', Salto() => '\n', _ => '' },
      ].join();
}

class Celda {
  const Celda(this.ancho, this.bloques, {this.fondo, this.borde = false});
  final double ancho;
  final List<Bloque> bloques;
  final int? fondo;
  final bool borde;
}

class Tabla extends Bloque {
  const Tabla(this.filas, {this.x = 0, this.margen = 5.4});
  final List<List<Celda>> filas;
  final double x, margen;
}

class Seccion {
  Seccion(
      {this.ancho = 595.3, this.alto = 841.9, this.izquierda = 72, this.derecha = 72, this.arriba = 72, this.abajo = 72, this.cabecera = 36,
      this.pie = 36, this.columnas = 1, this.espacio = 36, this.seguida = false, this.arribaTodas = const [], this.abajoTodas = const [],
      this.arribaPrimera, this.abajoPrimera});
  double ancho, alto, izquierda, derecha, arriba, abajo, cabecera, pie, espacio;
  int columnas;

  /// Empieza en la misma hoja que la anterior.
  bool seguida;
  List<Bloque> bloques = [];

  /// Lo que va arriba y abajo de todas las hojas, y lo de la primera si es distinto.
  List<Bloque> arribaTodas, abajoTodas;
  List<Bloque>? arribaPrimera, abajoPrimera;
}

class Escrito {
  Escrito(this.secciones, {this.imagenes = const {}, this.tabulador = 35.4});
  final List<Seccion> secciones;
  final Map<String, Uint8List> imagenes;
  final double tabulador;

  /// Los archivos de fuente que usa.
  Set<String> get fuentes {
    final r = <String>{};
    void de(List<Bloque> l) {
      for (final x in l) {
        switch (x) {
          case Parrafo():
            r.add(x.base.archivo);
            if (x.vineta case final v?) r.add(v.estilo.archivo);
            for (final p in x.piezas) {
              if (p case Texto(:final estilo) || NumeroPagina(:final estilo)) r.add(estilo.archivo);
            }
          case Tabla(:final filas):
            for (final c in filas.expand((f) => f)) {
              de(c.bloques);
            }
        }
      }
    }

    for (final s in secciones) {
      [s.bloques, s.arribaTodas, s.abajoTodas, ?s.arribaPrimera, ?s.abajoPrimera].forEach(de);
    }
    return r;
  }

  /// Todo seguido, para buscar.
  String get texto {
    final b = StringBuffer();
    void de(List<Bloque> l) {
      for (final x in l) {
        switch (x) {
          case Parrafo():
            b.writeln(x.texto);
          case Tabla(:final filas):
            for (final f in filas) {
              for (final c in f) {
                de(c.bloques);
              }
            }
        }
      }
    }

    for (final s in secciones) {
      de(s.arribaTodas);
      de(s.bloques);
    }
    return b.toString();
  }
}
