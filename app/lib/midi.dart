// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'ajustes.dart';
import 'grabacion.dart' show Dejado;
import 'tocar.dart';

/// Una parte de un MIDI: lo que toca un instrumento.
class ParteMidi {
  const ParteMidi(this.nombre, this.programa, {this.percusion = false, this.notas = 0});
  final String nombre;
  final int programa, notas;
  final bool percusion;

  String get instrumento => percusion ? 'Percusión' : instrumentosMidi[programa.clamp(0, 127)];

  /// El nombre que le puso quien lo escribió o, si no lo lleva, el instrumento.
  String get titulo => nombre.isEmpty ? instrumento : nombre;

  /// De los renglones que da el motor. Dos con el mismo nombre se numeran.
  static List<ParteMidi> leer(Uint8List bytes) {
    String texto(List<int> b) {
      try {
        return utf8.decode(b);
      } on FormatException {
        // Los programas antiguos de Windows.
        return latin1.decode(b);
      }
    }

    final l = <ParteMidi>[];
    var desde = 0;
    for (var i = 0; i < bytes.length; i++) {
      if (bytes[i] != 10) continue;
      final c = texto(bytes.sublist(desde, i)).split('\t');
      desde = i + 1;
      if (c.length < 5) continue;
      l.add(ParteMidi(c.sublist(4).join(' ').trim(), int.tryParse(c[0]) ?? 0, percusion: c[1] == '1', notas: int.tryParse(c[3]) ?? 0));
    }
    final cuantas = <String, int>{}, va = <String, int>{};
    for (final p in l) {
      cuantas.update(p.titulo, (n) => n + 1, ifAbsent: () => 1);
    }
    return [
      for (final p in l)
        if (cuantas[p.titulo]! > 1)
          ParteMidi('${p.titulo} (${va.update(p.titulo, (n) => n + 1, ifAbsent: () => 1)})', p.programa, percusion: p.percusion, notas: p.notas)
        else
          p,
    ];
  }
}

// ---- Los bancos de sonidos --------------------------------------------------

/// Los sonidos con que se tocan los MIDI.
enum BancoSonidos {
  dentro('Normal', 'FluidR3 Mono. Viene con TotalAtril.', 'FluidR3Mono_GM.sf3', 23614353),
  muse('MuseScore', 'MuseScore General, el de ese programa.', 'MuseScore_General.sf3', 39900972,
      url: 'https://ftp.osuosl.org/pub/musescore/soundfont/MuseScore_General/MuseScore_General.sf3'),
  completo('Completo', 'FluidR3 GM, en estéreo.', 'FluidR3_GM.sf2', 148398306,
      url: 'https://github.com/pianobooster/fluid-soundfont/releases/download/v3.1/FluidR3_GM.sf2'),
  propio('Uno tuyo', 'Un archivo SF2 o SF3.', 'propio.sf', 0);

  const BancoSonidos(this.nombre, this.que, this.archivo, this.tamano, {this.url});
  final String nombre, que, archivo;
  final int tamano;
  final String? url;
}

/// Dónde están, y traerlos o quitarlos. Nada se descarga sin que se pida.
class Bancos extends ChangeNotifier {
  Bancos(this.ajustes, this._datos);
  final Ajustes ajustes;
  final Directory? _datos;

  /// Lo que lleva la descarga, de 0 a 1; null, no hay ninguna.
  double? baja;
  bool _dejar = false;

  Directory get _dir => Directory('${(_datos ?? Directory.systemTemp).path}${Platform.pathSeparator}bancos');
  File archivo(BancoSonidos b) => File('${_dir.path}${Platform.pathSeparator}${b.archivo}');
  bool hay(BancoSonidos b) => b == BancoSonidos.dentro || archivo(b).existsSync();

  /// El que se va a usar: si el elegido ya no está, el de dentro.
  BancoSonidos get usado => hay(ajustes.bancoMidi) ? ajustes.bancoMidi : BancoSonidos.dentro;

  /// Lo deja puesto antes de abrir un MIDI.
  Future<void> poner() async {
    final f = archivo(usado);
    if (usado == BancoSonidos.dentro && (!f.existsSync() || f.lengthSync() != usado.tamano)) {
      // La primera vez se saca de la aplicación: el motor necesita un archivo.
      await _dir.create(recursive: true);
      final d = await rootBundle.load('assets/sonidos/${usado.archivo}'), p = File('${f.path}.parte');
      await p.writeAsBytes(d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes), flush: true);
      await p.rename(f.path);
      rootBundle.evict('assets/sonidos/${usado.archivo}');
    }
    MotorTocar.actual.banco(f.path, ajustes.salaMidi);
  }

  /// Lanza [Dejado] si se cancela. A medias no queda nada.
  Future<void> bajar(BancoSonidos b) async {
    if (baja != null) return;
    _dejar = false;
    baja = 0;
    notifyListeners();
    await _dir.create(recursive: true);
    final p = File('${archivo(b).path}.parte'), http = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final r = await (await http.getUrl(Uri.parse(b.url!))).close();
      if (r.statusCode != 200) throw HttpException('El servidor contesta ${r.statusCode}.');
      final s = p.openWrite();
      var n = 0;
      try {
        await for (final x in r.timeout(const Duration(seconds: 30))) {
          if (_dejar) throw Dejado();
          s.add(x);
          n += x.length;
          final ahora = (n / b.tamano).clamp(0.0, 1.0);
          if (ahora - baja! < 0.005) continue;
          baja = ahora;
          notifyListeners();
          // Que el disco no se quede atrás: si no, todo se acumula en la memoria.
          await s.flush();
        }
      } finally {
        await s.close();
      }
      if (n != b.tamano) throw const FormatException('La descarga no ha llegado entera.');
      await p.rename(archivo(b).path);
    } finally {
      http.close(force: true);
      if (p.existsSync()) p.deleteSync();
      baja = null;
      notifyListeners();
    }
  }

  void dejar() => _dejar = true;

  /// [ruta]: una copia que se puede leer. El archivo de quien lo elige no se toca.
  Future<void> traer(String ruta) async {
    final f = File(ruta), c = await f.open();
    final List<int> b;
    try {
      b = await c.read(12);
    } finally {
      await c.close();
    }
    if (b.length < 12 || ascii.decode(b.sublist(0, 4), allowInvalid: true) != 'RIFF' || ascii.decode(b.sublist(8), allowInvalid: true) != 'sfbk') {
      throw const FormatException('Ese archivo no es un banco de sonidos SF2 ni SF3.');
    }
    await _dir.create(recursive: true);
    final p = await f.copy('${archivo(BancoSonidos.propio).path}.parte');
    await p.rename(archivo(BancoSonidos.propio).path);
    notifyListeners();
  }

  Future<void> quitar(BancoSonidos b) async {
    if (b == BancoSonidos.dentro) return;
    if (ajustes.bancoMidi == b) ajustes.bancoMidi = BancoSonidos.dentro;
    if (archivo(b).existsSync()) await archivo(b).delete();
    notifyListeners();
  }
}

/// Los 128 instrumentos de la norma General MIDI, en su orden.
const instrumentosMidi = [
  'Piano de cola', 'Piano brillante', 'Piano eléctrico de cola', 'Piano de salón', 'Piano eléctrico 1', 'Piano eléctrico 2', 'Clavecín', 'Clavinet', //
  'Celesta', 'Glockenspiel', 'Caja de música', 'Vibráfono', 'Marimba', 'Xilófono', 'Campanas tubulares', 'Salterio', //
  'Órgano Hammond', 'Órgano percusivo', 'Órgano de rock', 'Órgano de tubos', 'Armonio', 'Acordeón', 'Armónica', 'Bandoneón', //
  'Guitarra clásica', 'Guitarra acústica', 'Guitarra de jazz', 'Guitarra eléctrica limpia', 'Guitarra apagada', 'Guitarra saturada', 'Guitarra distorsionada', 'Armónicos de guitarra', //
  'Contrabajo pizzicato', 'Bajo con dedos', 'Bajo con púa', 'Bajo sin trastes', 'Bajo slap 1', 'Bajo slap 2', 'Bajo sintetizado 1', 'Bajo sintetizado 2', //
  'Violín', 'Viola', 'Violonchelo', 'Contrabajo', 'Cuerdas en trémolo', 'Cuerdas en pizzicato', 'Arpa', 'Timbales', //
  'Orquesta de cuerda 1', 'Orquesta de cuerda 2', 'Cuerdas sintetizadas 1', 'Cuerdas sintetizadas 2', 'Coro «aah»', 'Voces «ooh»', 'Voz sintetizada', 'Golpe de orquesta', //
  'Trompeta', 'Trombón', 'Tuba', 'Trompeta con sordina', 'Trompa', 'Metales', 'Metales sintetizados 1', 'Metales sintetizados 2', //
  'Saxofón soprano', 'Saxofón alto', 'Saxofón tenor', 'Saxofón barítono', 'Oboe', 'Corno inglés', 'Fagot', 'Clarinete', //
  'Flautín', 'Flauta', 'Flauta dulce', 'Flauta de pan', 'Botella soplada', 'Shakuhachi', 'Silbido', 'Ocarina', //
  'Solo: onda cuadrada', 'Solo: diente de sierra', 'Solo: calíope', 'Solo: chiff', 'Solo: charango', 'Solo: voz', 'Solo: quintas', 'Solo: bajo y solo', //
  'Fondo: nueva era', 'Fondo: cálido', 'Fondo: polysynth', 'Fondo: coro', 'Fondo: arco', 'Fondo: metálico', 'Fondo: halo', 'Fondo: barrido', //
  'Efecto: lluvia', 'Efecto: banda sonora', 'Efecto: cristal', 'Efecto: atmósfera', 'Efecto: brillo', 'Efecto: duendes', 'Efecto: ecos', 'Efecto: ciencia ficción', //
  'Sitar', 'Banjo', 'Shamisen', 'Koto', 'Kalimba', 'Gaita', 'Violín popular', 'Shanai', //
  'Campanilla', 'Agogó', 'Tambor metálico', 'Caja china', 'Taiko', 'Tom melódico', 'Tambor sintetizado', 'Platillo al revés', //
  'Trasteo de guitarra', 'Respiración', 'Orilla del mar', 'Canto de pájaro', 'Teléfono', 'Helicóptero', 'Aplausos', 'Disparo', //
];
