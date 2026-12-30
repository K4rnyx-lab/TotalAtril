// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';

import 'package:flutter/material.dart';

import 'ajustes.dart';
import 'colecciones.dart' show pedirTexto;
import 'dibujo.dart';
import 'ipp.dart';
import 'movible.dart';
import 'red.dart';

/// Busca, elige y recuerda la impresora. La de siempre se encuentra aunque le haya cambiado la dirección.
class LaImpresora extends ChangeNotifier {
  LaImpresora(this.ajustes, this._buscador, {this.red = const RedPropia()});
  final Ajustes ajustes;
  final BuscadorImpresoras Function() _buscador;
  final RedPropia red;

  Impresora? _i;
  SabeImprimir? _s;
  List<Impresora> hay = const [];
  BuscadorImpresoras? _busca;
  String? _fallo;
  bool _mirando = false, _empezada = false, _fin = false, _sinRed = false;
  int _turno = 0;

  Impresora? get impresora => _i;
  bool get mirando => _mirando;
  bool get sistema => ajustes.imprimeSistema;

  /// Se le manda a ella, sin la ventana del sistema.
  bool get directa => !sistema && _i != null && (_s == null || _s!.formato != null);

  (String, String) get estado {
    if (sistema) return ('La ventana de Android', 'Ella elige la impresora');
    if (_i case final i?) {
      final s = _s;
      return (
        i.nombre,
        _fallo ??
            (s == null
                ? 'Buscándola…'
                : s.formato == null
                    ? 'Solo con la ventana de Android'
                    : s.avisos.firstOrNull ?? (s.parada ? 'Está parada' : 'Lista para imprimir')),
      );
    }
    if (_mirando) return ('Buscando impresoras…', 'Encendidas y en tu misma red');
    return hay.length > 1
        ? ('Elige una', 'Se han encontrado ${hay.length}')
        : ('Ninguna todavía', _sinRed ? 'No estás en ninguna wifi' : 'Toca para conectar una');
  }

  bool get mal => !sistema && _i != null && (_fallo != null || (_s?.atascada ?? false));

  void _avisar() {
    if (!_fin) notifyListeners();
  }

  void empezar() {
    if (_empezada) return;
    _empezada = true;
    unawaited(() async {
      await red.porLaWifi(true);
      if (_fin || sistema) return;
      if (ajustes.impresora case final i?) {
        await elegir(i);
      } else {
        await buscar();
      }
    }());
  }

  /// La [i], o la que ahora tenga su nombre en otra dirección.
  Future<void> elegir(Impresora i) async {
    final turno = ++_turno;
    ajustes.imprimeSistema = false;
    ajustes.impresora = _i = i;
    _s = null;
    _fallo = null;
    _avisar();
    final r = await encontrar(i, buscador: _buscador);
    if (_fin || turno != _turno) return;
    if (r == null) {
      _fallo = 'No contesta: ¿está encendida?';
    } else {
      _i = r.$1;
      _s = r.$2;
      ajustes.impresora = r.$1;
    }
    _avisar();
  }

  void elSistema() {
    _turno++;
    ajustes.imprimeSistema = true;
    _avisar();
  }

  /// Con [direccion], solo ahí. Devuelve si ha aparecido alguna.
  Future<bool> buscar({String? direccion}) async {
    _busca?.cerrar();
    final b = _busca = _buscador();
    _mirando = true;
    _sinRed = false;
    if (direccion == null) hay = const [];
    _avisar();
    b.encontrados.addListener(() {
      if (_fin || b != _busca) return;
      hay = {for (final e in [...hay, ...b.encontrados.value]) e.url.host: e}.values.toList();
      if (direccion != null) unawaited(elegir(b.encontrados.value.first));
      _avisar();
    });
    try {
      await red.porLaWifi(true);
      await b.buscar(direccion: direccion, espera: Duration(seconds: direccion == null ? 6 : 4));
    } catch (e) {
      debugPrint('Buscando impresoras: $e');
    }
    b.cerrar();
    if (_fin || b != _busca) return b.encontrados.value.isNotEmpty;
    _sinRed = hay.isEmpty && await red.direccion() == null;
    if (_fin) return false;
    _mirando = false;
    // Si solo hay una, es esa.
    if (_i == null && !sistema && hay.length == 1) unawaited(elegir(hay.single));
    _avisar();
    return b.encontrados.value.isNotEmpty;
  }

  /// Como está justo antes de imprimir.
  Future<(Impresora, SabeImprimir)> ahora() async {
    final r = await encontrar(_i!, buscador: _buscador);
    if (r == null) {
      _fallo = 'No contesta: ¿está encendida?';
      _avisar();
      throw FalloImpresora('${_i!.nombre} no contesta. Mira que esté encendida y en tu misma red.');
    }
    if (r.$2.formato == null) throw FalloImpresora('${r.$1.nombre} no entiende las hojas así. Elige «La ventana de Android».');
    if (!_fin) {
      _fallo = null;
      ajustes.impresora = _i = r.$1;
      _s = r.$2;
      _avisar();
    }
    return r;
  }

  @override
  void dispose() {
    _fin = true;
    _busca?.cerrar();
    unawaited(red.porLaWifi(false));
    super.dispose();
  }
}

/// El recuadro con la impresora elegida y cómo está. Al tocarlo, se cambia.
class CampoImpresora extends StatelessWidget {
  const CampoImpresora(this.la, {super.key, this.apagado = false});
  final LaImpresora la;
  final bool apagado;

  Future<void> _elegir(BuildContext context) async {
    void decir(String t) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text(t)));
      }
    }

    final r = await dialogo<Object>(
      context: context,
      builder: (d) => ListenableBuilder(
        listenable: la,
        builder: (d, _) => SimpleDialog(title: const Text('¿Con qué impresora?'), children: [
          for (final e in {for (final e in [?la.impresora, ...la.hay]) e.url.host: e}.values)
            ListTile(
              leading: const Dibujo('printer'),
              title: Text(e.nombre, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(e.url.host),
              selected: !la.sistema && e.url.host == la.impresora?.url.host,
              onTap: () => Navigator.pop(d, e),
            ),
          ListTile(
            leading: const Dibujo('gear'),
            title: const Text('La ventana de Android'),
            subtitle: const Text('Con los complementos que tengas de cada marca.'),
            selected: la.sistema,
            onTap: () => Navigator.pop(d, 'sistema'),
          ),
          ListTile(
            leading: la.mirando
                ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5))
                : const Dibujo('magnifying_glass_tilted_left'),
            title: Text(la.mirando ? 'Buscando…' : 'Buscar otra vez'),
            onTap: la.mirando ? null : () => unawaited(la.buscar()),
          ),
          ListTile(
            leading: const Dibujo('red_question_mark'),
            title: const Text('Conectar una que no sale…'),
            onTap: () => Navigator.pop(d, 'conectar'),
          ),
        ]),
      ),
    );
    if (!context.mounted || r == null) return;
    if (r is Impresora) return la.elegir(r);
    if (r == 'sistema') return la.elSistema();
    final m = await conectarImpresora(context, la);
    if (m != 'direccion' || !context.mounted) return;
    final t = await pedirTexto(context, 'Dirección de la impresora', si: 'Buscar', ayuda: 'Por ejemplo, 192.168.1.20');
    if (t == null || t.trim().isEmpty) return;
    if (!await la.buscar(direccion: t.trim())) decir('En ${t.trim()} no contesta ninguna impresora.');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: la,
        builder: (context, _) {
          final t = Theme.of(context), c = t.colorScheme;
          final (titulo, texto) = apagado && la.impresora == null ? ('Impresora', 'No hace falta') : la.estado;
          final caja = Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
                color: c.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: la.mal && !apagado ? c.error : c.outlineVariant)),
            child: Row(children: [
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall?.copyWith(height: 1.2)),
                  Text(texto,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.textTheme.labelSmall?.copyWith(color: la.mal && !apagado ? c.error : c.onSurfaceVariant)),
                ]),
              ),
              if (!apagado) Icon(Icons.arrow_drop_down, color: c.onSurfaceVariant),
            ]),
          );
          if (apagado) return Opacity(opacity: 0.5, child: caja);
          return Tooltip(
            message: 'Impresora',
            child: InkWell(borderRadius: BorderRadius.circular(10), onTap: () => unawaited(_elegir(context)), child: caja),
          );
        },
      );
}

/// Las maneras de llegar a una impresora que no sale sola, y lo que hay que hacer en cada una.
Future<String?> conectarImpresora(BuildContext context, LaImpresora la) async {
  final ip = await la.red.direccion();
  if (!context.mounted) return null;
  return dialogo<String>(
    context: context,
    builder: (d) => _Conectar(la, ip),
  );
}

class _Conectar extends StatefulWidget {
  const _Conectar(this.la, this.ip);
  final LaImpresora la;
  final String? ip;

  @override
  State<_Conectar> createState() => _ConectarState();
}

/// Al volver de los ajustes de Android se busca sin que haya que pedirlo.
class _ConectarState extends State<_Conectar> with WidgetsBindingObserver {
  late String? _ip = widget.ip;
  bool _fuera = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed || !_fuera) return;
    _fuera = false;
    unawaited(() async {
      final ip = await widget.la.red.direccion();
      if (mounted) setState(() => _ip = ip);
      await _buscar();
    }());
  }

  Future<void> _buscar() async {
    if (await widget.la.buscar() && mounted) {
      final l = widget.la;
      if (l.hay.length == 1) {
        unawaited(l.elegir(l.hay.single));
        Navigator.pop(context);
      }
    }
  }

  Future<void> _salir(Future<void> Function() a) {
    _fuera = true;
    return a();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context), la = widget.la;
    Widget manera(IconData i, String titulo, String texto, String boton, VoidCallback? al) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(children: [
            Icon(i, color: t.colorScheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(titulo, style: t.textTheme.titleSmall),
                Text(texto, style: t.textTheme.bodySmall),
              ]),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 92,
              child: OutlinedButton(
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
                  onPressed: al,
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text(boton))),
            ),
          ]),
        );
    return ListenableBuilder(
      listenable: la,
      builder: (context, _) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
        contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        actionsPadding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        title: const Text('Conectar la impresora'),
        content: SizedBox(
          width: 520,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: (MediaQuery.sizeOf(context).width - 72).clamp(300, 520),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_ip == null || _ip!.isEmpty ? 'Este aparato no está en ninguna wifi.' : 'Este aparato está en la red con la dirección $_ip.',
                    style: t.textTheme.bodyMedium),
                manera(Icons.wifi, 'La misma red', 'Las dos en el mismo router, por wifi o por cable. Sale sola.',
                    la.mirando ? 'Buscando…' : 'Buscar', la.mirando ? null : _buscar),
                manera(Icons.wifi_tethering, 'Wi-Fi Direct, sin router',
                    'Actívalo en la impresora y elige aquí su red, que empieza por DIRECT. La contraseña sale en la impresora. Al volver, se busca sola.',
                    'Ver redes', () => _salir(la.red.ajustesWifi)),
                manera(Icons.pin_outlined, 'Por su dirección IP', 'Está en la pantalla de la impresora, en los ajustes de red.', 'Escribirla',
                    () => Navigator.pop(context, 'direccion')),
                manera(Icons.extension_outlined, 'Bluetooth, USB u otras',
                    'Con el complemento de impresión de su marca, si lo tiene. Después, elige «La ventana de Android».', 'Ajustes',
                    () => _salir(la.red.ajustesImprimir)),
              ]),
            ),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cerrar'))],
      ),
    );
  }
}
