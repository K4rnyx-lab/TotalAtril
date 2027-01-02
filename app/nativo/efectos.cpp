// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

#include "efectos.h"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace efectos {
namespace {

constexpr double kPi = 3.14159265358979323846;

/// Las mismas que en VLC. Las tres últimas están muy juntas: por eso van más estrechas.
constexpr double kHz[kBandas] = {60, 170, 310, 600, 1000, 3000, 6000, 12000, 14000, 16000};
constexpr double kQ[kBandas] = {0.9, 1.3, 1.6, 1.6, 1.3, 0.9, 1.1, 4, 7, 5};
constexpr int kPeines[] = {1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617}, kPasa[] = {556, 441, 341, 225};
constexpr int kTrozo = 32;

float de_db(float db) { return std::pow(10.f, db / 20); }

struct Coefs {
  double b0, b1, b2, a1, a2;
};
Coefs campana(double hz, double f, double q, double db) {
  const double a = std::pow(10.0, db / 40), w = 2 * kPi * f / hz, al = std::sin(w) / (2 * q), c = std::cos(w), d = 1 + al / a;
  return {(1 + al * a) / d, -2 * c / d, (1 - al * a) / d, -2 * c / d, (1 - al / a) / d};
}

/// Lo que sube esa campana en [f], en dB.
double sube(const Coefs& c, double hz, double f) {
  const double w = 2 * kPi * f / hz, c1 = std::cos(w), s1 = std::sin(w), c2 = std::cos(2 * w), s2 = std::sin(2 * w);
  const double n = std::hypot(c.b0 + c.b1 * c1 + c.b2 * c2, c.b1 * s1 + c.b2 * s2), d = std::hypot(1 + c.a1 * c1 + c.a2 * c2, c.a1 * s1 + c.a2 * s2);
  return 20 * std::log10(n / d);
}

bool cabe(int i, double hz) { return kHz[i] < hz * 0.45; }

/// Cada banda empuja también a sus vecinas. Lo que hay que dar a cada una para que en su centro quede justo lo pedido.
void repartir(double hz, const float* pedido, float* sale) {
  double g[kBandas];
  for (int i = 0; i < kBandas; i++) g[i] = pedido[i];
  for (int vez = 0; vez < 40; vez++) {
    Coefs c[kBandas];
    for (int i = 0; i < kBandas; i++) c[i] = campana(hz, kHz[i], kQ[i], cabe(i, hz) ? g[i] : 0);
    double peor = 0;
    for (int i = 0; i < kBandas; i++) {
      if (!cabe(i, hz)) continue;
      double r = 0;
      for (const Coefs& x : c) r += sube(x, hz, kHz[i]);
      const double falta = pedido[i] - r;
      peor = std::max(peor, std::fabs(falta));
      g[i] = std::max(-30.0, std::min(30.0, g[i] + falta * 0.6));
    }
    if (peor < 0.05) break;
  }
  for (int i = 0; i < kBandas; i++) sale[i] = cabe(i, hz) ? float(g[i]) : 0;
}

}  // namespace

Cadena::Cadena(int hz) : hz_(float(hz)) {
  for (int i = 0; i < kCuantos; i++) quiere_[i] = va_[i] = 0;
  quiere_[kAncho] = va_[kAncho] = 1;
  std::fill(puesta_, puesta_ + kBandas, 0.f);
  for (int c = 0; c < 2; c++) {
    for (int i = 0; i < 8; i++) peines_[c][i].v.assign(size_t((kPeines[i] + c * 23) * double(hz) / 44100), 0.f);
    for (int i = 0; i < 4; i++) pasa_[c][i].v.assign(size_t((kPasa[i] + c * 23) * double(hz) / 44100), 0.f);
  }
}

void Cadena::poner(const float* p) {
  float b[kBandas] = {};
  if (p[kEcualiza] > 0) repartir(hz_, p + kBanda0, b);
  bool hay = p[kEcualiza] > 0 || p[kCanales] != 0 || p[kBalance] != 0 || p[kAncho] != 1 || p[kSala] > 0 || p[kCompresor] > 0 || p[kIguala] > 0;
  for (int i = 0; i < kCuantos; i++) quiere_[i] = i >= kBanda0 && i < kBanda0 + kBandas ? b[i - kBanda0] : i == kPrevio && p[kEcualiza] <= 0 ? 0 : p[i];
  hay_ = hay;
}

void Cadena::banda(int i, float db) {
  puesta_[i] = db;
  const Coefs c = campana(hz_, kHz[i], kQ[i], db);
  Filtro& f = f_[i];
  f.b0 = float(c.b0), f.b1 = float(c.b1), f.b2 = float(c.b2), f.a1 = float(c.a1), f.a2 = float(c.a2);
}

void Cadena::sala(float* s, int n, float de, float a) {
  for (int k = 0; k < n; k++) {
    const float x = (s[2 * k] + s[2 * k + 1]) * 0.015f, moja = de + (a - de) * float(k) / float(n);
    for (int c = 0; c < 2; c++) {
      float y = 0;
      for (Linea& l : peines_[c]) {
        const float q = l.v[l.i];
        y += q;
        l.baja = q * 0.75f + l.baja * 0.25f + 1e-20f;
        l.v[l.i] = x + l.baja * 0.86f;
        if (++l.i == l.v.size()) l.i = 0;
      }
      for (Linea& l : pasa_[c]) {
        const float q = l.v[l.i];
        l.v[l.i] = y + q * 0.5f;
        y = q - y;
        if (++l.i == l.v.size()) l.i = 0;
      }
      s[2 * k + c] = s[2 * k + c] * (1 - moja * 0.35f) + y * moja * 1.6f;
    }
  }
}

void Cadena::hacer(float* s, int n) {
  for (int i = 0; i < n; i += kTrozo) trozo(s + 2 * i, std::min(kTrozo, n - i));
}

void Cadena::trozo(float* s, int n) {
  // Todo se mueve poco a poco, para que no chasque.
  const float acerca = 1 - std::exp(-float(n) / (0.03f * hz_));
  float antes[kCuantos];
  std::memcpy(antes, va_, sizeof antes);
  for (int i = 0; i < kCuantos; i++) {
    const float q = quiere_[i].load(std::memory_order_relaxed);
    va_[i] = std::fabs(q - va_[i]) < 0.001f ? q : va_[i] + (q - va_[i]) * acerca;
  }

  if (antes[kPrevio] != 0 || va_[kPrevio] != 0) {
    const float g0 = de_db(antes[kPrevio]), g1 = de_db(va_[kPrevio]);
    for (int k = 0; k < n; k++) {
      const float g = g0 + (g1 - g0) * float(k) / float(n);
      s[2 * k] *= g, s[2 * k + 1] *= g;
    }
  }
  for (int i = 0; i < kBandas; i++) {
    if (va_[kBanda0 + i] != puesta_[i]) banda(i, va_[kBanda0 + i]);
    Filtro& f = f_[i];
    if (puesta_[i] == 0) {
      std::fill(f.x1, f.x1 + 2, 0.f), std::fill(f.x2, f.x2 + 2, 0.f), std::fill(f.y1, f.y1 + 2, 0.f), std::fill(f.y2, f.y2 + 2, 0.f);
      continue;
    }
    for (int k = 0; k < n; k++) {
      for (int c = 0; c < 2; c++) {
        const float x = s[2 * k + c], y = f.b0 * x + f.b1 * f.x1[c] + f.b2 * f.x2[c] - f.a1 * f.y1[c] - f.a2 * f.y2[c] + 1e-20f;
        f.x2[c] = f.x1[c], f.x1[c] = x, f.y2[c] = f.y1[c], f.y1[c] = y;
        s[2 * k + c] = y;
      }
    }
  }

  const int modo = int(quiere_[kCanales].load(std::memory_order_relaxed));
  const float ancho = va_[kAncho], iz = std::min(1.f, 1 - va_[kBalance]), de = std::min(1.f, 1 + va_[kBalance]);
  if (modo != kEstereo || ancho != 1 || iz != 1 || de != 1) {
    for (int k = 0; k < n; k++) {
      float &i = s[2 * k], &d = s[2 * k + 1];
      switch (modo) {
        case kCambiados: std::swap(i, d); break;
        case kIzquierdo: d = i; break;
        case kDerecho: i = d; break;
        case kMono: i = d = (i + d) / 2; break;
        // Lo que está justo en el centro, que suele ser la voz, se anula.
        case kSinVoz: i = d = (i - d) * 0.7f; break;
        default: break;
      }
      const float m = (i + d) / 2, l = (i - d) / 2 * ancho;
      i = (m + l) * iz, d = (m - l) * de;
    }
  }

  float pico = 0, suma = 0;
  for (int k = 0; k < 2 * n; k++) pico = std::max(pico, std::fabs(s[k])), suma += s[k] * s[k];

  if (va_[kCompresor] > 0 || baja_ != 1) {
    const float q = va_[kCompresor], umbral = -8 - 22 * q, razon = 1 - 1 / (1 + 4 * q);
    const float t = float(n) / hz_;
    sobre_ += (pico - sobre_) * (1 - std::exp(-t / (pico > sobre_ ? 0.008f : 0.2f)));
    const float db = 20 * std::log10(std::max(1e-5f, sobre_)), baja = de_db((db > umbral ? (umbral - db) * razon : 0) - umbral * razon * 0.7f), g0 = baja_;
    baja_ = q > 0 ? baja : 1;
    for (int k = 0; k < n; k++) {
      const float g = g0 + (baja_ - g0) * float(k) / float(n);
      s[2 * k] *= g, s[2 * k + 1] *= g;
    }
  }

  const bool iguala = quiere_[kIguala].load(std::memory_order_relaxed) > 0;
  if (iguala || gana_ != 1) {
    const float t = float(n) / hz_, m = suma / float(2 * n), g0 = gana_;
    // El silencio no cuenta: si no, subiría el ruido. Al principio se fía antes de lo que oye.
    if (iguala && m > 1e-5f) {
      visto_ += t;
      medio_ += (m - medio_) * (1 - std::exp(-t / std::max(0.3f, std::min(4.f, visto_))));
    }
    const float meta = iguala && visto_ > 0.2f ? std::max(0.25f, std::min(4.f, 0.13f / std::sqrt(std::max(1e-6f, medio_)))) : 1;
    const float paso = de_db((visto_ < 2 && iguala ? 20 : 4) * t);
    gana_ = std::max(gana_ / paso, std::min(gana_ * paso, meta));
    if (!iguala && std::fabs(gana_ - 1) < 0.001f) gana_ = 1, medio_ = visto_ = 0;
    for (int k = 0; k < n; k++) {
      const float g = g0 + (gana_ - g0) * float(k) / float(n);
      s[2 * k] *= g, s[2 * k + 1] *= g;
    }
  }

  if (antes[kSala] > 0 || va_[kSala] > 0) sala(s, n, antes[kSala], va_[kSala]);
}

Tope::Tope(int hz) : suelta_(1 - std::exp(-1.f / (0.15f * float(hz)))) {}

void Tope::hacer(float* s) {
  const float pico = std::max(std::fabs(s[0]), std::fabs(s[1]));
  tope_ = std::min(1.f, tope_ + (1.f - tope_) * suelta_);
  if (pico * tope_ > 0.985f) tope_ = 0.985f / pico;
  s[0] *= tope_, s[1] *= tope_;
}

}  // namespace efectos
