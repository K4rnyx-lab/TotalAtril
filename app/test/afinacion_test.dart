// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:totalatril/afinacion.dart';

/// Un instrumento inventado: armónicos con la fuerza de [arm], algo de ruido y la fase que caiga.
Float32List suena(double f, int hz, int n, List<double> arm, {double ruido = 0.01, double inarmonia = 0, int semilla = 1}) {
  final r = math.Random(semilla), fases = [for (final _ in arm) r.nextDouble() * 6.28];
  return Float32List.fromList([
    for (var i = 0; i < n; i++)
      () {
        var s = 0.0;
        for (var k = 1; k <= arm.length; k++) {
          final fk = f * k * math.sqrt(1 + inarmonia * k * k);
          if (fk < hz * 0.45) s += arm[k - 1] * math.sin(2 * math.pi * fk * i / hz + fases[k - 1]);
        }
        return 0.1 * s + ruido * (r.nextDouble() * 2 - 1);
      }(),
  ]);
}

double cents(double a, double b) => 1200 * math.log(a / b) / math.ln2;

void main() {
  test('nombres, índices y frecuencias', () {
    const la = NotaMusical(69);
    expect((la.castellano, la.cifrado, la.octava), ('La', 'A', 4));
    expect(la.indice(IndiceAcustico.francoBelga), 3);
    expect(const NotaMusical(36).indice(IndiceAcustico.francoBelga), 1); // Do 2 internacional
    expect(const NotaMusical(35).indice(IndiceAcustico.francoBelga), -1); // no hay octava 0
    expect(const NotaMusical(23).indice(IndiceAcustico.francoBelga), -2);
    expect(const NotaMusical(60).hz(440), closeTo(261.626, 0.001));
    expect(const NotaMusical(69).hz(415), 415);
    expect((const NotaMusical(61).castellano, const NotaMusical(61).otroCastellano), ('Do♯', 'Re♭'));
    final (:nota, cents: c) = notaDe(445, 440);
    expect(nota.midi, 69);
    expect(c, closeTo(19.56, 0.01));
    // Con el La a 445 está justo.
    expect(notaDe(445, 445).cents, closeTo(0, 1e-9));
    // Un La que suena se escribe Si en un instrumento en Si♭.
    expect(NotaMusical(69 + Transpositor.enSib.semitonos).castellano, 'Si');
    expect(NotaMusical(69 + Transpositor.enMib.semitonos).castellano, 'Fa♯');
  });

  const timbres = <String, List<double>>{
    'flauta': [1, 0.35, 0.1],
    'clarinete': [1, 0.03, 0.75, 0.05, 0.5, 0.06, 0.14, 0.05],
    'trompeta': [0.6, 0.8, 1, 0.9, 0.7, 0.5, 0.35, 0.2, 0.1],
    // En los graves la nota casi no está: hay que sacarla de los armónicos.
    'cuerda grave': [0.08, 1, 0.8, 0.9, 0.4, 0.5, 0.3, 0.2, 0.2, 0.1],
  };
  for (final hz in const [44100, 48000]) {
    test('oye todas las notas de viento y de cuerda a $hz', () {
      final o = Oido(hz), reloj = Stopwatch();
      var peor = 0.0, veces = 0;
      final porTimbre = <String, double>{};
      for (final MapEntry(key: n, value: arm) in timbres.entries) {
        final (de, a) = switch (n) { 'cuerda grave' => (28, 64), 'flauta' => (60, 108), 'clarinete' => (50, 94), _ => (52, 84) };
        for (var m = de; m <= a; m++) {
          final f = NotaMusical(m).hz(440) * math.pow(2, ((m * 37) % 90 - 45) / 1200);
          final x = suena(f, hz, o.muestras, arm, inarmonia: n == 'cuerda grave' ? 0.00005 : 0, semilla: m);
          reloj.start();
          final r = o.escuchar(x);
          reloj.stop();
          veces++;
          expect(r, isNotNull, reason: '$n $m');
          final e = cents(r!.hz, f).abs();
          peor = math.max(peor, e);
          porTimbre[n] = math.max(porTimbre[n] ?? 0, e);
          // La inarmonía de una cuerda gruesa sube de verdad la nota unas décimas.
          expect(e, lessThan(n == 'cuerda grave' ? 1 : 0.15), reason: '$n $m: ${r.hz} y es $f');
        }
      }
      printOnFailure('peor $peor');
      // ignore: avoid_print
      print('$hz: $porTimbre peor error ${peor.toStringAsFixed(2)} cents, ${(reloj.elapsedMicroseconds / veces / 1000).toStringAsFixed(1)} ms');
    });
  }

  test('con silencio o ruido no se inventa una nota', () {
    final o = Oido(48000), r = math.Random(3);
    expect(o.escuchar(Float32List(o.muestras)), isNull);
    expect(o.escuchar(Float32List.fromList([for (var i = 0; i < o.muestras; i++) 0.1 * (r.nextDouble() * 2 - 1)])), isNull);
  });

  test('la aguja no salta por una lectura suelta', () {
    final a = Aguja();
    expect(a.poner(440), isNull);
    expect(a.poner(440), 440);
    a.poner(440);
    expect(a.poner(880), closeTo(440, 0.5));
    expect(a.poner(null), closeTo(440, 0.5));
    for (var i = 0; i < 4; i++) {
      a.poner(null);
    }
    expect(a.poner(null), isNull);
  });

  test('decibelios: nivel, ponderación A y media', () {
    Float32List seno(double f, double pico, int n, int hz) =>
        Float32List.fromList([for (var i = 0; i < n; i++) pico * math.sin(2 * math.pi * f * i / hz)]);
    for (final hz in const [44100, 48000]) {
      // Lo que pide Android: 90 dB a 1000 Hz son 2500 de 32768 eficaces.
      final pico = 2500 / 32768 * math.sqrt2;
      final s = Sonometro(hz)..oir(seno(1000, pico, hz * 2, hz));
      expect(s.actual, closeTo(90, 0.2));
      expect(s.medio, closeTo(90, 0.2));
      expect(s.maximo, closeTo(90, 0.3));
      for (final (f, quita) in const [(50.0, -30.2), (100.0, -19.1), (200.0, -10.9), (500.0, -3.2), (2000.0, 1.2), (4000.0, 1.0), (8000.0, -1.1)]) {
        final x = Sonometro(hz)..oir(seno(f, pico, hz * 2, hz));
        expect(x.actual, closeTo(90 + quita, 1.0), reason: '$f Hz');
      }
      // Callado y luego fuerte: el medio queda entre el mínimo y el máximo, también nada más empezar de nuevo.
      final v = Sonometro(hz)..oir(seno(1000, pico / 100, hz, hz));
      for (var i = 0; i < 6; i++) {
        if (i == 2) v.empezar();
        v.oir(seno(1000, i.isEven ? pico : pico / 100, hz ~/ 10, hz));
        expect(v.medio, inInclusiveRange(v.minimo, v.maximo));
      }
      expect((Sonometro(hz)..correccion = 5..oir(seno(1000, pico, hz * 2, hz))).actual, closeTo(95, 0.2));
    }
  });
}
