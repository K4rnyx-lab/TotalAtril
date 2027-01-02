// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

import 'dart:async';
import 'dart:math' as math;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ajustes.dart';
import 'apartados.dart';
import 'apuntes.dart' show Apunte;
import 'apuntes_ui.dart';
import 'nota_pdf.dart';
import 'archivos.dart';
import 'buscar.dart';
import 'coleccion.dart';
import 'exportar.dart';
import 'grabacion.dart';
import 'grabadora_ui.dart';
import 'tocar.dart';
import 'escanear.dart';
import 'ficha_ui.dart';
import 'imprimir.dart';
import 'indice.dart';
import 'inicio.dart' show DialogoAjustes;
import 'notas_pdf.dart';
import 'dibujo.dart';
import 'documento.dart';
import 'recuperacion.dart';
import 'sesion.dart';
import 'sincro.dart';
import 'tiempos.dart';
import 'metronomo.dart';
import 'midi.dart';
import 'musica.dart';
import 'visor.dart';
import 'vista.dart';
import 'movible.dart';

/// Abre partituras desde Inicio, desde una carpeta o desde el propio visor, y las anota en los recientes.
class Abridor {
  Abridor(this.archivos, this.ajustes, this.recuperacion, {this.datos}) {
    metronomo.alCambiar = _pulsoCambiado;
  }

  /// Donde se apuntan los cambios sin guardar.
  final Directory recuperacion;
  /// Donde se guarda lo que ya se sabe de las carpetas. null: en ningún sitio.
  final Directory? datos;
  late final indice = Indice(archivos, ajustes, datos);
  final Archivos archivos;

  /// Lee otra vez los ajustes y empieza de nuevo, con otro [Abridor]. null: no se puede (pruebas).
  Future<Abridor> Function()? volverAEmpezar;
  final Ajustes ajustes;
  bool _ocupado = false;

  /// El metrónomo de toda la app. Cada partitura guarda su tempo.
  late final metronomo = Metronomo(
      pulso: ajustes.musica.pulso, timbre: ajustes.musica.timbreMetronomo, volumen: ajustes.musica.volumenMetronomo, estudio: ajustes.musica.estudio);

  void _pulsoCambiado() {
    final m = ajustes.musica
      ..timbreMetronomo = metronomo.timbre
      ..volumenMetronomo = metronomo.volumen
      ..estudio = metronomo.estudio;
    if (metronomo.de case final r?) return ajustes.ponerPulso(r, metronomo.pulso);
    m.pulso = metronomo.pulso;
    ajustes.musicaCambiada();
  }

  /// Bloqueo de concierto: sigue puesto al pasar de una pieza a otra, hasta salir de la partitura.
  late final ValueNotifier<bool> concierto = ValueNotifier(false)..addListener(() => concierto.value ? _empezo ??= DateTime.now() : null);

  /// Cuándo se puso el bloqueo por primera vez, hasta que se cierra la última partitura.
  DateTime? _empezo;

  /// Una para toda la app: sigue grabando aunque se cambie de pantalla.
  late final grabadora = Grabadora(datos);
  late final bancos = Bancos(ajustes, datos);
  late Sincro sincro = Sincro(ajustes.apuntes, datos, conocida: conocida);

  /// Una partitura de este aparato que se llama así, aunque esté en otra carpeta.
  Reciente? conocida(String nombre) {
    for (final r in [...ajustes.recientes, ...ajustes.favoritas, for (final c in ajustes.colecciones) for (final p in c.piezas) p.partitura]) {
      if (r.nombre == nombre) return Reciente([...r.ids], r.nombre, sub: r.sub);
    }
    final h = indice.todo.where((h) => !h.e.carpeta && h.e.nombre == nombre).firstOrNull;
    return h == null ? null : Reciente([h.e.id], nombre, sub: h.sub);
  }

  late final oidor = Oidor()
    ..antesDeMidi = bancos.poner
    ..efectos = ajustes.efectos
    ..alDejar = (id, va, dura) {
      if (ajustes.seguirAudio) ajustes.ponerPorDonde(id, va, dura);
    }
    ..alAcabar = _alAcabarDeOir;

  /// Suena un audio de la carpeta, como se dejó la última vez.
  Future<void> oir(Elemento e) async {
    final ruta = await archivos.preparar(e.id);
    if (!oidor.oidos.contains(e.id)) oidor.oidos.add(e.id);
    await oidor.tocar(e.id, ruta, como: ajustes.comoTocar(e.id), elemento: e, desde: ajustes.seguirAudio ? ajustes.porDonde(e.id) : null);
  }

  final _azar = math.Random();
  late int _suerte = _azar.nextInt(1 << 20);

  /// El anterior o el siguiente de la lista que suena. null si no hay más.
  Elemento? vecino(int s) {
    final l = oidor.lista;
    if (ajustes.alAzar) {
      // Hacia atrás, por donde se ha venido; hacia delante, uno que aún no haya sonado.
      final h = oidor.oidos, i = h.indexOf(oidor.id ?? ''), j = i + s;
      if (i >= 0 && j >= 0 && j < h.length) return l.where((x) => x.id == h[j]).firstOrNull;
      final quedan = [for (final x in l) if (!h.contains(x.id)) x];
      // Siempre el mismo hasta que suene: los botones lo preguntan muchas veces.
      return s < 0 || quedan.isEmpty ? null : quedan[(_suerte ^ h.length) % quedan.length];
    }
    final i = l.indexWhere((x) => x.id == oidor.id), j = i + s;
    return i >= 0 && j >= 0 && j < l.length ? l[j] : null;
  }

  /// Como en todos: si ya ha empezado, «anterior» vuelve primero al principio.
  void oirVecino(int s) {
    final e = vecino(s);
    if (s < 0 && (e == null || oidor.va > const Duration(seconds: 3))) return unawaited(oidor.ir(Duration.zero));
    if (e != null) _oirSinPantalla(e);
  }

  void _oirSinPantalla(Elemento e) => unawaited(oir(e).catchError((Object x) async {
        await oidor.callar();
        if (navegador.currentState case final n?) avisar(n, 'No se puede escuchar «${e.nombre}»', x);
      }));

  bool _alAcabarDeOir() {
    final ya = oidor.elemento, l = oidor.lista;
    if (ya == null || ajustes.alFinal == AlFinal.parar) return false;
    Elemento e;
    if (ajustes.alFinal == AlFinal.uno || l.isEmpty) {
      e = ya;
    } else if (ajustes.alAzar) {
      // Han sonado todos: otra vuelta, con otro orden y sin empezar por el mismo.
      if (vecino(1) == null) {
        _suerte = _azar.nextInt(1 << 20);
        oidor.oidos
          ..clear()
          ..add(ya.id);
      }
      e = vecino(1) ?? ya;
    } else {
      e = l[(l.indexWhere((x) => x.id == ya.id) + 1) % l.length];
    }
    _oirSinPantalla(e);
    return true;
  }

  /// Los audios de esa partitura o, si aún no tiene, todos, para unirle uno.
  Future<void> audiosDe(NavigatorState nav, Reciente r) {
    final tiene = ajustes.tieneAudios(r);
    if (!tiene) avisoCorto(nav, 'Aún no tiene audios. En el menú ⋮ de uno, elige «Unir a una partitura».');
    return audio(nav, vista: VistaAudio.reproductor, solo: tiene ? r : null);
  }
  final navegador = GlobalKey<NavigatorState>();

  /// La pantalla no se apaga mientras se lee o se afina.
  void mirando(bool si) {
    _abiertos += si ? 1 : -1;
    if (_abiertos == (si ? 1 : 0)) unawaited(archivos.pantallaEncendida(si));
  }

  /// La partitura abierta. Sigue ahí, con lo anotado, mientras se busca otra o se afina.
  Route<void>? _lector;
  GlobalKey<VisorState>? _visor;

  Sesion? _sesion;

  /// La partitura abierta que tiene anotaciones sin guardar. null si no hay ninguna.
  String? get sinGuardar => _lector != null && (_sesion?.anotaciones.sinGuardar ?? false) ? _sesion!.reciente.nombre : null;

  /// Si este archivo es el que está abierto en el lector, o su copia anotada.
  bool enLector(String id) =>
      _lector != null && [...?_sesion?.reciente.ids, ?_sesion?.copia?.id].any((x) => mismoArchivo(x, id));

  static const _enBuscar = RouteSettings(name: 'buscar'), _enMusica = RouteSettings(name: 'musica'), _enApuntes = RouteSettings(name: 'apuntes');

  /// La última de las útiles musicales que se ha usado.
  Util ultima = Util.metronomo;

  /// Va a un apartado con los botones grandes. La partitura abierta solo se cierra al volver a Inicio, y pregunta si hay algo
  /// sin guardar.
  Future<void> ir(NavigatorState nav, Apartado a) async {
    if (_ocupado) return;
    void quitar(bool Function(Route<dynamic>) hasta) => nav.popUntil((r) => r.isFirst || r == _lector || hasta(r));
    switch (a) {
      case Apartado.ajustes:
        await dialogo<void>(context: nav.context, builder: (_) => DialogoAjustes(archivos: archivos, ajustes: ajustes, abridor: this));
      case Apartado.mas:
        break; // Lo abre la propia barra.
      case Apartado.ayuda:
        avisoCorto(nav, 'La ayuda está en preparación.');
      case Apartado.inicio:
        quitar((_) => false);
        if (_lector != null) await _visor?.currentState?.salir();
        // Debajo del lector puede quedar la carpeta o la búsqueda desde la que se abrió.
        if (!(_lector?.isActive ?? false) && nav.mounted) nav.popUntil((r) => r.isFirst);
      case Apartado.lector:
        if (_lector != null) return quitar((_) => false);
        quitar((r) => r.settings.name != 'musica');
        final l = ajustes.recientes;
        await (l.isEmpty ? elegir(nav) : abrir(nav, Reciente(l.first.ids, l.first.nombre, sub: l.first.sub), seguir: true));
      case Apartado.buscar:
        quitar((r) => r.settings.name == 'buscar');
        var ya = false;
        nav.popUntil((r) {
          ya = r.settings.name == 'buscar';
          return true;
        });
        if (!ya) unawaited(nav.push(MaterialPageRoute<void>(settings: _enBuscar, builder: (_) => PantallaBuscar(abridor: this))));
      case Apartado.apuntes:
        await apuntes(nav);
      case Apartado.musica:
        await musica(nav, ultima);
      case Apartado.metronomo || Apartado.afinador || Apartado.notas || Apartado.audio || Apartado.decibelios:
        await musica(nav, Util.values.byName(a.name));
    }
  }

  /// Las notas escritas. Con [solo], las de esa partitura. Debajo sigue lo que hubiera: la partitura abierta, por ejemplo.
  Future<void> apuntes(NavigatorState nav, {Reciente? solo}) {
    nav.popUntil((r) => r.settings.name != 'apuntes' && r.settings.name != 'apunte');
    return nav.push(MaterialPageRoute<void>(settings: _enApuntes, builder: (_) => PantallaApuntes(abridor: this, solo: solo)));
  }

  /// La partitura que hay abierta en el atril.
  Reciente? get abierta => _lector == null ? null : _sesion?.reciente;

  Future<void> musica(NavigatorState nav, [Util inicial = Util.metronomo]) {
    ultima = inicial;
    nav.popUntil((r) => r.settings.name != 'musica');
    return nav.push(MaterialPageRoute<void>(settings: _enMusica, builder: (_) => PantallaMusica(abridor: this, inicial: inicial)));
  }

  Future<void> audio(NavigatorState nav, {VistaAudio vista = VistaAudio.grabadora, Reciente? solo, Elemento? oir, List<Elemento> lista = const []}) {
    ultima = Util.audio;
    nav.popUntil((r) => r.settings.name != 'musica');
    return nav.push(MaterialPageRoute<void>(
        settings: _enMusica, builder: (_) => PantallaMusica(abridor: this, inicial: Util.audio, vistaAudio: vista, solo: solo, oir: oir, lista: lista)));
  }

  Future<void> irAGrabar() async {
    if (navegador.currentState case final n?) await audio(n);
  }

  /// Desde la pastilla: lo grabado espera en la grabadora hasta que se guarde.
  Future<void> pararYAvisar() async {
    await grabadora.parar();
    final n = navegador.currentState;
    if (n == null || !n.mounted || grabadora.toma == null) return;
    final avisos = ScaffoldMessenger.of(n.context)..clearSnackBars();
    avisos.showSnackBar(SnackBar(
      duration: const Duration(seconds: 6),
      content: Row(children: [
        Expanded(child: Text('Grabación de ${duracion(grabadora.dura)} sin guardar')),
        FilledButton(
            onPressed: () {
              avisos.hideCurrentSnackBar();
              unawaited(audio(n));
            },
            child: const Text('Guardarla')),
      ]),
    ));
  }

  /// Graba mientras se toca con la partitura delante.
  Future<void> grabarCon(NavigatorState nav, Reciente r) async {
    if (grabadora.activa) return audio(nav);
    if (grabadora.toma == null) grabadora.recuperar();
    if (grabadora.toma != null) {
      avisoCorto(nav, 'Antes, guarda o elimina la grabación anterior.');
      return audio(nav);
    }
    await oidor.callar();
    await grabadora.empezar(ajustes.comoGrabar, partitura: (r.ids, r.nombre));
    if (!nav.mounted || grabadora.activa) return;
    if (grabadora.sinPermiso) {
      avisoCorto(nav, 'Para grabar hace falta permiso para usar el micrófono.');
    } else if (grabadora.fallo case final f?) {
      avisar(nav, 'No se puede grabar', f);
    }
  }

  int _abiertos = 0, _lectores = 0;

  Future<void> elegir(NavigatorState nav, {String? desde, bool cambiar = false}) async {
    try {
      final l = [...?await archivos.elegirArchivos(desde: desde)];
      if (l.isEmpty) return;
      l.sort((a, b) => compararNombres(a.nombre, b.nombre));
      final nombre = l.length == 1 ? l.first.nombre : '${l.first.nombre} y ${l.length - 1} más';
      await abrir(nav, Reciente([for (final e in l) e.id], nombre), cambiar: cambiar);
    } catch (e) {
      _aviso(nav, 'No se ha podido elegir la partitura', e);
    }
  }

  /// Lo que se manda aquí desde Drive, WhatsApp, el correo…, también si la aplicación ya estaba abierta.
  void recibirSiempre() {
    archivos.alLlegar = () => unawaited(recibir());
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(recibir()));
  }

  Future<void> recibir() async {
    final nav = navegador.currentState;
    if (nav == null) return;
    try {
      final l = await archivos.recibidos();
      if (l.isEmpty || !nav.mounted) return;
      final si = [for (final e in l) if (esPartitura(e.nombre)) e];
      if (si.isEmpty) return avisar(nav, 'No se puede abrir «${l.first.nombre}»', 'Aquí se abren PDF, fotos, Word, texto y ChordPro.');
      si.sort((a, b) => compararNombres(a.nombre, b.nombre));
      await abrir(nav, Reciente([for (final e in si) e.id], si.length == 1 ? si.first.nombre : '${si.first.nombre} y ${si.length - 1} más'));
    } catch (e) {
      _aviso(nav, 'No se ha podido abrir lo que ha llegado', e);
    }
  }

  /// Una carpeta nueva para recorrer. Queda en las ubicaciones. null si se cancela.
  Future<Elemento?> elegirCarpeta(NavigatorState nav, {Unidad? unidad}) async {
    final c = await archivos.elegirCarpeta(unidad: unidad);
    if (c == null) return null;
    final lugar = lugarDe(c.id);
    // En las nubes el lugar no dice qué carpeta es.
    final nombre = !c.id.startsWith('content:') || lugar.isEmpty
        ? c.id
        : lugar.contains('›') || lugar == c.nombre
            ? lugar
            : '$lugar › ${c.nombre}';
    for (final u in ajustes.anotarUbicacion(Ubicacion(c.id, nombre, carpeta: true))) {
      unawaited(soltar(u.id));
    }
    return c;
  }

  /// Una pieza de una colección. Al acabarla se pasa a la siguiente.
  Future<void> abrirColeccion(NavigatorState nav, EnColeccion en, {bool cambiar = false, bool porElFinal = false}) {
    final p = en.pieza.partitura;
    return abrir(nav, Reciente(p.ids, p.nombre, sub: p.sub), cambiar: cambiar, en: en, porElFinal: porElFinal);
  }

  /// Comparte los archivos con otra aplicación, por Bluetooth… Si alguno tiene copia anotada, pregunta cuál.
  Future<void> compartir(NavigatorState nav, List<Reciente> l) async {
    if (_ocupado || l.isEmpty) return;
    _ocupado = true;
    try {
      final copias = <Reciente, Copia>{};
      for (final r in l) {
        final c = ajustes.copiaDe(r);
        if (c != null && c.id != r.ids.first && await archivos.existe(c.id)) copias[r] = c;
      }
      var anotada = false;
      if (copias.isNotEmpty) {
        if (!nav.mounted) return;
        final v = await dialogo<bool>(
          context: nav.context,
          builder: (d) => AlertDialog(
            title: const Text('¿Qué quieres compartir?'),
            content: Text(l.length == 1
                ? '«${l.first.nombre}» tiene una copia con tus anotaciones: «${copias.values.first.nombre}».'
                : '${copias.length} de las ${l.length} tienen una copia con tus anotaciones.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
              TextButton(onPressed: () => Navigator.pop(d, false), child: Text(l.length == 1 ? 'El original' : 'Los originales')),
              FilledButton(
                  onPressed: () => Navigator.pop(d, true), child: Text(l.length == 1 ? 'La copia anotada' : 'Las anotadas')),
            ],
          ),
        );
        if (v == null) return;
        anotada = v;
      }
      final ids = {
        for (final r in l)
          if (anotada && copias[r] != null) copias[r]!.id else ...r.ids,
      }.toList();
      if (!nav.mounted) return;
      final rutas = await _conEspera(nav, 'Preparando…', () => archivos.prepararVarios(ids));
      if (rutas != null) await archivos.enviar(rutas);
    } catch (e) {
      _aviso(nav, 'No se ha podido compartir', e);
    } finally {
      _ocupado = false;
    }
  }

  /// Una colección entera en un solo PDF, para guardarlo donde se quiera.
  Future<void> exportar(NavigatorState nav, Coleccion c) async {
    if (_ocupado || c.piezas.isEmpty) return;
    _ocupado = true;
    Directory? tmp;
    try {
      final copias = <Reciente, Copia>{}, faltan = <String>{};
      for (final p in c.piezas) {
        final r = p.partitura, x = ajustes.copiaDe(r);
        if (x != null && x.id != r.ids.first && await archivos.existe(x.id)) copias[r] = x;
        for (final id in r.ids) {
          if (copias[r] == null && !await archivos.existe(id)) faltan.add(r.nombre);
        }
      }
      if (!nav.mounted) return;
      if (faltan.isNotEmpty) {
        return _aviso(nav, 'No se puede exportar', FormatException('No se encuentra ${faltan.map((n) => '«$n»').join(', ')}.'));
      }
      final v = await _comoExportar(nav, c);
      if (v == null) return;
      final (indice, notas) = v;
      final sale = await _conEspera(nav, 'Preparando el PDF…', () async {
        final d = tmp = await Directory.systemTemp.createTemp('atril');
        return exportarColeccion(archivos, c, notas ? copias : const {}, d, conIndice: indice, conNotas: notas);
      });
      if (sale == null || !nav.mounted) return;
      final e = await archivos.elegirDestino('${c.nombre.replaceAll(RegExp(r'[/\\:*?"<>|]'), '-')}.pdf', desde: ajustes.anotadas?.id);
      if (e == null) return;
      if (c.piezas.any((p) => p.partitura.ids.any((x) => mismoArchivo(x, e.id)) || copias[p.partitura]?.id == e.id)) {
        throw const FormatException('Ese archivo es una de las partituras de la colección. Elige otro nombre.');
      }
      await archivos.sobrescribir(sale, e.id);
      if (!nav.mounted) return;
      final avisos = ScaffoldMessenger.of(nav.context)..clearSnackBars();
      avisos.showSnackBar(SnackBar(
        duration: const Duration(seconds: 6),
        // Con SnackBarAction, el Flutter de Windows no lo quita nunca.
        content: Row(children: [
          Expanded(child: Text('Guardada como «${e.nombre}»')),
          FilledButton(
              onPressed: () {
                avisos.hideCurrentSnackBar();
                unawaited(abrir(nav, Reciente([e.id], e.nombre)));
              },
              child: const Text('Abrir')),
        ]),
      ));
    } catch (e) {
      _aviso(nav, 'No se ha podido exportar', e);
    } finally {
      _ocupado = false;
      if (tmp case final d?) unawaited(colaPdf.hacer(() => d.delete(recursive: true)).then((_) {}, onError: (_) {}));
    }
  }

  /// Escanea a la carpeta que se elija. null si no se guarda.
  Future<Reciente?> escanear(NavigatorState nav, {String? para}) => nav.push(MaterialPageRoute<Reciente>(
      builder: (_) => PantallaEscanear(archivos: archivos, ajustes: ajustes, para: para)));

  /// Desde Inicio: lo escaneado se puede abrir enseguida.
  Future<void> escanearYAbrir(NavigatorState nav) async {
    final e = await escanear(nav);
    if (e == null || !nav.mounted) return;
    final abrirla = await dialogo<bool>(
      context: nav.context,
      builder: (d) => AlertDialog(
        title: const Text('Partitura guardada'),
        content: Text('«${e.nombre}» está en ${ajustes.escaneadas?.nombre ?? 'la carpeta elegida'}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cerrar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Abrirla')),
        ],
      ),
    );
    if (abrirla == true && nav.mounted) await abrir(nav, e);
  }

  Future<void> _pantallaImprimir(NavigatorState nav, ParaImprimir que) =>
      nav.push(MaterialPageRoute<void>(builder: (_) => PantallaImprimir(que: que, archivos: archivos, ajustes: ajustes)));

  /// La vista previa para imprimir una partitura o guardarla en PDF. Con [sesion], la que está abierta, por [pagina].
  Future<void> imprimir(NavigatorState nav, Reciente r, {Sesion? sesion, int pagina = 0}) async {
    if (_ocupado) return;
    _ocupado = true;
    Sesion? s = sesion;
    try {
      if (s == null) {
        final c = ajustes.copiaDe(r);
        final copia = c != null && c.id != r.ids.first && await archivos.existe(c.id) ? c : null;
        if (!nav.mounted) return;
        s = await _conEspera(nav, 'Preparando…', () => Sesion.abrir(archivos, ajustes, r, recuperacion, copia: copia));
      }
      final x = s;
      if (x == null || !nav.mounted) return;
      _ocupado = false;
      await _pantallaImprimir(
          nav,
          ParaImprimir(nombreObra(r.nombre), x.pdf,
              hayNotas: !x.anotaciones.vacia, foto: x.deFotos, pagina: pagina, originales: {...r.ids, ?x.copia?.id}));
    } catch (e) {
      _aviso(nav, 'No se ha podido preparar «${r.nombre}»', e);
    } finally {
      _ocupado = false;
      if (sesion == null) s?.cerrar();
    }
  }

  /// Una nota, en hojas DIN A4: vista previa, imprimir, guardar en PDF o compartir.
  Future<void> imprimirNota(NavigatorState nav, Apunte a) async {
    if (_ocupado) return;
    final tmp = await Directory.systemTemp.createTemp('nota');
    try {
      if (!nav.mounted) return;
      await _pantallaImprimir(nav, ParaImprimir(_nombreNota(a), (_) => notaAPdf(a, ajustes.apuntes, tmp)));
    } catch (e) {
      _aviso(nav, 'No se ha podido preparar la nota', e);
    } finally {
      unawaited(colaPdf.hacer(() => tmp.delete(recursive: true)).then((_) {}, onError: (_) {}));
    }
  }

  static String _nombreNota(Apunte a) {
    final n = a.nombre.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ').replaceAll(RegExp(r' +'), ' ').trim();
    return n.isEmpty ? 'Nota' : n.length > 60 ? n.substring(0, 60).trim() : n;
  }

  /// La nota en PDF, por Bluetooth, correo…
  Future<void> compartirNota(Apunte a) async {
    final tmp = await Directory.systemTemp.createTemp('nota');
    final f = await File(await notaAPdf(a, ajustes.apuntes, tmp)).rename('${tmp.path}${Platform.pathSeparator}${_nombreNota(a)}.pdf');
    await archivos.enviar([f.path]);
  }

  /// Una colección entera, con su índice delante.
  Future<void> imprimirColeccion(NavigatorState nav, Coleccion c) async {
    if (_ocupado || c.piezas.isEmpty) return;
    _ocupado = true;
    final tmp = await Directory.systemTemp.createTemp('atril');
    try {
      final copias = <Reciente, Copia>{};
      for (final p in c.piezas) {
        final x = ajustes.copiaDe(p.partitura);
        if (x != null && x.id != p.partitura.ids.first && await archivos.existe(x.id)) copias[p.partitura] = x;
      }
      if (!nav.mounted) return;
      _ocupado = false;
      await _pantallaImprimir(
          nav,
          ParaImprimir(c.nombre, (notas) async {
            final d = await Directory('${tmp.path}${Platform.pathSeparator}$notas').create();
            return exportarColeccion(archivos, c, notas ? copias : const {}, d, conNotas: notas);
          }, hayNotas: copias.isNotEmpty, originales: {
            for (final p in c.piezas) ...[...p.partitura.ids, ?copias[p.partitura]?.id],
          }));
    } catch (e) {
      _aviso(nav, 'No se ha podido preparar «${c.nombre}»', e);
    } finally {
      _ocupado = false;
      unawaited(colaPdf.hacer(() => tmp.delete(recursive: true)).then((_) {}, onError: (_) {}));
    }
  }

  /// (con índice, con anotaciones), o null si se cancela.
  Future<(bool, bool)?> _comoExportar(NavigatorState nav, Coleccion c) {
    var indice = true, notas = true;
    return dialogo<(bool, bool)>(
      context: nav.context,
      builder: (d) => StatefulBuilder(
        builder: (d, pon) => AlertDialog(
          title: const Text('Exportar a un PDF'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Las partituras de «${c.nombre}», en su orden, en un solo archivo. Las tuyas no cambian.'),
            const SizedBox(height: 8),
            for (final (x, s, v, f) in [
              ('Índice al principio', 'Tocando un título se va a la pieza.', indice, (bool v) => indice = v),
              ('Con mis anotaciones', 'Las guardadas en las copias anotadas.', notas, (bool v) => notas = v),
            ])
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(x),
                subtitle: Text(s),
                value: v,
                onChanged: (v) => pon(() => f(v!)),
              ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(d, (indice, notas)), child: const Text('Exportar')),
          ],
        ),
      ),
    );
  }

  /// Dónde está un archivo o una carpeta, y su copia anotada si la tiene.
  Future<void> mostrarUbicacion(NavigatorState nav, Reciente r) async {
    final c = ajustes.copiaDe(r);
    Widget sitio(BuildContext d, String titulo, String nombre, String id) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(titulo, style: Theme.of(d).textTheme.labelLarge),
            const SizedBox(height: 2),
            SelectableText([if (lugarDe(id) case final x when x.isNotEmpty) x, nombre]
                .join(id.startsWith('content:') ? ' › ' : Platform.pathSeparator)),
            if (archivos.puedeVerCarpeta(id))
              TextButton.icon(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                icon: const Dibujo('open_file_folder', tamano: 20),
                label: const Text('Abrir la carpeta'),
                onPressed: () async {
                  Navigator.pop(d);
                  try {
                    await archivos.verCarpeta(id);
                  } catch (e) {
                    _aviso(nav, 'No se ha podido abrir la carpeta', e);
                  }
                },
              ),
          ]),
        );
    await dialogo<void>(
      context: nav.context,
      builder: (d) => AlertDialog(
        title: const Text('Ubicación'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            sitio(d, c == null ? 'Está en' : 'Original', r.nombre, r.ids.first),
            if (c != null && c.id != r.ids.first) sitio(d, 'Copia anotada', c.nombre, c.id),
          ]),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Cerrar'))],
      ),
    );
  }

  /// Quien cambia el original es su programa, no este.
  Future<void> _editar(NavigatorState nav, Reciente r) async {
    try {
      if (!await archivos.editar(r.ids.first) && nav.mounted) {
        ScaffoldMessenger.of(nav.context).showSnackBar(const SnackBar(
            duration: Duration(seconds: 8), content: Text('Se ha abierto solo para leer: si la cambias, tu programa la guardará en otro archivo.')));
      }
    } catch (e) {
      _aviso(nav, 'No se ha podido abrir en otro programa', e);
    }
  }

  /// [cambiar]: ocupa el sitio del visor que ya está abierto.
  Future<void> abrir(NavigatorState nav, Reciente r, 
      {bool cambiar = false, Pendiente? pendiente, EnColeccion? en, bool porElFinal = false, bool seguir = false}) async {
    if (_ocupado) return;
    _ocupado = true;
    try {
      // Desde la búsqueda, con otra abierta debajo.
      if (!cambiar && _lector != null && !(await _visor?.currentState?.puedeSalir('Abrir otra') ?? true)) return;
      if (!nav.mounted) return;
      var copia = pendiente?.copia;
      if (pendiente == null && ajustes.copiaDe(r) != null) {
        final c = ajustes.copiaDe(r)!;
        if (r.ids.first == c.id) {
          // Es la propia copia: se abre sin más.
        } else if (await archivos.existe(c.id)) {
          if (!nav.mounted) return;
          // En mitad de un concierto no se pregunta: la anotada.
          final seguir = ajustes.abrirAnotada ?? (en != null ? true : await _cual(nav, c));
          if (seguir == null) return;
          if (seguir) copia = c;
        } else {
          _aviso(nav, 'Se abre el original', FormatException('No se encuentra la copia anotada «${c.nombre}».'));
        }
      }
      if (!nav.mounted) return;
      final s = await _conEspera(nav, 'Abriendo ${r.nombre}…',
          () => Sesion.abrir(archivos, ajustes, r, recuperacion, copia: copia, pendiente: pendiente));
      if (s == null) return;
      final (queda, fuera) = ajustes.anotar(r);
      final lugar = lugarDe(r.ids.first);
      final sobran = lugar.isEmpty || lugar.startsWith('Recibidas')
          ? const <Ubicacion>[]
          : ajustes.anotarUbicacion(r.ids.first.startsWith('content:')
              ? Ubicacion(r.ids.first, lugar, carpeta: false)
              : Ubicacion(lugar, lugar, carpeta: true));
      for (final id in [for (final f in fuera) ...f.ids, for (final u in sobran) u.id]) {
        unawaited(soltar(id));
      }
      _mostrar(nav, s.documento, queda, cambiar, s, recuperada: pendiente != null, en: en, porElFinal: porElFinal, seguir: seguir);
    } catch (e) {
      _aviso(nav, 'No se ha podido abrir «${r.nombre}»', e);
    } finally {
      _ocupado = false;
    }
  }

  /// true: seguir con la anotada. false: el original. null: nada.
  Future<bool?> _cual(NavigatorState nav, Copia c) async {
    var recordar = false;
    final r = await dialogo<bool>(
      context: nav.context,
      builder: (d) => StatefulBuilder(
        builder: (d, pon) => AlertDialog(
          title: const Text('Tiene una copia anotada'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('¿Quieres seguir con «${c.nombre}» o abrir el original, sin anotaciones?'),
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('No volver a preguntar'),
              subtitle: const Text('Se puede cambiar en Ajustes.'),
              value: recordar,
              onChanged: (v) => pon(() => recordar = v!),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Abrir el original')),
            FilledButton(autofocus: true, onPressed: () => Navigator.pop(d, true), child: const Text('Seguir con la anotada')),
          ],
        ),
      ),
    );
    // Si se cancela no se recuerda nada.
    if (r != null && recordar) ajustes.abrirAnotada = r;
    return r;
  }

  /// Al empezar: lo que se quedó sin guardar.
  Future<void> ofrecerRecuperar(NavigatorState nav) async {
    for (final p in await Recuperacion.pendientes(recuperacion)) {
      if (!nav.mounted) return;
      final f = p.fecha;
      String dos(int n) => '$n'.padLeft(2, '0');
      final r = await dialogo<bool>(
        context: nav.context,
        barrierDismissible: false,
        builder: (d) => AlertDialog(
          title: const Text('Hay anotaciones sin guardar'),
          content: Text('La aplicación se cerró sin guardar los cambios de «${p.reciente.nombre}», del '
              '${dos(f.day)}/${dos(f.month)}/${f.year} a las ${dos(f.hour)}:${dos(f.minute)}.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Ahora no')),
            TextButton(
              onPressed: () async {
                if (await confirmar(d, '¿Descartar las anotaciones?', 'Los cambios sin guardar de '
                        '«${p.reciente.nombre}» se perderán.', 'Descartar') &&
                    d.mounted) {
                  Navigator.pop(d, false);
                }
              },
              child: const Text('Descartar'),
            ),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Recuperar')),
          ],
        ),
      );
      if (r == false) await p.archivo.delete();
      if (r == true) return abrir(nav, p.reciente, pendiente: p);
    }
  }

  /// Las zonas marcadas con el dedo son de cada una: esas no se copian.
  Future<void> _vistaATodas(NavigatorState nav, Coleccion c, VistaPartitura v) async {
    final n = c.piezas.length;
    if (!await confirmar(
        nav.context,
        '¿Poner esta vista a toda la colección?',
        'Las $n piezas de «${c.nombre}» se verán así: «${v.modo.nombre}», con los mismos márgenes e igual de estiradas. '
            'Cambia la vista que tuviera cada una. Las partituras no se tocan.',
        'Poner')) {
      return;
    }
    ajustes.ponerVistas([for (final p in c.piezas) p.partitura], v);
    if (nav.mounted) ScaffoldMessenger.of(nav.context).showSnackBar(SnackBar(content: Text('Puesta a las $n piezas.')));
  }

  void _mostrar(NavigatorState nav, Documento doc, Reciente? r, bool cambiar, Sesion? sesion, 
      {bool recuperada = false, EnColeccion? en, bool porElFinal = false, bool seguir = false}) {
    if (!nav.mounted) return sesion == null ? doc.cerrar() : sesion.cerrar();
    final clave = GlobalKey<VisorState>(), otro = cambiar ? null : _lector;
    final ruta = MaterialPageRoute<void>(
      builder: (_) => Visor(
        key: clave,
        inicial: doc,
        sesion: sesion,
        ajustes: ajustes,
        // Lo que se cortó a medias, por donde iba.
        pagina: en == null && ajustes.seguir || recuperada || seguir ? r?.pagina ?? 0 : 0,
        porElFinal: porElFinal,
        titulo: en?.titulo,
        versos: sesion?.versos,
        editar: sesion?.versos == null || !archivos.puedeEditar ? null : () => _editar(nav, r!),
        recargar: sesion?.versos == null
            ? null
            : () async {
                if (_ocupado || !await sesion!.haCambiado() || !nav.mounted) return;
                if (!(await clave.currentState?.puedeSalir('Leer la nueva') ?? false) || !nav.mounted) return;
                await abrir(nav, r!, cambiar: true, en: en);
                if (nav.mounted) {
                  ScaffoldMessenger.of(nav.context).showSnackBar(const SnackBar(content: Text('La letra había cambiado: aquí está la nueva.')));
                }
              },
        otraPieza: en == null
            ? null
            : (d, alPrincipio) => switch (en.mover(d)) {
                  final x? => () => abrirColeccion(nav, x, cambiar: true, porElFinal: d < 0 && !alPrincipio),
                  _ => null,
                },
        orden: ajustes.ordenDe(r),
        ponerOrden: r == null ? null : (l) => ajustes.ponerOrden(r, l),
        empezo: () => _empezo,
        quedan: en == null ? null : quedanDe(ajustes, en),
        vista: ajustes.vistaDe(r),
        alCambiarVista: r == null ? null : (v) => ajustes.ponerVista(r, v),
        vistaATodas: en == null ? null : (v) => _vistaATodas(nav, en.coleccion, v),
        sinNumero: r != null && ajustes.sinNumero(r),
        alVerNumero: r == null ? null : (impreso) => ajustes.ponerSinNumero(r, !impreso),
        alCambiarPagina: r == null ? null : (p, n) => ajustes.pagina(r, p, n),
        imprimir: sesion == null ? null : (p) => imprimir(nav, r!, sesion: sesion, pagina: p),
        ficha: r == null ? null : (context) => pedirFicha(context, ajustes, [(r.ids.first, r.nombre)]),
        abrirOtra: () => elegir(nav, cambiar: true),
        metronomo: metronomo,
        concierto: concierto,
        afinar: () => musica(nav, Util.afinador),
        grabar: r == null ? null : () => grabarCon(nav, r),
        oir: r == null ? null : () => audiosDe(nav, r),
        notas: r == null ? null : () => apuntes(nav, solo: r),
        cuantasNotas: r == null ? null : () => ajustes.apuntes.cuantasDe(r),
        ir: (a) => ir(nav, a),
      ),
    );
    mirando(true);
    _lectores++;
    metronomo.ponerDe(r?.clave, ajustes.pulsoDe(r));
    // Al cambiar de partitura, el visor nuevo se abre antes de cerrar el otro.
    unawaited(ruta.popped.then((_) {
      mirando(false);
      if (_lector == ruta) _lector = _sesion = null;
      if (--_lectores == 0) {
        metronomo.ponerDe(null, ajustes.musica.pulso);
        concierto.value = false;
        _empezo = null;
      }
    }));
    unawaited(cambiar ? nav.pushReplacement(ruta) : nav.push(ruta));
    if (otro != null) nav.removeRoute(otro);
    _lector = ruta;
    _sesion = sesion;
    _visor = clave;
  }

  /// Quita el permiso guardado si ya no lo necesita nada de las listas.
  Future<void> soltar(String id) async {
    if (!ajustes.usa(id)) await archivos.soltar(id);
  }

  /// Desde una nube puede tardar: se ve que está en ello y se puede cancelar.
  Future<T?> _conEspera<T>(NavigatorState nav, String texto, Future<T> Function() tarea) async {
    var cancelado = false;
    var abierto = true;
    final dialogo = DialogRoute<void>(
      context: nav.context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        content: Row(children: [
          const CircularProgressIndicator(),
          const SizedBox(width: 20),
          Expanded(child: Text(texto, maxLines: 4, overflow: TextOverflow.ellipsis)),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar'))],
      ),
    );
    unawaited(nav.push(dialogo).then((_) {
      if (abierto) cancelado = true;
    }));
    try {
      final d = await tarea();
      if (cancelado) {
        if (d is Sesion) d.cerrar();
        return null;
      }
      return d;
    } catch (_) {
      if (cancelado) return null;
      rethrow;
    } finally {
      abierto = false;
      if (!cancelado && nav.mounted) nav.removeRoute(dialogo);
    }
  }

  void _aviso(NavigatorState nav, String que, Object e) => avisar(nav, que, e);
}

/// El motivo en palabras normales, sin la clase del error.
String motivo(Object e) => switch (e) {
      PlatformException(:final message?) => message,
      FormatException(:final message) => message,
      _ => '$e',
    };

void avisoCorto(NavigatorState nav, String que) => ScaffoldMessenger.of(nav.context)
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(que)));

void avisar(NavigatorState nav, String que, Object e) {
  debugPrint('$que: $e');
  if (!nav.mounted) return;
  ScaffoldMessenger.of(nav.context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text('$que. ${motivo(e)}')));
}
