// SPDX-FileCopyrightText: 2026 KnX
// SPDX-License-Identifier: GPL-3.0-or-later
// Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)

part of 'musica.dart';

// ---- Decibelios -------------------------------------------------------------

class _Decibelios extends StatefulWidget {
  const _Decibelios(this.ajustes, {super.key, required this.entera});
  final Ajustes ajustes;
  final bool entera;

  @override
  State<_Decibelios> createState() => _DecibeliosState();
}

class _DecibeliosState extends State<_Decibelios> with _Escucha {
  Sonometro? _s;
  final _historia = <double>[];
  int _pasos = 0;

  @override
  Ajustes get susAjustes => widget.ajustes;
  @override
  String? get entrada => widget.ajustes.musica.entradaDb;
  double get _correccion => widget.ajustes.musica.correcciones[EntradaViva.usando.value] ?? 0;

  /// Lo que se escribe en grande cambia despacio, para poder leerlo.
  double _enGrande = 0;

  @override
  Duration get cada => const Duration(milliseconds: 100);

  @override
  void empieza(int hz) {
    _s = Sonometro(hz)..correccion = _correccion;
    _historia.clear();
  }

  @override
  void mirar(int nuevas) {
    final s = _s!..oir(Sonido.actual.oido(math.min(nuevas, 32768)).$2);
    // Al cambiar la corrección, lo ya medido sube o baja con ella.
    final d = _correccion - s.correccion;
    if (d != 0) {
      s.correccion += d;
      for (var i = 0; i < _historia.length; i++) {
        _historia[i] += d;
      }
      _enGrande += d;
    }
    setState(() {
      if (_pasos++ % 3 == 0) _enGrande = s.actual;
      _historia.add(s.actual);
      if (_historia.length > 600) _historia.removeAt(0);
    });
  }

  static String _comoQue(double d) => switch (d) {
        < 35 => 'Silencio de una habitación tranquila',
        < 50 => 'Ambiente tranquilo',
        < 65 => 'Conversación',
        < 78 => 'Instrumento suave, calle con tráfico',
        < 85 => 'Instrumento fuerte de cerca',
        < 95 => 'Fuerte: varias horas al día cansan el oído',
        < 105 => 'Muy fuerte: conviene protegerse el oído',
        _ => 'Peligroso para el oído aunque sea poco rato',
      };

  static const _letra = TextStyle(color: Lcd.tinta, fontSize: 13, fontWeight: FontWeight.w600);

  Widget _lcd(Widget w) => SizedBox.expand(child: Lcd(child: w));

  /// Un sonómetro de mano, con la cara que se elija.
  Widget _aparato(Sonometro? s, VistaDb vista) {
    final v = s?.actual ?? 0;
    Widget dato(String n, double? v) => Column(mainAxisSize: MainAxisSize.min, children: [
          Text(n, style: _letra.copyWith(fontSize: 11, height: 1.1)),
          const SizedBox(height: 3),
          Segmentos(v == null || !v.isFinite ? '---' : '${v.round()}', alto: 24),
        ]);
    final cara = switch (vista) {
      VistaDb.aguja => RelojDb(v, s?.maximo),
      VistaDb.luces => ColumnaDb(v, s?.maximo),
      VistaDb.digital => _lcd(FittedBox(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Segmentos(s == null ? '---' : '${_enGrande.round()}', alto: 96),
              const SizedBox(width: 10),
              const Text('dB(A)', style: TextStyle(color: Lcd.tinta, fontSize: 24, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 10),
            SizedBox(width: 280, child: BarraLcd((v - 20) / 100)),
            SizedBox(
              width: 280,
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                for (final x in const ['20', '40', '60', '80', '100', '120']) Text(x, style: _letra),
              ]),
            ),
          ]),
        )),
      VistaDb.grafica => _lcd(Column(children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: CustomPaint(
                  size: Size.infinite,
                  painter: _Historia(List.of(_historia),
                      linea: Lcd.tinta, tenue: const Color(0x331c2617), letra: _letra.copyWith(fontSize: 10, fontFamily: 'TA normal'))),
            ),
          ),
          Text('Último minuto', style: _letra.copyWith(fontSize: 11, height: 1.1)),
        ])),
    };
    final caja = Carcasa(
      material: Material3D.amarillo,
      titulo: 'Sonómetro',
      luces: [(const Color(0xff2bff7a), s != null && _enGrande < 85), (const Color(0xffff4338), _enGrande >= 85)],
      child: Column(children: [
        Expanded(child: cara),
        const SizedBox(height: 6),
        SizedBox(
          height: 58,
          width: double.infinity,
          child: Lcd(
            child: FittedBox(
              child: SizedBox(
                width: 290,
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Semantics(label: '${_enGrande.round()} dB(A)', excludeSemantics: true, child: dato('AHORA', s == null ? null : _enGrande)),
                  dato('MÍNIMO', s?.minimo),
                  dato('MEDIO', s?.medio),
                  dato('MÁXIMO', s?.maximo),
                ]),
              ),
            ),
          ),
        ),
        const SizedBox(height: 5),
        SizedBox(
          height: 20,
          child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(s == null ? 'Escuchando…' : _comoQue(_enGrande),
                  style: const TextStyle(color: Color(0xff2a1c04), fontSize: 15, fontWeight: FontWeight.w700))),
        ),
      ]),
    );
    return LayoutBuilder(
      builder: (context, c) => c.maxHeight < 380 || c.maxWidth > c.maxHeight
          ? caja
          : Column(children: [const Espuma(), Expanded(child: caja)]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (aviso() case final w?) return Center(child: Mesa.encajar(w, 400));
    final s = _s;
    return ListenableBuilder(
      listenable: widget.ajustes,
      builder: (context, _) {
        final m = widget.ajustes.musica, aparato = _aparato(s, m.vistaDb);
        if (widget.entera) return Padding(padding: const EdgeInsets.fromLTRB(10, 0, 10, 10), child: aparato);
        return Mesa(
          aparato: aparato,
          mandos: Column(mainAxisSize: MainAxisSize.min, children: [
            SegmentedButton<VistaDb>(
              showSelectedIcon: false,
              style: const ButtonStyle(
                  visualDensity: VisualDensity.compact, padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 6))),
              segments: [for (final v in VistaDb.values) ButtonSegment(value: v, label: rotulo(v.nombre))],
              selected: {m.vistaDb},
              onSelectionChanged: (v) {
                m.vistaDb = v.single;
                widget.ajustes.musicaCambiada();
              },
            ),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: s == null
                  ? null
                  : () => setState(() {
                        s.empezar();
                        _historia.clear();
                      }),
              icon: const Icon(Icons.restart_alt),
              label: const Text('Empezar de nuevo'),
            ),
            FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                    EntradaViva.usando.value.isEmpty || EntradaViva.usando.value == 'El de este aparato'
                        ? 'Medida orientativa. Se corrige en Opciones, arriba.'
                        : 'Orientativa. Con una pinza o una pastilla no son decibelios reales.',
                    style: Theme.of(context).textTheme.bodySmall)),
          ]),
        );
      },
    );
  }
}

class _Historia extends CustomPainter {
  _Historia(this.l, {required this.linea, required this.tenue, required this.letra});
  final List<double> l;
  final Color linea, tenue;
  final TextStyle letra;

  @override
  void paint(Canvas canvas, Size s) {
    const izquierda = 30.0, de = 20.0, a = 120.0;
    double y(double d) => s.height - (d.clamp(de, a) - de) / (a - de) * s.height;
    for (var d = 20; d <= 120; d += 20) {
      canvas.drawLine(Offset(izquierda, y(d.toDouble())), Offset(s.width, y(d.toDouble())), Paint()..color = tenue);
      final t = TextPainter(text: TextSpan(text: '$d', style: letra), textDirection: TextDirection.ltr)..layout();
      t.paint(canvas, Offset(izquierda - 6 - t.width, y(d.toDouble()) - t.height / 2));
    }
    if (l.length < 2) return;
    final p = Path();
    for (final (i, d) in l.indexed) {
      final x = s.width - (l.length - 1 - i) / 599 * (s.width - izquierda);
      i == 0 ? p.moveTo(x, y(d)) : p.lineTo(x, y(d));
    }
    canvas.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..color = linea);
  }

  @override
  bool shouldRepaint(_Historia o) => true;
}
