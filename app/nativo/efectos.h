// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

#pragma once
// Los efectos del reproductor: ecualizador, canales, sala, compresor e igualar el volumen. Sobre lo que sale, en estéreo.

#include <atomic>
#include <vector>

namespace efectos {

constexpr int kBandas = 10;

/// Lo que llega de Dart, en este orden.
enum Cual { kEcualiza, kPrevio, kBanda0, kCanales = kBanda0 + kBandas, kBalance, kAncho, kSala, kCompresor, kIguala, kCuantos };

/// Cómo se reparten los dos lados.
enum Canales { kEstereo, kCambiados, kIzquierdo, kDerecho, kMono, kSinVoz };

class Cadena {
 public:
  explicit Cadena(int hz);

  /// De cualquier hilo.
  void poner(const float* p);
  bool hay() const { return hay_.load(); }

  /// Del hilo de audio: no reserva ni espera.
  void hacer(float* s, int n);

 private:
  struct Filtro {
    float b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0, x1[2] = {}, x2[2] = {}, y1[2] = {}, y2[2] = {};
  };
  struct Linea {
    std::vector<float> v;
    size_t i = 0;
    float baja = 0;
  };
  void trozo(float* s, int n);
  void banda(int i, float db);
  void sala(float* s, int n, float de, float a);

  const float hz_;
  std::atomic<bool> hay_{false};
  std::atomic<float> quiere_[kCuantos];
  // Del hilo de audio.
  float va_[kCuantos];
  float puesta_[kBandas];
  Filtro f_[kBandas];
  Linea peines_[2][8], pasa_[2][4];
  float sobre_ = 0, baja_ = 1, medio_ = 0, gana_ = 1, visto_ = 0;
};

/// Por encima del tope, en vez de recortar las ondas, baja un momento el volumen.
class Tope {
 public:
  explicit Tope(int hz);
  void hacer(float* s);

 private:
  float tope_ = 1;
  const float suelta_;
};

}  // namespace efectos
