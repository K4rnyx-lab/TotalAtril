// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// El reproductor de audio: lee el archivo, le cambia el tono y la velocidad por separado (Rubber Band) y lo manda al altavoz.
// Se usa desde Dart (lib/tocar.dart). Un hilo lee y estira, y deja lo que sale en un anillo; el hilo de audio solo lo recoge.
#define MA_NO_ENCODING
#define MA_NO_GENERATION
#define MA_NO_RESOURCE_MANAGER
#define MA_NO_NODE_GRAPH
#define MA_NO_ENGINE
#include "acompanar.h"
#include "efectos.h"
#include "midi.h"
#include "miniaudio.h"

#include <rubberband/RubberBandStretcher.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#if defined(__ANDROID__)
#include <fcntl.h>
#include <media/NdkMediaCodec.h>
#include <media/NdkMediaExtractor.h>
#include <sys/stat.h>
#include <unistd.h>
#endif

#if defined(_WIN32)
#define NOMINMAX
#include <windows.h>
#define EXPORTAR extern "C" __declspec(dllexport)
#else
#define EXPORTAR extern "C" __attribute__((visibility("default"))) __attribute__((used))
#endif

namespace {

using RubberBand::RubberBandStretcher;

constexpr int kNoLee = -2, kNoEscribe = -3, kCancelado = -10;

// ---- De dónde sale el sonido ------------------------------------------------

/// Un archivo de audio, siempre en estéreo y en coma flotante.
struct Origen {
  int hz = 0;
  int lados = 2;  // los canales del archivo
  int64_t marcos = 0;
  virtual ~Origen() = default;

  /// Los que ha leído; 0, se acabó.
  virtual int leer(float* p, int n) = 0;
  virtual bool ir(int64_t a) = 0;

  /// Lo que avanza el archivo por cada marco que da. Solo los MIDI lo cambian: llevan dentro el tono y la velocidad.
  virtual double paso() const { return 1; }
  virtual midi::Sinte* sinte() { return nullptr; }
  virtual par::Mezcla* mezcla() { return nullptr; }
};

/// Las notas de un MIDI, tocadas con el banco de sonidos que haya puesto.
struct DeNotas : Origen {
  midi::Sinte s;
  int abrir(const char* ruta, const char* banco) {
    const int r = s.abrir(ruta, banco);
    hz = midi::Sinte::kHz, marcos = int64_t(s.marcos());
    return r;
  }
  int leer(float* p, int n) override {
    if (s.acabado()) return 0;
    s.leer(p, n);
    return n;
  }
  bool ir(int64_t a) override {
    s.ir(double(a));
    return true;
  }
  double paso() const override { return s.paso(); }
  midi::Sinte* sinte() override { return &s; }
};

/// WAV, MP3 y FLAC, igual en todos los aparatos.
struct Propio : Origen {
  ma_decoder d;
  bool abierto = false;
  ~Propio() override {
    if (abierto) ma_decoder_uninit(&d);
  }

  bool abrir(const char* ruta) {
    ma_decoder_config c = ma_decoder_config_init(ma_format_f32, 2, 0);
    // Sin esta tabla, ir a un punto de un MP3 obliga a leerlo desde el principio.
    c.seekPointCount = 512;
#if defined(_WIN32)
    wchar_t w[2048];
    if (!MultiByteToWideChar(CP_UTF8, 0, ruta, -1, w, 2048)) return false;
    abierto = ma_decoder_init_file_w(w, &c, &d) == MA_SUCCESS;
#else
    abierto = ma_decoder_init_file(ruta, &c, &d) == MA_SUCCESS;
#endif
    if (!abierto) return false;
    hz = int(d.outputSampleRate);
    ma_uint64 n = 0;
    if (ma_decoder_get_length_in_pcm_frames(&d, &n) != MA_SUCCESS) return false;
    marcos = int64_t(n);
    ma_uint32 k = 0;
    if (ma_data_source_get_data_format(d.pBackend, nullptr, &k, nullptr, nullptr, 0) == MA_SUCCESS && k > 0) lados = int(k);
    return hz >= 4000 && marcos > 0;
  }
  int leer(float* p, int n) override {
    ma_uint64 k = 0;
    ma_decoder_read_pcm_frames(&d, p, ma_uint64(n), &k);
    return int(k);
  }
  bool ir(int64_t a) override { return ma_decoder_seek_to_pcm_frame(&d, ma_uint64(a)) == MA_SUCCESS; }
};

#if defined(__ANDROID__)
/// Lo demás (M4A, AAC, OGG, Opus, AMR…), con los decodificadores de Android.
struct DeAndroid : Origen {
  AMediaExtractor* e = nullptr;
  AMediaCodec* c = nullptr;
  int fd = -1, canales = 2;
  bool flotante = false, metido = false, sacado = false;
  std::vector<float> cola;  // en estéreo
  size_t van = 0;
  int64_t saltar = -1;  // el marco al que hay que llegar después de un salto

  ~DeAndroid() override {
    if (c) AMediaCodec_stop(c), AMediaCodec_delete(c);
    if (e) AMediaExtractor_delete(e);
    if (fd >= 0) ::close(fd);
  }

  bool abrir(const char* ruta) {
    fd = ::open(ruta, O_RDONLY | O_CLOEXEC);
    struct stat s;
    if (fd < 0 || fstat(fd, &s) != 0) return false;
    e = AMediaExtractor_new();
    if (!e || AMediaExtractor_setDataSourceFd(e, fd, 0, s.st_size) != AMEDIA_OK) return false;
    const size_t n = AMediaExtractor_getTrackCount(e);
    for (size_t i = 0; i < n && !c; i++) {
      AMediaFormat* f = AMediaExtractor_getTrackFormat(e, i);
      const char* m = nullptr;
      int64_t us = 0;
      if (AMediaFormat_getString(f, AMEDIAFORMAT_KEY_MIME, &m) && m && !std::strncmp(m, "audio/", 6)) {
        AMediaFormat_getInt32(f, AMEDIAFORMAT_KEY_SAMPLE_RATE, &hz);
        AMediaFormat_getInt32(f, AMEDIAFORMAT_KEY_CHANNEL_COUNT, &canales);
        AMediaFormat_getInt64(f, AMEDIAFORMAT_KEY_DURATION, &us);
        AMediaExtractor_selectTrack(e, i);
        c = AMediaCodec_createDecoderByType(m);
        if (c && (AMediaCodec_configure(c, f, nullptr, nullptr, 0) != AMEDIA_OK || AMediaCodec_start(c) != AMEDIA_OK)) {
          AMediaCodec_delete(c);
          c = nullptr;
        }
        marcos = us * hz / 1000000;
      }
      AMediaFormat_delete(f);
    }
    if (!c || canales < 1) return false;
    // Hasta la primera muestra no se sabe de verdad a cuántos hercios sale (pasa con el AAC de alta eficiencia).
    const int antes = hz;
    if (!llenar()) return false;
    lados = canales;
    if (hz != antes && antes > 0) marcos = marcos * hz / antes;
    return hz >= 4000 && marcos > 0;
  }

  void formato() {
    AMediaFormat* f = AMediaCodec_getOutputFormat(c);
    if (!f) return;
    AMediaFormat_getInt32(f, AMEDIAFORMAT_KEY_SAMPLE_RATE, &hz);
    AMediaFormat_getInt32(f, AMEDIAFORMAT_KEY_CHANNEL_COUNT, &canales);
    int32_t cual = 2;
    AMediaFormat_getInt32(f, "pcm-encoding", &cual);
    flotante = cual == 4;
    AMediaFormat_delete(f);
  }

  bool llenar() {
    cola.clear();
    van = 0;
    for (int vueltas = 0; cola.empty() && !sacado && vueltas < 2000; vueltas++) {
      if (!metido) {
        const ssize_t i = AMediaCodec_dequeueInputBuffer(c, 2000);
        if (i >= 0) {
          size_t cabe = 0;
          uint8_t* b = AMediaCodec_getInputBuffer(c, size_t(i), &cabe);
          const ssize_t n = b ? AMediaExtractor_readSampleData(e, b, cabe) : -1;
          if (n < 0) {
            AMediaCodec_queueInputBuffer(c, size_t(i), 0, 0, 0, AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM);
            metido = true;
          } else {
            AMediaCodec_queueInputBuffer(c, size_t(i), 0, size_t(n), uint64_t(AMediaExtractor_getSampleTime(e)), 0);
            AMediaExtractor_advance(e);
          }
        }
      }
      AMediaCodecBufferInfo x;
      const ssize_t o = AMediaCodec_dequeueOutputBuffer(c, &x, 2000);
      if (o == AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED) {
        formato();
      } else if (o >= 0) {
        size_t cabe = 0;
        const uint8_t* b = AMediaCodec_getOutputBuffer(c, size_t(o), &cabe);
        if (b && x.size > 0) sacar(b + x.offset, size_t(x.size), x.presentationTimeUs);
        if (x.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM) sacado = true;
        AMediaCodec_releaseOutputBuffer(c, size_t(o), false);
      }
    }
    return !cola.empty();
  }

  void sacar(const uint8_t* b, size_t bytes, int64_t us) {
    const int de = flotante ? 4 : 2;
    const int64_t n = int64_t(bytes / size_t(de * canales));
    int64_t i = 0;
    if (saltar >= 0) {
      const int64_t en = (us * hz + 500000) / 1000000;
      if (en + n <= saltar) return;
      i = std::max<int64_t>(0, saltar - en);
      saltar = -1;
    }
    cola.reserve(size_t(n - i) * 2);
    for (; i < n; i++) {
      float izq = 0, der = 0;
      // Con más de dos canales: los de delante, y el centro repartido.
      auto en = [&](int k) {
        const uint8_t* p = b + (i * canales + k) * de;
        if (flotante) {
          float v;
          std::memcpy(&v, p, 4);
          return v;
        }
        int16_t v;
        std::memcpy(&v, p, 2);
        return float(v) / 32768.f;
      };
      izq = en(0), der = canales > 1 ? en(1) : izq;
      if (canales > 2) {
        const float m = en(2) * 0.7071f;
        izq = (izq + m) * 0.6f, der = (der + m) * 0.6f;
      }
      cola.push_back(izq), cola.push_back(der);
    }
  }

  int leer(float* p, int n) override {
    int hechos = 0;
    while (hechos < n) {
      const int hay = int((cola.size() - van) / 2);
      if (hay == 0) {
        if (sacado || !llenar()) break;
        continue;
      }
      const int k = std::min(hay, n - hechos);
      std::memcpy(p + hechos * 2, cola.data() + van, size_t(k) * 8);
      van += size_t(k) * 2, hechos += k;
    }
    return hechos;
  }

  bool ir(int64_t a) override {
    // Un poco antes, y se tira lo que sobra: el decodificador necesita coger carrerilla.
    AMediaExtractor_seekTo(e, std::max<int64_t>(0, a * 1000000 / hz - 100000), AMEDIAEXTRACTOR_SEEK_PREVIOUS_SYNC);
    AMediaCodec_flush(c);
    cola.clear();
    van = 0, metido = sacado = false, saltar = a;
    return true;
  }
};
#endif

std::mutex cual_banco;
std::string banco;
std::atomic<bool> con_sala{true};

/// Una toma con su acompañamiento.
struct DeMezcla : Origen {
  std::unique_ptr<par::Mezcla> m;
  int leer(float* p, int n) override { return m->leer(p, n); }
  bool ir(int64_t a) override { return m->ir(a); }
  par::Mezcla* mezcla() override { return m.get(); }
};

/// Silencio, para medir el retraso.
struct Callado : Origen {
  int64_t va = 0;
  Callado() { hz = 48000, marcos = 48000 * 60; }
  int leer(float* p, int n) override {
    n = int(std::min<int64_t>(n, marcos - va));
    std::memset(p, 0, size_t(n) * 8);
    va += n;
    return n;
  }
  bool ir(int64_t a) override {
    va = a;
    return true;
  }
};

/// [error]: por qué no se puede.
std::unique_ptr<Origen> abrir_origen(const char* ruta, int* error = nullptr) {
  if (error) *error = kNoLee;
  if (!std::strcmp(ruta, "silencio:")) return std::unique_ptr<Origen>(new Callado);
  if (!std::strncmp(ruta, "mezcla:", 7)) {
    std::unique_ptr<DeMezcla> p(new DeMezcla);
    p->m = par::Mezcla::abrir(ruta + 7);
    if (!p->m) return nullptr;
    p->hz = p->m->hz, p->marcos = p->m->marcos;
    return p;
  }
  if (midi::es_midi(ruta)) {
    std::string b;
    {
      std::lock_guard<std::mutex> l(cual_banco);
      b = banco;
    }
    std::unique_ptr<DeNotas> p(new DeNotas);
    const int r = p->abrir(ruta, b.c_str());
    if (error) *error = r;
    if (r != 0) return nullptr;
    p->s.sala = con_sala.load();
    return p;
  }
  {
    std::unique_ptr<Propio> p(new Propio);
    if (p->abrir(ruta)) return p;
  }
#if defined(__ANDROID__)
  std::unique_ptr<DeAndroid> p(new DeAndroid);
  if (p->abrir(ruta)) return p;
#endif
  return nullptr;
}

double de_semitonos(double s) { return std::pow(2.0, s / 12.0); }

// ---- El que suena -----------------------------------------------------------

constexpr int kAnillo = 1 << 16, kPaso = 512, kMotas = 4096;
constexpr int kDirecto = 0, kFino = 1, kLigero = 2;

/// En qué punto del archivo está el marco número [sale] de los que han salido.
struct Mota {
  std::atomic<int64_t> sale{0}, en{0};
  std::atomic<float> va{1};
};

class Toque {
 public:
  explicit Toque(std::unique_ptr<Origen> o) : efecto(o->hz), o_(std::move(o)), hz_(o_->hz) {}

  ~Toque() {
    acaba_ = true;
    if (hilo_.joinable()) hilo_.join();
    if (hay_aparato_) ma_device_uninit(&d_);
  }

  bool empezar(bool aparato) {
    de_mentira_ = !aparato;
    if (aparato) {
      ma_device_config c = ma_device_config_init(ma_device_type_playback);
      c.playback.format = ma_format_f32;
      c.playback.channels = 2;
      c.sampleRate = ma_uint32(hz_);
      c.dataCallback = [](ma_device* d, void* s, const void*, ma_uint32 n) { static_cast<Toque*>(d->pUserData)->recoger(static_cast<float*>(s), int(n)); };
      c.pUserData = this;
      c.performanceProfile = par::rapido() ? ma_performance_profile_low_latency : ma_performance_profile_conservative;
      c.aaudio.usage = ma_aaudio_usage_media;
      c.aaudio.contentType = ma_aaudio_content_type_music;
      if (ma_device_init(nullptr, &c, &d_) != MA_SUCCESS) return false;
      hay_aparato_ = true;
      // Los de Bluetooth y los HDMI se pueden quitar a medias: miniaudio cambia al altavoz que toque.
      if (ma_device_start(&d_) != MA_SUCCESS) return false;
    }
    hilo_ = std::thread([this] { bucle(); });
    return true;
  }

  /// Antes de la música, [golpes] clics cada [cada] marcos; con [compas], el primero de cada uno es más agudo. [hasta]: dónde se acaba, o -1.
  /// Espera a tener algo preparado, para que empiece en su sitio.
  void entrada(int golpes, int cada, int compas, int64_t hasta) {
    hasta_ = hasta;
    ir(sitio());
    for (int i = 0; i < 1500 && !(quieto() && (hay() > hz_ / 8 || ultimo_)); i++) dormir(1);
    cada_ = std::max(1, cada), compas_ = compas;
    previo_va_ = 0;
    previo_ = int64_t(golpes) * cada;
    avisa_ = true;
  }
  int preparado() const { return int(previo_va_.load() / std::max(1, cada_.load())); }

  void sonar(bool si) {
    if (si && fin_.load()) ir(a_ >= 0 ? a_.load() : 0);
    suena_ = si;
  }
  void ir(int64_t marco) {
    marco = std::max<int64_t>(0, std::min(marco, o_->marcos));
    fin_ = false;
    pedido_en_ = marco;
    pedido_++;
  }
  void trozo(int64_t a, int64_t b) {
    if (b - a < hz_ / 10) a = b = -1;
    a_ = a, b_ = b;
    // Lo que ya estaba preparado iba por el camino de antes.
    ir(a >= 0 && (sitio() < a || sitio() >= b) ? a : sitio());
  }

  std::atomic<float> semitonos{0}, velocidad{1}, volumen{1};
  efectos::Cadena efecto;
  std::atomic<int> motor_pedido{0};  // 0, el que pueda; kFino o kLigero

  int hz() const { return hz_; }
  midi::Sinte* sinte() { return o_->sinte(); }
  par::Mezcla* mezcla() { return o_->mezcla(); }
  int64_t marcos() const { return o_->marcos; }
  int lados() const { return o_->lados; }

  /// El marco del archivo que se oye.
  int64_t sitio() const {
    // Un salto que aún no ha llegado al altavoz ya cuenta.
    if (hecho_.load() != pedido_.load()) return pedido_en_.load();
    const int64_t s = salido_.load();
    int64_t mejor = pedido_en_.load(), de = -1;
    double va = 0;
    const int64_t ultima = motas_n_.load();
    for (int64_t i = ultima - 1; i >= std::max<int64_t>(0, ultima - kMotas + 8); i--) {
      const Mota& m = motas_[size_t(i % kMotas)];
      if (m.sale.load() <= s) {
        mejor = m.en.load(), de = m.sale.load(), va = m.va.load();
        break;
      }
    }
    if (de < 0) return mejor;
    int64_t r = mejor + int64_t(double(s - de) * va);
    const int64_t a = a_.load(), b = b_.load();
    if (a >= 0 && mejor < b && r >= b) r = a + (r - b) % (b - a);
    return std::min(r, o_->marcos);
  }

  void estado(double* p) {
    p[0] = double(sitio()) * 1000 / hz_;
    p[1] = suena_.load() ? 1 : 0;
    p[2] = fin_.load() ? 1 : 0;
    p[3] = pico_[0].exchange(0);
    p[4] = pico_[1].exchange(0);
    p[5] = motor_.load();
    p[6] = carga_.load();
    p[7] = huecos_.load();
    p[8] = falla_.load() ? 1 : 0;
  }

  /// Lo que pide el altavoz. Nunca espera a nadie.
  void recoger(float* s, int n) {
    while (n > kTrozo) {
      recoger(s, kTrozo);
      s += kTrozo * 2, n -= kTrozo;
    }
    dar(s, n);
    par::suena(limpio_.data(), n);
    par::oirme(s, n, hz_);
  }

 private:
  static constexpr int kTrozo = 2048;

  void dar(float* s, int n) {
    std::memset(s, 0, size_t(n) * 8);
    std::memset(limpio_.data(), 0, size_t(n) * 8);
    const bool callar = !suena_.load() || vaciar_.load();
    const float paso = 1.f / float(hz_ / 150);
    int64_t r = r_.load(std::memory_order_relaxed);
    const int64_t w = w_.load(std::memory_order_acquire);
    const float quiere = volumen.load();
    int i = 0;
    // Los clics de la entrada van en el mismo hilo que la música: no se pueden descuadrar.
    const int64_t previo = previo_.load(std::memory_order_acquire);
    if (!callar && previo_va_.load(std::memory_order_relaxed) < previo) {
      int64_t p = previo_va_.load(std::memory_order_relaxed);
      const int cada = cada_.load(), compas = compas_.load();
      for (; i < n && p < previo; i++, p++) s[2 * i] = s[2 * i + 1] = par::clic(int(p % cada), hz_, compas > 0 && p / cada % compas == 0);
      previo_va_.store(p, std::memory_order_relaxed);
      if (p < previo) return;
    }
    if (!callar && avisa_.load(std::memory_order_relaxed)) {
      par::empieza(i);
      avisa_.store(false, std::memory_order_relaxed);
    }
    const int desde = i;
    float sube = sube_;
    for (; i < n; i++) {
      sube_ = callar ? std::max(0.f, sube_ - paso) : std::min(1.f, sube_ + paso);
      if (callar && sube_ == 0) break;
      if (r >= w) break;
      const float* x = &anillo_[size_t(r % kAnillo) * 2];
      limpio_[size_t(2 * i)] = x[0] * sube_, limpio_[size_t(2 * i + 1)] = x[1] * sube_;
      s[2 * i] = x[0], s[2 * i + 1] = x[1];
      r++;
    }
    if (efecto.hay() || afecta_) {
      efecto.hacer(s + 2 * desde, i - desde);
      // Al quitarlos, aún les falta volver poco a poco a su sitio.
      afecta_ = efecto.hay() ? hz_ : std::max(0, afecta_ - (i - desde));
    }
    for (int k = desde; k < i; k++) {
      // Al final, para que el eco de sala también se calle con la pausa.
      sube = callar ? std::max(0.f, sube - paso) : std::min(1.f, sube + paso);
      vol_ += (quiere - vol_) * 0.002f;
      s[2 * k] *= vol_ * sube, s[2 * k + 1] *= vol_ * sube;
      tope_.hacer(s + 2 * k);
      picos_[0] = std::max(picos_[0], std::fabs(s[2 * k])), picos_[1] = std::max(picos_[1], std::fabs(s[2 * k + 1]));
    }
    if (r >= w && !callar && i < n) {
      sube_ = 0;
      if (!ultimo_.load()) huecos_++;
    }
    // Callado no se toca: puede estar moviéndolo el otro hilo.
    if (i > desde) {
      salido_ = r;
      r_.store(r, std::memory_order_release);
    }
    if (vaciar_.load() && (sube_ == 0 || r >= w)) sube_ = 0, callado_ = true;
    for (int c = 0; c < 2; c++) {
      if (picos_[c] > pico_[c].load()) pico_[c] = picos_[c];
      picos_[c] = 0;
    }
  }

 public:
  bool llega_al_final() const { return ultimo_.load() && r_.load() >= w_.load(); }
  int hay() const { return int(w_.load() - r_.load()); }
  bool quieto() const { return hecho_.load() == pedido_.load(); }

 private:
  static double ahora() { return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count(); }
  static void dormir(int ms) { std::this_thread::sleep_for(std::chrono::milliseconds(ms)); }

  void bucle() {
    int visto = -1;
    motor_ = kDirecto;
    while (!acaba_) {
      const int p = pedido_.load();
      if (p != visto) {
        if (visto >= 0) {
          // Se baja el volumen de lo que está sonando y se tira lo preparado.
          callado_ = false;
          vaciar_ = true;
          // Si el altavoz no pide nada (se ha quitado, o es una prueba), no se espera para siempre.
          for (int i = 0; i < 60 && !callado_ && !acaba_ && !de_mentira_; i++) dormir(2);
        }
        // En pausa o de prueba nadie recoge: el puntero lo mueve este hilo, con el altavoz callado.
        r_ = w_.load();
        salido_ = w_.load();
        en_ = double(pedido_en_.load());
        ultimo_ = false;
        if (!o_->ir(int64_t(en_))) falla_ = true;
        lee_ = en_;
        cruce_.clear();
        cruzado_ = 0;
        apuntar(0);
        preparar(true);
        visto = p;
        hecho_ = p;
        vaciar_ = false;
      }
      // Cuanto menos haya preparado, antes se nota un cambio; con menos de esto, una tableta lenta se corta.
      if (hay() > hz_ / 4 || ultimo_) {
        if (ultimo_ && r_.load() >= w_.load() && suena_.load()) suena_ = false, fin_ = true;
        dormir(5);
        continue;
      }
      un_poco();
    }
  }

  int el_que_toca() const {
    if (o_->sinte()) return kDirecto;
    if (std::fabs(semitonos.load()) < 0.005f && std::fabs(velocidad.load() - 1.f) < 0.002f) return kDirecto;
    const int m = motor_pedido.load();
    return m == kFino || m == kLigero ? m : lento_ ? kLigero : kFino;
  }

  /// Pone el motor que hace falta y lo deja justo en [en_].
  void preparar(bool de_nuevo) {
    const int m = el_que_toca();
    if (m == kDirecto) {
      motor_ = m;
      if (!de_nuevo) o_->ir(int64_t(lee_ = std::floor(en_)));
      return;
    }
    if (!rb_ || motor_.load() != m) {
      using R = RubberBandStretcher;
      rb_.reset(new R(size_t(hz_), 2,
                      R::OptionProcessRealTime | R::OptionThreadingNever | R::OptionPitchHighConsistency | R::OptionChannelsTogether |
                          (m == kFino ? R::OptionEngineFiner : R::OptionEngineFaster)));
      rb_->setMaxProcessSize(kPaso);
    } else {
      rb_->reset();
    }
    motor_ = m;
    ajustar();
    if (!de_nuevo) o_->ir(int64_t(lee_ = std::floor(en_)));
    // Lo que tarda en arrancar se llena de silencio y luego se tira.
    int relleno = int(rb_->getPreferredStartPad());
    std::vector<float> cero(kPaso, 0.f);
    const float* c[2] = {cero.data(), cero.data()};
    while (relleno > 0) {
      const int k = std::min(relleno, kPaso);
      rb_->process(c, size_t(k), false);
      relleno -= k;
    }
    tirar_ = int(rb_->getStartDelay());
  }

  void ajustar() {
    const double v = velocidad.load(), t = de_semitonos(semitonos.load());
    if (rb_->getTimeRatio() != 1 / v) rb_->setTimeRatio(1 / v);
    if (rb_->getPitchScale() != t) rb_->setPitchScale(t);
  }

  /// Lee del archivo dando la vuelta en el trozo que se repite. Menos de los pedidos: se acabó.
  int leer(float* p, int n) {
    int hechos = 0, vacias = 0;
    while (hechos < n) {
      const double a = double(a_.load()), b = double(b_.load()), antes = lee_;
      int k = n - hechos;
      const int64_t tope = hasta_.load();
      if (tope >= 0) {
        k = std::min(k, int(std::max(0.0, std::ceil((double(tope) - lee_) / o_->paso()))));
        if (k == 0) break;
      }
      if (a >= 0 && lee_ < b) k = std::max(1, int(std::min(double(k), std::ceil((b - lee_) / o_->paso()))));
      const int l = o_->leer(p + hechos * 2, k);
      hechos += l, lee_ += l * o_->paso();
      vacias = l ? 0 : vacias + 1;
      const bool vuelta = a >= 0 && ((antes < b && lee_ >= b) || l < k);
      if (vuelta && vacias < 2) {
        o_->ir(int64_t(lee_ = a));
      } else if (l < k) {
        break;
      }
    }
    return hechos;
  }

  void apuntar(float va) {
    const int64_t i = motas_n_.load();
    Mota& m = motas_[size_t(i % kMotas)];
    m.sale = w_.load(), m.en = int64_t(en_), m.va = va;
    motas_n_ = i + 1;
  }

  void un_poco() {
    const double t0 = ahora();
    const int m = el_que_toca();
    if (m != motor_.load()) {
      // Se funde lo que venía con lo nuevo, para que no se note el cambio.
      const int n = hz_ / 100;
      std::vector<float> antes;
      const double desde = en_;
      for (int i = 0; i < 40 && int(antes.size()) < n * 2 && !ultimo_; i++) sacar(antes);
      en_ = desde;
      const bool acababa = ultimo_;
      ultimo_ = false;
      preparar(false);
      if (!acababa) antes.resize(size_t(std::min<int>(n * 2, int(antes.size())))), cruce_ = std::move(antes);
    }
    if (motor_.load() != kDirecto) ajustar();
    fuera_.clear();
    const double en = en_;
    sacar(fuera_);
    const int n = int(fuera_.size() / 2);
    if (n == 0) return;
    const int largo = int(cruce_.size() / 2);
    if (largo) {
      const int k = std::min(n, largo);
      for (int i = 0; i < k; i++) {
        const float x = float(cruzado_ + i) / float(largo + cruzado_);
        for (int c = 0; c < 2; c++) fuera_[size_t(2 * i + c)] = fuera_[size_t(2 * i + c)] * x + cruce_[size_t(2 * i + c)] * (1 - x);
      }
      cruce_.erase(cruce_.begin(), cruce_.begin() + k * 2);
      cruzado_ = cruce_.empty() ? 0 : cruzado_ + k;
    }
    // Se apunta en qué punto del archivo empieza esto, y se deja en el anillo.
    const double ya = en_;
    en_ = en;
    apuntar(velocidad.load());
    en_ = ya;
    const int64_t w = w_.load();
    const int hasta = kAnillo - int(w % kAnillo), k = std::min(n, hasta);
    std::memcpy(&anillo_[size_t(w % kAnillo) * 2], fuera_.data(), size_t(k) * 8);
    std::memcpy(anillo_.data(), fuera_.data() + k * 2, size_t(n - k) * 8);
    w_.store(w + n, std::memory_order_release);
    medir(ahora() - t0, double(n) / hz_);
  }

  /// Un paso más de sonido ya cambiado. Avanza [en_].
  void sacar(std::vector<float>& s) {
    int n;
    if (motor_.load() == kDirecto) {
      const size_t va = s.size();
      s.resize(va + kPaso * 2);
      n = leer(&s[va], kPaso);
      s.resize(va + size_t(n) * 2);
      if (n < kPaso) ultimo_ = true;
      avanzar(n * o_->paso());
      return;
    }
    for (int vueltas = 0; vueltas < 64; vueltas++) {
      n = rb_->available();
      if (n != 0) break;
      const int l = leer(entra_.data(), kPaso);
      for (int i = 0; i < l; i++) izq_[size_t(i)] = entra_[size_t(2 * i)], der_[size_t(i)] = entra_[size_t(2 * i + 1)];
      const float* c[2] = {izq_.data(), der_.data()};
      rb_->process(c, size_t(l), l < kPaso);
      if (l < kPaso) acabado_ = true;
    }
    if (n < 0 || (n == 0 && acabado_)) {
      acabado_ = false;
      ultimo_ = true;
      return;
    }
    while ((n = rb_->available()) > 0) {
      n = std::min(n, 4096);
      sale_[0].resize(size_t(n)), sale_[1].resize(size_t(n));
      float* q[2] = {sale_[0].data(), sale_[1].data()};
      n = int(rb_->retrieve(q, size_t(n)));
      int i = std::min(n, tirar_);
      tirar_ -= i;
      const int utiles = n - i;
      for (; i < n; i++) s.push_back(q[0][i]), s.push_back(q[1][i]);
      avanzar(utiles * double(velocidad.load()));
    }
    // Aquí se sabe que ha salido todo lo que tenía dentro.
    if (acabado_ && rb_->available() < 0) acabado_ = false, ultimo_ = true;
  }

  void avanzar(double n) {
    const double antes = en_;
    en_ += n;
    const double a = double(a_.load()), b = double(b_.load());
    if (a >= 0 && antes < b && en_ >= b) en_ = a + std::fmod(en_ - b, b - a);
  }

  /// Si este aparato no puede con el motor bueno, se pasa al ligero antes de que se corte.
  void medir(double tarda, double dura) {
    gasta_ += tarda, hace_ += dura;
    if (hace_ < 1.5) return;
    const double c = gasta_ / hace_;
    carga_ = float(c);
    if (motor_.load() == kFino && c > 0.8) lento_ = true;
    gasta_ = hace_ = 0;
  }

  std::unique_ptr<Origen> o_;
  const int hz_;
  ma_device d_;
  bool hay_aparato_ = false, de_mentira_ = false;
  std::thread hilo_;
  std::atomic<bool> acaba_{false}, suena_{false}, fin_{false}, vaciar_{false}, callado_{false}, ultimo_{false}, falla_{false};
  std::atomic<int> pedido_{0}, hecho_{-1}, motor_{0}, huecos_{0};
  std::atomic<int64_t> pedido_en_{0}, a_{-1}, b_{-1}, w_{0}, r_{0}, salido_{0}, motas_n_{0};
  std::atomic<float> carga_{0};
  std::atomic<float> pico_[2] = {{0}, {0}};
  std::vector<float> anillo_ = std::vector<float>(size_t(kAnillo) * 2);
  std::vector<Mota> motas_ = std::vector<Mota>(kMotas);

  std::atomic<int64_t> previo_{0}, previo_va_{0}, hasta_{-1};
  std::atomic<int> cada_{1}, compas_{0};
  std::atomic<bool> avisa_{false};

  // Del hilo de audio.
  std::vector<float> limpio_ = std::vector<float>(size_t(kTrozo) * 2);
  float sube_ = 0, vol_ = 1, picos_[2] = {0, 0};
  efectos::Tope tope_{hz_};
  int afecta_ = 0;

  // Del hilo que estira.
  std::unique_ptr<RubberBandStretcher> rb_;
  double en_ = 0, lee_ = 0, gasta_ = 0, hace_ = 0;
  int tirar_ = 0, cruzado_ = 0;
  bool lento_ = false, acabado_ = false;
  std::vector<float> fuera_, cruce_, entra_ = std::vector<float>(kPaso * 2), izq_ = std::vector<float>(kPaso), der_ = std::vector<float>(kPaso), sale_[2];
};

std::mutex cierre;
std::unique_ptr<Toque> actual;

FILE* abrir_archivo(const char* ruta, const char* modo) {
#if defined(_WIN32)
  wchar_t w[2048], m[8];
  if (!MultiByteToWideChar(CP_UTF8, 0, ruta, -1, w, 2048) || !MultiByteToWideChar(CP_UTF8, 0, modo, -1, m, 8)) return nullptr;
  return _wfopen(w, m);
#else
  return std::fopen(ruta, modo);
#endif
}

struct Cierra {
  void operator()(FILE* f) const { std::fclose(f); }
};

bool cabecera_wav(FILE* f, int hz, uint32_t datos) {
  uint8_t h[44];
  auto p = [&](int i, uint32_t v, int n) {
    for (int k = 0; k < n; k++) h[i + k] = uint8_t(v >> (8 * k));
  };
  std::memcpy(h, "RIFF", 4), p(4, 36 + datos, 4), std::memcpy(h + 8, "WAVEfmt ", 8), p(16, 16, 4), p(20, 1, 2), p(22, 2, 2), p(24, uint32_t(hz), 4);
  p(28, uint32_t(hz) * 6, 4), p(32, 6, 2), p(34, 24, 2), std::memcpy(h + 36, "data", 4), p(40, datos, 4);
  return std::fseek(f, 0, SEEK_SET) == 0 && std::fwrite(h, 1, 44, f) == 44;
}

}  // namespace

/// Abre un archivo, parado al principio, y cierra el que hubiera. Lo que dura en milésimas; -1, no suena el altavoz; -2, no se entiende; -4, es un
/// MIDI y no hay banco de sonidos; -5, el banco no vale; -6, no cabe en la memoria.
/// [altavoz] a 0: sin sonido, para las pruebas (se saca con atril_tocar_sacar).
EXPORTAR int64_t atril_tocar_abrir(const char* ruta, int altavoz) {
  int error;
  std::unique_ptr<Origen> o = abrir_origen(ruta, &error);
  if (!o) return error;
  std::unique_ptr<Toque> t(new Toque(std::move(o)));
  const int64_t ms = t->marcos() * 1000 / t->hz();
  std::lock_guard<std::mutex> l(cierre);
  actual.reset();
  if (!t->empezar(altavoz != 0)) return -1;
  actual = std::move(t);
  return ms;
}

EXPORTAR void atril_tocar_cerrar() {
  std::lock_guard<std::mutex> l(cierre);
  actual.reset();
}

EXPORTAR void atril_tocar_sonar(int si) {
  std::lock_guard<std::mutex> l(cierre);
  if (actual) actual->sonar(si != 0);
}

EXPORTAR void atril_tocar_ir(double ms) {
  std::lock_guard<std::mutex> l(cierre);
  if (actual) actual->ir(int64_t(ms * actual->hz() / 1000));
}

/// [motor]: 0, el que pueda este aparato; 1, el bueno; 2, el ligero.
EXPORTAR void atril_tocar_como(double semitonos, double velocidad, double volumen, int motor) {
  std::lock_guard<std::mutex> l(cierre);
  if (!actual) return;
  actual->semitonos = float(std::max(-24.0, std::min(24.0, semitonos)));
  actual->velocidad = float(std::max(0.2, std::min(4.0, velocidad)));
  actual->volumen = float(std::max(0.0, std::min(4.0, volumen)));
  actual->motor_pedido = motor;
  if (midi::Sinte* s = actual->sinte()) s->semitonos = int(std::lround(semitonos)), s->velocidad = actual->velocidad.load();
}

/// Los efectos de lo que esté abierto, en el orden de efectos::Cual.
EXPORTAR void atril_tocar_efectos(const float* p) {
  std::lock_guard<std::mutex> l(cierre);
  if (actual) actual->efecto.poner(p);
}

/// Herzios y canales del archivo abierto. 0 si no hay.
EXPORTAR int atril_tocar_datos(int32_t* p) {
  std::lock_guard<std::mutex> l(cierre);
  if (!actual) return 0;
  p[0] = actual->hz(), p[1] = actual->lados();
  return 1;
}

/// El banco de sonidos (SF2 o SF3) para los MIDI que se abran desde ahora.
EXPORTAR void atril_midi_banco(const char* ruta) {
  std::lock_guard<std::mutex> l(cual_banco);
  banco = ruta;
}

/// El eco de sala de los MIDI.
EXPORTAR void atril_midi_sala(int si) {
  con_sala = si != 0;
  std::lock_guard<std::mutex> l(cierre);
  if (actual && actual->sinte()) actual->sinte()->sala = si != 0;
}

/// Las partes del MIDI abierto, una por renglón: programa, percusión, canal, notas y nombre, separados por tabuladores. Lo que ocupa; 0, no es un MIDI.
EXPORTAR int atril_midi_partes(char* s, int cabe) {
  std::lock_guard<std::mutex> l(cierre);
  midi::Sinte* m = actual ? actual->sinte() : nullptr;
  if (!m) return 0;
  std::string r;
  for (const midi::Parte& p : m->pieza.partes) {
    r += std::to_string(p.programa) + '\t' + (p.percusion ? '1' : '0') + '\t' + std::to_string(p.canal) + '\t' + std::to_string(p.notas) + '\t';
    for (const char c : p.nombre) r += uint8_t(c) < 32 ? ' ' : c;
    r += '\n';
  }
  if (int(r.size()) <= cabe) std::memcpy(s, r.data(), r.size());
  return int(r.size());
}

/// El volumen de una parte del MIDI abierto, de 0 a 2.
EXPORTAR void atril_midi_volumen(int parte, double v) {
  std::lock_guard<std::mutex> l(cierre);
  midi::Sinte* m = actual ? actual->sinte() : nullptr;
  if (m && parte >= 0 && size_t(parte) < m->pieza.partes.size()) m->volumen[size_t(parte)] = float(std::max(0.0, std::min(2.0, v)));
}

/// Repite de [a] a [b], en milésimas. Negativo, nada.
EXPORTAR void atril_tocar_trozo(double a, double b) {
  std::lock_guard<std::mutex> l(cierre);
  if (!actual) return;
  const double k = actual->hz() / 1000.0;
  if (a < 0) actual->trozo(-1, -1);
  else actual->trozo(int64_t(a * k), std::min(int64_t(b * k), actual->marcos()));
}

/// [p], de 9: por dónde va (ms), si suena, si ha llegado al final, picos izquierdo y derecho, motor, lo que trabaja (1, todo), cortes y si falla.
/// 0 si no hay nada abierto.
EXPORTAR int atril_tocar_estado(double* p) {
  std::lock_guard<std::mutex> l(cierre);
  if (!actual) return 0;
  actual->estado(p);
  return 1;
}

/// Para las pruebas: hace de altavoz. Los marcos que ha dado, en estéreo.
EXPORTAR int atril_tocar_sacar(float* s, int n) {
  std::lock_guard<std::mutex> l(cierre);
  if (!actual) return 0;
  int hechos = 0;
  while (hechos < n) {
    for (int i = 0; i < 4000 && (!actual->quieto() || (actual->hay() < 256 && !actual->llega_al_final() && !(actual->hay() > 0 && i > 200))); i++)
      std::this_thread::sleep_for(std::chrono::milliseconds(1));
    const int k = std::min(256, std::min(n - hechos, actual->hay()));
    if (k <= 0) break;
    actual->recoger(s + hechos * 2, k);
    hechos += k;
  }
  return hechos;
}

/// El dibujo del sonido: [n] alturas, de 0 a 1. [van], por mil; negativo, para dejarlo.
EXPORTAR int atril_onda(const char* ruta, float* s, int n, int32_t* van) {
  std::unique_ptr<Origen> o = abrir_origen(ruta);
  if (!o) return kNoLee;
  auto* v = reinterpret_cast<std::atomic<int32_t>*>(van);
  std::fill(s, s + n, 0.f);
  if (midi::Sinte* m = o->sinte()) {
    // De un MIDI se dibujan las notas: tocarlo entero para esto tardaría.
    std::vector<std::pair<int, float>> suenan;
    size_t i = 0;
    const auto& l = m->pieza.sucesos;
    for (int x = 0; x < n; x++) {
      const double hasta = m->pieza.dura * (x + 1) / n;
      float q = 0;
      for (const auto& p : suenan) q += p.second * 0.6f;
      for (; i < l.size() && l[i].ms < hasta; i++) {
        const int cual = l[i].parte * 128 + l[i].a;
        if (l[i].tipo == 0x90) q += float(l[i].b) * float(l[i].b), suenan.emplace_back(cual, float(l[i].b) * float(l[i].b));
        if (l[i].tipo != 0x80) continue;
        for (size_t k = 0; k < suenan.size(); k++) {
          if (suenan[k].first != cual) continue;
          suenan.erase(suenan.begin() + long(k));
          break;
        }
      }
      s[x] = std::sqrt(q);
    }
    const float mas = *std::max_element(s, s + n);
    for (int x = 0; x < n && mas > 0; x++) s[x] = s[x] / mas * 0.9f;
    return 0;
  }
  std::vector<float> b(8192);
  int64_t va = 0;
  int k;
  while ((k = o->leer(b.data(), 4096)) > 0) {
    for (int i = 0; i < k; i++) {
      float& x = s[std::min<int64_t>(n - 1, (va + i) * n / o->marcos)];
      x = std::max(x, std::max(std::fabs(b[size_t(2 * i)]), std::fabs(b[size_t(2 * i + 1)])));
    }
    va += k;
    int32_t antes = v->load();
    while (antes >= 0 && !v->compare_exchange_weak(antes, int32_t(std::min<int64_t>(1000, va * 1000 / o->marcos)))) {
    }
    if (antes < 0) return kCancelado;
  }
  return 0;
}

/// Guarda en un WAV de 24 bits lo que se oye con ese tono y esa velocidad, siempre con el motor bueno. Entre [a] y [b] ms; [b] negativo, hasta el final.
/// [mezcla], de [partes]: el volumen de cada parte, si es un MIDI. [con]: los efectos, o null.
EXPORTAR int atril_tocar_guardar(const char* de, const char* a_donde, double semitonos, double velocidad, double a, double b, const float* mezcla, int partes,
                                 const float* con, int32_t* van) {
  int error;
  std::unique_ptr<Origen> o = abrir_origen(de, &error);
  if (!o) return error;
  midi::Sinte* notas = o->sinte();
  if (notas) {
    notas->semitonos = int(std::lround(semitonos)), notas->velocidad = float(velocidad);
    for (int i = 0; i < partes && size_t(i) < notas->pieza.partes.size(); i++) notas->volumen[size_t(i)] = mezcla[i];
  }
  std::unique_ptr<FILE, Cierra> f(abrir_archivo(a_donde, "wb+"));
  if (!f || !cabecera_wav(f.get(), o->hz, 0)) return kNoEscribe;
  auto* v = reinterpret_cast<std::atomic<int32_t>*>(van);
  const int64_t desde = std::max<int64_t>(0, int64_t(a * o->hz / 1000)), hasta = b < 0 ? o->marcos : std::min(o->marcos, int64_t(b * o->hz / 1000));
  if (hasta <= desde) return kNoLee;
  // Un WAV no pasa de 4 GB.
  if (double(hasta - desde) / velocidad * 6 > 4.0e9) return kNoEscribe;
  const bool directo = notas || (std::fabs(semitonos) < 0.005 && std::fabs(velocidad - 1) < 0.002);
  using R = RubberBandStretcher;
  std::unique_ptr<R> r;
  if (!directo) {
    r.reset(new R(size_t(o->hz), 2, R::OptionProcessOffline | R::OptionThreadingNever | R::OptionEngineFiner | R::OptionPitchHighQuality | R::OptionChannelsTogether,
                  1 / velocidad, de_semitonos(semitonos)));
    r->setExpectedInputDuration(size_t(hasta - desde));
    r->setMaxProcessSize(4096);
  }
  std::vector<float> x(8192), izq(4096), der(4096), s, junto;
  std::vector<uint8_t> bytes;
  uint32_t datos = 0;
  const bool dos_veces = notas || o->mezcla();
  // Los MIDI y las mezclas se tocan dos veces: la primera, para saber lo fuerte que suena y que no se recorte.
  float pico = 0, gana = 1;
  efectos::Cadena efecto(o->hz);
  efectos::Tope tope(o->hz);
  if (con) efecto.poner(con);
  auto escribir = [&](const float* i, const float* d, int salto, int n) {
    bytes.clear();
    if (con) {
      junto.resize(size_t(n) * 2);
      for (int k = 0; k < n; k++) junto[size_t(2 * k)] = i[k * salto] * gana, junto[size_t(2 * k + 1)] = d[k * salto] * gana;
      efecto.hacer(junto.data(), n);
    }
    for (int k = 0; k < n; k++) {
      float s[2] = {i[k * salto] * gana, d[k * salto] * gana};
      if (con) {
        s[0] = junto[size_t(2 * k)], s[1] = junto[size_t(2 * k + 1)];
        tope.hacer(s);
      }
      for (const float q : s) {
        const int32_t e = int32_t(std::lround(std::max(-1.f, std::min(1.f, q)) * 8388607.f));
        bytes.push_back(uint8_t(e)), bytes.push_back(uint8_t(e >> 8)), bytes.push_back(uint8_t(e >> 16));
      }
    }
    datos += uint32_t(bytes.size());
    return std::fwrite(bytes.data(), 1, bytes.size(), f.get()) == bytes.size();
  };
  for (int pasada = directo && !dos_veces ? 1 : 0; pasada < 2; pasada++) {
    if (dos_veces && pasada == 1 && pico > 0.98f) gana = 0.98f / pico;
    if (!o->ir(desde)) return kNoLee;
    double va = double(desde);
    bool fin = false;
    while (!fin) {
      const int n = o->leer(x.data(), std::max(1, int(std::min(4096.0, std::ceil((double(hasta) - va) / o->paso())))));
      va += n * o->paso();
      fin = n == 0 || va >= double(hasta);
      const double parte = (va - double(desde)) / double(hasta - desde);
      int32_t antes = v->load();
      const int32_t ahora = int32_t(1000 * (directo && dos_veces ? (parte + pasada) / 2 : directo ? parte : pasada == 0 ? parte * 0.15 : 0.15 + parte * 0.85));
      while (antes >= 0 && !v->compare_exchange_weak(antes, ahora)) {
      }
      if (antes < 0) return kCancelado;
      if (directo) {
        if (pasada == 0) {
          for (int i = 0; i < 2 * n; i++) pico = std::max(pico, std::fabs(x[size_t(i)]));
          continue;
        }
        if (n && !escribir(x.data(), x.data() + 1, 2, n)) return kNoEscribe;
        continue;
      }
      for (int i = 0; i < n; i++) izq[size_t(i)] = x[size_t(2 * i)], der[size_t(i)] = x[size_t(2 * i + 1)];
      const float* c[2] = {izq.data(), der.data()};
      if (pasada == 0) {
        r->study(c, size_t(n), fin);
        continue;
      }
      r->process(c, size_t(n), fin);
      int hay;
      while ((hay = r->available()) > 0) {
        hay = std::min(hay, 4096);
        s.resize(8192);
        float* q[2] = {s.data(), s.data() + 4096};
        hay = int(r->retrieve(q, size_t(hay)));
        if (!escribir(q[0], q[1], 1, hay)) return kNoEscribe;
      }
    }
  }
  return cabecera_wav(f.get(), o->hz, datos) && std::fflush(f.get()) == 0 ? 0 : kNoEscribe;
}

int acompanar_empezar(const char* ruta, int hz);

/// Empieza a apuntar en [ruta] lo que da el reproductor y toca lo que esté abierto, con [golpes] clics antes, cada [cada] ms. La toma ya se está
/// grabando. [hasta]: dónde se para, en ms; negativo, al final. 0 si va bien.
EXPORTAR int atril_par_empezar(const char* ruta, int golpes, double cada, int compas, double hasta) {
  std::lock_guard<std::mutex> l(cierre);
  if (!actual) return -3;
  const double k = actual->hz() / 1000.0;
  actual->entrada(golpes, int(std::lround(cada * k)), compas, hasta < 0 ? -1 : int64_t(hasta * k));
  const int r = acompanar_empezar(ruta, actual->hz());
  if (r == 0) actual->sonar(true);
  return r;
}

/// Cuántos clics de la entrada han sonado ya.
EXPORTAR int atril_par_golpe() {
  std::lock_guard<std::mutex> l(cierre);
  return actual ? actual->preparado() : 0;
}

/// Los volúmenes y el retraso de la mezcla abierta, mientras suena.
EXPORTAR void atril_par_mezcla(double toma, double fondo, double retraso) {
  std::lock_guard<std::mutex> l(cierre);
  par::Mezcla* m = actual ? actual->mezcla() : nullptr;
  if (m) m->toma = float(toma), m->fondo = float(fondo), m->retraso = float(retraso);
}

EXPORTAR int atril_tocar_hz() {
  std::lock_guard<std::mutex> l(cierre);
  return actual ? actual->hz() : 0;
}

/// El pulso de un MIDI en [ms]. [out]: pulsos por minuto y cuántos lleva cada compás. 0 si lo dice.
EXPORTAR int atril_midi_pulso(const char* ruta, double ms, double* out) {
  midi::Pieza p;
  if (!midi::es_midi(ruta) || !midi::leer(ruta, p)) return -2;
  midi::Pieza::Pulso x = p.pulsos.front();
  for (const auto& y : p.pulsos)
    if (y.ms <= ms + 1) x = y;
  // En 6/8 y los de su clase se cuenta de tres en tres.
  const bool compuesto = x.abajo >= 8 && x.arriba % 3 == 0 && x.arriba > 3;
  out[0] = x.negras * x.abajo / 4 / (compuesto ? 3 : 1), out[1] = compuesto ? x.arriba / 3 : x.arriba;
  return 0;
}
