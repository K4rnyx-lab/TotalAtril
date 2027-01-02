// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// La grabadora: del micrófono a un WAV sin comprimir y, al acabar, de ese WAV a MP3, FLAC u Opus.
// Se usa desde Dart (lib/grabacion.dart). El hilo de audio deja las muestras en un anillo y otro hilo las escribe en el disco:
// así un disco lento no corta la grabación. La cabecera del WAV se pone al día cada segundo: si se va la batería, se puede abrir.
#define MA_NO_DECODING
#define MA_NO_ENCODING
#define MA_NO_GENERATION
#define MA_NO_RESOURCE_MANAGER
#define MA_NO_NODE_GRAPH
#define MA_NO_ENGINE
#include "acompanar.h"
#include "miniaudio.h"

#include <FLAC/stream_encoder.h>
#include <lame.h>
#include <ogg/ogg.h>
#include <opus.h>

#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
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

/// Las rutas vienen en UTF-8, también en Windows.
FILE* abrir(const char* ruta, const char* modo) {
#if defined(_WIN32)
  wchar_t r[2048], m[8];
  if (!MultiByteToWideChar(CP_UTF8, 0, ruta, -1, r, 2048) || !MultiByteToWideChar(CP_UTF8, 0, modo, -1, m, 8)) return nullptr;
  return _wfopen(r, m);
#else
  return std::fopen(ruta, modo);
#endif
}

int ir(FILE* f, int64_t a, int desde) {
#if defined(_WIN32)
  return _fseeki64(f, a, desde);
#else
  return fseeko(f, off_t(a), desde);
#endif
}

int64_t donde(FILE* f) {
#if defined(_WIN32)
  return _ftelli64(f);
#else
  return int64_t(ftello(f));
#endif
}

struct Cerrar {
  void operator()(FILE* f) const {
    if (f) std::fclose(f);
  }
};
using Archivo = std::unique_ptr<FILE, Cerrar>;

// ---- WAV --------------------------------------------------------------------

void p16(uint8_t* b, uint32_t v) { b[0] = uint8_t(v), b[1] = uint8_t(v >> 8); }
void p32(uint8_t* b, uint32_t v) { p16(b, v), p16(b + 2, v >> 16); }
uint32_t l16(const uint8_t* b) { return b[0] | uint32_t(b[1]) << 8; }
uint32_t l32(const uint8_t* b) { return l16(b) | l16(b + 2) << 16; }

bool cabecera(FILE* f, int canales, int hz, int bits, uint32_t datos) {
  uint8_t b[44];
  std::memcpy(b, "RIFF", 4), p32(b + 4, datos + 36), std::memcpy(b + 8, "WAVEfmt ", 8), p32(b + 16, 16);
  p16(b + 20, 1), p16(b + 22, canales), p32(b + 24, hz), p32(b + 28, hz * canales * bits / 8), p16(b + 32, canales * bits / 8), p16(b + 34, bits);
  std::memcpy(b + 36, "data", 4), p32(b + 40, datos);
  return ir(f, 0, SEEK_SET) == 0 && std::fwrite(b, 1, 44, f) == 44;
}

int32_t entero(float x, int bits) {
  const float tope = float((int64_t(1) << (bits - 1)) - 1);
  x *= tope;
  return int32_t(std::lrintf(x > tope ? tope : x < -tope ? -tope : x));
}

/// Lo que cabe en un WAV, menos algo de margen. En los Android de 32 bits, la mitad: no saben ir más allá en un archivo.
#if defined(_WIN32)
constexpr int64_t kMaxDatos = 0xFFFF0000LL;
#else
constexpr int64_t kMaxDatos = sizeof(off_t) < 8 ? 0x7FFF0000LL : 0xFFFF0000LL;
#endif

struct Wav {
  Archivo f;
  int canales = 0, hz = 0, bits = 0;
  int64_t marcos = 0, leidos = 0;
  std::vector<uint8_t> trozo;

  bool leer(const char* ruta) {
    f.reset(abrir(ruta, "rb"));
    uint8_t b[24];
    if (!f || std::fread(b, 1, 12, f.get()) != 12 || std::memcmp(b, "RIFF", 4) || std::memcmp(b + 8, "WAVE", 4)) return false;
    while (std::fread(b, 1, 8, f.get()) == 8) {
      const uint32_t n = l32(b + 4);
      if (!std::memcmp(b, "fmt ", 4)) {
        if (n < 16 || std::fread(b, 1, 16, f.get()) != 16) return false;
        canales = int(l16(b + 2)), hz = int(l32(b + 4)), bits = int(l16(b + 14));
        if (ir(f.get(), int64_t(n) - 16 + (n & 1), SEEK_CUR)) return false;
      } else if (!std::memcmp(b, "data", 4)) {
        if (canales < 1 || canales > 2 || hz < 8000 || hz > 192000 || (bits != 16 && bits != 24)) return false;
        // Si se cortó de golpe, manda lo que de verdad hay en el archivo.
        const int64_t aqui = donde(f.get());
        if (ir(f.get(), 0, SEEK_END)) return false;
        const int64_t hay = donde(f.get()) - aqui;
        if (ir(f.get(), aqui, SEEK_SET)) return false;
        marcos = (hay > int64_t(n) && hay - n > hz * canales * bits / 8 * 3 ? int64_t(n) : hay) / (canales * bits / 8);
        return true;
      } else if (ir(f.get(), int64_t(n) + (n & 1), SEEK_CUR)) {
        return false;
      }
    }
    return false;
  }

  /// Muestras de 24 bits a la izquierda de un int32, entrelazadas. Devuelve los marcos.
  int seguir(int32_t* out, int n) {
    if (n > marcos - leidos) n = int(marcos - leidos);
    const int ancho = bits / 8;
    trozo.resize(size_t(n) * canales * ancho);
    n = int(std::fread(trozo.data(), size_t(canales) * ancho, size_t(n), f.get()));
    for (int i = 0; i < n * canales; i++) {
      const uint8_t* p = &trozo[size_t(i) * ancho];
      out[i] = int32_t(ancho == 2 ? l16(p) << 16 : (l16(p) | uint32_t(p[2]) << 16) << 8);
    }
    leidos += n;
    return n;
  }
};

// ---- Grabar -----------------------------------------------------------------

constexpr uint32_t kAnillo = 1 << 19;  // más de cinco segundos en estéreo
std::vector<float> anillo;
std::atomic<uint64_t> entran{0}, salen{0};
std::atomic<bool> escribiendo{false}, pausa{false}, acabar{false}, saturado{false}, cortado{false};
std::atomic<float> pico[2];
std::atomic<int64_t> grabados{0}, perdidos{0};
std::atomic<int> fallo{0};  // 1 el disco, 2 no cabe más en un WAV

ma_context contexto;
ma_device micro;
bool hay_contexto = false, hay_micro = false, de_mentira = false;
int canales = 1, hz = 48000, bits = 16;
std::atomic<float> ganancia{1};
Archivo salida;
std::thread hilo;

void llega(const float* p, uint32_t n) {
  const int c = canales;
  const float g = ganancia.load(std::memory_order_relaxed);
  float alto[2] = {0, 0};
  const bool guarda = escribiendo.load(std::memory_order_acquire) && !pausa.load(std::memory_order_relaxed);
  const uint64_t w = entran.load(std::memory_order_relaxed);
  if (guarda) par::reloj_micro(int64_t(w / uint64_t(c)));
  const bool cabe = w + uint64_t(n) * c - salen.load(std::memory_order_acquire) <= kAnillo;
  for (uint32_t i = 0; i < n * c; i++) {
    const float x = (p ? p[i] : 0) * g, a = std::fabs(x);
    if (a > alto[i % c]) alto[i % c] = a;
    if (guarda && cabe) anillo[(w + i) & (kAnillo - 1)] = x;
  }
  if (guarda && cabe) entran.store(w + uint64_t(n) * c, std::memory_order_release);
  if (guarda && !cabe) perdidos.fetch_add(n, std::memory_order_relaxed);
  for (int k = 0; k < c; k++) {
    if (alto[k] > pico[k].load(std::memory_order_relaxed)) pico[k].store(alto[k], std::memory_order_relaxed);
    if (alto[k] >= 0.995f) saturado.store(true, std::memory_order_relaxed);
  }
}

void al_llegar(ma_device*, void*, const void* in, ma_uint32 n) {
  llega(static_cast<const float*>(in), n);
  par::oye(static_cast<const float*>(in), canales, int(n), hz);
}

void al_avisar(const ma_device_notification* a) {
  if (a->type == ma_device_notification_type_stopped) cortado.store(true);
}

void escribir_disco() {
  const int ancho = bits / 8;
  std::vector<uint8_t> b;
  int64_t datos = 0;
  auto ultima = std::chrono::steady_clock::now();
  for (;;) {
    const bool fin = acabar.load(std::memory_order_acquire);
    const uint64_t r = salen.load(std::memory_order_relaxed), w = entran.load(std::memory_order_acquire);
    uint64_t n = w - r;
    if (n > 65536) n = 65536;
    if (n && !fallo.load()) {
      b.resize(size_t(n) * ancho);
      for (uint64_t i = 0; i < n; i++) {
        const int32_t v = entero(anillo[(r + i) & (kAnillo - 1)], bits);
        p16(&b[size_t(i) * ancho], uint32_t(v));
        if (ancho == 3) b[size_t(i) * ancho + 2] = uint8_t(uint32_t(v) >> 16);
      }
      if (datos + int64_t(b.size()) > kMaxDatos) {
        fallo.store(2);
      } else if (std::fwrite(b.data(), 1, b.size(), salida.get()) != b.size()) {
        fallo.store(1);
      } else {
        datos += int64_t(b.size());
        grabados.store(datos / (ancho * canales), std::memory_order_relaxed);
      }
    }
    salen.store(r + n, std::memory_order_release);
    const auto ya = std::chrono::steady_clock::now();
    if ((fin && !n) || ya - ultima > std::chrono::seconds(1)) {
      ultima = ya;
      // Con el disco lleno, lo grabado hasta ahí tiene que valer.
      const bool bien = cabecera(salida.get(), canales, hz, bits, uint32_t(datos)) && ir(salida.get(), 44 + datos, SEEK_SET) == 0 && std::fflush(salida.get()) == 0;
      if (!bien && !fallo.load()) fallo.store(1);
      if (fin && !n) return;
    }
    if (!n) std::this_thread::sleep_for(std::chrono::milliseconds(20));
  }
}

}  // namespace

/// Prepara el micrófono [aparato] (el número que le da Android, o su puesto en la lista; -1, el que elija el sistema).
/// Lo usan la grabadora y, en sonido.cpp, el afinador y los decibelios.
ma_result abrir_entrada(int aparato, ma_device_config& c, ma_device& d) {
  ma_device_id id;
  std::memset(&id, 0, sizeof id);
  if (aparato >= 0) {
#if defined(__ANDROID__)
    id.aaudio = aparato;
    c.capture.pDeviceID = &id;
#else
    ma_device_info* l;
    ma_uint32 n;
    if (!hay_contexto && ma_context_init(nullptr, 0, nullptr, &contexto) == MA_SUCCESS) hay_contexto = true;
    if (hay_contexto && ma_context_get_devices(&contexto, nullptr, nullptr, &l, &n) == MA_SUCCESS && ma_uint32(aparato) < n) {
      id = l[aparato].id;
      c.capture.pDeviceID = &id;
    }
#endif
  }
  ma_result r = ma_device_init(hay_contexto ? &contexto : nullptr, &c, &d);
  // Un micrófono que no graba en estéreo o que ya no está: el de siempre.
  if (r != MA_SUCCESS && c.capture.pDeviceID) {
    c.capture.pDeviceID = nullptr;
    r = ma_device_init(nullptr, &c, &d);
  }
  return r;
}

EXPORTAR void atril_grabar_cerrar();
EXPORTAR int64_t atril_grabar_parar();

/// Abre el micrófono y empieza a medir, sin guardar nada. [aparato]: el número que le da Android, -1 el de siempre, -2 ninguno (pruebas).
/// Devuelve las muestras por segundo, o un error negativo.
EXPORTAR int atril_grabar_abrir(int canales_, int hz_, int aparato) {
  atril_grabar_cerrar();
  canales = canales_ == 2 ? 2 : 1;
  hz = hz_;
  if (anillo.empty()) anillo.resize(kAnillo);
  pico[0] = pico[1] = 0;
  saturado = false;
  cortado = false;
  if (aparato == -2) {
    de_mentira = true;
    return hz;
  }
  ma_device_config c = ma_device_config_init(ma_device_type_capture);
  c.capture.format = ma_format_f32;
  c.capture.channels = ma_uint32(canales);
  c.sampleRate = ma_uint32(hz);
  c.periodSizeInMilliseconds = par::rapido() ? 5 : 20;
  c.performanceProfile = par::rapido() ? ma_performance_profile_low_latency : ma_performance_profile_conservative;
  // Sin el volumen automático ni el quitarruidos de las llamadas: estropean la música.
  c.aaudio.inputPreset = ma_aaudio_input_preset_voice_recognition;
  c.opensl.recordingPreset = ma_opensl_recording_preset_voice_recognition;
  c.dataCallback = al_llegar;
  c.notificationCallback = al_avisar;
  ma_result r = abrir_entrada(aparato, c, micro);
  if (r != MA_SUCCESS) return r < 0 ? r : -1;
  hay_micro = true;
  r = ma_device_start(&micro);
  if (r != MA_SUCCESS) {
    atril_grabar_cerrar();
    return r < 0 ? r : -1;
  }
  cortado = false;
  return hz;
}

/// Empieza a guardar en [ruta]. 0 si va bien.
EXPORTAR int atril_grabar_empezar(const char* ruta, int bits_) {
  if (escribiendo.load() || (!hay_micro && !de_mentira)) return -1;
  bits = bits_ == 24 ? 24 : 16;
  salida.reset(abrir(ruta, "wb"));
  if (!salida || !cabecera(salida.get(), canales, hz, bits, 0)) {
    salida.reset();
    return -2;
  }
  entran = 0;
  salen = 0;
  grabados = 0;
  perdidos = 0;
  fallo = 0;
  pausa = false;
  acabar = false;
  saturado = false;
  hilo = std::thread(escribir_disco);
  escribiendo.store(true, std::memory_order_release);
  return 0;
}

EXPORTAR void atril_grabar_pausa(int si) { pausa.store(si != 0); }

/// Lo que se amplifica: 1 es como llega.
EXPORTAR void atril_grabar_ganancia(float g) { ganancia.store(g); }

/// Acaba el archivo y sigue midiendo. Devuelve los marcos grabados.
EXPORTAR int64_t atril_grabar_parar() {
  if (!escribiendo.load()) return 0;
  escribiendo.store(false);
  // El hilo de audio puede estar acabando su último trozo.
  std::this_thread::sleep_for(std::chrono::milliseconds(30));
  acabar.store(true, std::memory_order_release);
  hilo.join();
  salida.reset();
  return grabados.load();
}

EXPORTAR void atril_grabar_cerrar() {
  atril_grabar_parar();
  if (hay_micro) ma_device_uninit(&micro);
  hay_micro = false;
  de_mentira = false;
}

/// [out]: picos de cada lado desde la última vez, si ha saturado, si se ha cortado el micrófono, fallo del disco,
/// marcos perdidos. Devuelve los marcos grabados.
EXPORTAR int64_t atril_grabar_estado(float* out) {
  out[0] = pico[0].exchange(0);
  out[1] = canales == 2 ? pico[1].exchange(0) : out[0];
  out[2] = saturado.exchange(false) ? 1.f : 0.f;
  out[3] = cortado.load() ? 1.f : 0.f;
  out[4] = float(fallo.load());
  out[5] = float(perdidos.load());
  return grabados.load();
}

/// Para las pruebas: como si lo oyera el micrófono.
EXPORTAR void atril_grabar_probar(const float* p, int marcos) { llega(p, uint32_t(marcos)); }

/// Los micrófonos del ordenador, uno por línea. En Android los da el sistema.
EXPORTAR int atril_grabar_aparatos(char* out, int n) {
  if (n < 1) return 0;
  out[0] = 0;
#if !defined(__ANDROID__)
  if (!hay_contexto && ma_context_init(nullptr, 0, nullptr, &contexto) == MA_SUCCESS) hay_contexto = true;
  ma_device_info* l;
  ma_uint32 k;
  if (!hay_contexto || ma_context_get_devices(&contexto, nullptr, nullptr, &l, &k) != MA_SUCCESS) return 0;
  int van = 0;
  for (ma_uint32 i = 0; i < k; i++) {
    const int m = int(std::strlen(l[i].name));
    if (van + m + 2 > n) return int(i);
    std::memcpy(out + van, l[i].name, size_t(m));
    van += m;
    out[van++] = '\n';
    out[van] = 0;
  }
  return int(k);
#else
  return 0;
#endif
}

// ---- Convertir --------------------------------------------------------------

namespace {

constexpr int kBloque = 4096;

/// Lee en bloques, en mono si se pide, y avisa de cuánto lleva.
struct Fuente {
  Wav w;
  bool mezclar = false;
  int c = 1;
  std::atomic<int32_t>* van;  // por mil; negativo para dejarlo
  std::vector<int32_t> b;

  int leer() {
    if (van->load() < 0) return -1;
    b.resize(kBloque * 2);
    const int n = w.seguir(b.data(), kBloque);
    if (mezclar) {
      for (int i = 0; i < n; i++) b[i] = int32_t((int64_t(b[2 * i]) + b[2 * i + 1]) / 2);
    }
    if (w.marcos > 0) {
      int32_t antes = van->load();
      const int32_t ahora = int32_t(w.leidos * 1000 / w.marcos);
      while (antes >= 0 && !van->compare_exchange_weak(antes, ahora)) {
      }
    }
    return n;
  }
};

constexpr int kCancelado = -10, kNoEscribe = -3, kNoLee = -2, kNoCodifica = -4;

int a_wav(Fuente& s, FILE* f, int bits) {
  if (!cabecera(f, s.c, s.w.hz, bits, 0)) return kNoEscribe;
  std::vector<uint8_t> o;
  int64_t datos = 0;
  int n;
  while ((n = s.leer()) > 0) {
    o.resize(size_t(n) * s.c * bits / 8);
    uint8_t* p = o.data();
    for (int i = 0; i < n * s.c; i++) {
      if (bits == 24) {
        *p++ = uint8_t(uint32_t(s.b[i]) >> 8);
      }
      const int32_t v = bits == 24 ? s.b[i] : s.b[i] > INT32_MAX - 0x8000 ? INT32_MAX : s.w.bits == 24 ? s.b[i] + 0x8000 : s.b[i];
      *p++ = uint8_t(uint32_t(v) >> 16);
      *p++ = uint8_t(uint32_t(v) >> 24);
    }
    if (std::fwrite(o.data(), 1, o.size(), f) != o.size()) return kNoEscribe;
    datos += int64_t(o.size());
  }
  return n < 0 ? kCancelado : cabecera(f, s.c, s.w.hz, bits, uint32_t(datos)) ? 0 : kNoEscribe;
}

int a_mp3(Fuente& s, FILE* f, bool variable, int calidad) {
  std::unique_ptr<lame_global_flags, int (*)(lame_global_flags*)> g(lame_init(), lame_close);
  if (!g) return kNoCodifica;
  lame_set_num_channels(g.get(), s.c);
  lame_set_in_samplerate(g.get(), s.w.hz);
  lame_set_out_samplerate(g.get(), s.w.hz);
  lame_set_mode(g.get(), s.c == 1 ? MONO : JOINT_STEREO);
  lame_set_quality(g.get(), 3);
  lame_set_write_id3tag_automatic(g.get(), 0);
  if (variable) {
    lame_set_VBR(g.get(), vbr_mtrh);
    lame_set_VBR_quality(g.get(), float(calidad));
  } else {
    lame_set_VBR(g.get(), vbr_off);
    lame_set_brate(g.get(), calidad);
  }
  lame_set_bWriteVbrTag(g.get(), 1);
  if (lame_init_params(g.get()) < 0) return kNoCodifica;
  std::vector<uint8_t> o(kBloque * 5 / 4 * 2 + 7200);
  std::vector<int32_t> d(kBloque);
  int n;
  while ((n = s.leer()) > 0) {
    int k;
    if (s.c == 2) {
      std::vector<int32_t>& i = d;
      i.resize(kBloque * 2);
      for (int j = 0; j < n; j++) i[j] = s.b[2 * j], i[kBloque + j] = s.b[2 * j + 1];
      k = lame_encode_buffer_int(g.get(), i.data(), i.data() + kBloque, n, o.data(), int(o.size()));
    } else {
      k = lame_encode_buffer_int(g.get(), s.b.data(), s.b.data(), n, o.data(), int(o.size()));
    }
    if (k < 0) return kNoCodifica;
    if (k && std::fwrite(o.data(), 1, size_t(k), f) != size_t(k)) return kNoEscribe;
  }
  if (n < 0) return kCancelado;
  const int k = lame_encode_flush(g.get(), o.data(), int(o.size()));
  if (k < 0) return kNoCodifica;
  if (k && std::fwrite(o.data(), 1, size_t(k), f) != size_t(k)) return kNoEscribe;
  // La primera trama dice cuánto dura: sin ella, con calidad variable los reproductores se equivocan.
  const size_t m = lame_get_lametag_frame(g.get(), o.data(), o.size());
  if (m > 0 && m <= o.size() && (ir(f, 0, SEEK_SET) || std::fwrite(o.data(), 1, m, f) != m)) return kNoEscribe;
  return 0;
}

FLAC__StreamEncoderWriteStatus flac_escribe(const FLAC__StreamEncoder*, const FLAC__byte* b, size_t n, uint32_t, uint32_t, void* f) {
  return std::fwrite(b, 1, n, static_cast<FILE*>(f)) == n ? FLAC__STREAM_ENCODER_WRITE_STATUS_OK : FLAC__STREAM_ENCODER_WRITE_STATUS_FATAL_ERROR;
}
FLAC__StreamEncoderSeekStatus flac_va(const FLAC__StreamEncoder*, FLAC__uint64 a, void* f) {
  return ir(static_cast<FILE*>(f), int64_t(a), SEEK_SET) ? FLAC__STREAM_ENCODER_SEEK_STATUS_ERROR : FLAC__STREAM_ENCODER_SEEK_STATUS_OK;
}
FLAC__StreamEncoderTellStatus flac_dice(const FLAC__StreamEncoder*, FLAC__uint64* a, void* f) {
  *a = FLAC__uint64(donde(static_cast<FILE*>(f)));
  return FLAC__STREAM_ENCODER_TELL_STATUS_OK;
}

int a_flac(Fuente& s, FILE* f, int bits) {
  if (bits > s.w.bits) bits = s.w.bits;
  std::unique_ptr<FLAC__StreamEncoder, void (*)(FLAC__StreamEncoder*)> e(FLAC__stream_encoder_new(), FLAC__stream_encoder_delete);
  if (!e) return kNoCodifica;
  FLAC__stream_encoder_set_channels(e.get(), uint32_t(s.c));
  FLAC__stream_encoder_set_bits_per_sample(e.get(), uint32_t(bits));
  FLAC__stream_encoder_set_sample_rate(e.get(), uint32_t(s.w.hz));
  FLAC__stream_encoder_set_compression_level(e.get(), 5);
  FLAC__stream_encoder_set_total_samples_estimate(e.get(), FLAC__uint64(s.w.marcos));
  if (FLAC__stream_encoder_init_stream(e.get(), flac_escribe, flac_va, flac_dice, nullptr, f) != FLAC__STREAM_ENCODER_INIT_STATUS_OK) return kNoCodifica;
  int n;
  while ((n = s.leer()) > 0) {
    for (int i = 0; i < n * s.c; i++) s.b[i] >>= 32 - bits;
    if (!FLAC__stream_encoder_process_interleaved(e.get(), s.b.data(), uint32_t(n))) return kNoEscribe;
  }
  const bool bien = FLAC__stream_encoder_finish(e.get());
  return n < 0 ? kCancelado : bien ? 0 : kNoEscribe;
}

struct Ogg {
  ogg_stream_state s;
  FILE* f;
  Ogg(FILE* f_, int serie) : f(f_) { ogg_stream_init(&s, serie); }
  ~Ogg() { ogg_stream_clear(&s); }

  bool poner(uint8_t* b, int n, int64_t grano, int cual, bool fin) {
    ogg_packet p;
    std::memset(&p, 0, sizeof p);
    p.packet = b, p.bytes = n, p.b_o_s = cual == 0, p.e_o_s = fin, p.granulepos = grano, p.packetno = cual;
    return ogg_stream_packetin(&s, &p) == 0;
  }
  bool sacar(bool todo) {
    ogg_page g;
    while (todo ? ogg_stream_flush(&s, &g) : ogg_stream_pageout(&s, &g)) {
      if (std::fwrite(g.header, 1, size_t(g.header_len), f) != size_t(g.header_len) || std::fwrite(g.body, 1, size_t(g.body_len), f) != size_t(g.body_len)) return false;
    }
    return true;
  }
};

int a_opus(Fuente& s, FILE* f, bool variable, int kbps) {
  int r;
  std::unique_ptr<OpusEncoder, void (*)(OpusEncoder*)> e(opus_encoder_create(48000, s.c, OPUS_APPLICATION_AUDIO, &r), opus_encoder_destroy);
  if (r != OPUS_OK) return kNoCodifica;
  opus_encoder_ctl(e.get(), OPUS_SET_BITRATE(kbps * 1000));
  opus_encoder_ctl(e.get(), OPUS_SET_VBR(variable ? 1 : 0));
  opus_encoder_ctl(e.get(), OPUS_SET_COMPLEXITY(8));
  opus_encoder_ctl(e.get(), OPUS_SET_SIGNAL(OPUS_SIGNAL_MUSIC));
  opus_int32 antes = 312;
  opus_encoder_ctl(e.get(), OPUS_GET_LOOKAHEAD(&antes));

  // Opus trabaja siempre a 48 kHz.
  ma_resampler_config rc = ma_resampler_config_init(ma_format_f32, ma_uint32(s.c), ma_uint32(s.w.hz), 48000, ma_resample_algorithm_linear);
  rc.linear.lpfOrder = 8;
  ma_resampler re;
  const bool cambia = s.w.hz != 48000;
  if (cambia && ma_resampler_init(&rc, nullptr, &re) != MA_SUCCESS) return kNoCodifica;
  struct Limpia {
    ma_resampler* r;
    ~Limpia() {
      if (r) ma_resampler_uninit(r, nullptr);
    }
  } limpia{cambia ? &re : nullptr};

  Ogg o(f, 0x41747269);
  uint8_t h[19];
  std::memcpy(h, "OpusHead", 8), h[8] = 1, h[9] = uint8_t(s.c), p16(h + 10, uint32_t(antes)), p32(h + 12, uint32_t(s.w.hz)), p16(h + 16, 0), h[18] = 0;
  if (!o.poner(h, 19, 0, 0, false) || !o.sacar(true)) return kNoEscribe;
  const char* quien = opus_get_version_string();
  const uint32_t q = uint32_t(std::strlen(quien));
  std::vector<uint8_t> t(16 + q);
  std::memcpy(t.data(), "OpusTags", 8), p32(&t[8], q), std::memcpy(&t[12], quien, q), p32(&t[12 + q], 0);
  if (!o.poner(t.data(), int(t.size()), 0, 1, false) || !o.sacar(true)) return kNoEscribe;

  constexpr int kTrama = 960;
  std::vector<float> cola, x(kBloque * 2), y;
  std::vector<uint8_t> paquete(4000);
  int64_t dentro = 0, tramas = 0;  // marcos a 48 kHz que hay que oír, y tramas hechas
  int cual = 2, n;
  bool fin = false;
  size_t van = 0;
  while (!fin) {
    n = s.leer();
    if (n < 0) return kCancelado;
    for (int i = 0; i < n * s.c; i++) x[i] = float(s.b[i]) / 2147483648.f;
    if (n == 0) {
      fin = true;
      // Silencio al final para que salga lo que guarda el codificador.
      cola.resize(cola.size() + size_t(antes + kTrama) * s.c, 0.f);
    } else if (cambia) {
      ma_uint64 a = ma_uint64(n), b = ma_uint64(n) * 48000 / ma_uint64(s.w.hz) + 32;
      y.resize(size_t(b) * s.c);
      if (ma_resampler_process_pcm_frames(&re, x.data(), &a, y.data(), &b) != MA_SUCCESS) return kNoCodifica;
      cola.insert(cola.end(), y.begin(), y.begin() + int64_t(b) * s.c);
      dentro += int64_t(b);
    } else {
      cola.insert(cola.end(), x.begin(), x.begin() + int64_t(n) * s.c);
      dentro += n;
    }
    while (cola.size() - van >= size_t(kTrama) * s.c) {
      const int k = opus_encode_float(e.get(), &cola[van], kTrama, paquete.data(), int(paquete.size()));
      if (k < 0) return kNoCodifica;
      van += size_t(kTrama) * s.c;
      tramas++;
      const bool ultima = fin && tramas * kTrama >= dentro + antes;
      if (!o.poner(paquete.data(), k, ultima ? dentro + antes : tramas * kTrama, cual++, ultima) || !o.sacar(ultima)) return kNoEscribe;
      if (ultima) break;
    }
    cola.erase(cola.begin(), cola.begin() + int64_t(van));
    van = 0;
  }
  return 0;
}

/// Un micrófono de un solo canal, grabado en estéreo, da lo mismo en los dos lados: ocuparía el doble para nada.
bool iguales(const char* ruta) {
  Wav w;
  if (!w.leer(ruta) || w.canales != 2) return false;
  std::vector<int32_t> b(kBloque * 2);
  int n;
  while ((n = w.seguir(b.data(), kBloque)) > 0) {
    for (int i = 0; i < n; i++) {
      if (std::llabs(int64_t(b[2 * i]) - b[2 * i + 1]) > (int64_t(2) << 16)) return false;
    }
  }
  return true;
}

}  // namespace

/// De un WAV de la grabadora a [formato]: 0 WAV, 1 MP3, 2 FLAC, 3 Opus. [calidad]: bits en WAV y FLAC; kbps, o de 0 a 9 en MP3 variable.
/// [mono]: 0 como está, 1 sí, 2 solo si los dos lados son iguales.
/// [van] va de 0 a 1000 y, si se pone negativo, se deja. 0 si va bien. Tarda: se llama en otro hilo.
EXPORTAR int atril_convertir(const char* de, const char* a, int formato, int variable, int calidad, int mono, int32_t* van) {
  Fuente s;
  static_assert(sizeof(std::atomic<int32_t>) == sizeof(int32_t), "se comparte con Dart");
  s.van = reinterpret_cast<std::atomic<int32_t>*>(van);
  if (!s.w.leer(de)) return kNoLee;
  s.mezclar = s.w.canales == 2 && (mono == 1 || (mono == 2 && iguales(de)));
  s.c = s.mezclar ? 1 : s.w.canales;
  Archivo f(abrir(a, "wb+"));
  if (!f) return kNoEscribe;
  int r;
  switch (formato) {
    case 1:
      r = a_mp3(s, f.get(), variable != 0, calidad);
      break;
    case 2:
      r = a_flac(s, f.get(), calidad == 24 ? 24 : 16);
      break;
    case 3:
      r = a_opus(s, f.get(), variable != 0, calidad);
      break;
    default:
      r = a_wav(s, f.get(), calidad == 24 ? 24 : 16);
  }
  if (std::fflush(f.get()) != 0 && r == 0) r = kNoEscribe;
  return r;
}

/// Lo más grande que puede ser una grabación, en bytes.
EXPORTAR int64_t atril_grabar_tope() { return kMaxDatos; }

/// Lo que dura un WAV de la grabadora, en milésimas. -1 si no se puede leer.
EXPORTAR int64_t atril_wav_dura(const char* ruta) {
  Wav w;
  return w.leer(ruta) ? w.marcos * 1000 / w.hz : -1;
}
