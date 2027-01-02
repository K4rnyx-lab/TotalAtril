// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

#pragma once
// Grabar con acompañamiento: lo que une la grabadora (grabar.cpp) y el reproductor (tocar.cpp).

#include <atomic>
#include <cstdint>
#include <memory>

namespace par {

/// Baja latencia en el micrófono y el altavoz, para oírse a uno mismo.
bool rapido();

// ---- Lo llaman los hilos de audio: nunca esperan ni reservan memoria ----

/// Lo que ha dado el reproductor, en estéreo y antes de su volumen. En cada llamada del altavoz, aunque sea silencio.
void suena(const float* s, int n);
/// La música empieza [dentro] marcos después de lo ya dado.
void empieza(int dentro);
/// Cuántos marcos llevaba grabados el micrófono.
void reloj_micro(int64_t marcos);
/// Lo que oye el micrófono, para devolverlo por los auriculares.
void oye(const float* p, int canales, int n, int hz);
void oirme(float* s, int n, int hz);

/// El clic de la entrada, [i] marcos después de empezar.
float clic(int i, int hz, bool fuerte);

/// La toma y su acompañamiento, cuadrados. [que]: «toma\nfondo\np0 p1 musica retraso vtoma vfondo».
class Mezcla {
 public:
  static std::unique_ptr<Mezcla> abrir(const char* que);
  virtual ~Mezcla() = default;
  virtual int leer(float* p, int n) = 0;
  virtual bool ir(int64_t a) = 0;
  int hz = 0;
  int64_t marcos = 0;
  std::atomic<float> toma{1}, fondo{1}, retraso{0};
};

}  // namespace par
