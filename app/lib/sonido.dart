// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

import 'grabacion.dart' show Microfono, MotorGrabar;

/// El altavoz y el micrófono. El motor está en nativo/sonido.cpp; las pruebas usan uno de mentira.
abstract class Sonido {
  static Sonido actual = _SonidoNativo();

  /// Lanza una excepción si no hay altavoz.
  void metronomo({required bool si, required double bpm, required List<int> acentos, int partes = 1, int timbre = 0, double volumen = 1});

  /// Para estudiar: compases de entrada al empezar, y cuántos suenan y se callan por turno.
  void estudio({required int entrada, required int suenan, required int callan});

  /// El golpe que se oye ahora: cuántos van, tiempo, parte y tramo (0 normal, 1 de entrada, 2 callado). null si no hay.
  (int, int, int, int)? golpe();

  /// [fuerza]: de 1 a 3. false si el aparato no tiene vibrador.
  Future<bool> vibrar(int fuerza);
  void nota({required bool si, required double hz, int timbre = 1, double volumen = 0.6});

  /// Pide permiso si hace falta y empieza a escuchar. Devuelve las muestras por segundo, o null si no se da permiso.
  /// [microfono]: el de [microfonos], o -1 para el que elija el sistema.
  Future<int?> escuchar([int microfono = -1]);

  /// Los que hay enchufados. Vacía si el sistema no deja elegir (antes de Android 8.1).
  Future<List<Microfono>> microfonos();
  void noEscuchar();

  /// Cuántas muestras se han oído desde el principio, y las últimas [n].
  (int, Float32List) oido(int n);
}

class _SonidoNativo extends Sonido {
  static const _canal = MethodChannel('totalatril/archivos');
  late final DynamicLibrary _lib =
      DynamicLibrary.open(Platform.environment['SONIDO_LIB'] ?? (Platform.isWindows ? 'atril_sonido.dll' : 'libatril_sonido.so'));

  late final _encender = _lib.lookupFunction<Int32 Function(), int Function()>('atril_encender');
  late final _apagar = _lib.lookupFunction<Void Function(), void Function()>('atril_apagar');
  late final _metronomo = _lib.lookupFunction<Void Function(Int32, Float, Int32, Pointer<Uint8>, Int32, Int32, Float),
      void Function(int, double, int, Pointer<Uint8>, int, int, double)>('atril_metronomo');
  late final _estudio = _lib.lookupFunction<Void Function(Int32, Int32, Int32), void Function(int, int, int)>('atril_estudio');
  late final _golpe = _lib.lookupFunction<Int64 Function(), int Function()>('atril_golpe', isLeaf: true);
  late final _nota = _lib.lookupFunction<Void Function(Int32, Float, Int32, Float), void Function(int, double, int, double)>('atril_nota');
  late final _escuchar = _lib.lookupFunction<Int32 Function(Int32), int Function(int)>('atril_escuchar');
  late final _noEscuchar = _lib.lookupFunction<Void Function(), void Function()>('atril_no_escuchar');
  late final _oido = _lib.lookupFunction<Int64 Function(Pointer<Float>, Int32), int Function(Pointer<Float>, int)>('atril_oido');

  final _acentos = malloc<Uint8>(16);
  final _muestras = malloc<Float>(32768);
  bool _hayMetro = false, _hayNota = false;
  Timer? _espera;

  void _preparar(bool suena) {
    _espera?.cancel();
    if (suena) {
      final e = _encender();
      if (e != 0) throw FormatException('El altavoz no responde (error $e).');
    } else if (!_hayMetro && !_hayNota) {
      // Se deja acabar el último golpe y se apaga, para no gastar batería.
      _espera = Timer(const Duration(milliseconds: 1200), _apagar.call);
    }
  }

  @override
  void metronomo({required bool si, required double bpm, required List<int> acentos, int partes = 1, int timbre = 0, double volumen = 1}) {
    if (!si && !_hayMetro) return;
    _hayMetro = si;
    final n = acentos.length.clamp(1, 16);
    for (var i = 0; i < n; i++) {
      _acentos[i] = acentos[i];
    }
    _metronomo(si ? 1 : 0, bpm, n, _acentos, partes, timbre, volumen);
    _preparar(si);
  }

  @override
  void estudio({required int entrada, required int suenan, required int callan}) => _estudio(entrada, suenan, callan);

  @override
  Future<bool> vibrar(int fuerza) async =>
      Platform.isAndroid && await _canal.invokeMethod<bool>('vibrar', {'fuerza': fuerza}) == true;

  @override
  (int, int, int, int)? golpe() {
    if (!_hayMetro) return null;
    final g = _golpe();
    return g < 0 ? null : (g ~/ 100000, g % 10000 ~/ 100, g % 100, g % 100000 ~/ 10000);
  }

  @override
  void nota({required bool si, required double hz, int timbre = 1, double volumen = 0.6}) {
    if (!si && !_hayNota) return;
    _hayNota = si;
    _nota(si ? 1 : 0, hz, timbre, volumen);
    _preparar(si);
  }

  @override
  Future<List<Microfono>> microfonos() => MotorGrabar.actual.microfonos();

  @override
  Future<int?> escuchar([int microfono = -1]) async {
    if (Platform.isAndroid && await _canal.invokeMethod<bool>('microfono') != true) return null;
    final hz = _escuchar(microfono);
    if (hz <= 0) throw FormatException('El micrófono no responde (error ${-hz}).');
    return hz;
  }

  @override
  void noEscuchar() => _noEscuchar();

  @override
  (int, Float32List) oido(int n) {
    final van = _oido(_muestras, n);
    return (van, Float32List.fromList(_muestras.asTypedList(n)));
  }
}
