import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------------------------------------------------------------------------
// Geometria dos segmentos (replica do DigiHUD, celula de 724 x 1025)
// ---------------------------------------------------------------------------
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

/// Largura de um texto em segmentos, para uma altura [h].
/// Depois da virgula, os caracteres ficam na escala [dec].
double segWidth(String s, double h, [double dec = 1.0]) {
  double w = 0;
  bool after = false;
  for (final ch in s.split('')) {
    if (ch == ',') after = true;
    final hh = after ? h * dec : h;
    w += _isSep(ch) ? hh * 90 / 1025 : hh * 724 / 1025;
  }
  return w;
}

class _SegPainter extends CustomPainter {
  _SegPainter(this.s, this.h, this.color, this.ghost, this.glow, this.dec);

  final String s;
  final double h;
  final Color color;
  final double ghost;
  final bool glow;
  final double dec;

  @override
  void paint(Canvas canvas, Size size) {
    double x = 0;
    bool after = false;
    for (final ch in s.split('')) {
      if (ch == ',') after = true;
      final hh = after ? h * dec : h;
      final k = hh / 1025.0;
      canvas.save();
      canvas.translate(x, h - hh);
      canvas.scale(k, k);
      if (_isSep(ch)) {
        _sep(canvas, ch);
        x += 90 * k;
      } else {
        _digit(canvas, ch);
        x += 724 * k;
      }
      canvas.restore();
    }
  }

  void _fill(Canvas c, Path p, bool lit) {
    if (lit) {
      if (glow) {
        c.drawPath(
          p,
          Paint()
            ..color = color.withOpacity(0.55)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22),
        );
      }
      c.drawPath(p, Paint()..color = color);
    } else if (ghost > 0) {
      c.drawPath(p, Paint()..color = color.withOpacity(ghost));
    }
  }

  void _digit(Canvas c, String ch) {
    final on = _dig[ch] ?? '';
    _paths.forEach((k, p) => _fill(c, p, on.contains(k)));
  }

  void _sep(Canvas c, String ch) {
    if (ch == '_') return;
    final ys = ch == ':' ? <double>[340, 700] : <double>[988];
    for (final y in ys) {
      final p = Path()..addOval(Rect.fromCircle(center: Offset(45, y), radius: 28.5));
      _fill(c, p, true);
    }
    if (ch == ',') {
      final t = Path()
        ..moveTo(22, 1010)
        ..lineTo(66, 1010)
        ..lineTo(38, 1060)
        ..lineTo(8, 1060)
        ..close();
      _fill(c, t, true);
    }
  }

  @override
  bool shouldRepaint(covariant _SegPainter oldDelegate) => true;
}

class Seg extends StatelessWidget {
  const Seg(
    this.s, {
    super.key,
    required this.h,
    required this.color,
    this.ghost = 0.03,
    this.glow = true,
    this.dec = 1.0,
  });

  final String s;
  final double h;
  final Color color;
  final double ghost;
  final bool glow;
  final double dec;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: segWidth(s, h, dec),
      height: h,
      child: CustomPaint(painter: _SegPainter(s, h, color, ghost, glow, dec)),
    );
  }
}

// ---------------------------------------------------------------------------
// Dados: GPS, odometro e configuracoes (tudo salvo no aparelho)
// ---------------------------------------------------------------------------
class Tracker extends ChangeNotifier {
  SharedPreferences? _p;
  double speedKmh = 0, odoM = 0, tripM = 0, maxKmh = 0, sumKmh = 0;
  double heading = 0, altM = 0;
  int nAvg = 0;
  bool gpsOk = false, miles = false, showTrip = true, glow = true;
  Color color = const Color(0xFF7CFF4F);
  String status = 'Aguardando GPS...';
  StreamSubscription<Position>? _sub;
  Position? _last;
  Timer? _timer;

  double get avgKmh => nAvg == 0 ? 0 : sumKmh / nAvg;
  double spd(double kmh) => miles ? kmh * 0.621371 : kmh;
  double dist(double m) => miles ? m / 1609.344 : m / 1000.0;

  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    _p = p;
    odoM = p.getDouble('odoM') ?? 0;
    tripM = p.getDouble('tripM') ?? 0;
    maxKmh = p.getDouble('maxKmh') ?? 0;
    sumKmh = p.getDouble('sumKmh') ?? 0;
    nAvg = p.getInt('nAvg') ?? 0;
    miles = p.getBool('miles') ?? false;
    showTrip = p.getBool('showTrip') ?? true;
    glow = p.getBool('glow') ?? true;
    color = Color(p.getInt('color') ?? 0xFF7CFF4F);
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
    await p.setBool('miles', miles);
    await p.setBool('showTrip', showTrip);
    await p.setBool('glow', glow);
    await p.setInt('color', color.value);
  }

  Future<void> _start() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      status = 'Ative a localizacao do aparelho';
      notifyListeners();
      return;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      status = 'Permissao de localizacao negada';
      notifyListeners();
      return;
    }
    final settings = AndroidSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 0,
      intervalDuration: const Duration(seconds: 1),
      foregroundNotificationConfig: ForegroundNotificationConfig(
        notificationTitle: 'Velocimetro',
        notificationText: 'Contando a distancia pelo GPS',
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

  void setMiles(bool v) {
    miles = v;
    notifyListeners();
    save();
  }

  void setShowTrip(bool v) {
    showTrip = v;
    notifyListeners();
    save();
  }

  void setGlow(bool v) {
    glow = v;
    notifyListeners();
    save();
  }

  void setColor(Color c) {
    color = c;
    notifyListeners();
    save();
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

// ---------------------------------------------------------------------------
// Interface
// ---------------------------------------------------------------------------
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
      title: 'Velocimetro',
      theme: ThemeData.dark(useMaterial3: true).copyWith(scaffoldBackgroundColor: Colors.black),
      home: const HudPage(),
    );
  }
}

const List<Color> _palette = [
  Color(0xFF7CFF4F),
  Color(0xFF3DF2FF),
  Color(0xFFFFB000),
  Color(0xFFFF2BD6),
  Color(0xFFF2F2F2),
  Color(0xFFFF4D4D),
];

const List<String> _cards = ['N', 'NE', 'L', 'SE', 'S', 'SO', 'O', 'NO'];

String _two(int n) => n.toString().padLeft(2, '0');

String fmtOdo(double v) {
  final s = v.toStringAsFixed(2).split('.');
  var i = s[0].padLeft(8, '0');
  if (i.length > 8) i = i.substring(i.length - 8);
  return '${i.substring(0, 2)}.${i.substring(2, 5)}.${i.substring(5)},${s[1]}';
}

String fmtNum(double v, int w) {
  final s = v.toStringAsFixed(2).split('.');
  return '${s[0].padLeft(w, ' ')},${s[1]}';
}

class HudPage extends StatefulWidget {
  const HudPage({super.key});

  @override
  State<HudPage> createState() => _HudPageState();
}

class _HudPageState extends State<HudPage> with WidgetsBindingObserver {
  final Tracker t = Tracker();
  Timer? _clockTimer;
  DateTime now = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    t.init();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    t.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) t.save();
  }

  Color get col => t.color;

  Widget lbl(String s, double fs) => Text(
        s,
        style: TextStyle(color: col.withOpacity(0.85), fontSize: fs, letterSpacing: 1, fontWeight: FontWeight.w600),
      );

  Widget fit(Widget c) => FittedBox(fit: BoxFit.scaleDown, child: c);

  Widget clockW(double hh) => Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Seg('${_two(now.hour)}:${_two(now.minute)}', h: hh, color: col, glow: t.glow),
          SizedBox(width: hh * 0.2),
          Text(_two(now.second), style: TextStyle(color: col, fontSize: hh * 0.5, fontWeight: FontWeight.w600)),
        ],
      );

  Widget compassW(double hh) {
    final hd = t.heading.round() % 360;
    final card = _cards[((hd + 22.5) / 45).floor() % 8];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(card, style: TextStyle(color: col, fontSize: hh * 1.1, fontWeight: FontWeight.w700)),
        SizedBox(width: hh * 0.3),
        Seg(hd.toString().padLeft(3, ' '), h: hh, color: col, glow: t.glow),
        Text('\u00B0', style: TextStyle(color: col, fontSize: hh * 0.8)),
      ],
    );
  }

  Widget altW(double hh) {
    final v = t.miles ? t.altM * 3.28084 : t.altM;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        lbl('ALT ${t.miles ? 'ft' : 'm'}', hh * 0.45),
        Seg(v.round().toString().padLeft(5, ' '), h: hh, color: col, glow: t.glow),
      ],
    );
  }

  Widget statusW(double iconSize) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.satellite_alt, size: iconSize, color: t.gpsOk ? col : col.withOpacity(0.25)),
          IconButton(
            icon: Icon(Icons.settings, size: iconSize, color: col.withOpacity(0.5)),
            onPressed: () => _settings(context),
          ),
        ],
      );

  Widget statW(String label, double kmh, double hh, CrossAxisAlignment al) => Column(
        crossAxisAlignment: al,
        mainAxisSize: MainAxisSize.min,
        children: [
          lbl(label, hh * 0.45),
          Seg(fmtNum(t.spd(kmh), 3), h: hh, color: col, glow: t.glow, dec: 0.7),
        ],
      );

  Widget tripW(double hh) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          lbl('TRIP A', hh * 0.35),
          Seg(fmtNum(t.dist(t.tripM), 5), h: hh, color: col, glow: t.glow, dec: 0.7),
        ],
      );

  Widget odoW(double hh, String txt, double fs) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          lbl('ODOMETRO ${t.miles ? 'mi' : 'km'}', fs),
          fit(Seg(txt, h: hh, color: col, glow: t.glow, dec: 0.7)),
        ],
      );

  Widget speedW(double sh, String spdTxt, double unitFs) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Seg(spdTxt, h: sh, color: col, glow: t.glow),
          Text(
            t.miles ? 'MPH' : 'KMH',
            style: TextStyle(color: col, fontSize: unitFs, fontWeight: FontWeight.w700, letterSpacing: 2),
          ),
          if (t.status.isNotEmpty) lbl(t.status, unitFs * 0.45),
        ],
      );

  Widget _port(BoxConstraints bc) {
    final w = bc.maxWidth, h = bc.maxHeight;
    final spdTxt = t.spd(t.speedKmh).round().toString().padLeft(3, ' ');
    final sh = math.min(h * 0.34, w * 0.9 / segWidth(spdTxt, 1));
    final odoTxt = fmtOdo(t.dist(t.odoM));
    final oh = math.min(h * 0.08, w * 0.92 / segWidth(odoTxt, 1, 0.7));
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: w * 0.04, vertical: h * 0.015),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [clockW(w * 0.075), statusW(w * 0.06)]),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [compassW(w * 0.075), altW(w * 0.065)]),
          speedW(sh, spdTxt, w * 0.09),
          if (t.showTrip) tripW(w * 0.095),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              statW('MAX', t.maxKmh, w * 0.075, CrossAxisAlignment.start),
              statW('AVG', t.avgKmh, w * 0.075, CrossAxisAlignment.end),
            ],
          ),
          odoW(oh, odoTxt, w * 0.032),
        ],
      ),
    );
  }

  Widget _land(BoxConstraints bc) {
    final w = bc.maxWidth, h = bc.maxHeight;
    final spdTxt = t.spd(t.speedKmh).round().toString().padLeft(3, ' ');
    final sh = math.min(h * 0.58, w * 0.46 / segWidth(spdTxt, 1));
    final odoTxt = fmtOdo(t.dist(t.odoM));
    final oh = math.min(h * 0.1, w * 0.3 / segWidth(odoTxt, 1, 0.7));
    return Padding(
      padding: EdgeInsets.all(h * 0.03),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 3,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                clockW(h * 0.075),
                compassW(h * 0.075),
                statW('MAX', t.maxKmh, h * 0.07, CrossAxisAlignment.start),
                statW('AVG', t.avgKmh, h * 0.07, CrossAxisAlignment.start),
              ],
            ),
          ),
          Expanded(flex: 5, child: Center(child: speedW(sh, spdTxt, h * 0.1))),
          Expanded(
            flex: 4,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                statusW(h * 0.07),
                altW(h * 0.065),
                if (t.showTrip) tripW(h * 0.075),
                odoW(oh, odoTxt, h * 0.035),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: AnimatedBuilder(
          animation: t,
          builder: (c, _) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onLongPress: () => _settings(context),
            child: LayoutBuilder(
              builder: (c, bc) => bc.maxWidth > bc.maxHeight ? _land(bc) : _port(bc),
            ),
          ),
        ),
      ),
    );
  }

  void _settings(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF111111),
      isScrollControlled: true,
      builder: (c) => AnimatedBuilder(
        animation: t,
        builder: (c, _) => SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  title: const Text('Milhas (MPH)'),
                  subtitle: const Text('Altitude em pes e distancias em milhas'),
                  value: t.miles,
                  onChanged: t.setMiles,
                ),
                SwitchListTile(title: const Text('Mostrar TRIP'), value: t.showTrip, onChanged: t.setShowTrip),
                SwitchListTile(title: const Text('Brilho neon'), value: t.glow, onChanged: t.setGlow),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Wrap(
                    spacing: 12,
                    children: [
                      for (final c0 in _palette)
                        GestureDetector(
                          onTap: () => t.setColor(c0),
                          child: CircleAvatar(
                            backgroundColor: c0,
                            radius: 18,
                            child: t.color.value == c0.value ? const Icon(Icons.check, color: Colors.black) : null,
                          ),
                        ),
                    ],
                  ),
                ),
                ListTile(title: const Text('Zerar TRIP'), onTap: t.resetTrip),
                ListTile(title: const Text('Zerar maxima e media'), onTap: t.resetMax),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
