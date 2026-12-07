import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ===========================================================================
// FONTES DE SEGMENTOS
// Fonte 0: replica DigiHUD (celula 724 x 1025). Fonte 1: matriz de pontos 5x8.
// ===========================================================================
const Map<String, List<double>> _poly = {
  'a': [171, 40, 172, 45, 251, 132, 547, 132, 637, 52, 629, 39, 609, 22, 576, 8, 564, 6, 237, 6, 197, 19],
  'b': [649, 60, 556, 146, 528, 426, 525, 436, 583, 500, 645, 444, 651, 436, 680, 171, 683, 126, 680, 101, 671, 81, 661, 69],
  'c': [582, 524, 573, 529, 512, 586, 485, 850, 481, 872, 481, 882, 563, 971, 590, 945, 601, 919, 635, 583],
  'd': [82, 971, 89, 983, 108, 1000, 128, 1010, 150, 1016, 484, 1016, 508, 1010, 524, 1003, 548, 983, 548, 979, 468, 891, 172, 891],
  'e': [137, 524, 71, 582, 68, 587, 38, 861, 36, 898, 38, 918, 45, 937, 52, 948, 69, 962, 162, 879, 164, 872, 193, 585],
  'f': [157, 54, 142, 64, 130, 77, 118, 104, 84, 431, 85, 442, 138, 500, 207, 437, 231, 200, 239, 144],
  'g': [150, 512, 206, 575, 499, 576, 568, 510, 514, 451, 219, 450],
};

const Map<String, String> _dig = {
  '0': 'abcdef',
  '1': 'bc',
  '2': 'abdeg',
  '3': 'abcdg',
  '4': 'bcfg',
  '5': 'acdfg',
  '6': 'acdefg',
  '7': 'abc',
  '8': 'abcdefg',
  '9': 'abcdfg',
};

const Map<String, String> _gl = {
  '0': '.XXX./X...X/X...X/X...X/X...X/X...X/X...X/.XXX.',
  '1': '..X../.XX../..X../..X../..X../..X../..X../.XXX.',
  '2': '.XXX./X...X/....X/....X/...X./..X../.X.../XXXXX',
  '3': '.XXX./X...X/....X/..XX./....X/....X/X...X/.XXX.',
  '4': '...X./..XX./.X.X./X..X./XXXXX/...X./...X./...X.',
  '5': 'XXXXX/X..../X..../XXXX./....X/....X/X...X/.XXX.',
  '6': '.XXX./X...X/X..../XXXX./X...X/X...X/X...X/.XXX.',
  '7': 'XXXXX/....X/....X/...X./..X../..X../..X../..X..',
  '8': '.XXX./X...X/X...X/.XXX./X...X/X...X/X...X/.XXX.',
  '9': '.XXX./X...X/X...X/.XXXX/....X/....X/X...X/.XXX.',
};

Path _mkPath(List<double> v) {
  final p = Path()..moveTo(v[0], v[1]);
  for (int i = 2; i < v.length; i += 2) {
    p.lineTo(v[i], v[i + 1]);
  }
  p.close();
  return p;
}

final Map<String, Path> _paths = {
  for (final e in _poly.entries) e.key: _mkPath(e.value),
};

bool _isSep(String c) => c == '.' || c == ',' || c == ':' || c == '_';

/// Largura de um texto em segmentos para a altura [h].
/// Depois da virgula, os caracteres ficam na escala [dec].
double segWidth(String s, double h, double dec, int font) {
  final dw = font == 0 ? 724.0 : 45.0;
  final dh = font == 0 ? 1025.0 : 80.0;
  final sw = font == 0 ? 90.0 : 11.0;
  double w = 0;
  bool after = false;
  for (final ch in s.split('')) {
    if (ch == ',') after = true;
    final hh = after ? h * dec : h;
    w += (_isSep(ch) ? sw : dw) * hh / dh;
  }
  return w;
}

class Seg extends StatelessWidget {
  const Seg(
    this.s, {
    super.key,
    required this.h,
    required this.color,
    this.decColor,
    this.c1,
    this.c2,
    this.dir = 0,
    this.rb = false,
    this.anim = false,
    this.phase = 0.0,
    this.font = 0,
    this.ghost = 0.03,
    this.glow = 1.0,
    this.dec = 1.0,
  });

  final String s;
  final double h;
  final Color color;
  final Color? decColor;
  final Color? c1;
  final Color? c2;
  final int dir;
  final bool rb;
  final bool anim;
  final double phase;
  final int font;
  final double ghost;
  final double glow;
  final double dec;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: segWidth(s, h, dec, font),
      height: h,
      child: CustomPaint(painter: _SegPainter(this)),
    );
  }
}

class _SegPainter extends CustomPainter {
  _SegPainter(this.w);
  final Seg w;

  Color get _gc => w.rb ? HSVColor.fromAHSV(1, w.anim ? (w.phase * 360) % 360 : 180.0, 1, 1).toColor() : (w.c1 ?? w.color);

  Paint _litPaint(bool dec, double cw, double ch) {
    final p = Paint();
    if (w.rb || (w.c1 != null && w.c2 != null)) {
      final a = w.dir == 1 ? Alignment.centerLeft : (w.dir == 2 ? Alignment.topLeft : Alignment.topCenter);
      final b = w.dir == 1 ? Alignment.centerRight : (w.dir == 2 ? Alignment.bottomRight : Alignment.bottomCenter);
      p.shader = LinearGradient(begin: a, end: b, colors: w.rb ? [for (int i = 0; i <= 6; i++) HSVColor.fromAHSV(1, (w.phase * 360 + i * 60) % 360, 1, 1).toColor()] : [w.c1!, w.c2!]).createShader(Rect.fromLTWH(0, 0, cw, ch));
    } else {
      p.color = (dec && w.decColor != null) ? w.decColor! : w.color;
    }
    return p;
  }

  void _fill(Canvas c, Path p, bool lit, bool dec, double cw, double ch) {
    final gc = w.rb ? _gc : ((dec && w.decColor != null && w.c1 == null) ? w.decColor! : _gc);
    if (lit) {
      if (w.glow > 0) {
        c.drawPath(
          p,
          Paint()
            ..color = gc.withOpacity(0.55)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, ch * 0.021 * w.glow),
        );
      }
      c.drawPath(p, _litPaint(dec, cw, ch));
    } else if (w.ghost > 0) {
      c.drawPath(p, Paint()..color = gc.withOpacity(w.ghost));
    }
  }

  void _digit(Canvas c, String ch, bool dec, double cw, double chh) {
    if (w.font == 0) {
      final on = _dig[ch] ?? '';
      _paths.forEach((k, p) => _fill(c, p, on.contains(k), dec, cw, chh));
    } else {
      final g = (_gl[ch] ?? '...../...../...../...../...../...../...../.....').split('/');
      for (int y = 0; y < 8; y++) {
        for (int x = 0; x < 5; x++) {
          final p = Path()..addOval(Rect.fromCircle(center: Offset(x * 9 + 4.5, y * 10 + 5.0), radius: 3.8));
          _fill(c, p, g[y][x] == 'X', dec, cw, chh);
        }
      }
    }
  }

  void _sep(Canvas c, String ch, bool dec, double cw, double chh) {
    if (ch == '_') return;
    if (w.font == 0) {
      final ys = ch == ':' ? <double>[340, 700] : <double>[988];
      for (final y in ys) {
        _fill(c, Path()..addOval(Rect.fromCircle(center: Offset(45, y), radius: 28.5)), true, dec, cw, chh);
      }
      if (ch == ',') {
        final t = Path()
          ..moveTo(22, 1010)
          ..lineTo(66, 1010)
          ..lineTo(38, 1060)
          ..lineTo(8, 1060)
          ..close();
        _fill(c, t, true, dec, cw, chh);
      }
    } else {
      final ys = ch == ':' ? <double>[25, 55] : (ch == ',' ? <double>[65, 75] : <double>[75]);
      for (final y in ys) {
        _fill(c, Path()..addOval(Rect.fromCircle(center: Offset(5.5, y), radius: 3.8)), true, dec, cw, chh);
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cw = w.font == 0 ? 724.0 : 45.0;
    final chh = w.font == 0 ? 1025.0 : 80.0;
    final sw = w.font == 0 ? 90.0 : 11.0;
    double x = 0;
    bool after = false;
    for (final ch in w.s.split('')) {
      if (ch == ',') after = true;
      final hh = after ? w.h * w.dec : w.h;
      final k = hh / chh;
      canvas.save();
      canvas.translate(x, w.h - hh);
      canvas.scale(k, k);
      if (_isSep(ch)) {
        _sep(canvas, ch, after, cw, chh);
        x += sw * k;
      } else {
        _digit(canvas, ch, after, cw, chh);
        x += cw * k;
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _SegPainter oldDelegate) => true;
}

// ===========================================================================
// CONFIGURACOES (tudo salvo no aparelho como um unico texto JSON)
// ===========================================================================
class Cfg extends ChangeNotifier {
  Map<String, dynamic> m = {};
  SharedPreferences? _p;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    _p = p;
    final s = p.getString('cfg');
    if (s != null) {
      try {
        m = Map<String, dynamic>.from(jsonDecode(s) as Map);
      } catch (_) {}
    }
    notifyListeners();
  }

  int gi(String k, int d) => m[k] is num ? (m[k] as num).toInt() : d;
  double gd(String k, double d) => m[k] is num ? (m[k] as num).toDouble() : d;
  bool gb(String k, bool d) => m[k] is bool ? m[k] as bool : d;
  Color gc(String k, Color d) => m[k] is int ? Color(m[k] as int) : d;
  bool has(String k) => m[k] != null;

  void s(String k, dynamic v) {
    if (v == null) {
      m.remove(k);
    } else {
      m[k] = v;
    }
    _p?.setString('cfg', jsonEncode(m));
    notifyListeners();
  }
}

/// Estilo calculado a partir das configuracoes.
class Ctx {
  Ctx(this.c, [this.ph = 0.0]);
  final Cfg c;
  final double ph;

  bool get day => c.gi('mode', 0) == 1;
  int get sch => c.m.containsKey('sch') ? c.gi('sch', 0) : (c.gb('grad', false) ? 1 : 0);
  bool get grad => sch == 1;
  bool get rb => sch >= 2;
  bool get mi => c.gb('mi', false);
  int get font => c.gi('font', 0);
  Color get base => c.gc(day ? 'cd' : 'cn', day ? const Color(0xFF1F2E16) : const Color(0xFF7CFF4F));
  Color get bg => c.gc('bg', day ? const Color(0xFFC9D3B2) : Colors.black);
  Color get g1 => c.gc('g1', const Color(0xFFFF2BD6));
  Color get g2 => c.gc('g2', const Color(0xFF00E5FF));
  Color get lc => grad ? g1 : (rb ? HSVColor.fromAHSV(1, sch == 3 ? (ph * 360) % 360 : 180.0, 1, 1).toColor() : base);
  double get op => c.gd('op', 1.0);

  Color? ov(List<String> ks) {
    if (sch != 0) return null;
    for (final k in ks) {
      if (c.m[k] is int) return Color(c.m[k] as int);
    }
    return null;
  }

  Color lab(List<String> ks) => ov(ks) ?? lc;

  Widget seg(String s, double h, {List<String> ik = const [], List<String> dk = const [], bool big = false, double dec = 1.0}) {
    final o = ov(ik);
    final d = ov(dk) ?? o;
    return Seg(
      s,
      h: h,
      color: o ?? base,
      decColor: d,
      c1: grad ? g1 : null,
      c2: grad ? g2 : null,
      rb: rb,
      anim: sch == 3,
      phase: ph,
      dir: c.gi('gdir', 0),
      font: font,
      ghost: c.gb('ghost', true) ? 0.03 : 0.0,
      glow: day ? 0.0 : c.gd(big ? 'glB' : 'glS', 1.0),
      dec: dec,
    );
  }

  Widget lbl(String s, double fs, {List<String> ik = const []}) => Text(
        s,
        style: TextStyle(color: lab(ik).withOpacity(0.85), fontSize: fs, letterSpacing: 1, fontWeight: FontWeight.w600),
      );

  Widget dim(Widget w) => op >= 1 ? w : Opacity(opacity: op, child: w);
}

// ===========================================================================
// GPS + ODOMETRO
// ===========================================================================
class Tracker extends ChangeNotifier {
  SharedPreferences? _p;
  double speedKmh = 0, odoM = 0, tripM = 0, maxKmh = 0, sumKmh = 0;
  double heading = 0, altM = 0;
  int nAvg = 0;
  bool gpsOk = false;
  String status = 'Aguardando GPS...';
  StreamSubscription<Position>? _sub;
  Position? _last;
  Timer? _timer;

  double get avgKmh => nAvg == 0 ? 0 : sumKmh / nAvg;

  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    _p = p;
    odoM = p.getDouble('odoM') ?? 0;
    tripM = p.getDouble('tripM') ?? 0;
    maxKmh = p.getDouble('maxKmh') ?? 0;
    sumKmh = p.getDouble('sumKmh') ?? 0;
    nAvg = p.getInt('nAvg') ?? 0;
    notifyListeners();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => save());
    await _start();
  }

  Future<void> save() async {
    final p = _p;
    if (p == null) return;
    await p.setDouble('odoM', odoM);
    await p.setDouble('tripM', tripM);
    await p.setDouble('maxKmh', maxKmh);
    await p.setDouble('sumKmh', sumKmh);
    await p.setInt('nAvg', nAvg);
  }

  Future<void> _start() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      status = 'Ative a localização do aparelho';
      notifyListeners();
      return;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      status = 'Permissão de localização negada';
      notifyListeners();
      return;
    }
    final settings = AndroidSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 0,
      intervalDuration: const Duration(seconds: 1),
      foregroundNotificationConfig: ForegroundNotificationConfig(
        notificationTitle: 'Velocímetro',
        notificationText: 'Contando a distância pelo GPS',
        enableWakeLock: true,
        setOngoing: true,
      ),
    );
    _sub = Geolocator.getPositionStream(locationSettings: settings).listen(
      _onPos,
      onError: (Object e) {
        status = 'Erro de GPS';
        notifyListeners();
      },
    );
  }

  void _onPos(Position p) {
    if (p.accuracy > 40) {
      gpsOk = false;
      status = 'Sinal de GPS fraco';
      notifyListeners();
      return;
    }
    gpsOk = true;
    status = '';
    final v = p.speed.isNaN ? 0.0 : p.speed * 3.6;
    speedKmh = v < 2.0 ? 0.0 : v;
    if (!p.heading.isNaN && p.heading >= 0 && speedKmh > 2) heading = p.heading;
    altM = p.altitude;
    final last = _last;
    if (last != null && speedKmh > 0) {
      final d = Geolocator.distanceBetween(last.latitude, last.longitude, p.latitude, p.longitude);
      final dt = p.timestamp.difference(last.timestamp).inMilliseconds / 1000.0;
      if (dt > 0 && d / dt < 80) {
        odoM += d;
        tripM += d;
      }
    }
    if (speedKmh > 0) {
      if (speedKmh > maxKmh) maxKmh = speedKmh;
      sumKmh += speedKmh;
      nAvg++;
    }
    _last = p;
    notifyListeners();
  }

  void resetTrip() {
    tripM = 0;
    notifyListeners();
    save();
  }

  void resetMax() {
    maxKmh = 0;
    sumKmh = 0;
    nAvg = 0;
    notifyListeners();
    save();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _timer?.cancel();
    super.dispose();
  }
}

// ===========================================================================
// FORMATACAO
// ===========================================================================
const List<String> _cards = ['N', 'NE', 'L', 'SE', 'S', 'SO', 'O', 'NO'];

String _two(int n) => n.toString().padLeft(2, '0');

double _spd(double kmh, bool mi) => mi ? kmh * 0.621371 : kmh;
double _dst(double m, bool mi) => mi ? m / 1609.344 : m / 1000.0;

/// 99.999.999,99 com [zo] zeros a esquerda no maximo.
String fmtOdo(double v, int dec, int zo) {
  final s = v.toStringAsFixed(dec).split('.');
  var i = s[0];
  if (i.length > 8) i = i.substring(i.length - 8);
  final z = math.min(zo, math.max(0, 8 - i.length));
  i = ('0' * z + i).padLeft(8, ' ');
  final a = i.substring(0, 2), b = i.substring(2, 5), c = i.substring(5);
  final s1 = a.trim().isEmpty ? '_' : '.';
  final s2 = (a + b).trim().isEmpty ? '_' : '.';
  return a + s1 + b + s2 + c + (dec > 0 ? ',${s[1]}' : '');
}

String fmtTrip(double v, int zt) {
  final s = v.toStringAsFixed(2).split('.');
  var i = s[0];
  if (i.length > 5) i = i.substring(i.length - 5);
  final z = math.min(zt, math.max(0, 5 - i.length));
  i = ('0' * z + i).padLeft(5, ' ');
  return '$i,${s[1]}';
}

String fmtNum(double v, int w) {
  final s = v.toStringAsFixed(2).split('.');
  return '${s[0].padLeft(w, ' ')},${s[1]}';
}

const List<String> _nomes = [
  'Verde neon', 'Verde', 'Verde-limão', 'Verde-água', 'Ciano', 'Azul', 'Azul-marinho', 'Roxo', 'Magenta',
  'Rosa', 'Vermelho', 'Coral', 'Laranja', 'Âmbar', 'Amarelo', 'Marrom', 'Branco', 'Cinza', 'Preto',
];
const List<List<int>> _rgbs = [
  [124, 255, 79], [0, 160, 60], [191, 255, 0], [0, 200, 170], [61, 242, 255], [30, 90, 255], [0, 0, 128],
  [140, 60, 220], [255, 0, 200], [255, 130, 190], [255, 0, 0], [255, 77, 77], [255, 140, 0], [255, 176, 0],
  [255, 240, 0], [140, 80, 30], [242, 242, 242], [140, 140, 140], [0, 0, 0],
];

String corNome(Color c) {
  var best = 0;
  var bd = 1 << 30;
  for (int i = 0; i < _rgbs.length; i++) {
    final dr = _rgbs[i][0] - c.red, dg = _rgbs[i][1] - c.green, db = _rgbs[i][2] - c.blue;
    final d = dr * dr + dg * dg + db * db;
    if (d < bd) {
      bd = d;
      best = i;
    }
  }
  return (bd == 0 ? '' : 'Mais próxima: ') + _nomes[best];
}

Future<Color?> pickColor(BuildContext context, Color init, String title) {
  int r = init.red, g = init.green, b = init.blue;
  return showDialog<Color>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        final col = Color.fromARGB(255, r, g, b);
        Widget sl(String n, int v, void Function(int) f) => Row(
              children: [
                SizedBox(width: 72, child: Text(n)),
                Expanded(child: Slider(min: 0, max: 255, value: v.toDouble(), onChanged: (d) => set(() => f(d.round())))),
                SizedBox(width: 32, child: Text('$v')),
              ],
            );
        return AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(height: 48, decoration: BoxDecoration(color: col, borderRadius: BorderRadius.circular(8))),
              const SizedBox(height: 8),
              Text(corNome(col)),
              Text('#${col.value.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}'),
              sl('Vermelho', r, (v) => r = v),
              sl('Verde', g, (v) => g = v),
              sl('Azul', b, (v) => b = v),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
            TextButton(onPressed: () => Navigator.pop(c, col), child: const Text('OK')),
          ],
        );
      },
    ),
  );
}

// ===========================================================================
// APP
// ===========================================================================
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const VelocimetroApp());
}

class VelocimetroApp extends StatelessWidget {
  const VelocimetroApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Velocímetro',
      theme: ThemeData.dark(useMaterial3: true),
      home: const HudPage(),
    );
  }
}

class HudPage extends StatefulWidget {
  const HudPage({super.key});

  @override
  State<HudPage> createState() => _HudPageState();
}

class _HudPageState extends State<HudPage> with WidgetsBindingObserver {
  final Tracker t = Tracker();
  final Cfg cfg = Cfg();
  final PageController pc = PageController();
  Timer? _clockTimer, _batTimer;
  DateTime now = DateTime.now();
  int batt = -1;
  int page = 0;
  final ValueNotifier<double> ph = ValueNotifier<double>(0.0);
  Timer? _anim;
  bool resumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    cfg.load();
    cfg.addListener(_syncAnim);
    t.init();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => now = DateTime.now());
    });
    _bat();
    _batTimer = Timer.periodic(const Duration(seconds: 30), (_) => _bat());
  }

  Future<void> _bat() async {
    try {
      final l = await Battery().batteryLevel;
      if (mounted) setState(() => batt = l);
    } catch (_) {}
  }

  void _syncAnim() {
    final want = resumed && Ctx(cfg).sch == 3;
    if (want && _anim == null) {
      _anim = Timer.periodic(const Duration(milliseconds: 50), (_) {
        final sp = cfg.gd('rgbS', 0.15);
        ph.value = (ph.value + sp * 0.05) % 1.0;
      });
    } else if (!want && _anim != null) {
      _anim!.cancel();
      _anim = null;
    }
  }

  @override
  void dispose() {
    cfg.removeListener(_syncAnim);
    _anim?.cancel();
    ph.dispose();
    _clockTimer?.cancel();
    _batTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    t.dispose();
    cfg.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    resumed = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.paused) t.save();
    _syncAnim();
  }

  // ---- pecas reutilizaveis -------------------------------------------------
  double spdOf(Ctx x) => x.mi ? t.speedKmh * 0.621371 : t.speedKmh;
  double distOf(Ctx x, double m) => x.mi ? m / 1609.344 : m / 1000.0;

  Widget clockW(Ctx x, double hh) => Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          x.seg('${_two(now.hour)}:${_two(now.minute)}', hh),
          SizedBox(width: hh * 0.2),
          Text(_two(now.second), style: TextStyle(color: x.lc, fontSize: hh * 0.5, fontWeight: FontWeight.w600)),
        ],
      );

  Widget compassW(Ctx x, double hh) {
    final hd = t.heading.round() % 360;
    final card = _cards[((hd + 22.5) / 45).floor() % 8];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(card, style: TextStyle(color: x.lc, fontSize: hh * 1.1, fontWeight: FontWeight.w700)),
        SizedBox(width: hh * 0.3),
        x.seg(hd.toString().padLeft(3, ' '), hh),
        Text('\u00B0', style: TextStyle(color: x.lc, fontSize: hh * 0.8)),
      ],
    );
  }

  Widget altW(Ctx x, double hh) {
    final v = x.mi ? t.altM * 3.28084 : t.altM;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        x.lbl('ALT ${x.mi ? 'ft' : 'm'}', hh * 0.45),
        x.seg(v.round().toString().padLeft(5, ' '), hh),
      ],
    );
  }

  Widget altDualW(Ctx x, double hh) => Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          x.lbl('ALT', hh * 0.45),
          Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
            x.seg(t.altM.round().toString().padLeft(5, ' '), hh),
            SizedBox(width: hh * 0.2),
            x.lbl('m', hh * 0.5),
          ]),
          SizedBox(height: hh * 0.15),
          Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
            x.seg((t.altM * 3.28084).round().toString().padLeft(5, ' '), hh),
            SizedBox(width: hh * 0.2),
            x.lbl('ft', hh * 0.5),
          ]),
        ],
      );

  Widget batW(Ctx x, double fs) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(batt < 0 ? '--' : '$batt%', style: TextStyle(color: x.lc, fontSize: fs, fontWeight: FontWeight.w600)),
          Icon(Icons.battery_full, color: x.lc, size: fs * 1.5),
        ],
      );

  Widget statusW(Ctx x, double fs) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.satellite_alt, size: fs * 1.3, color: t.gpsOk ? x.lc : x.lc.withOpacity(0.25)),
          const SizedBox(width: 8),
          batW(x, fs),
          IconButton(
            icon: Icon(Icons.settings, size: fs * 1.3, color: x.lc.withOpacity(0.5)),
            onPressed: () => _settings(context),
          ),
        ],
      );

  Widget statW(Ctx x, String label, double kmh, double hh, String key, CrossAxisAlignment al) => Column(
        crossAxisAlignment: al,
        mainAxisSize: MainAxisSize.min,
        children: [
          x.lbl(label, hh * 0.45, ik: [key]),
          x.seg(fmtNum(x.mi ? kmh * 0.621371 : kmh, 3), hh, ik: [key], dec: x.c.gd('decS', 0.7)),
        ],
      );

  Widget tripW(Ctx x, double hh) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          x.lbl('TRIP A', hh * 0.35, ik: const ['ci_t']),
          x.seg(fmtTrip(distOf(x, t.tripM), x.c.gi('zt', 0)), hh, ik: const ['ci_t'], dk: const ['ci_d'], dec: x.c.gd('decS', 0.7)),
        ],
      );

  Widget odoCol(Ctx x, double hh, String txt, double fs, String unit, List<String> ik, List<String> dk) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          x.lbl('ODÔMETRO $unit', fs, ik: ik),
          FittedBox(fit: BoxFit.scaleDown, child: x.seg(txt, hh, ik: ik, dk: dk, dec: x.c.gd('decS', 0.7))),
        ],
      );

  Widget speedW(Ctx x, double sh, String spdTxt, double unitFs, String unit, List<String> ik, {bool status = false}) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          x.seg(spdTxt, sh, ik: ik, big: true),
          Text(unit, style: TextStyle(color: x.lab(ik), fontSize: unitFs, fontWeight: FontWeight.w700, letterSpacing: 2)),
          if (status && t.status.isNotEmpty) x.lbl(t.status, unitFs * 0.45),
        ],
      );

  String odoTxt(Ctx x, bool miles) => fmtOdo(miles ? t.odoM / 1609.344 : t.odoM / 1000.0, x.c.gi('odoDec', 2), x.c.gi('zo', 7));

  // ---- tela 1 --------------------------------------------------------------
  Widget _mainP(Ctx x, BoxConstraints bc) {
    final w = bc.maxWidth, h = bc.maxHeight;
    final spdTxt = spdOf(x).round().toString().padLeft(3, ' ');
    final sh = math.min(h * 0.34, w * 0.86 / segWidth(spdTxt, 1, 1, x.font));
    final ot = odoTxt(x, x.mi);
    final ds = x.c.gd('decS', 0.7);
    final oh = math.min(w * 0.06, w * 0.5 / segWidth(ot, 1, ds, x.font));
    final clockTxt = '${_two(now.hour)}:${_two(now.minute)}:${_two(now.second)}';
    final chh = math.min(w * 0.06, w * 0.46 / segWidth(clockTxt, 1, 1, x.font));
    return Padding(
      padding: EdgeInsets.fromLTRB(w * 0.025, h * 0.01, w * 0.025, h * 0.02),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    x.dim(x.seg(clockTxt, chh)),
                    SizedBox(height: w * 0.025),
                    x.dim(compassW(x, w * 0.05)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (x.c.gb('trip', true)) x.dim(tripU(x, w * 0.04, x.mi, const ['ci_t'], const ['ci_d'])),
                  SizedBox(height: w * 0.02),
                  x.dim(odoCol(x, oh, ot, w * 0.025, x.mi ? 'mi' : 'km', const ['ci_o'], const ['ci_d'])),
                ],
              ),
            ],
          ),
          SizedBox(height: h * 0.012),
          x.dim(altW(x, w * 0.045)),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  x.seg(spdTxt, sh, big: true),
                  Text(
                    x.mi ? 'MPH' : 'KMH',
                    style: TextStyle(color: x.lab(const []), fontSize: w * 0.07, fontWeight: FontWeight.w700, letterSpacing: 2),
                  ),
                  if (t.status.isNotEmpty) x.lbl(t.status, w * 0.035),
                ],
              ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              x.dim(statW(x, 'MAX', t.maxKmh, w * 0.06, 'ci_m', CrossAxisAlignment.start)),
              x.dim(statW(x, 'AVG', t.avgKmh, w * 0.06, 'ci_a', CrossAxisAlignment.end)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _mainL(Ctx x, BoxConstraints bc) {
    final w = bc.maxWidth, h = bc.maxHeight;
    final spdTxt = spdOf(x).round().toString().padLeft(3, ' ');
    final sh = math.min(h * 0.55, w * 0.46 / segWidth(spdTxt, 1, 1, x.font));
    final ot = odoTxt(x, x.mi);
    final oh = math.min(h * 0.08, w * 0.3 / segWidth(ot, 1, x.c.gd('decS', 0.7), x.font));
    return Padding(
      padding: EdgeInsets.fromLTRB(h * 0.03, h * 0.03, h * 0.03, h * 0.05),
      child: Stack(
        children: [
          Align(
            alignment: Alignment.topLeft,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [x.dim(clockW(x, h * 0.075)), SizedBox(height: h * 0.02), x.dim(compassW(x, h * 0.075))],
            ),
          ),
          Align(alignment: const Alignment(0.06, -1), child: x.dim(altW(x, h * 0.05))),
          Align(
            alignment: Alignment.topRight,
            child: x.dim(odoCol(x, oh, ot, h * 0.03, x.mi ? 'mi' : 'km', const ['ci_o'], const ['ci_d'])),
          ),
          Padding(
            padding: EdgeInsets.only(right: w * 0.12),
            child: Align(
              alignment: const Alignment(1, -0.08),
              child: spdBlock(x, sh, spdTxt, h * 0.09, x.mi ? 'MPH' : 'KMH', const [], status: true),
            ),
          ),
          Align(alignment: const Alignment(1, 0.5), child: x.dim(batW(x, h * 0.05))),
          Align(
            alignment: Alignment.bottomLeft,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                x.dim(statW(x, 'MAX', t.maxKmh, h * 0.07, 'ci_m', CrossAxisAlignment.start)),
                SizedBox(height: h * 0.02),
                x.dim(statW(x, 'AVG', t.avgKmh, h * 0.07, 'ci_a', CrossAxisAlignment.start)),
              ],
            ),
          ),
          Align(
            alignment: Alignment.bottomRight,
            child: x.dim(tripU(x, h * 0.06, x.mi, const ['ci_t'], const ['ci_d'])),
          ),
        ],
      ),
    );
  }

  // ---- tela 2 (Dual) -------------------------------------------------------
  Widget tripU(Ctx x, double hh, bool miles, List<String> ik, List<String> dk) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          x.lbl('TRIP', hh * 0.4, ik: ik),
          x.seg(fmtTrip(_dst(t.tripM, miles), x.c.gi('zt', 0)), hh, ik: ik, dk: dk, dec: x.c.gd('decS', 0.7)),
        ],
      );

  Widget altBoth(Ctx x, double hh, {bool label = false}) {
    final mm = x.mi;
    final a1 = mm ? t.altM * 3.28084 : t.altM;
    final a2 = mm ? t.altM : t.altM * 3.28084;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label) x.lbl('ALT', hh * 0.45),
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            x.seg(a1.round().toString().padLeft(5, ' '), hh),
            SizedBox(width: hh * 0.15),
            x.lbl(mm ? 'ft' : 'm', hh * 0.5),
            SizedBox(width: hh * 0.2),
            x.lbl('/', hh * 0.6),
            SizedBox(width: hh * 0.2),
            x.seg(a2.round().toString().padLeft(5, ' '), hh * 0.62),
            SizedBox(width: hh * 0.15),
            x.lbl(mm ? 'm' : 'ft', hh * 0.35),
          ],
        ),
      ],
    );
  }

  Widget statBoth(Ctx x, String label, double kmh, double hh, String key, CrossAxisAlignment al) {
    final mm = x.mi;
    final ds = x.c.gd('decS', 0.7);
    return Column(
      crossAxisAlignment: al,
      mainAxisSize: MainAxisSize.min,
      children: [
        x.lbl('$label  ${mm ? 'mph / km/h' : 'km/h / mph'}', hh * 0.4, ik: [key]),
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            x.seg(fmtNum(_spd(kmh, mm), 3), hh, ik: [key], dec: ds),
            SizedBox(width: hh * 0.2),
            x.lbl('/', hh * 0.5, ik: [key]),
            SizedBox(width: hh * 0.2),
            x.seg(fmtNum(_spd(kmh, !mm), 3), hh * 0.62, ik: [key], dec: ds),
          ],
        ),
      ],
    );
  }

  Widget spdBlock(Ctx x, double sh, String txt, double ufs, String unit, List<String> ik, {bool status = false}) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          x.seg(txt, sh, ik: ik, big: true),
          Text(unit, style: TextStyle(color: x.lab(ik), fontSize: ufs, fontWeight: FontWeight.w700, letterSpacing: 2)),
          if (status && t.status.isNotEmpty) x.lbl(t.status, ufs * 0.45),
        ],
      );

  Widget _dualP(Ctx x, BoxConstraints bc) {
    final w = bc.maxWidth, h = bc.maxHeight;
    final m1 = x.mi, m2 = !x.mi;
    final f = x.font;
    final ds = x.c.gd('decS', 0.7);
    final dec = x.c.gi('odoDec', 2), zo = x.c.gi('zo', 7);
    final s1 = _spd(t.speedKmh, m1).round().toString().padLeft(3, ' ');
    final s2 = _spd(t.speedKmh, m2).round().toString().padLeft(3, ' ');
    final o1 = fmtOdo(_dst(t.odoM, m1), dec, zo);
    final o2 = fmtOdo(_dst(t.odoM, m2), dec, zo);
    final sh1 = math.min(h * 0.22, w * 0.86 / segWidth(s1, 1, 1, f));
    final sh2 = sh1 * 0.5;
    final oh1 = math.min(w * 0.06, w * 0.5 / segWidth(o1, 1, ds, f));
    final oh2 = oh1 * 0.6;
    final clockTxt = '${_two(now.hour)}:${_two(now.minute)}:${_two(now.second)}';
    final chh = math.min(w * 0.06, w * 0.46 / segWidth(clockTxt, 1, 1, f));
    final List<String> kp1 = m1 ? const ['ci_p'] : const <String>[];
    final List<String> kp2 = m2 ? const ['ci_p'] : const <String>[];
    final List<String> ok1 = ['ci_q', ...kp1];
    final List<String> ok2 = ['ci_q', ...kp2];
    return Padding(
      padding: EdgeInsets.fromLTRB(w * 0.025, h * 0.01, w * 0.025, h * 0.02),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    x.dim(x.seg(clockTxt, chh)),
                    SizedBox(height: w * 0.025),
                    x.dim(compassW(x, w * 0.05)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  x.dim(tripU(x, w * 0.04, m1, kp1, const ['ci_e'])),
                  SizedBox(height: w * 0.02),
                  x.dim(odoCol(x, oh1, o1, w * 0.025, m1 ? 'mi' : 'km', ok1, const ['ci_e'])),
                ],
              ),
            ],
          ),
          SizedBox(height: h * 0.012),
          x.dim(altBoth(x, w * 0.045)),
          Expanded(
            flex: 30,
            child: Align(
              alignment: Alignment.centerRight,
              child: spdBlock(x, sh1, s1, w * 0.07, m1 ? 'MPH' : 'KMH', kp1, status: true),
            ),
          ),
          Expanded(
            flex: 44,
            child: Align(
              alignment: Alignment.centerRight,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  x.dim(tripU(x, w * 0.028, m2, kp2, const ['ci_e'])),
                  SizedBox(height: w * 0.01),
                  x.dim(odoCol(x, oh2, o2, w * 0.02, m2 ? 'mi' : 'km', ok2, const ['ci_e'])),
                  SizedBox(height: w * 0.02),
                  spdBlock(x, sh2, s2, w * 0.045, m2 ? 'MPH' : 'KMH', kp2),
                ],
              ),
            ),
          ),
          Align(alignment: Alignment.centerRight, child: x.dim(batW(x, w * 0.04))),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              x.dim(statBoth(x, 'MAX', t.maxKmh, w * 0.05, 'ci_m', CrossAxisAlignment.start)),
              x.dim(statBoth(x, 'AVG', t.avgKmh, w * 0.05, 'ci_a', CrossAxisAlignment.end)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dualL(Ctx x, BoxConstraints bc) {
    final w = bc.maxWidth, h = bc.maxHeight;
    final m1 = x.mi, m2 = !x.mi;
    final f = x.font;
    final ds = x.c.gd('decS', 0.7);
    final dec = x.c.gi('odoDec', 2), zo = x.c.gi('zo', 7);
    final s1 = _spd(t.speedKmh, m1).round().toString().padLeft(3, ' ');
    final s2 = _spd(t.speedKmh, m2).round().toString().padLeft(3, ' ');
    final o1 = fmtOdo(_dst(t.odoM, m1), dec, zo);
    final o2 = fmtOdo(_dst(t.odoM, m2), dec, zo);
    final sh1 = math.min(h * 0.46, w * 0.84 / (segWidth(s1, 1, 1, f) + 0.5 * segWidth(s2, 1, 1, f) + 0.5));
    final sh2 = sh1 * 0.5;
    final oh1 = math.min(h * 0.075, w * 0.3 / segWidth(o1, 1, ds, f));
    final oh2 = oh1 * 0.6;
    final List<String> kp1 = m1 ? const ['ci_p'] : const <String>[];
    final List<String> kp2 = m2 ? const ['ci_p'] : const <String>[];
    final List<String> ok1 = ['ci_q', ...kp1];
    final List<String> ok2 = ['ci_q', ...kp2];
    return Padding(
      padding: EdgeInsets.fromLTRB(h * 0.03, h * 0.03, h * 0.03, h * 0.05),
      child: Stack(
        children: [
          Align(
            alignment: Alignment.topLeft,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [x.dim(clockW(x, h * 0.075)), SizedBox(height: h * 0.02), x.dim(compassW(x, h * 0.075))],
            ),
          ),
          Align(alignment: const Alignment(-0.28, -1), child: x.dim(altBoth(x, h * 0.05, label: true))),
          Align(
            alignment: Alignment.topRight,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                x.dim(odoCol(x, oh1, o1, h * 0.03, m1 ? 'mi' : 'km', ok1, const ['ci_e'])),
                SizedBox(height: h * 0.015),
                x.dim(odoCol(x, oh2, o2, h * 0.025, m2 ? 'mi' : 'km', ok2, const ['ci_e'])),
              ],
            ),
          ),
          Align(
            alignment: const Alignment(0, -0.05),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                spdBlock(x, sh1, s1, h * 0.08, m1 ? 'MPH' : 'KMH', kp1, status: true),
                SizedBox(width: sh1 * 0.15),
                Text('/', style: TextStyle(color: x.lc, fontSize: sh1 * 0.6, fontWeight: FontWeight.w300)),
                SizedBox(width: sh1 * 0.15),
                spdBlock(x, sh2, s2, h * 0.05, m2 ? 'MPH' : 'KMH', kp2),
              ],
            ),
          ),
          Align(
            alignment: Alignment.bottomLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                x.dim(statBoth(x, 'MAX', t.maxKmh, h * 0.06, 'ci_m', CrossAxisAlignment.start)),
                SizedBox(width: w * 0.04),
                x.dim(statBoth(x, 'AVG', t.avgKmh, h * 0.06, 'ci_a', CrossAxisAlignment.start)),
              ],
            ),
          ),
          Align(
            alignment: Alignment.bottomRight,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                x.dim(batW(x, h * 0.05)),
                SizedBox(height: h * 0.06),
                x.dim(tripU(x, h * 0.05, m1, kp1, const ['ci_e'])),
                SizedBox(height: h * 0.01),
                x.dim(tripU(x, h * 0.035, m2, kp2, const ['ci_e'])),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([t, cfg, ph]),
      builder: (c, _) {
        final x = Ctx(cfg, ph.value);
        return Scaffold(
          backgroundColor: x.bg,
          body: SafeArea(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onLongPress: () => _settings(context),
              child: Stack(
                children: [
                  PageView(
                    controller: pc,
                    onPageChanged: (i) => setState(() => page = i),
                    children: [
                      LayoutBuilder(builder: (c, bc) => bc.maxWidth > bc.maxHeight ? _mainL(x, bc) : _mainP(x, bc)),
                      LayoutBuilder(builder: (c, bc) => bc.maxWidth > bc.maxHeight ? _dualL(x, bc) : _dualP(x, bc)),
                    ],
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 4,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (int i = 0; i < 2; i++)
                          Container(
                            margin: const EdgeInsets.all(3),
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: x.lc.withOpacity(page == i ? 1.0 : 0.35)),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ---- configuracoes -------------------------------------------------------
  Widget _h(String s) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
        child: Text(s, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: Colors.white70)),
      );

  Widget _sw(String title, String key, bool def, {String? sub}) => SwitchListTile(
        title: Text(title),
        subtitle: sub == null ? null : Text(sub),
        value: cfg.gb(key, def),
        onChanged: (v) => cfg.s(key, v),
      );

  Widget _sl(String title, String key, double mn, double mx, double def, {bool pct = true, int? div, bool asInt = false}) {
    final v = cfg.gd(key, def).clamp(mn, mx).toDouble();
    final label = asInt ? v.round().toString() : '${(v * 100).round()}%';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$title: $label'),
          Slider(
            min: mn,
            max: mx,
            divisions: div,
            value: v,
            onChanged: (d) => cfg.s(key, asInt ? d.round() : d),
          ),
        ],
      ),
    );
  }

  Widget _seg(String title, String key, int def, List<String> labels) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title),
            const SizedBox(height: 6),
            SegmentedButton<int>(
              segments: [for (int i = 0; i < labels.length; i++) ButtonSegment<int>(value: i, label: Text(labels[i]))],
              selected: {math.max(0, math.min(labels.length - 1, cfg.gi(key, def)))},
              onSelectionChanged: (s) => cfg.s(key, s.first),
            ),
          ],
        ),
      );

  Widget _col(String title, String key, Color def, {bool clearable = false}) {
    final c = cfg.gc(key, def);
    return ListTile(
      title: Text(title),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (clearable && cfg.has(key)) IconButton(icon: const Icon(Icons.close), tooltip: 'Voltar ao padrão', onPressed: () => cfg.s(key, null)),
          CircleAvatar(radius: 14, backgroundColor: c),
        ],
      ),
      onTap: () async {
        final r = await pickColor(context, c, title);
        if (r != null) cfg.s(key, r.value);
      },
    );
  }

  void _settings(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF111111),
      builder: (c) => FractionallySizedBox(
        heightFactor: 0.92,
        child: AnimatedBuilder(
          animation: Listenable.merge([t, cfg]),
          builder: (c, _) {
            final x = Ctx(cfg);
            return ListView(
              children: [
                _h('UNIDADE'),
                _sw('Milhas (MPH)', 'mi', false, sub: 'Altitude em pés e distâncias em milhas'),
                _h('APARÊNCIA'),
                _seg('Fonte dos números', 'font', 0, const ['Segmentos', 'Matriz 5×8']),
                _seg('Modo', 'mode', 0, const ['Noite', 'Dia (LCD claro)']),
                _col('Cor do fundo', 'bg', x.day ? const Color(0xFFC9D3B2) : Colors.black, clearable: true),
                _seg('Esquema de cores', 'sch', x.sch, const ['Única', 'Gradiente', 'Arco-íris', 'RGB ao vivo']),
                if (x.sch == 1) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        ActionChip(label: const Text('Vice City'), onPressed: () { cfg.s('g1', 0xFFFF2BD6); cfg.s('g2', 0xFF00E5FF); }),
                        ActionChip(label: const Text('Pôr do sol'), onPressed: () { cfg.s('g1', 0xFFFF9A00); cfg.s('g2', 0xFFFF2BD6); }),
                        ActionChip(label: const Text('Oceano'), onPressed: () { cfg.s('g1', 0xFF00E5FF); cfg.s('g2', 0xFF2F5BFF); }),
                      ],
                    ),
                  ),
                  _col('Cor 1', 'g1', const Color(0xFFFF2BD6)),
                  _col('Cor 2', 'g2', const Color(0xFF00E5FF)),
                  _seg('Direção', 'gdir', 0, const ['Vertical', 'Horizontal', 'Diagonal']),
                ] else if (x.rb) ...[
                  _seg('Direção', 'gdir', 0, const ['Vertical', 'Horizontal', 'Diagonal']),
                  if (x.sch == 3) _sl('Velocidade do RGB', 'rgbS', 0.05, 1, 0.15, div: 19),
                ] else
                  _col('Cor dos números', x.day ? 'cd' : 'cn', x.day ? const Color(0xFF1F2E16) : const Color(0xFF7CFF4F)),
                _h('BRILHO E DESTAQUE'),
                _sl('Brilho neon da velocidade', 'glB', 0, 2, 1, div: 20),
                _sl('Brilho neon dos números pequenos', 'glS', 0, 2, 1, div: 20),
                _sl('Opacidade das demais informações', 'op', 0.2, 1, 1, div: 16),
                _sw('Mostrar segmentos apagados', 'ghost', true, sub: 'Fixo em 3%'),
                _h('NÚMEROS'),
                _sw('Mostrar TRIP', 'trip', true),
                _seg('Casas decimais do odômetro', 'odoDec', 2, const ['0', '2']),
                _sl('Tamanho das casas decimais', 'decS', 0.4, 1, 0.7, div: 12),
                _sl('Zeros à esquerda do odômetro', 'zo', 0, 7, 7, asInt: true, div: 7),
                _sl('Zeros à esquerda do TRIP', 'zt', 0, 4, 0, asInt: true, div: 4),
                if (x.sch == 0) ...[
                  _h('CORES INDIVIDUAIS (TELA 1)'),
                  _col('Odômetro', 'ci_o', x.base, clearable: true),
                  _col('TRIP', 'ci_t', x.base, clearable: true),
                  _col('Velocidade máxima', 'ci_m', x.base, clearable: true),
                  _col('Velocidade média', 'ci_a', x.base, clearable: true),
                  _col('Casas decimais', 'ci_d', x.base, clearable: true),
                  _h('CORES INDIVIDUAIS (TELA DUAL)'),
                  _col('MPH (velocidade e odômetro)', 'ci_p', x.base, clearable: true),
                  _col('Odômetros', 'ci_q', x.base, clearable: true),
                  _col('Casas decimais', 'ci_e', x.base, clearable: true),
                ],
                _h('AÇÕES'),
                ListTile(title: const Text('Zerar TRIP'), onTap: t.resetTrip),
                ListTile(title: const Text('Zerar máxima e média'), onTap: t.resetMax),
                const SizedBox(height: 24),
              ],
            );
          },
        ),
      ),
    );
  }
}
