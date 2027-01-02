// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

// Los archivos MIDI: leerlos y hacerlos sonar con un banco de sonidos (SF2 o SF3).
#pragma once
#include <atomic>
#include <cstdint>
#include <memory>
#include <string>
#include <vector>

struct tsf;

namespace midi {

/// Un instrumento de la partitura: lo que toca una pista por un canal.
struct Parte {
  std::string nombre;  // tal como viene en el archivo, sin convertir
  int pista = 0, canal = 0, programa = 0, notas = 0;
  bool percusion = false;
};

struct Suceso {
  double ms;
  uint8_t tipo, a, b;
  int16_t parte;  // -1: a todas las del canal
  int16_t canal;
};

/// Lo leído del archivo.
struct Pieza {
  std::vector<Parte> partes;
  std::vector<Suceso> sucesos;
  double dura = 0;

  /// A qué pulso va desde cada momento: negras por minuto y lo que dice el compás.
  struct Pulso {
    double ms;
    double negras;
    int arriba, abajo;
  };
  std::vector<Pulso> pulsos;
};

bool es_midi(const char* ruta);
bool leer(const char* ruta, Pieza& p);

constexpr int kSinBanco = -4, kBancoMal = -5, kSinMemoria = -6;

/// Suena en estéreo a 44 100 Hz. El tono y la velocidad se cambian en las notas, no en el sonido: no se pierde nada.
class Sinte {
 public:
  static constexpr int kHz = 44100;
  ~Sinte();

  /// 0, o uno de los errores de arriba.
  int abrir(const char* ruta, const char* banco);

  /// Cuánto avanza la pieza por cada marco que sale.
  double paso() const { return vel_; }
  void leer(float* s, int n);
  void ir(double marco);
  bool acabado() const { return t_ >= marcos(); }
  double marcos() const { return pieza.dura * kHz / 1000; }

  Pieza pieza;
  std::atomic<int> semitonos{0};
  std::atomic<float> velocidad{1};
  std::atomic<bool> sala{true};
  /// El volumen de cada parte, de 0 a 2.
  std::unique_ptr<std::atomic<float>[]> volumen;

 private:
  struct Canal {
    float volumen = 100.f / 127, expresion = 1;
  };
  struct Puesta {
    int parte, tecla, sale;
    float fuerza;
  };
  void hacer(const Suceso& s, bool callado);
  void nota(int parte, int tecla, float fuerza);
  void soltar(int parte, int tecla);
  void subir(int parte);
  void poner_de_fabrica();
  void cambios();
  void eco(float* s, int n);

  tsf* f_ = nullptr;
  double t_ = 0, vel_ = 1;
  size_t va_ = 0;
  int tono_ = 0;
  std::vector<std::vector<int>> del_canal_;
  std::vector<Canal> canales_;
  std::vector<int> primero_;   // el instrumento con el que empieza cada parte
  std::vector<float> puesto_;  // el volumen con el que está sonando cada parte
  std::vector<Puesta> puestas_;
  struct Linea {
    std::vector<float> v;
    size_t i = 0;
    float baja = 0;
  };
  std::vector<Linea> peines_[2], pasa_[2];
};

}  // namespace midi
