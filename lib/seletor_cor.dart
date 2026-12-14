part of 'main.dart';

const Map<String, List<int>> _paletas = {
  'Pastel': [
    0xFFFFB3BA, 0xFFFFC8DD, 0xFFFFDFBA, 0xFFFFE9A8, 0xFFFFFFBA, 0xFFDDF2B2, 0xFFBAFFC9, 0xFFB5EAD7,
    0xFFBAF2F0, 0xFFBAE1FF, 0xFFA2D2FF, 0xFFC7CEEA, 0xFFD5BAFF, 0xFFE4C1F9, 0xFFF1C0E8, 0xFFE2CFC4,
  ],
  'Neon': [
    0xFF39FF14, 0xFFBFFF00, 0xFFFFFF33, 0xFFFF5F1F, 0xFFFF073A, 0xFFFF00FF, 0xFFFF6EC7, 0xFF9D00FF,
    0xFF1F51FF, 0xFF04D9FF, 0xFF00FFFF, 0xFF00FF9F,
  ],
  'Vivas': [
    0xFFE53935, 0xFFFB8C00, 0xFFFDD835, 0xFF7CB342, 0xFF00897B, 0xFF039BE5, 0xFF3949AB, 0xFF8E24AA,
    0xFFD81B60, 0xFF6D4C41,
  ],
  'Terra': [
    0xFF8D6E63, 0xFFA1887F, 0xFFBCAAA4, 0xFFD7CCC8, 0xFFC2B280, 0xFFA3A380, 0xFF6B705C, 0xFF3F4F44,
    0xFFCB997E, 0xFFDDBEA9, 0xFFB7B7A4, 0xFFFFE8D6,
  ],
  'Cinzas': [
    0xFFFFFFFF, 0xFFF2F2F2, 0xFFD9D9D9, 0xFFBFBFBF, 0xFFA6A6A6, 0xFF8C8C8C, 0xFF737373, 0xFF595959,
    0xFF404040, 0xFF262626, 0xFF0D0D0D, 0xFF000000,
  ],
};

/// Abre o seletor de cores completo e devolve a cor escolhida (ou null se cancelar).
Future<Color?> pickColor(BuildContext context, Color init, String title) {
  return showDialog<Color>(
    context: context,
    builder: (c) => _ColorDlg(init: init, title: title),
  );
}

Color _hsvc(double h, double s, double v) => HSVColor.fromAHSV(
      1,
      h.clamp(0.0, 360.0).toDouble(),
      s.clamp(0.0, 1.0).toDouble(),
      v.clamp(0.0, 1.0).toDouble(),
    ).toColor();

void _pickMarker(Canvas c, Offset o) {
  c.drawCircle(
    o,
    11,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = Colors.white,
  );
  c.drawCircle(
    o,
    9,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = Colors.black,
  );
}

/// Area que recebe toque/arrasto sem brigar com a rolagem do dialogo.
class _Touch extends StatelessWidget {
  const _Touch({required this.onPos, required this.onLock, required this.child});
  final void Function(Offset p, Size s) onPos;
  final void Function(bool) onLock;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (c, bc) {
        final size = Size(bc.maxWidth, bc.maxHeight);
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            onLock(true);
            onPos(e.localPosition, size);
          },
          onPointerMove: (e) => onPos(e.localPosition, size),
          onPointerUp: (e) => onLock(false),
          onPointerCancel: (e) => onLock(false),
          child: child,
        );
      },
    );
  }
}

/// Desenha a roda de matiz (H).
class _WheelPainter extends CustomPainter {
  _WheelPainter(this.h, this.s, this.v);
  final double h, s, v;

  @override
  void paint(Canvas c, Size sz) {
    final r = sz.width / 2;
    final ctr = Offset(r, r);
    final rect = Rect.fromCircle(center: ctr, radius: r);
    c.drawCircle(
      ctr,
      r,
      Paint()
        ..shader = SweepGradient(colors: [
          for (final d in [0, 60, 120, 180, 240, 300, 360]) HSVColor.fromAHSV(1, d.toDouble(), 1, 1).toColor(),
        ]).createShader(rect),
    );
    c.drawCircle(
      ctr,
      r,
      Paint()..shader = RadialGradient(colors: [Colors.white, Colors.white.withOpacity(0)]).createShader(rect),
    );
    if (v < 1) c.drawCircle(ctr, r, Paint()..color = Colors.black.withOpacity(1 - v));
    final a = h * math.pi / 180;
    _pickMarker(c, ctr + Offset(math.cos(a), math.sin(a)) * (r * s));
  }

  @override
  bool shouldRepaint(covariant _WheelPainter old) => true;
}

/// Desenha o quadrado de saturacao (S) e brilho (V).
class _SvPainter extends CustomPainter {
  _SvPainter(this.h, this.s, this.v);
  final double h, s, v;

  @override
  void paint(Canvas c, Size sz) {
    final rect = Offset.zero & sz;
    c.drawRect(rect, Paint()..shader = LinearGradient(colors: [Colors.white, _hsvc(h, 1, 1)]).createShader(rect));
    c.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Colors.black],
        ).createShader(rect),
    );
    _pickMarker(c, Offset(s * sz.width, (1 - v) * sz.height));
  }

  @override
  bool shouldRepaint(covariant _SvPainter old) => true;
}

/// Desenha o fundo degrade de um slider (H, S, V, R, G ou B).
class _SliderPainter extends CustomPainter {
  _SliderPainter(this.t, this.colors);
  final double t;
  final List<Color> colors;

  @override
  void paint(Canvas c, Size sz) {
    final track = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, sz.height / 2 - 7, sz.width, 14),
      const Radius.circular(4),
    );
    c.drawRRect(track, Paint()..shader = LinearGradient(colors: colors).createShader(track.outerRect));
    final x = 9 + t.clamp(0.0, 1.0) * (sz.width - 18);
    _pickMarker(c, Offset(x, sz.height / 2));
  }

  @override
  bool shouldRepaint(covariant _SliderPainter old) => true;
}

class _GSlider extends StatelessWidget {
  const _GSlider({required this.t, required this.colors, required this.onT, required this.onLock});
  final double t;
  final List<Color> colors;
  final ValueChanged<double> onT;
  final void Function(bool) onLock;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 28,
      child: _Touch(
        onLock: onLock,
        onPos: (p, s) => onT(((p.dx - 9) / (s.width - 18)).clamp(0.0, 1.0).toDouble()),
        child: CustomPaint(painter: _SliderPainter(t, colors), size: Size.infinite),
      ),
    );
  }
}

/// Campo numerico ao lado de cada slider.
class _NumField extends StatefulWidget {
  const _NumField({required this.value, required this.max, required this.dec, required this.onChanged});
  final double value;
  final double max;
  final int dec;
  final ValueChanged<double> onChanged;

  @override
  State<_NumField> createState() => _NumFieldState();
}

class _NumFieldState extends State<_NumField> {
  late final TextEditingController tc;
  final FocusNode fn = FocusNode();

  String get _txt => widget.value.toStringAsFixed(widget.dec);

  @override
  void initState() {
    super.initState();
    tc = TextEditingController(text: _txt);
    fn.addListener(() {
      if (!fn.hasFocus) tc.text = _txt;
    });
  }

  @override
  void didUpdateWidget(covariant _NumField old) {
    super.didUpdateWidget(old);
    if (!fn.hasFocus) tc.text = _txt;
  }

  @override
  void dispose() {
    tc.dispose();
    fn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 64,
      child: TextField(
        controller: tc,
        focusNode: fn,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textAlign: TextAlign.end,
        style: const TextStyle(fontSize: 14),
        decoration: const InputDecoration(
          isDense: true,
          border: OutlineInputBorder(),
          contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 9),
        ),
        onChanged: (t) {
          final v = double.tryParse(t.replaceAll(',', '.'));
          if (v != null) widget.onChanged(v.clamp(0.0, widget.max).toDouble());
        },
        onSubmitted: (_) => tc.text = _txt,
      ),
    );
  }
}

/// Campo para digitar a cor em hexadecimal (#RRGGBB).
class _HexField extends StatefulWidget {
  const _HexField({required this.color, required this.onChanged});
  final Color color;
  final ValueChanged<Color> onChanged;

  @override
  State<_HexField> createState() => _HexFieldState();
}

class _HexFieldState extends State<_HexField> {
  late final TextEditingController tc;
  final FocusNode fn = FocusNode();

  String get _txt => '#${widget.color.value.toRadixString(16).padLeft(8, '0').substring(2)}';

  @override
  void initState() {
    super.initState();
    tc = TextEditingController(text: _txt);
    fn.addListener(() {
      if (!fn.hasFocus) tc.text = _txt;
    });
  }

  @override
  void didUpdateWidget(covariant _HexField old) {
    super.didUpdateWidget(old);
    if (!fn.hasFocus) tc.text = _txt;
  }

  @override
  void dispose() {
    tc.dispose();
    fn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 112,
      child: TextField(
        controller: tc,
        focusNode: fn,
        style: const TextStyle(fontSize: 15),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp('[#0-9a-fA-F]')),
          LengthLimitingTextInputFormatter(7),
        ],
        decoration: const InputDecoration(
          isDense: true,
          border: OutlineInputBorder(),
          contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        ),
        onChanged: (t) {
          final h = t.replaceAll('#', '');
          if (h.length == 6) {
            final n = int.tryParse(h, radix: 16);
            if (n != null) widget.onChanged(Color(0xFF000000 | n));
          }
        },
        onSubmitted: (_) => tc.text = _txt,
      ),
    );
  }
}

/// Janela do seletor: roda, sliders, hex, Antes/Novo, desfazer, paletas e cores salvas.
class _ColorDlg extends StatefulWidget {
  const _ColorDlg({required this.init, required this.title});
  final Color init;
  final String title;

  @override
  State<_ColorDlg> createState() => _ColorDlgState();
}

class _ColorDlgState extends State<_ColorDlg> {
  double h = 0, s = 0, v = 0;
  bool lock = false;
  String grp = 'Pastel';
  List<int> fav = [];

  @override
  void initState() {
    super.initState();
    _from(widget.init);
    _loadFav();
  }

  Future<void> _loadFav() async {
    try {
      final p = await SharedPreferences.getInstance();
      final l = p.getStringList('favCols') ?? <String>[];
      final r = <int>[];
      for (final e in l) {
        final n = int.tryParse(e);
        if (n != null) r.add(n);
      }
      if (mounted) setState(() => fav = r);
    } catch (_) {}
  }

  Future<void> _saveFav() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList('favCols', [for (final e in fav) e.toString()]);
    } catch (_) {}
  }

  Widget _dot(int argb, {VoidCallback? onLong}) {
    final cc = Color(argb);
    return GestureDetector(
      onTap: () => setState(() => _from(cc)),
      onLongPress: onLong,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(color: cc, shape: BoxShape.circle, border: Border.all(color: Colors.white24)),
      ),
    );
  }

  void _from(Color c) {
    final hv = HSVColor.fromColor(c);
    if (hv.saturation > 0.0001 && hv.value > 0.0001) h = hv.hue;
    s = hv.saturation;
    v = hv.value;
  }

  Color get col => _hsvc(h, s, v);

  void _lk(bool b) {
    if (lock != b) setState(() => lock = b);
  }

  void _rgb(int i, double val) {
    final c = col;
    final a = [c.red, c.green, c.blue];
    a[i] = val.round().clamp(0, 255).toInt();
    setState(() => _from(Color.fromARGB(255, a[0], a[1], a[2])));
  }

  Widget _row(String n, double t, List<Color> cols, ValueChanged<double> onT, double value, double max, int dec, ValueChanged<double> onNum) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(width: 18, child: Text(n)),
          const SizedBox(width: 6),
          Expanded(child: _GSlider(t: t, colors: cols, onT: onT, onLock: _lk)),
          const SizedBox(width: 8),
          _NumField(value: value, max: max, dec: dec, onChanged: onNum),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = col;
    final sw = MediaQuery.of(context).size.width;
    final wide = sw >= 560;
    final cw = math.min(560.0, sw - 56);
    final wheelSize = wide ? 200.0 : math.min(cw, 230.0);
    final hues = [for (final d in [0, 60, 120, 180, 240, 300, 360]) _hsvc(d.toDouble(), s, v)];

    final wheel = SizedBox(
      width: wheelSize,
      height: wheelSize,
      child: _Touch(
        onLock: _lk,
        onPos: (p, sz) {
          final r = sz.width / 2;
          final dx = p.dx - r, dy = p.dy - r;
          setState(() {
            h = (math.atan2(dy, dx) * 180 / math.pi + 360) % 360;
            s = (math.sqrt(dx * dx + dy * dy) / r).clamp(0.0, 1.0).toDouble();
          });
        },
        child: CustomPaint(painter: _WheelPainter(h, s, v)),
      ),
    );
    final svW = wide ? 200.0 : cw;
    final svH = wide ? 200.0 : 130.0;
    final sv = SizedBox(
      width: svW,
      height: svH,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: _Touch(
          onLock: _lk,
          onPos: (p, sz) => setState(() {
            s = (p.dx / sz.width).clamp(0.0, 1.0).toDouble();
            v = (1 - p.dy / sz.height).clamp(0.0, 1.0).toDouble();
          }),
          child: CustomPaint(painter: _SvPainter(h, s, v)),
        ),
      ),
    );

    final hsvRows = Column(children: [
      _row('H', h / 360, hues, (t) => setState(() => h = t * 360), h, 360, 1, (x) => setState(() => h = x)),
      _row('S', s, [_hsvc(h, 0, v), _hsvc(h, 1, v)], (t) => setState(() => s = t), s * 100, 100, 1, (x) => setState(() => s = x / 100)),
      _row('V', v, [_hsvc(h, s, 0), _hsvc(h, s, 1)], (t) => setState(() => v = t), v * 100, 100, 1, (x) => setState(() => v = x / 100)),
    ]);
    final rgbRows = Column(children: [
      _row('R', c.red / 255, [Color.fromARGB(255, 0, c.green, c.blue), Color.fromARGB(255, 255, c.green, c.blue)], (t) => _rgb(0, t * 255), c.red.toDouble(), 255, 0, (x) => _rgb(0, x)),
      _row('G', c.green / 255, [Color.fromARGB(255, c.red, 0, c.blue), Color.fromARGB(255, c.red, 255, c.blue)], (t) => _rgb(1, t * 255), c.green.toDouble(), 255, 0, (x) => _rgb(1, x)),
      _row('B', c.blue / 255, [Color.fromARGB(255, c.red, c.green, 0), Color.fromARGB(255, c.red, c.green, 255)], (t) => _rgb(2, t * 255), c.blue.toDouble(), 255, 0, (x) => _rgb(2, x)),
    ]);

    return AlertDialog(
      insetPadding: const EdgeInsets.all(12),
      title: Text(widget.title),
      content: SizedBox(
        width: cw,
        child: SingleChildScrollView(
          physics: lock ? const NeverScrollableScrollPhysics() : null,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _from(widget.init)),
                      child: Container(
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: widget.init, borderRadius: const BorderRadius.horizontal(left: Radius.circular(8))),
                        child: Text('Antes', style: TextStyle(fontSize: 11, color: widget.init.computeLuminance() > 0.5 ? Colors.black : Colors.white)),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Container(
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: c, borderRadius: const BorderRadius.horizontal(right: Radius.circular(8))),
                      child: Text('Novo', style: TextStyle(fontSize: 11, color: c.computeLuminance() > 0.5 ? Colors.black : Colors.white)),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Desfazer (voltar à cor de antes)',
                    icon: const Icon(Icons.undo),
                    onPressed: () => setState(() => _from(widget.init)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(child: Text(corNome(c), style: const TextStyle(fontSize: 13))),
                  _HexField(color: c, onChanged: (x) => setState(() => _from(x))),
                ],
              ),
              const SizedBox(height: 10),
              if (wide)
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [wheel, const SizedBox(width: 16), sv])
              else ...[
                Center(child: wheel),
                const SizedBox(height: 10),
                sv,
              ],
              const SizedBox(height: 10),
              if (wide)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: hsvRows),
                  const SizedBox(width: 16),
                  Expanded(child: rgbRows),
                ])
              else ...[hsvRows, const SizedBox(height: 4), rgbRows],
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 0,
                children: [
                  for (final g in ['Pastel', 'Neon', 'Vivas', 'Terra', 'Cinzas', 'Básicas'])
                    ChoiceChip(
                      label: Text(g, style: const TextStyle(fontSize: 12)),
                      visualDensity: VisualDensity.compact,
                      selected: grp == g,
                      onSelected: (_) => setState(() => grp = g),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (grp == 'Básicas')
                    for (final r in _rgbs) _dot(0xFF000000 | (r[0] << 16) | (r[1] << 8) | r[2])
                  else
                    for (final e in _paletas[grp]!) _dot(e),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                    icon: const Icon(Icons.auto_awesome, size: 16),
                    label: const Text('Deixar pastel', style: TextStyle(fontSize: 12)),
                    onPressed: () => setState(() {
                      s = math.min(s, 0.32);
                      v = math.max(v, 0.95);
                    }),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                    icon: const Icon(Icons.bookmark_add_outlined, size: 16),
                    label: const Text('Salvar esta cor', style: TextStyle(fontSize: 12)),
                    onPressed: () {
                      final n = c.value;
                      if (!fav.contains(n)) {
                        setState(() {
                          fav.insert(0, n);
                          if (fav.length > 24) fav = fav.sublist(0, 24);
                        });
                        _saveFav();
                      }
                    },
                  ),
                ],
              ),
              if (fav.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Text('Minhas cores (segure para apagar)', style: TextStyle(fontSize: 12, color: Colors.white60)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final e in fav)
                      _dot(e, onLong: () {
                        setState(() => fav.remove(e));
                        _saveFav();
                      }),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        TextButton(onPressed: () => Navigator.pop(context, c), child: const Text('OK')),
      ],
    );
  }
}
