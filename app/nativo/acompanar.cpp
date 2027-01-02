// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Grabar con acompañamiento. Mientras se graba la toma, se guarda aparte lo que de verdad ha dado el reproductor («el fondo»). El altavoz y el
// micrófono llevan relojes distintos: se apunta cuándo pide cada uno, y de ahí sale qué punto del fondo corresponde a cada punto de la toma.
// Queda lo que tarda el sonido en salir y en volver a entrar (el retraso): se mide con unos clics o se ajusta a oído.
#define MA_NO_ENCODING
#define MA_NO_GENERATION
#define MA_NO_RESOURCE_MANAGER
#define MA_NO_NODE_GRAPH
#define MA_NO_ENGINE
#include "acompanar.h"

#include "miniaudio.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <thread>
#include <vector>

#if defined(_WIN32)
#define NOMINMAX
#include <windows.h>
#define EXPORTAR extern "C" __declspec(dllexport)
#else
#define EXPORTAR extern "C" __attribute__((visibility("default"))) __attribute__((used))
#endif

namespace {

constexpr double kPi = 3.14159265358979323846;

double ahora() { return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count(); }

#if defined(_WIN32)
bool ancha(const char* ruta, wchar_t* w) { return MultiByteToWideChar(CP_UTF8, 0, ruta, -1, w, 2048) != 0; }
#endif

ma_result abrir_wav(const char* ruta, const ma_decoder_config* c, ma_decoder* d) {
#if defined(_WIN32)
  wchar_t w[2048];
  return ancha(ruta, w) ? ma_decoder_init_file_w(w, c, d) : MA_ERROR;
#else
  return ma_decoder_init_file(ruta, c, d);
#endif
}

/// La recta «a tal hora, tantos marcos». La escribe un solo hilo, sin esperar nunca; quien lee repite si le ha pillado a medias.
struct Recta {
  std::atomic<double> n{0}, t{0}, m{0}, tt{0}, tm{0}, ultima{0};
  std::atomic<uint32_t> vez{0};  // impar: se está escribiendo
  void vaciar() { n = 0, t = 0, m = 0, tt = 0, tm = 0, ultima = 0; }
  static void mas(std::atomic<double>& a, double x) { a.store(a.load(std::memory_order_relaxed) + x, std::memory_order_relaxed); }
  void apuntar(double cuando, double marcos) {
    vez++;
    mas(n, 1), mas(t, cuando), mas(m, marcos), mas(tt, cuando * cuando), mas(tm, cuando * marcos), ultima.store(cuando);
    vez++;
  }

  /// marcos = a + b · hora. En poco tiempo no se puede saber si el reloj corre de más: se da por bueno.
  bool sacar(double hz, double& a, double& b) const {
    double k, st, sm, stt, stm, u;
    for (int i = 0;; i++) {
      const uint32_t a0 = vez.load();
      k = n.load(), st = t.load(), sm = m.load(), stt = tt.load(), stm = tm.load(), u = ultima.load();
      if (!(a0 & 1) && vez.load() == a0) break;
      if (i == 1000) return false;
      std::this_thread::yield();
    }
    if (k < 3) return false;
    const double mt = st / k, mm = sm / k, v = stt / k - mt * mt;
    b = hz;
    if (u > 10 && v > 0) {
      const double x = (stm / k - mt * mm) / v;
      if (std::fabs(x / hz - 1) < 0.003) b = x;
    }
    a = mm - b * mt;
    return true;
  }
};

constexpr uint32_t kAnillo = 1 << 18;  // tres segundos en estéreo
std::vector<float> anillo;
std::atomic<uint64_t> entran{0}, salen{0};
std::atomic<bool> graba{false}, acabar{false}, mal{false};
std::atomic<int64_t> dados{0}, musica{-1};
std::atomic<double> cero{0};
Recta altavoz, micro;
int hz_fondo = 0;
std::FILE* salida = nullptr;
std::thread hilo;

bool cabecera(std::FILE* f, int hz, uint32_t datos) {
  uint8_t h[44];
  auto p = [&](int i, uint32_t v, int n) {
    for (int k = 0; k < n; k++) h[i + k] = uint8_t(v >> (8 * k));
  };
  std::memcpy(h, "RIFF", 4), p(4, 36 + datos, 4), std::memcpy(h + 8, "WAVEfmt ", 8), p(16, 16, 4), p(20, 1, 2), p(22, 2, 2), p(24, uint32_t(hz), 4);
  p(28, uint32_t(hz) * 4, 4), p(32, 4, 2), p(34, 16, 2), std::memcpy(h + 36, "data", 4), p(40, datos, 4);
  return std::fseek(f, 0, SEEK_SET) == 0 && std::fwrite(h, 1, 44, f) == 44;
}

void escribir() {
  std::vector<uint8_t> b;
  uint32_t datos = 0;
  auto ultima = std::chrono::steady_clock::now();
  for (;;) {
    const bool fin = acabar.load();
    const uint64_t r = salen.load(), n = std::min<uint64_t>(entran.load(std::memory_order_acquire) - r, 32768);
    if (n && !mal) {
      b.resize(size_t(n) * 2);
      for (uint64_t i = 0; i < n; i++) {
        const int v = int(std::lrint(std::max(-1.f, std::min(1.f, anillo[(r + i) & (kAnillo - 1)])) * 32767.f));
        b[size_t(2 * i)] = uint8_t(v), b[size_t(2 * i + 1)] = uint8_t(v >> 8);
      }
      if (datos > 0xFFFF0000u - b.size() || std::fwrite(b.data(), 1, b.size(), salida) != b.size()) mal = true;
      else datos += uint32_t(b.size());
    }
    salen.store(r + n, std::memory_order_release);
    if (!n && fin) break;
    // Si la aplicación se cierra de golpe, lo de antes tiene que valer.
    const auto ya = std::chrono::steady_clock::now();
    if (!mal && ya - ultima > std::chrono::seconds(2)) {
      ultima = ya;
      if (!cabecera(salida, hz_fondo, datos) || std::fseek(salida, 0, SEEK_END) || std::fflush(salida)) mal = true;
    }
    if (!n) std::this_thread::sleep_for(std::chrono::milliseconds(20));
  }
  if (!cabecera(salida, hz_fondo, datos)) mal = true;
  if (std::fclose(salida)) mal = true;
  salida = nullptr;
}

// ---- Oírse ------------------------------------------------------------------

constexpr uint32_t kOido = 1 << 14;
float oido[kOido];
std::atomic<uint32_t> oido_w{0};
std::atomic<int> oido_hz{48000};
std::atomic<float> oido_vol{0};
std::atomic<bool> de_prisa{false};
// Del hilo del altavoz.
double oido_r = 0;
bool oido_va = false;

}  // namespace

namespace par {

bool rapido() { return de_prisa.load(); }

void suena(const float* s, int n) {
  if (!graba.load(std::memory_order_acquire)) return;
  const int64_t d = dados.load(std::memory_order_relaxed);
  altavoz.apuntar(ahora() - cero.load(std::memory_order_relaxed), double(d));
  const uint64_t w = entran.load(std::memory_order_relaxed);
  if (w + uint64_t(n) * 2 - salen.load(std::memory_order_acquire) <= kAnillo) {
    for (int i = 0; i < n * 2; i++) anillo[(w + uint64_t(i)) & (kAnillo - 1)] = s[i];
    entran.store(w + uint64_t(n) * 2, std::memory_order_release);
  } else {
    mal.store(true);
  }
  dados.store(d + n, std::memory_order_relaxed);
}

void empieza(int dentro) {
  if (graba.load(std::memory_order_acquire) && musica.load() < 0) musica.store(dados.load(std::memory_order_relaxed) + dentro);
}

void reloj_micro(int64_t marcos) {
  if (graba.load(std::memory_order_acquire)) micro.apuntar(ahora() - cero.load(std::memory_order_relaxed), double(marcos));
}

void oye(const float* p, int canales, int n, int hz) {
  if (oido_vol.load(std::memory_order_relaxed) <= 0 || !p) return;
  uint32_t w = oido_w.load(std::memory_order_relaxed);
  for (int i = 0; i < n; i++) oido[(w + uint32_t(i)) & (kOido - 1)] = canales == 2 ? (p[2 * i] + p[2 * i + 1]) / 2 : p[i];
  oido_hz.store(hz, std::memory_order_relaxed);
  oido_w.store(w + uint32_t(n), std::memory_order_release);
}

void oirme(float* s, int n, int hz) {
  const float v = oido_vol.load(std::memory_order_relaxed);
  if (v <= 0) {
    oido_va = false;
    return;
  }
  const uint32_t w = oido_w.load(std::memory_order_acquire);
  const double paso = double(oido_hz.load(std::memory_order_relaxed)) / hz, hace_falta = n * paso + 2;
  double hay = double(w) - oido_r;
  // Ni quedarse sin nada ni acumular retraso.
  if (!oido_va || hay < hace_falta || hay > hace_falta + oido_hz.load() * 0.03 + n * paso * 2) {
    if (double(w) < hace_falta * 1.5) return;
    oido_r = double(w) - hace_falta * 1.5;
    oido_va = true;
  }
  for (int i = 0; i < n; i++) {
    const double e = std::floor(oido_r);
    const float x = float(oido_r - e), a = oido[uint32_t(e) & (kOido - 1)], b = oido[(uint32_t(e) + 1) & (kOido - 1)], y = (a + (b - a) * x) * v;
    for (int c = 0; c < 2; c++) s[2 * i + c] = std::max(-1.f, std::min(1.f, s[2 * i + c] + y));
    oido_r += paso;
  }
}

float clic(int i, int hz, bool fuerte) {
  const double t = double(i) / hz;
  return t > 0.06 ? 0.f : float(0.7 * std::sin(2 * kPi * (fuerte ? 2600 : 1900) * t) * std::exp(-t * 90) * std::min(1.0, t * 4000));
}

// ---- La mezcla --------------------------------------------------------------

namespace {

/// Interpola con 24 muestras alrededor. La tabla se hace una vez.
constexpr int kLado = 12, kFases = 512;
const std::vector<float>& tabla() {
  static const std::vector<float> t = [] {
    std::vector<float> v(size_t(kFases + 1) * 2 * kLado);
    for (int f = 0; f <= kFases; f++) {
      double suma = 0;
      for (int k = 0; k < 2 * kLado; k++) {
        const double x = k - kLado + 1 - double(f) / kFases, w = std::fabs(x) >= kLado ? 0 : 0.5 + 0.5 * std::cos(kPi * x / kLado);
        const double y = (x == 0 ? 1 : std::sin(kPi * x) / (kPi * x)) * w;
        v[size_t(f * 2 * kLado + k)] = float(y), suma += y;
      }
      for (int k = 0; k < 2 * kLado; k++) v[size_t(f * 2 * kLado + k)] /= float(suma);
    }
    return v;
  }();
  return t;
}

class Dos : public Mezcla {
 public:
  ~Dos() override {
    if (ht_) ma_decoder_uninit(&t_);
    if (hf_) ma_decoder_uninit(&f_);
  }

  bool preparar(const char* rt, const char* rf, double p0, double p1, double musica, double ms) {
    ma_decoder_config c = ma_decoder_config_init(ma_format_f32, 2, 0);
    ht_ = abrir_wav(rt, &c, &t_) == MA_SUCCESS;
    hf_ = ht_ && abrir_wav(rf, &c, &f_) == MA_SUCCESS;
    ma_uint64 nt = 0, nf = 0;
    if (!hf_ || ma_decoder_get_length_in_pcm_frames(&t_, &nt) != MA_SUCCESS || ma_decoder_get_length_in_pcm_frames(&f_, &nf) != MA_SUCCESS || p1 <= 0) return false;
    hz = int(t_.outputSampleRate), nf_ = int64_t(nf), p0_ = p0, p1_ = p1, retraso = float(ms);
    tabla();
    // Se quita lo de antes de la música, menos un poco: si se entra antes de tiempo, que no se corte.
    de_ = int64_t((musica - p0) / p1 + (ms - 150) * hz / 1000);
    de_ = std::max<int64_t>(0, std::min<int64_t>(de_, int64_t(nt)));
    marcos = int64_t(nt) - de_;
    return marcos > 0 && ir(0);
  }

  bool ir(int64_t a) override {
    va_ = a;
    return ma_decoder_seek_to_pcm_frame(&t_, ma_uint64(de_ + a)) == MA_SUCCESS;
  }

  int leer(float* p, int n) override {
    ma_uint64 k = 0;
    ma_decoder_read_pcm_frames(&t_, p, ma_uint64(n), &k);
    n = int(k);
    if (!n) return 0;
    const double l = retraso.load() * hz / 1000.0, de = p0_ + p1_ * (double(de_ + va_) - l);
    const int64_t desde = int64_t(std::floor(de)) - kLado + 1, hasta = int64_t(std::floor(de + p1_ * n)) + kLado + 2;
    b_.assign(size_t(hasta - desde) * 2, 0.f);
    const int64_t x = std::max<int64_t>(0, desde), y = std::min(nf_, hasta);
    if (y > x && ma_decoder_seek_to_pcm_frame(&f_, ma_uint64(x)) == MA_SUCCESS) ma_decoder_read_pcm_frames(&f_, &b_[size_t(x - desde) * 2], ma_uint64(y - x), nullptr);
    const float qt = toma.load(), qf = fondo.load(), sube = 1.f / float(hz / 50);
    if (gt_ < 0) gt_ = qt, gf_ = qf;
    const std::vector<float>& h = tabla();
    for (int i = 0; i < n; i++) {
      const double q = de + p1_ * i - double(desde), e = std::floor(q), fase = (q - e) * kFases;
      const int f = int(fase);
      const float entre = float(fase - f), *u = &h[size_t(f) * 2 * kLado], *w = u + (f < kFases ? 2 * kLado : 0), *m = &b_[size_t(int64_t(e) - kLado + 1) * 2];
      float s[2] = {0, 0};
      for (int j = 0; j < 2 * kLado; j++) {
        const float g = u[j] + (w[j] - u[j]) * entre;
        s[0] += m[2 * j] * g, s[1] += m[2 * j + 1] * g;
      }
      gt_ += std::max(-sube, std::min(sube, qt - gt_)), gf_ += std::max(-sube, std::min(sube, qf - gf_));
      for (int c = 0; c < 2; c++) p[2 * i + c] = p[2 * i + c] * gt_ + s[c] * gf_;
    }
    va_ += n;
    return n;
  }

 private:
  ma_decoder t_, f_;
  bool ht_ = false, hf_ = false;
  int64_t de_ = 0, va_ = 0, nf_ = 0;
  double p0_ = 0, p1_ = 1;
  float gt_ = -1, gf_ = -1;
  std::vector<float> b_;
};

}  // namespace

std::unique_ptr<Mezcla> Mezcla::abrir(const char* que) {
  const std::string s(que);
  const size_t a = s.find('\n'), b = a == std::string::npos ? a : s.find('\n', a + 1);
  if (b == std::string::npos) return nullptr;
  double v[6];
  const char* p = s.c_str() + b + 1;
  for (double& x : v) {
    char* fin;
    x = std::strtod(p, &fin);
    if (fin == p) return nullptr;
    p = fin;
  }
  std::unique_ptr<Dos> m(new Dos);
  if (!m->preparar(s.substr(0, a).c_str(), s.substr(a + 1, b - a - 1).c_str(), v[0], v[1], v[2], v[3])) return nullptr;
  m->toma = float(v[4]), m->fondo = float(v[5]);
  return std::unique_ptr<Mezcla>(m.release());
}

}  // namespace par

/// Abre el archivo del fondo. El reproductor tiene que estar abierto, a [hz] marcos por segundo. 0 si va bien.
int acompanar_empezar(const char* ruta, int hz) {
  if (graba.load() || salida) return -1;
#if defined(_WIN32)
  wchar_t w[2048];
  salida = ancha(ruta, w) ? _wfopen(w, L"wb") : nullptr;
#else
  salida = std::fopen(ruta, "wb");
#endif
  if (!salida) return -2;
  if (!cabecera(salida, hz, 0)) {
    std::fclose(salida);
    salida = nullptr;
    return -2;
  }
  if (anillo.empty()) anillo.resize(kAnillo);
  hz_fondo = hz;
  entran = 0, salen = 0, dados = 0, musica = -1, acabar = false, mal = false;
  altavoz.vaciar(), micro.vaciar();
  cero = ahora();
  hilo = std::thread(escribir);
  graba.store(true, std::memory_order_release);
  return 0;
}

/// Cómo va el cuadre, sin parar. Lo mismo que atril_par_parar.
EXPORTAR int atril_par_recta(int hz, double* out) {
  double a, b, c, d;
  if (!hz_fondo || !altavoz.sacar(hz_fondo, a, b) || !micro.sacar(hz, c, d)) return -2;
  out[0] = a - b * c / d, out[1] = b / d, out[2] = double(std::max<int64_t>(0, musica.load())), out[3] = mal.load() ? 1 : 0;
  return 0;
}

/// Acaba el fondo. [out], de 4: p0 y p1 (el marco del fondo de cada marco de la toma, p0 + p1 · marco), el marco en el que empieza la música y si ha
/// faltado algo. 0 si se ha podido cuadrar. [hz]: el de la toma.
EXPORTAR int atril_par_parar(int hz, double* out) {
  if (!graba.load()) return -1;
  graba.store(false);
  // Los hilos de audio pueden estar acabando su último trozo.
  std::this_thread::sleep_for(std::chrono::milliseconds(60));
  acabar = true;
  hilo.join();
  return atril_par_recta(hz, out);
}

/// Oírse por los auriculares: [volumen] 0, no. Con él, el micrófono y el reproductor que se abran desde ahora van con menos retraso.
EXPORTAR void atril_par_oirme(float volumen) {
  oido_vol = volumen;
  de_prisa = volumen > 0;
}

/// Lo que tarda en volver por el micrófono lo que se manda a los auriculares, en milésimas, de una toma en la que se han grabado [n] clics cada
/// [cada] ms antes de [musica]. Negativo si no se oyen con claridad.
EXPORTAR double atril_par_medir(const char* toma, double p0, double p1, double musica, int hz_f, int n, double cada) {
  ma_decoder d;
  ma_decoder_config cfg = ma_decoder_config_init(ma_format_f32, 1, 0);
  if (abrir_wav(toma, &cfg, &d) != MA_SUCCESS) return -1;
  ma_uint64 largo = 0;
  ma_decoder_get_length_in_pcm_frames(&d, &largo);
  const int hz = int(d.outputSampleRate);
  std::vector<float> x(size_t(largo) + 1);
  ma_uint64 k = 0;
  ma_decoder_read_pcm_frames(&d, x.data(), largo, &k);
  ma_decoder_uninit(&d);
  x.resize(size_t(k));
  // El parecido con el clic, sin mirar en qué fase llega.
  const int m = hz / 50;
  std::vector<double> l;
  for (int i = 0; i < n; i++) {
    const double en = (musica - (n - i) * cada * hz_f / 1000 - p0) / p1;
    const int busca = int(std::min(cada - 60, 650.0) * hz / 1000);
    double mejor = 0, donde = -1;
    std::vector<double> sen(static_cast<size_t>(m)), cos_(static_cast<size_t>(m));
    double e2 = 0;
    for (int j = 0; j < m; j++) {
      const double t = double(j) / hz, g = std::exp(-t * 90) * std::min(1.0, t * 4000);
      sen[size_t(j)] = std::sin(2 * kPi * 1900 * t) * g, cos_[size_t(j)] = std::cos(2 * kPi * 1900 * t) * g, e2 += sen[size_t(j)] * sen[size_t(j)];
    }
    for (int s = 0; s < busca; s += 2) {
      const int64_t p = int64_t(en) + s;
      if (p < 0 || p + m > int64_t(x.size())) continue;
      double a = 0, b = 0, q = 1e-9;
      for (int j = 0; j < m; j++) {
        const double v = x[size_t(p + j)];
        a += v * sen[size_t(j)], b += v * cos_[size_t(j)], q += v * v;
      }
      const double fuerza = (a * a + b * b) / (e2 * q);
      // Lo que apenas suena no cuenta, por mucho que se parezca.
      if (q > m * 1e-8 && fuerza > mejor) mejor = fuerza, donde = s;
    }
    if (mejor > 0.25) l.push_back((donde - (en - std::floor(en))) * 1000 / hz);
  }
  if (int(l.size()) < (n + 1) / 2) return -2;
  std::sort(l.begin(), l.end());
  const double medio = l[l.size() / 2];
  int cerca = 0;
  for (const double v : l) cerca += std::fabs(v - medio) < 4;
  return cerca >= (n + 1) / 2 ? medio : -2;
}
