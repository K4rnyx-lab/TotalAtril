// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'package:flutter/foundation.dart';

/// Cómo se reparten los dos lados. El orden es el de nativo/efectos.h.
enum Canales {
  estereo('Estéreo'),
  cambiados('Cambiados'),
  izquierdo('Solo izquierdo'),
  derecho('Solo derecho'),
  mono('Mono'),
  sinVoz('Quitar la voz');

  const Canales(this.nombre);
  final String nombre;
}

/// Lo que se hace con el sonido del reproductor. Vale para todos los audios; los archivos no cambian.
@immutable
class Efectos {
  const Efectos(
      {this.ecualiza = false,
      this.previo = 0,
      this.bandas = plano,
      this.canales = Canales.estereo,
      this.balance = 0,
      this.ancho = 1,
      this.sala = 0,
      this.compresor = 0,
      this.iguala = false});

  final bool ecualiza, iguala;

  /// En dB. El volumen previo baja todo, para que al subir bandas no se apriete.
  final int previo;
  final List<int> bandas;
  final Canales canales;

  /// El balance, de −1 (izquierda) a 1. El ancho, de 0 (mono) a 2. Lo demás, de 0 a 1.
  final double balance, ancho, sala, compresor;

  static const plano = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0], maxDb = 20;
  static const frecuencias = ['60', '170', '310', '600', '1k', '3k', '6k', '12k', '14k', '16k'];

  /// Los de VLC, redondeados a decibelios enteros.
  static const preparados = <(String, int, List<int>)>[
    ('Plano', 0, plano),
    ('Clásica', 0, [0, 0, 0, 0, 0, 0, -7, -7, -7, -10]),
    ('Club', -6, [0, 0, 8, 6, 6, 6, 3, 0, 0, 0]),
    ('Baile', -7, [10, 7, 2, 0, 0, -6, -7, -7, 0, 0]),
    ('Graves', -7, [-8, 10, 10, 6, 2, -4, -8, -10, -11, -11]),
    ('Graves y agudos', -8, [7, 6, 0, -7, -5, 2, 8, 11, 12, 12]),
    ('Agudos', -9, [-10, -10, -10, -4, 2, 11, 16, 16, 16, 17]),
    ('Auriculares', -8, [5, 11, 6, -3, -2, 2, 5, 10, 13, 14]),
    ('Sala grande', -7, [10, 10, 6, 6, 0, -5, -5, -5, 0, 0]),
    ('En directo', -5, [-5, 0, 4, 6, 6, 6, 4, 2, 2, 2]),
    ('Fiesta', -6, [7, 7, 0, 0, 0, 0, 0, 0, 7, 7]),
    ('Pop', -6, [-2, 5, 7, 8, 6, 0, -2, -2, -2, -2]),
    ('Reggae', -4, [0, 0, 0, -6, 0, 6, 6, 0, 0, 0]),
    ('Rock', -7, [8, 5, -6, -8, -3, 4, 9, 11, 11, 11]),
    ('Ska', -6, [-2, -5, -4, 0, 4, 6, 9, 10, 11, 10]),
    ('Suave', -7, [5, 2, 0, -2, 0, 4, 8, 10, 11, 12]),
    ('Rock suave', -5, [4, 4, 2, 0, -4, -6, -3, 0, 2, 9]),
    ('Tecno', -7, [8, 6, 0, -6, -5, 0, 8, 10, 10, 9]),
  ];

  /// El preparado que está puesto, o null si se ha tocado algo.
  String? get preparado => preparados.where((p) => p.$2 == previo && listEquals(p.$3, bandas)).firstOrNull?.$1;

  bool get otros => canales != Canales.estereo || balance != 0 || ancho != 1 || sala != 0 || compresor != 0;
  bool get hay => ecualiza || otros || iguala;

  Efectos con({bool? ecualiza, int? previo, List<int>? bandas, Canales? canales, double? balance, double? ancho, double? sala, double? compresor, bool? iguala}) {
    double cien(double v, double de, double a) => (v.clamp(de, a) * 100).round() / 100;
    return Efectos(
      ecualiza: ecualiza ?? this.ecualiza,
      previo: (previo ?? this.previo).clamp(-maxDb, maxDb),
      bandas: bandas == null ? this.bandas : List.unmodifiable([for (final b in bandas) b.clamp(-maxDb, maxDb)]),
      canales: canales ?? this.canales,
      balance: cien(balance ?? this.balance, -1, 1),
      ancho: cien(ancho ?? this.ancho, 0, 2),
      sala: cien(sala ?? this.sala, 0, 1),
      compresor: cien(compresor ?? this.compresor, 0, 1),
      iguala: iguala ?? this.iguala,
    );
  }

  Efectos banda(int i, int db) => con(ecualiza: true, bandas: [...bandas]..[i] = db);

  /// Como lo espera nativo/efectos.h.
  List<double> get numeros =>
      [ecualiza ? 1 : 0, previo.toDouble(), for (final b in bandas) b.toDouble(), canales.index.toDouble(), balance, ancho, sala, compresor, iguala ? 1 : 0];

  Map<String, Object> get json => {
        'ecualiza': ecualiza,
        'previo': previo,
        'bandas': bandas,
        'canales': canales.name,
        'balance': balance,
        'ancho': ancho,
        'sala': sala,
        'compresor': compresor,
        'iguala': iguala,
      };
  static Efectos leer(Object? j) {
    if (j is! Map) return const Efectos();
    double? n(String k) => switch (j[k]) { final num x when x.isFinite => x.toDouble(), _ => null };
    final b = j['bandas'];
    return const Efectos().con(
      ecualiza: j['ecualiza'] == true,
      previo: n('previo')?.round(),
      bandas: b is List && b.length == plano.length && b.every((x) => x is int) ? b.cast<int>() : null,
      canales: Canales.values.asNameMap()[j['canales']],
      balance: n('balance'),
      ancho: n('ancho'),
      sala: n('sala'),
      compresor: n('compresor'),
      iguala: j['iguala'] == true,
    );
  }

  @override
  bool operator ==(Object other) => other is Efectos && listEquals(other.numeros, numeros);
  @override
  int get hashCode => Object.hashAll(numeros);
}

/// Un punto de un audio al que se quiere volver.
@immutable
class Marcador {
  const Marcador(this.en, this.nombre);
  final Duration en;
  final String nombre;

  List<Object> get json => [en.inMilliseconds, nombre];
  static Marcador? leer(Object? j) => j is List && j.length == 2 && j[0] is int && (j[0] as int) >= 0 && j[1] is String ? Marcador(Duration(milliseconds: j[0] as int), j[1] as String) : null;
}
