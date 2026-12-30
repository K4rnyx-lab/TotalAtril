// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:math' as math;
import 'dart:typed_data';

/// Cómo se numeran las octavas. El La de 440 Hz es el La 4 en el índice internacional y el La 3 en el franco-belga.
enum IndiceAcustico {
  internacional('Internacional (La 4 = 440)'),
  francoBelga('Franco-belga (La 3 = 440)');

  const IndiceAcustico(this.nombre);
  final String nombre;
}

const _castellano = ['Do', 'Do♯', 'Re', 'Mi♭', 'Mi', 'Fa', 'Fa♯', 'Sol', 'Sol♯', 'La', 'Si♭', 'Si'];
const _cifrado = ['C', 'C♯', 'D', 'E♭', 'E', 'F', 'F♯', 'G', 'G♯', 'A', 'B♭', 'B'];
const _otroCastellano = {1: 'Re♭', 3: 'Re♯', 6: 'Sol♭', 8: 'La♭', 10: 'La♯'};
const _otroCifrado = {1: 'D♭', 3: 'D♯', 6: 'G♭', 8: 'A♭', 10: 'A♯'};

/// Una nota por su número MIDI: 69 es el La de 440 Hz.
extension type const NotaMusical(int midi) {
  int get tono => midi % 12;
  int get octava => midi ~/ 12 - 1;
  String get castellano => _castellano[tono];
  String get cifrado => _cifrado[tono];

  /// El mismo sonido escrito de la otra forma (Do♯ = Re♭). null en las teclas blancas.
  String? get otroCastellano => _otroCastellano[tono];
  String? get otroCifrado => _otroCifrado[tono];
  bool get alterada => otroCifrado != null;

  int indice(IndiceAcustico i) {
    if (i == IndiceAcustico.internacional) return octava;
    // En el franco-belga no hay octava 0: del 1 se pasa al -1.
    final o = octava - 1;
    return o > 0 ? o : o - 1;
  }

  double hz(double la) => la * math.pow(2, (midi - 69) / 12);
}

/// La nota más cercana a una frecuencia y cuánto se desvía, de -50 a 50 centésimas de semitono.
({NotaMusical nota, double cents}) notaDe(double hz, double la) {
  final x = 69 + 12 * math.log(hz / la) / math.ln2;
  final n = x.round();
  return (nota: NotaMusical(n), cents: (x - n) * 100);
}

/// Los instrumentos transpositores leen una nota distinta de la que suena.
enum Transpositor {
  enDo('Do', 0),
  enSib('Si♭ (clarinete, trompeta, saxo tenor)', 2),
  enLa('La (clarinete en La)', 3),
  enFa('Fa (trompa, corno inglés)', 7),
  enMib('Mi♭ (saxo alto, saxo barítono)', 9);

  const Transpositor(this.nombre, this.semitonos);
  final String nombre;

  /// Cuánto más alta se escribe que suena, sin contar octavas.
  final int semitonos;
}

/// Cómo se ve el medidor de decibelios.
enum VistaDb {
  aguja('Aguja'),
  luces('Luces'),
  digital('Digital'),
  grafica('Gráfica');

  const VistaDb(this.nombre);
  final String nombre;
}

/// Encuentra la altura de un sonido: autocorrelación normalizada (McLeod), que no confunde la nota con sus armónicos
/// y sirve igual para un flautín que para un contrabajo.
class Oido {
  Oido(this.hz) : _n = hz > 50000 ? 16384 : 8192 {
    final m = _n * 2;
    _cos = Float64List(m ~/ 2);
    _sen = Float64List(m ~/ 2);
    for (var i = 0; i < m ~/ 2; i++) {
      _cos[i] = math.cos(2 * math.pi * i / m);
      _sen[i] = math.sin(2 * math.pi * i / m);
    }
    _re = Float64List(m);
    _im = Float64List(m);
    _nsdf = Float64List(_n ~/ 2 + 1);
  }

  /// Muestras por segundo.
  final int hz;
  final int _n;
  late final Float64List _cos, _sen, _re, _im, _nsdf;

  /// Cuántas muestras hacen falta.
  int get muestras => _n;

  static const minimo = 25.0, maximo = 5000.0;

  /// La frecuencia y lo clara que es (de 0 a 1). null si hay silencio o ruido.
  ({double hz, double claridad})? escuchar(Float32List x) {
    assert(x.length == _n);
    var media = 0.0;
    for (final v in x) {
      media += v;
    }
    media /= _n;
    var energia = 0.0;
    _im.fillRange(0, _im.length, 0);
    _re.fillRange(_n, _re.length, 0);
    for (var i = 0; i < _n; i++) {
      final v = x[i] - media;
      _re[i] = v;
      energia += v * v;
    }
    if (energia / _n < 1e-8) return null; // -80 dB
    _fft(false);
    for (var i = 0; i < _re.length; i++) {
      _re[i] = _re[i] * _re[i] + _im[i] * _im[i];
      _im[i] = 0;
    }
    _fft(true);
    // Cada retraso se compara con la energía de los dos trozos que coinciden.
    final largo = math.min(_nsdf.length - 1, (hz / minimo).ceil());
    var m = 2 * energia;
    for (var t = 0; t <= largo; t++) {
      if (t > 0) {
        final a = x[t - 1] - media, b = x[_n - t] - media;
        m -= a * a + b * b;
      }
      _nsdf[t] = m > 1e-12 ? 2 * _re[t] / m : 0;
    }
    // La mejor cima entre cada subida y bajada por cero. Vale la primera casi tan alta como la mayor.
    final cimas = <int>[];
    var t = 1;
    while (t < largo && _nsdf[t] > 0) {
      t++;
    }
    while (t < largo) {
      while (t < largo && _nsdf[t] <= 0) {
        t++;
      }
      var mejor = t;
      while (t < largo && _nsdf[t] > 0) {
        if (_nsdf[t] > _nsdf[mejor]) mejor = t;
        t++;
      }
      if (mejor > 0 && mejor < largo && _nsdf[mejor] >= _nsdf[mejor - 1] && _nsdf[mejor] >= _nsdf[mejor + 1]) cimas.add(mejor);
    }
    if (cimas.isEmpty) return null;
    final alta = cimas.map((c) => _nsdf[c]).reduce(math.max);
    if (alta < 0.6) return null;
    final k = cimas.firstWhere((c) => _nsdf[c] >= alta * 0.93);
    // Con varios periodos a la vista se mide el último: el error se reparte entre todos.
    var periodo = _cima(k);
    for (var v = 2; v * periodo < largo - 2 && v <= 64; v *= 2) {
      final cerca = (v * periodo).round();
      final margen = math.max(1, (periodo * 0.2).floor());
      var c = cerca;
      for (var i = math.max(1, cerca - margen); i <= math.min(largo - 1, cerca + margen); i++) {
        if (_nsdf[i] > _nsdf[c]) c = i;
      }
      if (_nsdf[c] < alta * 0.85) break;
      periodo = _cima(c) / v;
    }
    final f = hz / periodo;
    if (f < minimo || f > maximo) return null;
    return (hz: _afinar(x, media, f), claridad: _nsdf[k].clamp(0, 1).toDouble());
  }

  /// Afina la medida hasta centésimas de cent, como un estroboscopio: compara la fase de los primeros armónicos en dos
  /// momentos. Lo que ha girado de más o de menos es el error.
  double _afinar(Float32List x, double media, double f) {
    final paso = _n ~/ 4, largo = _n - paso;
    var mejor = f;
    for (var vuelta = 0; vuelta < 2; vuelta++) {
      var suma = 0.0, peso = 0.0;
      for (var k = 1; k <= 4 && k * mejor < hz * 0.45; k++) {
        final w = 2 * math.pi * k * mejor / hz;
        final (r1, i1) = _componente(x, media, 0, largo, w);
        final (r2, i2) = _componente(x, media, paso, largo, w);
        // Medidas desde el mismo origen, una nota justa da la misma fase en las dos.
        final giro = math.atan2(i2 * r1 - r2 * i1, r2 * r1 + i2 * i1);
        final p = math.sqrt((r1 * r1 + i1 * i1) * (r2 * r2 + i2 * i2));
        suma += p * giro * hz / (2 * math.pi * paso) / k;
        peso += p;
      }
      if (peso <= 0) return f;
      mejor += suma / peso;
    }
    // Si se va lejos es que no era una nota limpia: vale la primera medida.
    return (1200 * math.log(mejor / f) / math.ln2).abs() < 8 ? mejor : f;
  }

  /// La parte de [x] que vibra a [w] radianes por muestra, con una ventana de Hann desde [de].
  (double, double) _componente(Float32List x, double media, int de, int largo, double w) {
    final cw = math.cos(w), sw = math.sin(w), v = 2 * math.pi / largo, cv = math.cos(v), sv = math.sin(v);
    var c = math.cos(w * de), s = -math.sin(w * de), a = 1.0, b = 0.0, re = 0.0, im = 0.0;
    for (var i = 0; i < largo; i++) {
      final y = (x[de + i] - media) * (1 - a);
      re += y * c;
      im += y * s;
      final t = c * cw + s * sw;
      s = s * cw - c * sw;
      c = t;
      final u = a * cv - b * sv;
      b = b * cv + a * sv;
      a = u;
    }
    return (re, im);
  }

  /// La cima entre muestras, con una parábola.
  double _cima(int k) {
    final a = _nsdf[k - 1], b = _nsdf[k], c = _nsdf[k + 1], d = a - 2 * b + c;
    return d == 0 ? k.toDouble() : k + 0.5 * (a - c) / d;
  }

  void _fft(bool inversa) {
    final n = _re.length, re = _re, im = _im;
    for (var i = 1, j = 0; i < n; i++) {
      var b = n >> 1;
      for (; j & b != 0; b >>= 1) {
        j ^= b;
      }
      j ^= b;
      if (i < j) {
        final x = re[i], y = im[i];
        re[i] = re[j];
        im[i] = im[j];
        re[j] = x;
        im[j] = y;
      }
    }
    for (var l = 2; l <= n; l <<= 1) {
      final h = l >> 1, s = n ~/ l;
      for (var i = 0; i < n; i += l) {
        for (var k = 0, q = 0; k < h; k++, q += s) {
          final c = _cos[q], d = inversa ? _sen[q] : -_sen[q];
          final a = i + k, b = a + h;
          final x = re[b] * c - im[b] * d, y = re[b] * d + im[b] * c;
          re[b] = re[a] - x;
          im[b] = im[a] - y;
          re[a] += x;
          im[a] += y;
        }
      }
    }
    if (inversa) {
      for (var i = 0; i < n; i++) {
        re[i] /= n;
      }
    }
  }
}

/// Quita los saltos sueltos de la aguja: hace falta que la nota se repita, y luego la sigue con suavidad.
class Aguja {
  final _ultimas = <double>[];
  double? _hz;
  int _callado = 0;

  double? poner(double? hz) {
    if (hz == null) {
      if (++_callado >= 4) {
        _ultimas.clear();
        _hz = null;
      }
      return _hz;
    }
    _callado = 0;
    _ultimas.add(hz);
    if (_ultimas.length > 5) _ultimas.removeAt(0);
    if (_ultimas.length < 2) return _hz;
    final l = [..._ultimas]..sort();
    final media = l[l.length ~/ 2];
    final antes = _hz;
    // Una nota nueva se coge de golpe; un vibrato o una clavija, poco a poco.
    final salto = antes == null || (12 * math.log(media / antes) / math.ln2).abs() > 0.6;
    return _hz = salto ? media : antes + (media - antes) * 0.35;
  }
}

/// Nivel de sonido en dB(A), como un sonómetro en respuesta rápida.
class Sonometro {
  Sonometro(this.hz) {
    // La ponderación A en digital: seis filtros de primer orden (transformada bilineal con la frecuencia corregida).
    for (final (f, alto) in const [(20.6, true), (20.6, true), (107.7, true), (737.9, true), (12194.0, false), (12194.0, false)]) {
      final k = math.tan(math.pi * math.min(f, hz * 0.45) / hz);
      _filtros.add(alto ? [1 / (1 + k), -1 / (1 + k), (k - 1) / (k + 1), 0, 0] : [k / (1 + k), k / (1 + k), (k - 1) / (k + 1), 0, 0]);
    }
    // 0 dB a 1000 Hz.
    var g = 1.0;
    final w = 2 * math.pi * 1000 / hz;
    for (final f in _filtros) {
      final nr = f[0] + f[1] * math.cos(w), ni = -f[1] * math.sin(w), dr = 1 + f[2] * math.cos(w), di = -f[2] * math.sin(w);
      g *= math.sqrt((nr * nr + ni * ni) / (dr * dr + di * di));
    }
    _ganancia = 1 / g;
  }

  final int hz;
  final _filtros = <List<double>>[];
  late final double _ganancia;
  double _rapida = 0, _suma = 0;
  int _contadas = 0;
  bool _arrancado = false;

  /// Android pide que 90 dB den -22,35 dB de escala en la toma de voz: de ahí el 112. Se puede corregir a mano.
  static const base = 112.35;
  double correccion = 0;

  double get actual => _db(_rapida);
  double get medio => _contadas == 0 ? actual : _db(_suma / _contadas);
  double get maximo => _db(_alta);
  double get minimo => _db(_baja);
  double _alta = 0, _baja = double.infinity;

  double _db(double p) => math.max(0, 10 * math.log(math.max(p, 1e-13)) / math.ln10 + base + correccion);

  void oir(Float32List x) {
    final a = 1 - math.exp(-1 / (hz * 0.125));
    for (final m in x) {
      var v = m * _ganancia;
      for (final f in _filtros) {
        final y = f[0] * v + f[1] * f[3] - f[2] * f[4];
        f[3] = v;
        f[4] = y;
        v = y;
      }
      _rapida += (v * v - _rapida) * a;
      // Los tres datos salen de lo mismo: el medio queda siempre entre el mínimo y el máximo.
      _suma += _rapida;
      _contadas++;
      if (_rapida > _alta) _alta = _rapida;
      if (_rapida < _baja) _baja = _rapida;
      // El arranque del micrófono no cuenta.
      if (!_arrancado && _contadas == hz ~/ 2) {
        _arrancado = true;
        empezar();
      }
    }
  }

  void empezar() {
    _suma = 0;
    _contadas = 0;
    _alta = _baja = _rapida;
  }
}
