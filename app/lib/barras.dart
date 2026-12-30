// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Las barras de Android (hora, wifi… y los tres botones), como en TotalTeca. Escondidas, salen un momento al deslizar
/// desde el borde. Las que se ven no tapan nada.
enum BarrasSistema {
  escondidas('Escondidas'),
  botones('Solo botones'),
  todas('A la vista');

  const BarrasSistema(this.nombre);
  final String nombre;
}

BarrasSistema _elegidas = BarrasSistema.escondidas;
bool _llena = false;
BarrasSistema? _puestas;

/// Las de toda la aplicación, según los ajustes.
void ponerBarras(BarrasSistema b) {
  _elegidas = b;
  _aplicar();
}

/// A pantalla completa se esconden siempre; al salir vuelven las elegidas.
void pantallaLlena(bool si) {
  _llena = si;
  _aplicar();
}

void _aplicar() {
  if (defaultTargetPlatform != TargetPlatform.android) return;
  final b = _llena ? BarrasSistema.escondidas : _elegidas;
  if (b == _puestas) return;
  _puestas = b;
  unawaited(switch (b) {
    BarrasSistema.escondidas => SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
    BarrasSistema.botones => SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: [SystemUiOverlay.bottom]),
    // No «edgeToEdge»: con Android 5 no hace nada.
    BarrasSistema.todas => SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: SystemUiOverlay.values),
  });
}
