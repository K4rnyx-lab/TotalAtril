// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Motor de sonido de TotalAtril: metrónomo, nota de referencia y micrófono. El mismo en Android y en Windows.
// Se usa desde Dart (lib/sonido.dart). El hilo de audio solo lee valores atómicos: nunca espera a nadie.
#define MA_NO_ENCODING
#define MA_NO_GENERATION
#define MA_NO_RESOURCE_MANAGER
#define MA_NO_NODE_GRAPH
#define MA_NO_ENGINE
#define MINIAUDIO_IMPLEMENTATION
#include "miniaudio.h"

#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstring>

#if defined(_WIN32)
#define EXPORTAR extern "C" __declspec(dllexport)
#else
#define EXPORTAR extern "C" __attribute__((visibility("default"))) __attribute__((used))
#endif

namespace {

constexpr int kHz = 48000;
constexpr double kPi = 3.14159265358979323846;
constexpr int kMaxTiempos = 16;

// ---- Metrónomo --------------------------------------------------------------

std::atomic<bool> metro_on{false};
std::atomic<int> metro_vez{0};  // cambia en cada arranque: se empieza por el primer tiempo
std::atomic<float> metro_bpm{100}, metro_vol{1};
std::atomic<int> metro_tiempos{4}, metro_sub{1}, metro_timbre{0};
std::atomic<int> metro_acentos[kMaxTiempos];  // 0 callado, 1 suave, 2 medio, 3 fuerte

// Para estudiar: compases de entrada, y compases que suenan y que se callan por turno (0: no se calla ninguno).
std::atomic<int> metro_entrada{0}, metro_suenan{1}, metro_callan{0};

constexpr int kTimbres = 3, kNiveles = 4;  // nivel 0: las subdivisiones
constexpr int kLargo = kHz * 7 / 10;
float golpes[kTimbres][kNiveles][kLargo];
bool preparados = false;

void preparar_golpes() {
  if (preparados) return;
  // El primer tiempo no solo suena más fuerte: es otra nota, para distinguirlo sin mirar.
  const double madera[kNiveles] = {620, 880, 1175, 1760};
  const double pitido[kNiveles] = {700, 1000, 1500, 2000};
  const double fuerza[kNiveles] = {0.30, 0.60, 0.75, 0.95};
  for (int n = 0; n < kNiveles; n++) {
    for (int i = 0; i < kLargo; i++) {
      const double t = double(i) / kHz, w = 2 * kPi * t;
      const double ataque = i < 24 ? i / 24.0 : 1;
      // Madera: seco, con parciales que no son armónicos.
      golpes[0][n][i] = float(ataque * fuerza[n] *
          (0.70 * std::sin(w * madera[n]) * std::exp(-t * 55) + 0.32 * std::sin(w * madera[n] * 2.57) * std::exp(-t * 95)));
      // Electrónico: 45 ms del mismo tono.
      const double fin = t < 0.040 ? 1 : t < 0.050 ? (0.050 - t) / 0.010 : 0;
      golpes[1][n][i] = float(ataque * fin * fuerza[n] * (0.70 * std::sin(w * pitido[n]) + 0.14 * std::sin(w * pitido[n] * 3)));
      // Campana en el primero y madera en los demás.
      golpes[2][n][i] = n < 3 ? golpes[0][n][i]
          : float(ataque * (0.45 * std::sin(w * 1568) * std::exp(-t * 6) + 0.25 * std::sin(w * 1568 * 2.76) * std::exp(-t * 9) +
                            0.15 * std::sin(w * 1568 * 5.40) * std::exp(-t * 16)) * std::fmin(1, (0.7 - t) / 0.05));
    }
  }
  preparados = true;
}

struct Voz {
  const float* p = nullptr;
  int i = 0;
};

// Los últimos golpes, para que la pantalla los enseñe cuando de verdad se oyen.
struct Golpe {
  std::atomic<int64_t> marco{-1};
  std::atomic<int> cual{0};
};
constexpr int kGolpes = 32;
Golpe ultimos[kGolpes];
std::atomic<uint32_t> golpes_dados{0};
std::atomic<int64_t> marcos{0}, reloj_us{0};
std::atomic<int> retraso{0};  // marcos que tarda en oírse lo que se escribe

int64_t ahora_us() {
  return std::chrono::duration_cast<std::chrono::microseconds>(std::chrono::steady_clock::now().time_since_epoch()).count();
}

struct Metro {
  bool en_marcha = false;
  int vez = -1, tiempo = 0, parte = 0, espera = 0;
  int64_t compas = 0;  // cuántos van, contando los de entrada
  int entrada = 0;     // los pedidos al empezar
  double fase = 0;  // de 0 a 1 dentro del tiempo
  Voz voces[6];
  int voz = 0;
} metro;

/// 0 normal, 1 de entrada, 2 callado.
int tramo() {
  if (metro.compas < metro.entrada) return 1;
  const int callan = metro_callan.load(std::memory_order_relaxed);
  int suenan = metro_suenan.load(std::memory_order_relaxed);
  if (callan <= 0) return 0;
  if (suenan < 1) suenan = 1;
  return (metro.compas - metro.entrada) % (suenan + callan) < suenan ? 0 : 2;
}

void dar(int64_t marco, int tiempo, int parte) {
  const int cual = tramo();
  int nivel = metro_acentos[tiempo].load(std::memory_order_relaxed);
  if (nivel < 0) nivel = 0;
  if (nivel > 3) nivel = 3;
  // En la entrada no se calla ningún tiempo: hay que oírlos todos.
  if (cual == 1 && nivel == 0) nivel = 1;
  const bool callado = nivel == 0 || cual == 2 || (cual == 1 && parte > 0);
  if (parte > 0) nivel = 0;
  int timbre = metro_timbre.load(std::memory_order_relaxed);
  if (timbre < 0 || timbre >= kTimbres) timbre = 0;
  if (cual == 1) timbre = timbre == 1 ? 0 : 1;  // la entrada suena distinta
  if (!callado) {
    metro.voces[metro.voz] = {golpes[timbre][nivel], 0};
    metro.voz = (metro.voz + 1) % 6;
  }
  const uint32_t n = golpes_dados.load(std::memory_order_relaxed);
  ultimos[n % kGolpes].cual.store(cual * 10000 + tiempo * 100 + parte, std::memory_order_relaxed);
  ultimos[n % kGolpes].marco.store(marco, std::memory_order_release);
  golpes_dados.store(n + 1, std::memory_order_release);
}

float paso_metro(int64_t marco) {
  const bool on = metro_on.load(std::memory_order_relaxed);
  const int vez = metro_vez.load(std::memory_order_relaxed);
  if (!on) metro.en_marcha = false;
  if (on && (!metro.en_marcha || vez != metro.vez)) {
    metro.en_marcha = true;
    metro.vez = vez;
    metro.tiempo = 0;
    metro.compas = 0;
    metro.entrada = metro_entrada.load(std::memory_order_relaxed);
    metro.parte = -1;
    metro.fase = 0;
    metro.espera = kHz / 8;  // que el primer golpe no se coma el arranque del altavoz
  }
  if (metro.en_marcha) {
    if (metro.espera > 0) {
      metro.espera--;
    } else {
      int tiempos = metro_tiempos.load(std::memory_order_relaxed), sub = metro_sub.load(std::memory_order_relaxed);
      if (tiempos < 1) tiempos = 1;
      if (tiempos > kMaxTiempos) tiempos = kMaxTiempos;
      if (sub < 1) sub = 1;
      if (metro.fase >= 1) {
        metro.fase -= 1;
        metro.tiempo++;
        metro.parte = -1;
      }
      if (metro.tiempo >= tiempos) {
        metro.tiempo = 0;
        metro.compas++;
      }
      const int parte = int(metro.fase * sub + 1e-9);
      if (parte != metro.parte) {
        if (parte > metro.parte) dar(marco, metro.tiempo, parte);
        metro.parte = parte;
      }
      metro.fase += double(metro_bpm.load(std::memory_order_relaxed)) / 60 / kHz;
    }
  }
  float s = 0;
  for (Voz& v : metro.voces) {
    if (!v.p) continue;
    s += v.p[v.i];
    if (++v.i >= kLargo) v.p = nullptr;
  }
  return s * metro_vol.load(std::memory_order_relaxed);
}

// ---- Nota de referencia -----------------------------------------------------

std::atomic<bool> nota_on{false};
std::atomic<float> nota_hz{440}, nota_vol{0.6f};
std::atomic<int> nota_timbre{1};

struct Nota {
  double fase = 0, hz = 440;
  float nivel = 0;
  int timbre = 1;
} nota;

float paso_nota() {
  const bool on = nota_on.load(std::memory_order_relaxed);
  const double quiere = nota_hz.load(std::memory_order_relaxed);
  const int timbre = nota_timbre.load(std::memory_order_relaxed);
  // Al cambiar de nota o de timbre se baja y se vuelve a subir: sin chasquidos.
  const bool cambia = std::fabs(quiere / nota.hz - 1) > 0.02 || timbre != nota.timbre;
  const float meta = on && !cambia ? 1.f : 0.f;
  const float paso = 1.f / (kHz * 0.018f);
  if (nota.nivel < meta) nota.nivel = std::fmin(meta, nota.nivel + paso);
  if (nota.nivel > meta) nota.nivel = std::fmax(meta, nota.nivel - paso);
  if (nota.nivel <= 0) {
    nota.hz = quiere;
    nota.timbre = timbre;
    if (!on) return 0;
  }
  if (!cambia) nota.hz += (quiere - nota.hz) * 0.001;
  nota.fase += nota.hz / kHz;
  if (nota.fase >= 1) nota.fase -= 1;
  const double w = 2 * kPi * nota.fase;
  double s = 0;
  switch (nota.timbre) {
    case 0:
      s = std::sin(w);
      break;
    case 2: {  // órgano: octavas
      s = 0.5 * std::sin(w);
      if (nota.hz * 2 < 16000) s += 0.3 * std::sin(2 * w);
      if (nota.hz * 4 < 16000) s += 0.2 * std::sin(4 * w);
      if (nota.hz * 8 < 16000) s += 0.1 * std::sin(8 * w);
      break;
    }
    default: {  // lleno: los graves se oyen también en un altavoz pequeño, por sus armónicos
      const int armonicos = nota.hz < 130 ? 14 : 8;
      for (int k = 1; k <= armonicos && nota.hz * k < 16000; k++) s += std::sin(k * w) / (k == 1 && nota.hz < 130 ? 1.6 : k);
      s *= 0.42;
    }
  }
  return float(s) * nota.nivel * nota.nivel * nota_vol.load(std::memory_order_relaxed);
}

// ---- Salida -----------------------------------------------------------------

void escribir(float* out, uint32_t n) {
  int64_t m = marcos.load(std::memory_order_relaxed);
  for (uint32_t i = 0; i < n; i++) {
    const float s = 0.8f * (paso_metro(m + i) + paso_nota());
    // Por encima de 0,8 se redondea en vez de cortar.
    const float a = std::fabs(s);
    out[i] = a <= 0.8f ? s : std::copysign(0.8f + 0.2f * std::tanh((a - 0.8f) / 0.2f), s);
  }
  marcos.store(m + n, std::memory_order_relaxed);
  reloj_us.store(ahora_us(), std::memory_order_relaxed);
}

ma_device salida, entrada;
bool hay_salida = false, hay_entrada = false;

void al_salir(ma_device*, void* out, const void*, ma_uint32 n) { escribir(static_cast<float*>(out), n); }

// ---- Micrófono --------------------------------------------------------------

constexpr uint32_t kAnillo = 1 << 16;
std::atomic<float> anillo[kAnillo];
std::atomic<uint64_t> oidos{0};

void al_entrar(ma_device*, void*, const void* in, ma_uint32 n) {
  const float* p = static_cast<const float*>(in);
  const uint64_t w = oidos.load(std::memory_order_relaxed);
  for (uint32_t i = 0; i < n; i++) anillo[(w + i) & (kAnillo - 1)].store(p ? p[i] : 0, std::memory_order_relaxed);
  oidos.store(w + n, std::memory_order_release);
}

}  // namespace

/// Enciende el altavoz. 0 si va bien; si no, el error de miniaudio.
EXPORTAR int atril_encender() {
  preparar_golpes();
  if (!hay_salida) {
    ma_device_config c = ma_device_config_init(ma_device_type_playback);
    c.playback.format = ma_format_f32;
    c.playback.channels = 1;
    c.sampleRate = kHz;
    c.performanceProfile = ma_performance_profile_conservative;  // que no se corte vale más que unos ms
    c.periodSizeInMilliseconds = 20;
    c.periods = 3;
    c.aaudio.usage = ma_aaudio_usage_media;
    c.aaudio.contentType = ma_aaudio_content_type_music;
    c.dataCallback = al_salir;
    const ma_result r = ma_device_init(nullptr, &c, &salida);
    if (r != MA_SUCCESS) return r;
    hay_salida = true;
    const double hz = salida.playback.internalSampleRate ? salida.playback.internalSampleRate : kHz;
    retraso.store(int(double(salida.playback.internalPeriodSizeInFrames) * salida.playback.internalPeriods * kHz / hz));
  }
  if (ma_device_is_started(&salida)) return MA_SUCCESS;
  return ma_device_start(&salida);
}

/// Apaga el altavoz. Antes hay que callar el metrónomo y la nota, y esperar un poco para que no chasque.
EXPORTAR void atril_apagar() {
  if (!hay_salida) return;
  ma_device_uninit(&salida);
  hay_salida = false;
}

EXPORTAR void atril_metronomo(int on, float bpm, int tiempos, const uint8_t* acentos, int sub, int timbre, float vol) {
  for (int i = 0; i < tiempos && i < kMaxTiempos; i++) metro_acentos[i].store(acentos[i]);
  metro_bpm.store(bpm);
  metro_tiempos.store(tiempos);
  metro_sub.store(sub);
  metro_timbre.store(timbre);
  metro_vol.store(vol);
  if (on && !metro_on.load()) metro_vez.fetch_add(1);
  metro_on.store(on != 0);
}

/// Compases de entrada (al empezar), y los que suenan y se callan por turno.
EXPORTAR void atril_estudio(int entrada, int suenan, int callan) {
  metro_entrada.store(entrada);
  metro_suenan.store(suenan);
  metro_callan.store(callan);
}

/// El golpe que se está oyendo: número de golpe * 100000 + tramo * 10000 + tiempo * 100 + parte. -1 si aún no ha sonado ninguno.
EXPORTAR int64_t atril_golpe() {
  const uint32_t n = golpes_dados.load(std::memory_order_acquire);
  const int64_t pasado = (ahora_us() - reloj_us.load()) * kHz / 1000000;
  const int64_t oye = marcos.load() - retraso.load() + (pasado < kHz / 4 ? pasado : kHz / 4);
  for (uint32_t k = 1; k <= kGolpes && k <= n; k++) {
    const Golpe& g = ultimos[(n - k) % kGolpes];
    if (g.marco.load(std::memory_order_acquire) <= oye) return int64_t(n - k) * 100000 + g.cual.load(std::memory_order_relaxed);
  }
  return -1;
}

EXPORTAR void atril_nota(int on, float hz, int timbre, float vol) {
  nota_hz.store(hz);
  nota_timbre.store(timbre);
  nota_vol.store(vol);
  nota_on.store(on != 0);
}

/// En grabar.cpp.
ma_result abrir_entrada(int aparato, ma_device_config& c, ma_device& d);

/// Empieza a escuchar por [aparato] (-1: el que elija el sistema). Devuelve las muestras por segundo, o un error negativo.
EXPORTAR int atril_escuchar(int aparato) {
  if (!hay_entrada) {
    ma_device_config c = ma_device_config_init(ma_device_type_capture);
    c.capture.format = ma_format_f32;
    c.capture.channels = 1;
    c.sampleRate = 0;  // la del micrófono, sin convertir
    c.periodSizeInMilliseconds = 20;
    // Sin el volumen automático ni el quitarruidos de las llamadas, que falsean el nivel y el tono.
    c.aaudio.inputPreset = ma_aaudio_input_preset_voice_recognition;
    c.opensl.recordingPreset = ma_opensl_recording_preset_voice_recognition;
    c.dataCallback = al_entrar;
    const ma_result r = abrir_entrada(aparato, c, entrada);
    if (r != MA_SUCCESS) return r < 0 ? r : -1;
    hay_entrada = true;
  }
  if (!ma_device_is_started(&entrada)) {
    const ma_result r = ma_device_start(&entrada);
    if (r != MA_SUCCESS) return r < 0 ? r : -1;
  }
  return int(entrada.sampleRate);
}

EXPORTAR void atril_no_escuchar() {
  if (!hay_entrada) return;
  ma_device_uninit(&entrada);
  hay_entrada = false;
}

/// Las últimas [n] muestras (hasta 32768). Devuelve cuántas se han oído en total.
EXPORTAR int64_t atril_oido(float* out, int n) {
  const uint64_t w = oidos.load(std::memory_order_acquire);
  if (n > int(kAnillo / 2)) n = kAnillo / 2;
  for (int i = 0; i < n; i++) {
    const int64_t k = int64_t(w) - n + i;
    out[i] = k < 0 ? 0 : anillo[k & (kAnillo - 1)].load(std::memory_order_relaxed);
  }
  return int64_t(w);
}

/// Para las pruebas: lo que sonaría, sin altavoz.
EXPORTAR void atril_probar(float* out, int n) {
  preparar_golpes();
  escribir(out, uint32_t(n));
}
