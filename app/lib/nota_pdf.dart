// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'apuntes.dart';
import 'documento.dart';
import 'escrito.dart';
import 'hojas.dart';
import 'imagen_pdf.dart';
import 'letras.dart' show imagenParaPdf;
import 'maqueta.dart';
import 'notas_pdf.dart';
import 'tinta.dart';
import 'trazos.dart';

/// Una nota entera en hojas DIN A4: lo escrito con el teclado, las fotos y, detrás, las hojas a mano. Devuelve la ruta,
/// dentro de [tmp].
Future<String> notaAPdf(Apunte a, Apuntes n, Directory tmp) async {
  final b = await hojasDeNota(a, n, tmp);
  final suyas = [for (final f in a.fotos) if (a.puestas[f] case final p?) (f, p)];
  // Una foto que no se puede leer no impide lo demás.
  final sueltas = <String>[], puestas = <FotoPuesta>[];
  for (final (i, (f, p)) in suyas.indexed) {
    final r = '${tmp.path}${Platform.pathSeparator}foto$i.pdf';
    try {
      await imagenesAPdf([n.rutaFoto(f)], r);
      sueltas.add(r);
      puestas.add(p);
    } catch (e) {
      debugPrint('No se ha podido poner la foto: $e');
    }
  }
  if (sueltas.isEmpty) return b.ruta;
  final junto = '${tmp.path}${Platform.pathSeparator}junto.pdf', r = '${tmp.path}${Platform.pathSeparator}colocada.pdf';
  await unirPdf(b.ruta, sueltas, junto, const []);
  final d = await Documento.abrir([junto]);
  final List<Cara> caras;
  try {
    Puesta foto(int i, Size hoja) {
      final s = d.tamano(b.hojas + i), e = puestas[i].en;
      final en = Rect.fromLTWH(e.left * hoja.width, e.top * hoja.height, e.width * hoja.width, e.height * hoja.height);
      return Puesta(b.hojas + i, en, en.width / s.width, alto: en.height / s.height);
    }

    caras = [
      for (var h = 0; h < b.hojas; h++)
        () {
          final z = d.tamano(h);
          List<Puesta> las(bool delante) => [for (final (i, p) in puestas.indexed) if (b.hojaDe(p) == h && p.delante == delante) foto(i, z)];
          return Cara(z, [...las(false), Puesta(h, Offset.zero & z, 1), ...las(true)]);
        }(),
    ];
  } finally {
    d.cerrar();
  }
  await componerHojas(junto, r, caras);
  return r;
}

/// Las hojas de una nota sin las fotos colocadas: primero las del texto y luego las escritas a mano.
class HojasNota {
  const HojasNota(this.ruta, this.texto, this.mano);
  final String ruta;
  final int texto, mano;
  int get hojas => texto + mano;

  /// En cuál cae. Si la suya ya no está, en la última que quede.
  int hojaDe(FotoPuesta p) => p.mano && mano > 0 || texto == 0 ? texto + math.min(p.hoja, mano - 1) : math.min(p.hoja, texto - 1);
}

Future<HojasNota> hojasDeNota(Apunte a, Apuntes n, Directory tmp) async {
  String ruta(String x) => '${tmp.path}${Platform.pathSeparator}$x.pdf';
  final partes = <String>[];
  var texto = 0, mano = 0;
  final enMano = [for (final f in a.fotos) if (a.puestas[f] case final p? when p.mano) p.hoja + 1].fold(0, math.max);
  if (!a.sinTexto || a.fotos.any((f) => !a.puestas.containsKey(f))) {
    final (e, imagenes) = await _escrito(a, n);
    final fuentes = {
      for (final f in {...e.fuentes, 'simbolos-R'}) f: Uint8List.sublistView(await rootBundle.load('assets/fuentes/$f.ttf')),
    };
    final r = ruta('texto');
    await Isolate.run(() => File(r).writeAsBytesSync(escritoAPdf(e, fuentes, imagenes)));
    partes.add(r);
    final d = await Documento.abrir([r]);
    texto = d.paginas;
    d.cerrar();
  }
  if (a.tinta.isNotEmpty || enMano > 0 || partes.isEmpty) {
    final r = ruta('mano');
    mano = math.max(enMano, hojasTinta(a.papel, a.tinta));
    await File(r).writeAsBytes(tintaAPdf(a.papel, a.tinta, mano));
    partes.add(r);
  }
  if (partes.length == 1) return HojasNota(partes.single, texto, mano);
  final r = ruta('nota');
  await unirPdf(partes.first, partes.sublist(1), r, const []);
  return HojasNota(r, texto, mano);
}

Future<(Escrito, Map<String, ImagenLista>)> _escrito(Apunte a, Apuntes n) async {
  const base = Estilo(tamano: 12), nada = Formato(despues: 6);
  final s = Seccion(izquierda: 56, derecha: 56, arriba: 56, abajo: 56), ancho = s.ancho - 112;
  if (a.titulo.trim().isNotEmpty) {
    const e = Estilo(tamano: 20, negrita: true);
    s.bloques.add(Parrafo([Texto(a.titulo.trim(), e)], base: e, formato: const Formato(despues: 12, conSiguiente: true)));
  }
  if (a.texto.trim().isNotEmpty) {
    for (final x in a.texto.trimRight().split('\n')) {
      s.bloques.add(Parrafo([if (x.isNotEmpty) Texto(x, base)], base: base, formato: nada));
    }
  }
  for (final p in a.lista ?? const <Punto>[]) {
    if (p.texto.trim().isEmpty) continue;
    s.bloques.add(Parrafo([Texto(p.texto.trim(), Estilo(tamano: 12, tachado: p.hecho, color: p.hecho ? 0x666666 : 0))],
        base: base, formato: const Formato(izquierda: 22, primera: -22, despues: 6), vineta: Texto(p.hecho ? '☑' : '☐', base)));
  }
  final imagenes = <String, ImagenLista>{};
  for (final f in a.fotos.where((f) => !a.puestas.containsKey(f))) {
    try {
      final i = imagenes[f] = await imagenParaPdf(await File(n.rutaFoto(f)).readAsBytes());
      final e = math.min(ancho / i.ancho, 330 / i.alto);
      s.bloques.add(Parrafo([ImagenEscrita(f, i.ancho * e, i.alto * e)], base: base, formato: const Formato(alineacion: Alineacion.centro, antes: 8, despues: 8)));
    } catch (_) {
      s.bloques.add(const Parrafo([Texto('(Una foto que no se puede leer)', base)], base: base, formato: nada));
    }
  }
  return (Escrito([s]), imagenes);
}

/// Las hojas a mano, con sus líneas de verdad: se imprimen nítidas a cualquier tamaño.
Uint8List tintaAPdf(PapelMano papel, List<Trazo> l, [int? cuantas]) {
  final w = papel.tumbada ? 841.89 : 595.276, h = papel.tumbada ? 595.276 : 841.89, e = w / papel.ancho;
  String n(double v) => v.toStringAsFixed(2);
  String color(Color c) => '${n(c.r)} ${n(c.g)} ${n(c.b)} RG';
  final hojas = <String>[];
  for (var k = 0; k < (cuantas ?? hojasTinta(papel, l)); k++) {
    final y0 = k * papel.alto, b = StringBuffer('1 J 1 j ${n(e)} 0 0 ${n(-e)} 0 ${n(h)} cm\n');
    String p(Offset o) => '${n(o.dx)} ${n(o.dy - y0)}';
    b.writeln('${color(papel.tipo.color)} 1 w');
    for (final (x, y) in lineasPapel(papel)) {
      b.writeln('${n(x.dx)} ${n(x.dy)} m ${n(y.dx)} ${n(y.dy)} l S');
    }
    for (final t in l) {
      final r = t.limites.inflate(t.grosor);
      if (r.bottom < y0 || r.top > y0 + papel.alto) continue;
      final q = t.puntos.length == 1 ? [t.puntos.first, t.puntos.first + const Offset(0.01, 0)] : t.puntos;
      final pr = t.puntos.length == 1 ? [t.presiones.first, t.presiones.first] : t.presiones;
      b.writeln('${t.marcador ? '/M gs' : '/N gs'} ${color(t.color)}');
      if (t.marcador || t.grosorFijo) {
        b.writeln('${n(t.grosor * (t.marcador ? 1 : Trazo.factor(pr.first)))} w ${p(q.first)} m');
        // Por los puntos medios, como en la pantalla.
        var de = q.first;
        for (var i = 1; i < q.length - 1; i++) {
          final m = (q[i] + q[i + 1]) / 2;
          b.writeln('${p(de + (q[i] - de) * (2 / 3))} ${p(m + (q[i] - m) * (2 / 3))} ${p(m)} c');
          de = m;
        }
        b.writeln('${p(q.last)} l S');
      } else {
        for (var i = 1; i < q.length; i++) {
          b.writeln('${n(t.grosor * Trazo.factor((pr[i] + pr[i - 1]) / 2))} w ${p(q[i - 1])} m ${p(q[i])} l S');
        }
      }
    }
    hojas.add(b.toString());
  }
  final f = BytesBuilder(), pos = <int>[];
  void objeto(String cabeza, [List<int>? datos]) {
    pos.add(f.length);
    f.add(latin1.encode('${pos.length} 0 obj\n$cabeza'));
    if (datos != null) {
      f
        ..add(latin1.encode('\nstream\n'))
        ..add(datos)
        ..add(latin1.encode('\nendstream'));
    }
    f.add(latin1.encode('\nendobj\n'));
  }

  f.add(latin1.encode('%PDF-1.5\n'));
  objeto('<</Type/Catalog/Pages 2 0 R>>');
  objeto('<</Type/Pages/Count ${hojas.length}/Kids[${[for (var i = 0; i < hojas.length; i++) '${3 + i * 2} 0 R'].join(' ')}]>>');
  for (final (i, x) in hojas.indexed) {
    objeto('<</Type/Page/Parent 2 0 R/MediaBox[0 0 $w $h]/Contents ${4 + i * 2} 0 R'
        '/Resources<</ExtGState<</M<</BM/Multiply/CA 0.6>>/N<</BM/Normal/CA 1>>>>>>>>');
    final d = zlib.encode(latin1.encode(x));
    objeto('<</Length ${d.length}/Filter/FlateDecode>>', d);
  }
  final xref = f.length;
  f.add(latin1.encode('xref\n0 ${pos.length + 1}\n0000000000 65535 f \n${[for (final p in pos) '${'$p'.padLeft(10, '0')} 00000 n \n'].join()}'
      'trailer\n<</Size ${pos.length + 1}/Root 1 0 R>>\nstartxref\n$xref\n%%EOF\n'));
  return f.takeBytes();
}
