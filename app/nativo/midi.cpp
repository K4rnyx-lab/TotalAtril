// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

#include "midi.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <set>

#if defined(_WIN32)
#define NOMINMAX
#include <windows.h>
#endif

#define STB_VORBIS_HEADER_ONLY
#include "codec/tinysoundfont/stb_vorbis.c"

struct tsf_stream;
struct tsf_hydra;
static void apuntar_muestras(tsf_stream* s, unsigned n);
static int traer_muestras(tsf_stream* s, tsf_hydra* h, float** p, unsigned* n);
#define TSF_APUNTAR apuntar_muestras
#define TSF_TRAER traer_muestras
#define TSF_NO_STDIO
#define TSF_STATIC
#define TSF_IMPLEMENTATION
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#endif
#include "codec/tinysoundfont/tsf.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

namespace {

FILE* abrir_archivo(const char* ruta) {
#if defined(_WIN32)
  wchar_t w[2048];
  if (!MultiByteToWideChar(CP_UTF8, 0, ruta, -1, w, 2048)) return nullptr;
  return _wfopen(w, L"rb");
#else
  return std::fopen(ruta, "rb");
#endif
}
struct Cierra {
  void operator()(FILE* f) const { std::fclose(f); }
};
using Archivo = std::unique_ptr<FILE, Cierra>;

/// Un instrumento: banco y número. Los de percusión están en el banco 128.
using Programa = std::pair<int, int>;

/// El banco de sonidos mientras se carga.
struct Cargando {
  FILE* f;
  std::set<Programa> quiere;
  std::map<Programa, Programa> sale;  // el que se pide y el que hay
  long muestras = 0;
};

/// Las muestras, según llegan. Crece poco a poco y se entrega sin copiar: en una tableta antigua no sobra memoria.
struct Muestras {
  float* p = nullptr;
  size_t n = 0, cabe = 0;
  bool bien = true;
  float* hueco(size_t k) {
    if (n + k > cabe) {
      const size_t nuevo = std::max(n + k, cabe + cabe / 4 + 65536);
      auto* q = static_cast<float*>(std::realloc(p, nuevo * sizeof(float)));
      if (!q) {
        bien = false;
        return nullptr;
      }
      p = q, cabe = nuevo;
    }
    n += k;
    return p + n - k;
  }
  void ceros(size_t k) {
    if (float* q = hueco(k)) std::fill(q, q + k, 0.f);
  }
};

Cargando* de(tsf_stream* s) { return static_cast<Cargando*>(s->data); }

}  // namespace

static void apuntar_muestras(tsf_stream* s, unsigned) { de(s)->muestras = std::ftell(de(s)->f); }

/// Solo trae las muestras de los instrumentos que se van a usar: un banco entero ocuparía cientos de megas.
static int traer_muestras(tsf_stream* s, tsf_hydra* h, float** sale, unsigned* cuantas) {
  Cargando& c = *de(s);
  const unsigned total = *cuantas;
  *cuantas = 0;
  auto hay = [&](Programa p) {
    for (int i = 0; i < h->phdrNum - 1; i++)
      if (h->phdrs[i].bank == p.first && h->phdrs[i].preset == p.second) return true;
    return false;
  };
  std::set<Programa> usa;
  for (const Programa& p : c.quiere) {
    const bool ritmo = p.first == 128;
    Programa q = p;
    if (!hay(q)) q = ritmo ? Programa(128, 0) : Programa(0, p.second);
    if (!hay(q) && !ritmo) q = Programa(0, 0);
    if (!hay(q)) q = h->phdrNum > 1 ? Programa(h->phdrs[0].bank, h->phdrs[0].preset) : p;
    c.sale[p] = q;
    usa.insert(q);
  }
  // De los instrumentos a las muestras.
  std::vector<char> sirve(size_t(std::max(0, h->shdrNum)), 0), visto(size_t(std::max(0, h->instNum)), 0);
  for (int i = 0; i + 1 < h->phdrNum; i++) {
    if (!usa.count(Programa(h->phdrs[i].bank, h->phdrs[i].preset))) continue;
    for (int b = h->phdrs[i].presetBagNdx; b < h->phdrs[i + 1].presetBagNdx && b + 1 < h->pbagNum; b++) {
      for (int g = h->pbags[b].genNdx; g < h->pbags[b + 1].genNdx && g < h->pgenNum; g++) {
        const int in = h->pgens[g].genAmount.wordAmount;
        if (h->pgens[g].genOper != 41 || in + 1 >= h->instNum || visto[size_t(in)]) continue;
        visto[size_t(in)] = 1;
        for (int ib = h->insts[in].instBagNdx; ib < h->insts[in + 1].instBagNdx && ib + 1 < h->ibagNum; ib++) {
          for (int ig = h->ibags[ib].instGenNdx; ig < h->ibags[ib + 1].instGenNdx && ig < h->igenNum; ig++) {
            const int m = h->igens[ig].genAmount.wordAmount;
            if (h->igens[ig].genOper == 53 && m < h->shdrNum) sirve[size_t(m)] = 1;
          }
        }
      }
    }
  }
  // Un hueco al principio, para las que no se traen.
  Muestras todo;
  todo.ceros(64);
  std::vector<uint8_t> b;
  for (int i = 0; i < h->shdrNum && todo.bien; i++) {
    tsf_hydra_shdr& m = h->shdrs[i];
    const unsigned va = unsigned(todo.n);
    const bool ogg = (m.sampleType & 0x10) != 0;
    const uint64_t desde = ogg ? m.start : uint64_t(m.start) * 2, hasta = ogg ? m.end : uint64_t(m.end) * 2;
    bool bien = sirve[size_t(i)] && hasta > desde && hasta <= total;
    if (bien) {
      b.resize(size_t(hasta - desde));
      bien = std::fseek(c.f, c.muestras + long(desde), SEEK_SET) == 0 && std::fread(b.data(), 1, b.size(), c.f) == b.size();
    }
    if (bien && ogg) {
      int error = 0;
      stb_vorbis* v = stb_vorbis_open_memory(b.data(), int(b.size()), &error, nullptr);
      bien = v != nullptr;
      if (v) {
        float** x;
        int n;
        while ((n = stb_vorbis_get_frame_float(v, nullptr, &x)) > 0) {
          float* q = todo.hueco(size_t(n));
          if (!q) break;
          std::memcpy(q, x[0], size_t(n) * sizeof(float));
        }
        stb_vorbis_close(v);
      }
      m.startLoop += va, m.endLoop += va;
    } else if (bien) {
      if (float* q = todo.hueco(b.size() / 2))
        for (size_t k = 0; k + 1 < b.size(); k += 2) *q++ = float(int16_t(b[k] | b[k + 1] << 8)) / 32767.f;
      m.startLoop = m.startLoop - m.start + va, m.endLoop = m.endLoop - m.start + va;
    }
    if (!bien || todo.n == va) {
      todo.n = va;
      m.start = m.end = m.startLoop = m.endLoop = 0;
      continue;
    }
    m.start = va, m.end = unsigned(todo.n);
    m.startLoop = std::min(m.startLoop, m.end), m.endLoop = std::min(m.endLoop, m.end);
    // Al leer entre dos muestras se mira la siguiente.
    todo.ceros(16);
  }
  if (!todo.bien) {
    std::free(todo.p);
    return 0;
  }
  *sale = todo.p;
  *cuantas = unsigned(todo.n);
  return 1;
}

namespace midi {

// ---- Leer el archivo --------------------------------------------------------

namespace {

/// Los bytes de una pista. Pasado el final da ceros: un archivo cortado suena hasta donde llega.
struct Bytes {
  const uint8_t *p, *fin;
  bool queda() const { return p < fin; }
  int uno() { return p < fin ? *p++ : 0; }
  uint32_t grande(int n) {
    uint32_t v = 0;
    while (n--) v = v << 8 | uint32_t(uno());
    return v;
  }
  uint32_t variable() {
    uint32_t v = 0;
    for (int i = 0; i < 4; i++) {
      const int b = uno();
      v = v << 7 | uint32_t(b & 127);
      if (!(b & 128)) break;
    }
    return v;
  }
  Bytes trozo(uint32_t n) {
    Bytes r{p, p + std::min<size_t>(n, size_t(fin - p))};
    p = r.fin;
    return r;
  }
};

struct Crudo {
  uint64_t pulso;
  int orden;  // a la vez: primero se suelta, luego se cambia y luego se pulsa
  uint8_t tipo, a, b;
  int pista, canal;
};

constexpr int kTempo = 0x51, kCompas = 0x58;

}  // namespace

bool es_midi(const char* ruta) {
  Archivo f(abrir_archivo(ruta));
  char c[24] = {};
  if (!f || std::fread(c, 1, 24, f.get()) < 14) return false;
  return !std::memcmp(c, "MThd", 4) || (!std::memcmp(c, "RIFF", 4) && !std::memcmp(c + 8, "RMID", 4));
}

bool leer(const char* ruta, Pieza& z) {
  std::vector<uint8_t> todo;
  {
    Archivo f(abrir_archivo(ruta));
    if (!f || std::fseek(f.get(), 0, SEEK_END)) return false;
    const long n = std::ftell(f.get());
    if (n < 14 || n > 64 << 20) return false;
    todo.resize(size_t(n));
    std::rewind(f.get());
    if (std::fread(todo.data(), 1, todo.size(), f.get()) != todo.size()) return false;
  }
  Bytes t{todo.data(), todo.data() + todo.size()};
  if (!std::memcmp(t.p, "RIFF", 4)) {
    // El de Windows lleva el MIDI dentro.
    static const char cab[] = "MThd";
    t.p = std::search(t.p, t.fin, cab, cab + 4);
  }
  if (t.fin - t.p < 14 || std::memcmp(t.p, "MThd", 4)) return false;
  t.p += 4;
  Bytes cabeza = t.trozo(t.grande(4));
  const int formato = int(cabeza.grande(2));
  cabeza.grande(2);
  const int division = int(cabeza.grande(2));
  if (division == 0) return false;

  std::vector<Crudo> l;
  std::vector<std::string> nombres;
  uint64_t junta = 0;  // en el formato 2 las pistas van una detrás de otra
  while (t.fin - t.p >= 8) {
    const bool es = !std::memcmp(t.p, "MTrk", 4);
    t.p += 4;
    Bytes x = t.trozo(t.grande(4));
    if (!es) continue;
    const int pista = int(nombres.size());
    nombres.emplace_back();
    uint64_t en = formato == 2 ? junta : 0;
    int corre = 0, puerto = 0;
    std::map<int, uint64_t> abiertas;
    while (x.queda()) {
      en += x.variable();
      int s = x.uno();
      if (s == 0xff) {
        const int que = x.uno();
        Bytes d = x.trozo(x.variable());
        if (que == 0x2f) break;
        if (que == 3 && nombres.back().empty()) {
          nombres.back().assign(reinterpret_cast<const char*>(d.p), size_t(d.fin - d.p));
        } else if (que == 0x21) {
          puerto = d.uno();
        } else if (que == kTempo && d.fin - d.p >= 3) {
          // Va en tres bytes: el de más arriba, en [canal].
          l.push_back({en, 0, kTempo, d.p[1], d.p[2], pista, d.p[0]});
        } else if (que == kCompas && d.fin - d.p >= 2) {
          l.push_back({en, 0, kCompas, d.p[0], d.p[1], pista, 0});
        }
        continue;
      }
      if (s == 0xf0 || s == 0xf7) {
        x.trozo(x.variable());
        continue;
      }
      int a;
      if (s < 0x80) {
        if (!corre) return false;
        a = s, s = corre;
      } else if (s < 0xf0) {
        corre = s;
        a = x.uno();
      } else {
        continue;
      }
      a &= 127;
      const int tipo = s & 0xf0, canal = puerto * 16 + (s & 15), b = tipo == 0xc0 || tipo == 0xd0 ? 0 : x.uno() & 127;
      const bool pulsa = tipo == 0x90 && b > 0, suelta = tipo == 0x80 || (tipo == 0x90 && b == 0);
      if (suelta) {
        // Una nota que no dura nada se quedaría sonando: se soltaría antes de pulsarla.
        const auto i = abiertas.find(canal * 128 + a);
        const bool nada = i != abiertas.end() && i->second == en;
        if (i != abiertas.end()) abiertas.erase(i);
        l.push_back({en + (nada ? 1 : 0), 0, 0x80, uint8_t(a), 0, pista, canal});
      } else if (pulsa) {
        abiertas[canal * 128 + a] = en;
        l.push_back({en, 2, 0x90, uint8_t(a), uint8_t(b), pista, canal});
      } else if (tipo == 0xb0 || tipo == 0xc0 || tipo == 0xe0) {
        l.push_back({en, 1, uint8_t(tipo), uint8_t(a), uint8_t(b), pista, canal});
      }
    }
    // Las que se han quedado pulsadas acaban con la pista.
    for (const auto& [k, v] : abiertas) l.push_back({std::max(en, v + 1), 0, 0x80, uint8_t(k % 128), 0, pista, k / 128});
    junta = en;
  }
  std::stable_sort(l.begin(), l.end(), [](const Crudo& a, const Crudo& b) { return a.pulso != b.pulso ? a.pulso < b.pulso : a.orden < b.orden; });

  // Las partes: pista y canal que tocan algo.
  std::map<std::pair<int, int>, int> cual;
  for (const Crudo& c : l)
    if (c.tipo == 0x90) cual.emplace(std::make_pair(c.pista, c.canal), 0);
  if (cual.empty() || cual.size() > 2000) return false;
  for (auto& [k, v] : cual) {
    v = int(z.partes.size());
    Parte p;
    p.nombre = nombres[size_t(k.first)], p.pista = k.first, p.canal = k.second, p.percusion = k.second % 16 == 9, p.programa = -1;
    z.partes.push_back(std::move(p));
  }

  const bool segundos = (division & 0x8000) != 0;
  const double porPulso = segundos ? 1000.0 / ((256 - (division >> 8)) * std::max(1, division & 255)) : 0;
  double ms = 0, tempo = 500000;
  uint64_t antes = 0;
  int arriba = 4, abajo = 4;
  z.pulsos.push_back({0, 120, 4, 4});
  std::map<int, int> programa;
  for (const Crudo& c : l) {
    const double dt = double(c.pulso - antes);
    ms += segundos ? dt * porPulso : dt * tempo / 1000 / division;
    antes = c.pulso;
    if (c.tipo == kTempo) {
      const int v = c.canal << 16 | c.a << 8 | c.b;
      if (v > 0) tempo = v;
      z.pulsos.push_back({ms, 60e6 / tempo, arriba, abajo});
      continue;
    }
    if (c.tipo == kCompas) {
      if (c.a > 0 && c.b < 6) arriba = c.a, abajo = 1 << c.b;
      z.pulsos.push_back({ms, 60e6 / tempo, arriba, abajo});
      continue;
    }
    if (c.tipo == 0xc0) programa[c.canal] = c.a;
    int parte = -1;
    if (c.orden != 1) {
      const auto i = cual.find({c.pista, c.canal});
      if (i == cual.end()) continue;
      parte = i->second;
      if (c.tipo == 0x90) {
        Parte& p = z.partes[size_t(parte)];
        p.notas++;
        if (p.programa < 0) p.programa = programa.count(c.canal) ? programa[c.canal] : 0;
      }
    }
    z.sucesos.push_back({ms, c.tipo, c.a, c.b, int16_t(parte), int16_t(c.canal)});
  }
  // Lo que tarda en apagarse la última nota.
  z.dura = ms + 1500;
  return z.dura < 12 * 3600 * 1000.0;
}

// ---- Hacerlo sonar ----------------------------------------------------------

namespace {
float al_cubo(float x) { return x * x * x; }

/// Las medidas del eco de Freeverb (Jezar at Dreampoint, dominio público).
constexpr int kPeines[] = {1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617}, kPasa[] = {556, 441, 341, 225};
}  // namespace

Sinte::~Sinte() {
  if (f_) tsf_close(f_);
}

int Sinte::abrir(const char* ruta, const char* banco) {
  if (!midi::leer(ruta, pieza)) return -2;
  Archivo f(banco && *banco ? abrir_archivo(banco) : nullptr);
  if (!f) return kSinBanco;
  // Qué instrumentos pide: el número de cada uno, con el banco elegido antes por ese canal.
  Cargando c{f.get(), {}, {}, 0};
  struct Elegido {
    int alto = 0, bajo = 0, programa = 0;
    bool con = false;
  };
  std::map<int, Elegido> el;
  auto pide = [&](int canal) {
    const Elegido& e = el[canal];
    return Programa(canal % 16 == 9 ? 128 : e.con ? e.alto << 7 | e.bajo : e.alto, e.programa);
  };
  std::vector<Programa> pedidos;  // uno por cada cambio, en orden
  std::set<int> canales;
  for (const Parte& p : pieza.partes) canales.insert(p.canal);
  for (const int k : canales) c.quiere.insert(pide(k));
  for (const Suceso& s : pieza.sucesos) {
    Elegido& e = el[s.canal];
    if (s.tipo == 0xb0 && s.a == 0) e.alto = s.b, e.con = false;
    if (s.tipo == 0xb0 && s.a == 32) e.bajo = s.b, e.con = true;
    if (s.tipo != 0xc0) continue;
    e.programa = s.a;
    pedidos.push_back(pide(s.canal));
    if (canales.count(s.canal)) c.quiere.insert(pedidos.back());
  }
  tsf_stream x;
  x.data = &c;
  x.read = [](void* d, void* p, unsigned n) { return int(std::fread(p, 1, n, static_cast<Cargando*>(d)->f) == n); };
  x.skip = [](void* d, unsigned n) { return int(std::fseek(static_cast<Cargando*>(d)->f, long(n), SEEK_CUR) == 0); };
  f_ = tsf_load(&x);
  if (!f_) return kBancoMal;
  tsf_set_output(f_, TSF_STEREO_INTERLEAVED, kHz, -3);
  // Reservadas de una vez: con más notas a la vez, se quitan las que ya se están apagando.
  if (!tsf_set_max_voices(f_, 192)) return kSinMemoria;

  // El cambio de instrumento lleva ya apuntado el que hay de verdad en el banco.
  size_t i = 0;
  auto indice = [&](Programa p) {
    const auto q = c.sale.find(p);
    return std::max(0, q == c.sale.end() ? 0 : tsf_get_presetindex(f_, q->second.first, q->second.second));
  };
  for (Suceso& s : pieza.sucesos) {
    if (s.tipo != 0xc0) continue;
    const int n = indice(pedidos[i++]);
    s.a = uint8_t(n & 255), s.b = uint8_t(n >> 8);
  }
  int mayor = 0;
  for (const Suceso& s : pieza.sucesos) mayor = std::max(mayor, int(s.canal));
  for (const Parte& p : pieza.partes) mayor = std::max(mayor, p.canal);
  del_canal_.resize(size_t(mayor) + 1);
  for (size_t p = 0; p < pieza.partes.size(); p++) del_canal_[size_t(pieza.partes[p].canal)].push_back(int(p));
  el.clear();
  primero_.clear();
  for (const Parte& p : pieza.partes) primero_.push_back(indice(pide(p.canal)));
  volumen.reset(new std::atomic<float>[pieza.partes.size()]);
  for (size_t p = 0; p < pieza.partes.size(); p++) volumen[p] = 1;
  puesto_.assign(pieza.partes.size(), 1.f);
  for (int k = 0; k < 2; k++) {
    for (const int n : kPeines) peines_[k].push_back({std::vector<float>(size_t(n + k * 23)), 0, 0});
    for (const int n : kPasa) pasa_[k].push_back({std::vector<float>(size_t(n + k * 23)), 0, 0});
  }
  ir(0);
  return 0;
}

void Sinte::poner_de_fabrica() {
  tsf_note_off_all(f_);
  tsf_reset(f_);
  puestas_.clear();
  canales_.assign(del_canal_.size(), Canal());
  for (size_t p = 0; p < pieza.partes.size(); p++) {
    tsf_channel_midi_control(f_, int(p), 121, 0);
    tsf_channel_set_pitchwheel(f_, int(p), 8192);
    tsf_channel_set_sustain(f_, int(p), 0);
    tsf_channel_set_presetindex(f_, int(p), primero_[p]);
    subir(int(p));
  }
}

void Sinte::subir(int p) {
  const Canal& c = canales_[size_t(pieza.partes[size_t(p)].canal)];
  puesto_[size_t(p)] = volumen[size_t(p)].load();
  tsf_channel_set_volume(f_, p, al_cubo(c.volumen * c.expresion) * puesto_[size_t(p)]);
}

void Sinte::nota(int p, int tecla, float fuerza) {
  int sale = tecla;
  if (!pieza.partes[size_t(p)].percusion) {
    sale += tono_;
    while (sale > 127) sale -= 12;
    while (sale < 0) sale += 12;
  }
  puestas_.push_back({p, tecla, sale, fuerza});
  tsf_channel_note_on(f_, p, sale, fuerza);
}

void Sinte::soltar(int p, int tecla) {
  for (size_t i = 0; i < puestas_.size(); i++) {
    if (puestas_[i].parte != p || puestas_[i].tecla != tecla) continue;
    tsf_channel_note_off(f_, p, puestas_[i].sale);
    puestas_.erase(puestas_.begin() + long(i));
    return;
  }
}

/// [callado]: buscando el sitio; las notas solo se apuntan.
void Sinte::hacer(const Suceso& s, bool callado) {
  if (s.tipo == 0x90) {
    callado ? puestas_.push_back({s.parte, s.a, 0, float(s.b) / 127}) : nota(s.parte, s.a, float(s.b) / 127);
    return;
  }
  if (s.tipo == 0x80) {
    if (!callado) return soltar(s.parte, s.a);
    for (size_t i = 0; i < puestas_.size(); i++) {
      if (puestas_[i].parte != s.parte || puestas_[i].tecla != s.a) continue;
      puestas_.erase(puestas_.begin() + long(i));
      return;
    }
    return;
  }
  Canal& c = canales_[size_t(s.canal)];
  const bool control = s.tipo == 0xb0;
  if (control && s.a == 7) c.volumen = float(s.b) / 127;
  if (control && s.a == 11) c.expresion = float(s.b) / 127;
  if (control && s.a == 121) c.expresion = 1;
  for (const int p : del_canal_[size_t(s.canal)]) {
    if (s.tipo == 0xc0) {
      tsf_channel_set_presetindex(f_, p, s.a | s.b << 8);
    } else if (s.tipo == 0xe0) {
      tsf_channel_set_pitchwheel(f_, p, s.a | s.b << 7);
    } else if (s.a == 7 || s.a == 11) {
      subir(p);
    } else if (s.a == 121) {
      // Solo lo que dice la norma: el volumen y el sitio se quedan como están.
      tsf_channel_set_sustain(f_, p, 0), tsf_channel_set_pitchwheel(f_, p, 8192), subir(p);
    } else if (s.a != 0 && s.a != 32 && s.a != 39 && s.a != 43) {
      tsf_channel_midi_control(f_, p, s.a, s.b);
      if (s.a == 120 || s.a == 123)
        puestas_.erase(std::remove_if(puestas_.begin(), puestas_.end(), [&](const Puesta& x) { return x.parte == p; }), puestas_.end());
    }
  }
}

void Sinte::ir(double marco) {
  t_ = std::max(0.0, std::min(marco, marcos()));
  poner_de_fabrica();
  tono_ = semitonos.load();
  const double ms = t_ * 1000 / kHz;
  va_ = 0;
  // Las que acaban justo aquí también se sueltan: si no, se oiría un toque suelto.
  while (va_ < pieza.sucesos.size() && (pieza.sucesos[va_].ms < ms - 0.02 || (pieza.sucesos[va_].ms < ms + 0.02 && pieza.sucesos[va_].tipo == 0x80)))
    hacer(pieza.sucesos[va_++], true);
  // Lo que ya estaba sonando en ese punto.
  std::vector<Puesta> ya;
  ya.swap(puestas_);
  for (const Puesta& p : ya) nota(p.parte, p.tecla, p.fuerza);
  for (int k = 0; k < 2; k++) {
    for (Linea& l : peines_[k]) std::fill(l.v.begin(), l.v.end(), 0.f), l.baja = 0;
    for (Linea& l : pasa_[k]) std::fill(l.v.begin(), l.v.end(), 0.f);
  }
}

/// Lo que se ha movido en la pantalla.
void Sinte::cambios() {
  vel_ = std::max(0.05, double(velocidad.load()));
  for (size_t p = 0; p < pieza.partes.size(); p++)
    if (volumen[p].load() != puesto_[p]) subir(int(p));
  if (const int t = semitonos.load(); t != tono_) {
    tono_ = t;
    std::vector<Puesta> ya;
    for (size_t i = 0; i < puestas_.size();) {
      if (pieza.partes[size_t(puestas_[i].parte)].percusion) {
        i++;
        continue;
      }
      ya.push_back(puestas_[i]);
      tsf_channel_note_off(f_, puestas_[i].parte, puestas_[i].sale);
      puestas_.erase(puestas_.begin() + long(i));
    }
    for (const Puesta& p : ya) nota(p.parte, p.tecla, p.fuerza);
  }
}

void Sinte::leer(float* s, int n) {
  cambios();
  int hechos = 0;
  while (hechos < n) {
    int k = n - hechos;
    while (va_ < pieza.sucesos.size()) {
      const double en = pieza.sucesos[va_].ms * kHz / 1000;
      if (en > t_ + 0.5 * vel_) {
        k = std::max(1, int(std::min<double>(k, std::ceil((en - t_) / vel_))));
        break;
      }
      hacer(pieza.sucesos[va_++], false);
    }
    tsf_render_float(f_, s + hechos * 2, k, 0);
    hechos += k, t_ += k * vel_;
  }
  if (sala.load()) eco(s, n);
}

/// Un poco de sala: sin ella, los instrumentos suenan secos, como en un armario.
void Sinte::eco(float* s, int n) {
  constexpr float kVuelta = 0.80f, kApaga = 0.35f, kEntra = 0.015f, kSale = 0.55f;
  for (int i = 0; i < n; i++) {
    const float entra = (s[2 * i] + s[2 * i + 1]) * kEntra;
    float q[2];
    for (int k = 0; k < 2; k++) {
      float x = 0;
      for (Linea& l : peines_[k]) {
        float& v = l.v[l.i];
        x += v;
        l.baja = v * (1 - kApaga) + l.baja * kApaga + 1e-18f;
        v = entra + l.baja * kVuelta;
        if (++l.i == l.v.size()) l.i = 0;
      }
      for (Linea& l : pasa_[k]) {
        float& v = l.v[l.i];
        const float y = v - x;
        v = x + v * 0.5f;
        x = y;
        if (++l.i == l.v.size()) l.i = 0;
      }
      q[k] = x * kSale * 3;
    }
    s[2 * i] += q[0], s[2 * i + 1] += q[1];
  }
}

}  // namespace midi
