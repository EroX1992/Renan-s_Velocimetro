import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

part 'seletor_cor.dart';
part 'janela_flutuante.dart';

// Verdadeiro só no app nativo do iPhone. No navegador (web) a classe Platform
// não existe, por isso testamos kIsWeb antes.
bool get ehIOS => !kIsWeb && Platform.isIOS;

// ===========================================================================
// FONTES DE SEGMENTOS
// Fonte 0: replica DigiHUD (celula 724 x 1025). Fonte 1: matriz de pontos 5x8.
// ===========================================================================
/// Desenho dos segmentos (poligonos) de cada digito da fonte de 7 segmentos.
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
  '-': 'g',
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
  '-': '...../...../...../.XXX./...../...../...../.....',
};

Path _mkPath(List<double> v) {
  final p = Path()..moveTo(v[0], v[1]);
  for (int i = 2; i < v.length; i += 2) {
    p.lineTo(v[i], v[i + 1]);
  }
  p.close();
  return p;
}

/// Cache dos caminhos (Path) dos segmentos, para nao recalcular a cada quadro.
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

/// Widget que desenha um texto numerico em estilo display (7 segmentos, matriz de pontos etc.).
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

/// Pintor do display: desenha segmentos acesos/apagados, brilho (glow) e gradientes.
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
/// Configuracoes do app: guarda tudo num mapa JSON por perfil (ate 5) em SharedPreferences.
class Cfg extends ChangeNotifier {
  Map<String, dynamic> m = {};
  SharedPreferences? _p;
  int count = 1;
  int idx = 0;
  List<String> names = ['Perfil 1'];
  final ValueNotifier<int> layTick = ValueNotifier<int>(0);

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    _p = p;
    count = math.max(1, math.min(5, p.getInt('pcount') ?? 1));
    idx = math.max(0, math.min(count - 1, p.getInt('pidx') ?? 0));
    names = List<String>.from(p.getStringList('pnames') ?? <String>[]);
    while (names.length < count) {
      names.add('Perfil ${names.length + 1}');
    }
    _loadMap(p);
    notifyListeners();
  }

  void _loadMap(SharedPreferences p) {
    m = {};
    final s = p.getString('cfg$idx') ?? (idx == 0 ? p.getString('cfg') : null);
    if (s != null) {
      try {
        m = Map<String, dynamic>.from(jsonDecode(s) as Map);
      } catch (_) {}
    }
  }

  void _meta() {
    final p = _p;
    if (p == null) return;
    p.setInt('pcount', count);
    p.setInt('pidx', idx);
    p.setStringList('pnames', names);
  }

  int gi(String k, int d) => m[k] is num ? (m[k] as num).toInt() : d;
  double gd(String k, double d) => m[k] is num ? (m[k] as num).toDouble() : d;
  bool gb(String k, bool d) => m[k] is bool ? m[k] as bool : d;
  Color gc(String k, Color d) => m[k] is int ? Color(m[k] as int) : d;
  bool has(String k) => m[k] != null;

  /// Ajuste de um bloco: [deslocamento x, deslocamento y (em % da largura), escala].
  List<double> lay(String key) {
    final l = m['lay'];
    if (l is Map && l[key] is List) {
      final a = (l[key] as List).map((e) => (e as num).toDouble()).toList();
      if (a.length == 3) return a;
    }
    return const [0.0, 0.0, 1.0];
  }

  void layUpdate(String key, List<double> v) {
    final l = Map<String, dynamic>.from(m['lay'] is Map ? m['lay'] as Map : <String, dynamic>{});
    l[key] = v;
    m['lay'] = l;
    layTick.value++;
  }

  void layCommit() {
    _p?.setString('cfg$idx', jsonEncode(m));
  }

  void layClear(List<String>? keys) {
    if (keys == null) {
      m.remove('lay');
    } else if (m['lay'] is Map) {
      final l = Map<String, dynamic>.from(m['lay'] as Map);
      for (final k in keys) {
        l.remove(k);
      }
      m['lay'] = l;
    }
    layCommit();
    notifyListeners();
  }

  void s(String k, dynamic v) {
    if (v == null) {
      m.remove(k);
    } else {
      m[k] = v;
    }
    _p?.setString('cfg$idx', jsonEncode(m));
    notifyListeners();
  }

  void switchTo(int i) {
    final p = _p;
    if (p == null || i < 0 || i >= count || i == idx) return;
    idx = i;
    _loadMap(p);
    _meta();
    notifyListeners();
  }

  void addProfile() {
    if (count >= 5) return;
    count++;
    names.add('Perfil $count');
    idx = count - 1;
    _p?.setString('cfg$idx', jsonEncode(m));
    _meta();
    notifyListeners();
  }

  void rename(String n) {
    names[idx] = n.length > 16 ? n.substring(0, 16) : n;
    _meta();
    notifyListeners();
  }

  void deleteCurrent() {
    final p = _p;
    if (p == null || count < 2) return;
    for (int i = idx; i < count - 1; i++) {
      final nxt = p.getString('cfg${i + 1}');
      if (nxt != null) {
        p.setString('cfg$i', nxt);
      } else {
        p.remove('cfg$i');
      }
    }
    p.remove('cfg${count - 1}');
    names.removeAt(idx);
    count--;
    if (idx >= count) idx = count - 1;
    _loadMap(p);
    _meta();
    notifyListeners();
  }
}

/// Estilo calculado a partir das configuracoes.
class Ctx {
  Ctx(this.c, [this.ph = 0.0, DateTime? t, this.sun]) : now = t ?? DateTime.now();
  final Cfg c;
  final double ph;
  final DateTime now;
  final bool? sun;
  bool? force;

  bool get day {
    if (force != null) return force!;
    final m = c.gi('mode', 0);
    if (m == 1) return true;
    if (m == 3 && sun != null) return sun!;
    if (m >= 2) {
      final mins = now.hour * 60 + now.minute;
      final a = c.gi('dayStart', 360), b = c.gi('nightStart', 1080);
      return a < b ? (mins >= a && mins < b) : (mins >= a || mins < b);
    }
    return false;
  }
  int get sch => c.m.containsKey('sch') ? c.gi('sch', 0) : (c.gb('grad', false) ? 1 : 0);
  bool get grad => sch == 1;
  bool get rb => sch >= 2;
  bool get mi => c.gb('mi', false);
  int get font => c.gi('font', 0);
  /// Ciclo de cor: so no esquema "Unica" e so no modo Noite, se ligado nas opcoes.
  bool get cyc => sch == 0 && !day && c.gb('cyc', false);

  /// Cor dos numeros. Com o ciclo ligado, o matiz gira junto com [ph] (0 a 1).
  /// Tipos: 0 = Vivas, 1 = Neon (mais claras), 2 = Pastel (suaves e claras).
  Color get base {
    if (cyc) {
      const sat = [1.0, 1.0, 0.75];
      const lum = [0.5, 0.6, 0.82];
      final t = c.gi('cyp', 0).clamp(0, 2);
      return HSLColor.fromAHSL(1, (ph * 360) % 360, sat[t], lum[t]).toColor();
    }
    return c.gc(day ? 'cd' : 'cn', day ? const Color(0xFF1F2E16) : const Color(0xFF7CFF4F));
  }
  /// Chave da cor deste modo (cada modo guarda as suas cores).
  String mk(String k) => '${k}_${day ? 'd' : 'n'}';

  /// Valor salvo para este modo. Valores antigos (sem sufixo) valem so para a noite.
  dynamic mv(String k) {
    final v = c.m[mk(k)];
    if (v != null) return v;
    return day ? null : c.m[k];
  }

  Color gcm(String k, Color d) {
    final v = mv(k);
    return v is int ? Color(v) : d;
  }

  Color get bg => gcm('bg', day ? const Color(0xFFC9D3B2) : Colors.black);
  Color get g1 => gcm('g1', const Color(0xFFFF2BD6));
  Color get g2 => gcm('g2', const Color(0xFF00E5FF));
  Color get lc => grad ? g1 : (rb ? HSVColor.fromAHSV(1, sch == 3 ? (ph * 360) % 360 : 180.0, 1, 1).toColor() : base);
  double get op => c.gd('op', 1.0);

  Color? ov(List<String> ks) {
    if (sch != 0) return null;
    for (final k in ks) {
      final v = mv(k);
      if (v is int) return Color(v);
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
      ghost: c.gb('ghost', true) ? c.gd('go', 0.03) : 0.0,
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
/// Rastreador: le o GPS e calcula velocidade, maxima, media, ODO, 5 TRIPs, altitude e sinal.
class Tracker extends ChangeNotifier {
  SharedPreferences? _p;
  double speedKmh = 0, odoM = 0, maxKmh = 0, sumKmh = 0;
  final List<double> trips = [0, 0, 0, 0, 0];
  double heading = 0, altM = 0;
  int nAvg = 0;
  bool gpsOk = false;
  double accM = -1;
  DateTime? lastFix;

  /// Forca do sinal de GPS: 0 = sem sinal, 1 = fraco, 2 = medio, 3 = forte.
  int get sig {
    final f = lastFix;
    if (f == null || DateTime.now().difference(f).inSeconds > 5) return 0;
    if (accM < 0) return 0;
    if (accM <= 10) return 3;
    if (accM <= 20) return 2;
    return 1;
  }
  double? lat, lon;
  String status = 'Aguardando GPS...';
  StreamSubscription<Position>? _sub;
  Position? _last;
  Timer? _timer;

  double get avgKmh => nAvg == 0 ? 0 : sumKmh / nAvg;

  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    _p = p;
    odoM = p.getDouble('odoM') ?? 0;
    for (int i = 0; i < 5; i++) {
      trips[i] = p.getDouble(i == 0 ? 'tripM' : 'tripM$i') ?? 0;
    }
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
    for (int i = 0; i < 5; i++) {
      await p.setDouble(i == 0 ? 'tripM' : 'tripM$i', trips[i]);
    }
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
    // Cada sistema tem a sua configuração de GPS.
    final LocationSettings settings;
    if (kIsWeb) {
      // Navegador (Safari/Chrome): GPS só enquanto a página está aberta e visível.
      settings = const LocationSettings(accuracy: LocationAccuracy.bestForNavigation, distanceFilter: 0);
    } else if (ehIOS) {
      // iPhone: continua contando com a tela bloqueada ou com o app em segundo plano.
      // Enquanto isso, o iOS mostra o aviso azul de localização no topo da tela.
      settings = AppleSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        activityType: ActivityType.automotiveNavigation,
        distanceFilter: 0,
        pauseLocationUpdatesAutomatically: false, // não deixa o iOS pausar o GPS sozinho
        allowBackgroundLocationUpdates: true,
        showBackgroundLocationIndicator: true,
      );
    } else {
      // Android: igual a antes (notificação fixa mantém a contagem com a tela apagada).
      settings = AndroidSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 1),
        foregroundNotificationConfig: ForegroundNotificationConfig(
          notificationTitle: "Renan KM's SpeedHUD",
          notificationText: 'Contando a distância pelo GPS',
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    }
    _sub = Geolocator.getPositionStream(locationSettings: settings).listen(
      _onPos,
      onError: (Object e) {
        status = 'Erro de GPS';
        notifyListeners();
      },
    );
  }

  void _onPos(Position p) {
    accM = p.accuracy;
    lastFix = DateTime.now();
    if (p.accuracy > 40) {
      gpsOk = false;
      status = 'Sinal de GPS fraco';
      notifyListeners();
      return;
    }
    gpsOk = true;
    status = '';
    lat = p.latitude;
    lon = p.longitude;
    var v = p.speed.isNaN ? 0.0 : p.speed * 3.6;
    // Alguns navegadores não informam a velocidade (vem 0 ou inválida):
    // nesse caso calculamos pela distância entre as duas últimas leituras.
    final ant = _last;
    if (kIsWeb && v <= 0 && ant != null) {
      final dt = p.timestamp.difference(ant.timestamp).inMilliseconds / 1000.0;
      if (dt > 0 && dt < 10) {
        v = Geolocator.distanceBetween(ant.latitude, ant.longitude, p.latitude, p.longitude) / dt * 3.6;
      }
    }
    speedKmh = v < 2.0 ? 0.0 : v;
    if (!p.heading.isNaN && p.heading >= 0 && speedKmh > 2) heading = p.heading;
    altM = p.altitude;
    final last = _last;
    if (last != null && speedKmh > 0) {
      final d = Geolocator.distanceBetween(last.latitude, last.longitude, p.latitude, p.longitude);
      final dt = p.timestamp.difference(last.timestamp).inMilliseconds / 1000.0;
      if (dt > 0 && d / dt < 80) {
        odoM += d;
        for (int i = 0; i < 5; i++) {
          trips[i] += d;
        }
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

  void setOdo(double m) {
    odoM = m;
    notifyListeners();
    save();
  }

  void setTrip(int i, double m) {
    trips[i] = m;
    notifyListeners();
    save();
  }

  void resetTrip(int i) {
    if (i >= 5) {
      for (int k = 0; k < 5; k++) {
        trips[k] = 0;
      }
    } else {
      trips[i] = 0;
    }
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
const List<String> _tn = ['A', 'B', 'C', 'D', 'E'];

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

String fmtTrip(double v, int zt, [int dec = 2]) {
  final s = v.toStringAsFixed(dec).split('.');
  var i = s[0];
  if (i.length > 5) i = i.substring(i.length - 5);
  final z = math.min(zt, math.max(0, 5 - i.length));
  i = ('0' * z + i).padLeft(5, ' ');
  return dec > 0 ? '$i,${s[1]}' : i;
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

/// Pintor dos icones de clima (sol, lua, nuvem, chuva, neve, raio, neblina).
class _WxPainter extends CustomPainter {
  _WxPainter(this.code, this.day, this.color, this.bg);
  final int code;
  final bool day;
  final Color color;
  final Color bg;

  Path _cloud(double cx, double cy, double s) {
    final p = Path()
      ..addOval(Rect.fromCircle(center: const Offset(20, 28), radius: 12))
      ..addOval(Rect.fromCircle(center: const Offset(36, 20), radius: 16))
      ..addOval(Rect.fromCircle(center: const Offset(50, 28), radius: 11))
      ..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(10, 26, 50, 14), const Radius.circular(7)));
    final m = Matrix4.identity()
      ..translate(cx - 35 * s, cy - 22 * s)
      ..scale(s, s);
    return p.transform(m.storage);
  }

  void _drawCloud(Canvas c, double cx, double cy, double s, {bool dark = false}) {
    final path = _cloud(cx, cy, s);
    c.drawPath(
      path,
      Paint()
        ..color = bg
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeJoin = StrokeJoin.round,
    );
    c.drawPath(path, Paint()..color = dark ? color.withOpacity(0.9) : color);
  }

  Paint get _line => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;

  void _sun(Canvas c, double x, double y, double r) {
    c.drawCircle(Offset(x, y), r, Paint()..color = color);
    final l = _line..strokeWidth = 5;
    for (int i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      final ca = math.cos(a), sa = math.sin(a);
      c.drawLine(Offset(x + ca * (r + 5), y + sa * (r + 5)), Offset(x + ca * (r + 12), y + sa * (r + 12)), l);
    }
  }

  void _moon(Canvas c, double x, double y, double r) {
    final outer = Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
    final inner = Path()..addOval(Rect.fromCircle(center: Offset(x + r * 0.5, y - r * 0.3), radius: r * 0.85));
    c.drawPath(Path.combine(PathOperation.difference, outer, inner), Paint()..color = color);
  }

  void _body(Canvas c, double x, double y, double r) => day ? _sun(c, x, y, r) : _moon(c, x, y, r + 3);

  void _rain(Canvas c, double y, List<double> xs) {
    final l = _line..strokeWidth = 5;
    for (final x in xs) {
      c.drawLine(Offset(x, y), Offset(x - 4, y + 10), l);
    }
  }

  void _snow(Canvas c, double y, List<double> xs) {
    final l = _line..strokeWidth = 2.6;
    for (final x in xs) {
      c.drawLine(Offset(x - 4, y), Offset(x + 4, y), l);
      c.drawLine(Offset(x, y - 4), Offset(x, y + 4), l);
      c.drawLine(Offset(x - 3, y - 3), Offset(x + 3, y + 3), l);
      c.drawLine(Offset(x - 3, y + 3), Offset(x + 3, y - 3), l);
    }
  }

  void _bolt(Canvas c, double x, double y) {
    final p = Path()
      ..moveTo(x + 4, y)
      ..lineTo(x - 8, y + 20)
      ..lineTo(x + 1, y + 20)
      ..lineTo(x - 4, y + 36)
      ..lineTo(x + 14, y + 12)
      ..lineTo(x + 4, y + 12)
      ..lineTo(x + 10, y)
      ..close();
    c.drawPath(p, Paint()..color = color);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    final line = _line..strokeWidth = 6;
    if (code == -1) {
      _drawCloud(canvas, 50, 48, 1.3);
      canvas.drawLine(const Offset(24, 82), const Offset(76, 18), line);
    } else if (code == 0) {
      _body(canvas, 50, 50, day ? 20 : 21);
    } else if (code == 1) {
      _body(canvas, 40, 38, day ? 15 : 14);
      _drawCloud(canvas, 66, 64, 0.7);
    } else if (code == 2) {
      _body(canvas, 38, 36, day ? 14 : 13);
      _drawCloud(canvas, 58, 58, 1.0);
    } else if (code == 3) {
      _drawCloud(canvas, 50, 50, 1.35);
    } else if (code == 45 || code == 48) {
      for (int i = 0; i < 4; i++) {
        final y = 28.0 + i * 16;
        canvas.drawLine(Offset(20.0 + (i % 2) * 8, y), Offset(80.0 - ((i + 1) % 2) * 8, y), line);
      }
    } else if (code >= 95) {
      _drawCloud(canvas, 50, 38, 1.3, dark: true);
      _bolt(canvas, 52, 58);
    } else if (code == 71 || code == 85) {
      _body(canvas, 36, 30, day ? 12 : 11);
      _drawCloud(canvas, 58, 44, 1.0);
      _snow(canvas, 80, const [44, 58, 72]);
    } else if ((code >= 71 && code <= 77) || code == 86) {
      _drawCloud(canvas, 50, 40, 1.3);
      _snow(canvas, 84, const [34, 50, 66]);
    } else if (const [51, 53, 55, 56, 57, 61, 80, 81].contains(code)) {
      _body(canvas, 36, 30, day ? 12 : 11);
      _drawCloud(canvas, 58, 44, 1.0);
      _rain(canvas, 66, const [46, 58, 70]);
    } else {
      _drawCloud(canvas, 50, 38, 1.3);
      _rain(canvas, 66, const [34, 50, 66]);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WxPainter old) => true;
}

class _WxIcon extends StatelessWidget {
  const _WxIcon(this.code, this.day, this.color, this.bg, this.size);
  final int code;
  final bool day;
  final Color color;
  final Color bg;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(width: size, height: size, child: CustomPaint(painter: _WxPainter(code, day, color, bg)));
  }
}

class _GuidePainter extends CustomPainter {
  _GuidePainter(this.xs, this.ys, this.origin);
  final List<double> xs;
  final List<double> ys;
  final Offset origin;

  @override
  void paint(Canvas c, Size s) {
    final p = Paint()
      ..color = const Color(0xFFFF2BD6)
      ..strokeWidth = 1.2;
    for (final x in xs) {
      c.drawLine(Offset(x - origin.dx, 0), Offset(x - origin.dx, s.height), p);
    }
    for (final y in ys) {
      c.drawLine(Offset(0, y - origin.dy), Offset(s.width, y - origin.dy), p);
    }
  }

  @override
  bool shouldRepaint(covariant _GuidePainter old) => true;
}

Color battColor(int l) {
  if (l < 0) return Colors.grey;
  if (l >= 80) return const Color(0xFF00E5FF);
  if (l >= 40) return const Color(0xFF2EE66B);
  if (l >= 26) return const Color(0xFFFF9800);
  return const Color(0xFFFF3B30);
}

/// Pintor do icone de bateria (com raio quando esta carregando).
class _BattPainter extends CustomPainter {
  _BattPainter(this.level, this.color);
  final int level;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final bw = size.width * 0.92;
    final body = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, bw, size.height), Radius.circular(size.height * 0.2));
    canvas.drawRRect(
      body,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.height * 0.1,
    );
    canvas.drawRect(Rect.fromLTWH(bw, size.height * 0.3, size.width - bw, size.height * 0.4), Paint()..color = color);
    final f = (level < 0 ? 0 : (level > 100 ? 100 : level)) / 100.0;
    final inner = Rect.fromLTWH(size.height * 0.18, size.height * 0.18, (bw - size.height * 0.36) * f, size.height * 0.64);
    canvas.drawRRect(RRect.fromRectAndRadius(inner, Radius.circular(size.height * 0.08)), Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _BattPainter old) => true;
}

class _BattIcon extends StatelessWidget {
  const _BattIcon(this.level, this.charging, this.h);
  final int level;
  final bool charging;
  final double h;

  @override
  Widget build(BuildContext context) {
    final w = h * 1.9;
    return SizedBox(
      width: w,
      height: h,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(size: Size(w, h), painter: _BattPainter(level, battColor(level))),
          if (charging) Icon(Icons.flash_on, size: h * 0.95, color: Colors.white),
        ],
      ),
    );
  }
}

// ===========================================================================
// APP
// ===========================================================================
/// Ponto de entrada do app.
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
      title: "Renan KM's SpeedHUD",
      theme: ThemeData.dark(useMaterial3: true),
      home: const HudPage(),
    );
  }
}

/// Tela principal do HUD: 3 paginas (principal, dupla e velocidade em tela cheia).
class HudPage extends StatefulWidget {
  const HudPage({super.key});

  @override
  State<HudPage> createState() => _HudPageState();
}

/// Estado da tela principal: timers (relogio, bateria, clima), sons, edicao de layout e configuracoes.
class _HudPageState extends State<HudPage> with WidgetsBindingObserver {
  final Tracker t = Tracker();
  final Cfg cfg = Cfg();
  final PageController pc = PageController();
  Timer? _clockTimer, _batTimer;
  DateTime now = DateTime.now();
  int batt = -1;
  bool charging = false;
  StreamSubscription<BatteryState>? _batSub;
  double? tempC;
  int? wcode;
  bool? wDay;
  int wOff = 0;
  List<String> sunDates = [];
  List<DateTime> sunUp = [];
  List<DateTime> sunDown = [];
  DateTime? _lastW;
  Timer? _wxTimer;
  bool mirror = false;
  bool editing = false;
  final ValueNotifier<double> barY = ValueNotifier<double>(0);
  Widget? _frozen;
  bool _force = false;
  Map<String, Rect> _oth = {};
  List<double> _axs = [];
  List<double> _ays = [];
  final AudioPlayer _ap = AudioPlayer();
  bool _over = false;
  bool _mInit = false;
  int _k1 = 0, _k2 = 0, _k3 = 0;
  double _x1p = -1, _x2p = -1, _x3p = -1;
  String? selId;
  String? matchId;
  bool _land = false;
  double _cw = 400;
  final Map<String, GlobalKey> _bk = {};
  final GlobalKey _areaKey = GlobalKey();
  List<double> gx = [];
  List<double> gy = [];
  String _gsig = '';
  String? _dragId;
  Rect? _r0;
  List<double> _v0 = const [0.0, 0.0, 1.0];
  Offset _f0 = Offset.zero;
  int page = 0;
  final ValueNotifier<double> ph = ValueNotifier<double>(0.0);
  Timer? _anim;
  bool resumed = true;
  Timer? _owTimer; // envia os dados para a janela flutuante
  Timer? _owPosTimer; // vigia a posicao da janela (soltar no topo = voltar ao app)
  double _owSw = 0, _owSh = 0, _owLx = -1, _owLy = -1, _owUnid = 1;
  int _owParado = 0, _owWAplic = 0;
  bool _owTopo = false;
  StreamSubscription<dynamic>? _owSub; // recebe os comandos da janela

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    try {
      WakelockPlus.enable();
    } catch (_) {}
    cfg.load();
    cfg.addListener(_syncAnim);
    t.addListener(_snd);
    try {
      _ap.setAudioContext(AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build());
    } catch (_) {}
    t.init();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _dragId == null) setState(() => now = DateTime.now());
    });
    _bat();
    _batTimer = Timer.periodic(const Duration(seconds: 30), (_) => _bat());
    try {
      _batSub = Battery().onBatteryStateChanged.listen((st) {
        if (mounted) setState(() => charging = st == BatteryState.charging);
      });
    } catch (_) {}
    _wxTimer = Timer.periodic(const Duration(seconds: 30), (_) => _weather());
    if (janelaDisponivel) {
      // Comandos vindos da janela flutuante: voltar ao app, fechar, guardar tamanho.
      _owSub = FlutterOverlayWindow.overlayListener.listen(_msgJanela);
      JanelaCtl.aberta.addListener(_owLigaDesliga);
    }
  }

  // ---- janela flutuante (Android) --------------------------------------------
  void _msgJanela(dynamic e) {
    if (e is! Map) return;
    switch (e['cmd']) {
      case 'fechou':
        JanelaCtl.aberta.value = false;
        break;
      case 'tam':
        if (e['w'] is num) cfg.s('owW', (e['w'] as num).round());
        break;
    }
  }

  /// Liga o envio de dados quando a janela abre e desliga quando ela fecha.
  void _owLigaDesliga() {
    _owTimer?.cancel();
    _owTimer = null;
    _owPosTimer?.cancel();
    _owPosTimer = null;
    _owTopo = false;
    if (JanelaCtl.aberta.value) {
      _owWAplic = cfg.gd('owW', 200.0).round();
      _owPosTimer = Timer.periodic(const Duration(milliseconds: 250), (_) => _owVigia());
      _owTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
        try {
          FlutterOverlayWindow.shareData(_dadosJanela());
        } catch (_) {}
      });
    }
    _syncAnim();
  }

  /// Vigia a janela: se ela foi fechada (arrastada ate o X) desliga o envio; se foi
  /// solta parada no topo, no centro da tela, traz o app para a frente e fecha a janela.
  Future<void> _owVigia() async {
    try {
      if (!await FlutterOverlayWindow.isActive()) {
        JanelaCtl.aberta.value = false;
        return;
      }
      // Tamanho pedido nas configuracoes (ou pela pinca) aplicado na janela.
      final w = cfg.gd('owW', 200.0).round();
      if (w != _owWAplic) {
        _owWAplic = w;
        final ex = janelaExtras(cfg.gb('owt', true), cfg.gb('owo', false), cfg.gb('owh', true) || cfg.gb('owb', false) || cfg.gb('owg', true));
        await FlutterOverlayWindow.resizeOverlay(w, janelaAltura(w.toDouble(), ex), true);
      }
      // Le o tamanho da tela a cada vez: muda quando o celular gira (horizontal/vertical).
      final s = await FlutterOverlayWindow.getScreenSize();
      _owSw = s.x;
      _owSh = s.y;
      if (_owUnid <= 0 || _owUnid == 1) {
        // Unidade da tela do plugin (pixels ou dp) em relacao ao dp logico.
        final v = WidgetsBinding.instance.platformDispatcher.views.first;
        final larguraDp = math.min(v.physicalSize.width, v.physicalSize.height) / v.devicePixelRatio;
        final menor = math.min(_owSw, _owSh);
        _owUnid = larguraDp > 0 ? menor / larguraDp : 1;
      }
      if (_owSw <= 0 || _owSh <= 0) return;
      final p = await FlutterOverlayWindow.getOverlayPosition();
      final parado = (p.x - _owLx).abs() + (p.y - _owLy).abs() < 3;
      _owLx = p.x;
      _owLy = p.y;
      _owParado = parado ? _owParado + 1 : 0;
      final larg = cfg.gd('owW', 200.0) * _owUnid;
      final centro = p.x + larg / 2;
      final noTopo = p.y <= _owSh * 0.07 && (centro - _owSw / 2).abs() <= _owSw * 0.22;
      if (noTopo != _owTopo) {
        _owTopo = noTopo;
        try {
          FlutterOverlayWindow.shareData(_dadosJanela());
        } catch (_) {}
      }
      if (noTopo && _owParado >= 2) {
        _owTopo = false;
        await JanelaCtl.trazerApp();
        await JanelaCtl.fechar();
      }
    } catch (_) {}
  }

  /// Numeros prontos que a janela flutuante vai desenhar.
  Map<String, dynamic> _dadosJanela() {
    final agora = DateTime.now();
    final x = Ctx(cfg, ph.value, agora, sunDay());
    final miles = x.mi;
    final ti = x.c.gi('tsel', 0).clamp(0, 4);
    return {
      'v': spdOf(x).round().toString().padLeft(3, ' '),
      'u': miles ? 'mph' : 'km/h',
      'c': x.lc.value,
      'f': x.font,
      'op': cfg.gd('owO', 0.75),
      'w': cfg.gd('owW', 200.0),
      'st': cfg.gb('owt', true),
      'tl': 'TRIP ${_tn[ti]}',
      'tr': fmtTrip(_dst(t.trips[ti], miles), x.c.gi('zt', 0), x.c.gi('odoDec', 2)),
      'so': cfg.gb('owo', false),
      'od': odoTxt(x, miles),
      'sh': cfg.gb('owh', true),
      'h': '${agora.hour.toString().padLeft(2, '0')}:${agora.minute.toString().padLeft(2, '0')}',
      'sb': cfg.gb('owb', false),
      'b': batt,
      'ch': charging,
      'sg': cfg.gb('owg', true),
      'g': t.sig,
      'zt': _owTopo,
    };
  }

  /// Liga ou desliga a janela (botao nas configuracoes).
  Future<void> _janelaAlternar(BuildContext context) async {
    if (JanelaCtl.aberta.value) {
      await JanelaCtl.fechar();
      return;
    }
    final ok = await JanelaCtl.abrir(cfg);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Libere "Exibir sobre outros apps" para o SpeedHUD e ligue a janela de novo.'),
      ));
    }
  }

  // ---- sons: alerta de velocidade e marcos de distancia ---------------------
  static Uint8List _tone(List<List<double>> notes) {
    const sr = 22050;
    final pcm = <int>[];
    for (final n in notes) {
      final cnt = (n[1] * sr).round();
      for (int i = 0; i < cnt; i++) {
        double e = 1.0;
        final edge = (0.008 * sr).round();
        if (i < edge) e = i / edge;
        if (cnt - i < edge) e = (cnt - i) / edge;
        final v = n[0] <= 0 ? 0.0 : math.sin(2 * math.pi * n[0] * i / sr) * 0.45 * e;
        pcm.add((v * 32767).round());
      }
    }
    final b = ByteData(44 + pcm.length * 2);
    void str(int o, String t) {
      for (int i = 0; i < t.length; i++) {
        b.setUint8(o + i, t.codeUnitAt(i));
      }
    }
    str(0, 'RIFF');
    b.setUint32(4, 36 + pcm.length * 2, Endian.little);
    str(8, 'WAVE');
    str(12, 'fmt ');
    b.setUint32(16, 16, Endian.little);
    b.setUint16(20, 1, Endian.little);
    b.setUint16(22, 1, Endian.little);
    b.setUint32(24, sr, Endian.little);
    b.setUint32(28, sr * 2, Endian.little);
    b.setUint16(32, 2, Endian.little);
    b.setUint16(34, 16, Endian.little);
    str(36, 'data');
    b.setUint32(40, pcm.length * 2, Endian.little);
    for (int i = 0; i < pcm.length; i++) {
      b.setInt16(44 + i * 2, pcm[i], Endian.little);
    }
    return b.buffer.asUint8List();
  }

  Future<void> _play(String k) async {
    try {
      final path = await _caminhoSom(k);
      await _ap.stop();
      if (path != null && File(path).existsSync()) {
        await _ap.play(DeviceFileSource(path));
        return;
      }
      final notes = k == 'a'
          ? [
              [880.0, 0.12],
              [0.0, 0.06],
              [880.0, 0.12]
            ]
          : k == 'm3'
              ? [
                  [784.0, 0.1],
                  [988.0, 0.1],
                  [1175.0, 0.1],
                  [1568.0, 0.4]
                ]
              : k == 'm1'
              ? [
                  [660.0, 0.12],
                  [880.0, 0.12],
                  [1100.0, 0.2]
                ]
              : [
                  [523.0, 0.12],
                  [659.0, 0.12],
                  [784.0, 0.12],
                  [1047.0, 0.35]
                ];
      await _ap.play(BytesSource(_tone(notes)));
    } catch (_) {}
  }

  void _snd() {
    final mi = Ctx(cfg).mi;
    if (cfg.gb('al', false)) {
      final lim = cfg.gd('lim', 80);
      final v = mi ? t.speedKmh / 1.609344 : t.speedKmh;
      if (!_over && v > lim) {
        _over = true;
        _play('a');
      } else if (_over && v < lim - 2) {
        _over = false;
      }
    } else {
      _over = false;
    }
    final d = _dst(t.odoM, mi);
    final x1 = cfg.gd('x1', 100), x2 = cfg.gd('x2', 1000), x3 = cfg.gd('x3', 5000);
    final k1 = x1 > 0 ? (d / x1).floor() : 0;
    final k2 = x2 > 0 ? (d / x2).floor() : 0;
    final k3 = x3 > 0 ? (d / x3).floor() : 0;
    if (!_mInit || x1 != _x1p || x2 != _x2p || x3 != _x3p) {
      _mInit = true;
      _x1p = x1;
      _x2p = x2;
      _x3p = x3;
      _k1 = k1;
      _k2 = k2;
      _k3 = k3;
      return;
    }
    final b1 = cfg.gb('m1on', false) && k1 == _k1 + 1;
    final b2 = cfg.gb('m2on', false) && k2 == _k2 + 1;
    final b3 = cfg.gb('m3on', false) && k3 == _k3 + 1;
    _k1 = k1;
    _k2 = k2;
    _k3 = k3;
    // Se dois sons coincidirem, toca so o da maior distancia (3, depois 2, depois 1).
    if (b3) {
      _play('m3');
    } else if (b2) {
      _play('m2');
    } else if (b1) {
      _play('m1');
    }
  }

  // Devolve o caminho do som escolhido para o alerta k (ou null se for o som padrão).
  // No iPhone guardamos só "ios:nome" porque a pasta do app muda quando ele é reinstalado.
  Future<String?> _caminhoSom(String k) async {
    final v = cfg.m['snd_$k'];
    if (kIsWeb || v is! String) return null;
    if (v.startsWith('ios:')) {
      final dir = await getApplicationDocumentsDirectory();
      return '${dir.path}/sons/${v.substring(4)}';
    }
    return v; // Android: caminho completo, como sempre foi
  }

  Future<void> _pick(String k) async {
    // No navegador não dá para guardar o arquivo de som: ficam os sons padrão.
    if (kIsWeb) return;
    try {
      // No iPhone, o tipo "audio" abre só a biblioteca do Apple Music;
      // com extensões abre o app Arquivos, onde ficam os sons baixados.
      final r = ehIOS
          ? await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['mp3', 'm4a', 'wav', 'aac', 'caf'])
          : await FilePicker.platform.pickFiles(type: FileType.audio);
      final path = r?.files.single.path;
      if (path != null) {
        if (ehIOS) {
          // O iOS entrega uma cópia temporária que pode ser apagada:
          // copiamos para a pasta Documentos/sons do app.
          final dir = await getApplicationDocumentsDirectory();
          final pasta = Directory('${dir.path}/sons');
          await pasta.create(recursive: true);
          final nome = '${k}_${path.split('/').last}';
          await File(path).copy('${pasta.path}/$nome');
          cfg.s('snd_$k', 'ios:$nome');
        } else {
          cfg.s('snd_$k', path);
        }
        _play(k);
      }
    } catch (_) {}
  }

  Widget _sndRow(String k, String title) {
    final path = cfg.m['snd_$k'];
    final has = path is String;
    return ListTile(
      title: Text(title),
      subtitle: Text(kIsWeb
          ? 'Som padrão (no navegador não dá para escolher)'
          : has
              ? path.split('/').last.replaceFirst('ios:', '')
              : 'Som padrão do app'),
      onTap: () => _pick(k),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(icon: const Icon(Icons.play_arrow), onPressed: () => _play(k)),
          if (has) IconButton(icon: const Icon(Icons.close), onPressed: () => cfg.s('snd_$k', null)),
        ],
      ),
    );
  }

  Widget _numTile(String title, String key, double def, String unit) => ListTile(
        title: Text(title),
        subtitle: Text('${cfg.gd(key, def).toStringAsFixed(0)} $unit'),
        onTap: () => _ajustar(title, cfg.gd(key, def), (v) {
          if (v > 0) cfg.s(key, v);
        }),
      );

  Future<void> _bat() async {
    try {
      final b = Battery();
      final l = await b.batteryLevel;
      final st = await b.batteryState;
      if (mounted) {
        setState(() {
          batt = l;
          charging = st == BatteryState.charging;
        });
      }
    } catch (_) {}
  }

  void _syncAnim() {
    // A animacao roda no "RGB ao vivo" ou no ciclo de cor (esquema Unica).
    final sc = Ctx(cfg);
    // Com a janela flutuante aberta o app fica em segundo plano, mas a animacao continua.
    final want = (resumed || JanelaCtl.aberta.value) && (sc.sch == 3 || (sc.sch == 0 && cfg.gb('cyc', false)));
    if (want && _anim == null) {
      _anim = Timer.periodic(const Duration(milliseconds: 50), (_) {
        // O ciclo de cor gira bem mais devagar que o RGB ao vivo.
        final cic = Ctx(cfg).sch == 0;
        final sp = cic ? cfg.gd('cyS', 0.15) * 0.15 : cfg.gd('rgbS', 0.15);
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
    t.removeListener(_snd);
    barY.dispose();
    _edN.dispose();
    _ap.dispose();
    _anim?.cancel();
    ph.dispose();
    _clockTimer?.cancel();
    _batTimer?.cancel();
    _batSub?.cancel();
    _wxTimer?.cancel();
    _owTimer?.cancel();
    _owPosTimer?.cancel();
    _owSub?.cancel();
    JanelaCtl.aberta.removeListener(_owLigaDesliga);
    WidgetsBinding.instance.removeObserver(this);
    try {
      WakelockPlus.disable();
    } catch (_) {}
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
          x.seg(_two(now.second), hh * 0.55),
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
        x.seg(v.round().toString().padLeft(x.mi ? 6 : 5, ' '), hh),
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

  Widget batW(Ctx x, double hh) => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Icon(
            Icons.satellite_alt,
            size: hh * 1.0,
            color: t.sig == 3
                ? const Color(0xFF2EE66B)
                : t.sig == 2
                    ? const Color(0xFFFFEB3B)
                    : t.sig == 1
                        ? const Color(0xFFFF9800)
                        : x.lc.withOpacity(0.25),
          ),
          SizedBox(width: hh * 0.35),
          x.seg(batt < 0 ? ' --' : batt.toString().padLeft(3, ' '), hh),
          SizedBox(width: hh * 0.12),
          Text('%', style: TextStyle(color: x.lc, fontSize: hh * 0.7, fontWeight: FontWeight.w600)),
          SizedBox(width: hh * 0.35),
          _BattIcon(batt, charging, hh * 0.9),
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

  Widget odoCol(Ctx x, double hh, String txt, double fs, String unit, List<String> ik, List<String> dk) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          x.lbl('ODO $unit', fs, ik: ik),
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
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  blk(x, 'clk', x.dim(x.seg(clockTxt, chh))),
                  SizedBox(height: w * 0.025),
                  blk(x, 'hg', x.dim(compassW(x, w * 0.05))),
                ],
              ),
              Expanded(child: Align(alignment: Alignment.topCenter, child: blk(x, 'wx', x.dim(wxW(x, w * 0.04))))),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (x.c.gb('trip', true)) blk(x, 'tripb', x.dim(tripU(x, w * 0.04, x.mi, const ['ci_t'], const ['ci_d']))),
                  SizedBox(height: w * 0.02),
                  blk(x, 'oc', x.dim(odoCol(x, oh, ot, w * 0.025, x.mi ? 'mi' : 'km', const ['ci_o'], const ['ci_d']))),
                ],
              ),
            ],
          ),
          SizedBox(height: h * 0.012),
          blk(x, 'ac', x.dim(altW(x, w * 0.045))),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: blk(x, 'sc', Column(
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
              )),
            ),
          ),
          Align(alignment: Alignment.centerRight, child: blk(x, 'bl', x.dim(batW(x, w * 0.04)))),
          SizedBox(height: h * 0.006),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              blk(x, 'mc', x.dim(statW(x, 'MAX', t.maxKmh, w * 0.06, 'ci_m', CrossAxisAlignment.start))),
              blk(x, 'vc', x.dim(statW(x, 'AVG', t.avgKmh, w * 0.06, 'ci_a', CrossAxisAlignment.end))),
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
              children: [blk(x, 'clk', x.dim(clockW(x, h * 0.075))), SizedBox(height: h * 0.02), blk(x, 'hg', x.dim(compassW(x, h * 0.075)))],
            ),
          ),
          Align(alignment: const Alignment(0.06, -1), child: blk(x, 'ac', x.dim(altW(x, h * 0.05)))),
          Align(alignment: const Alignment(-0.3, -1), child: blk(x, 'wx', x.dim(wxW(x, h * 0.05)))),
          Align(
            alignment: Alignment.topRight,
            child: blk(x, 'oc', x.dim(odoCol(x, oh, ot, h * 0.03, x.mi ? 'mi' : 'km', const ['ci_o'], const ['ci_d']))),
          ),
          Padding(
            padding: EdgeInsets.only(right: w * 0.12),
            child: Align(
              alignment: const Alignment(1, -0.08),
              child: blk(x, 'sc', spdBlock(x, sh, spdTxt, h * 0.09, x.mi ? 'MPH' : 'KMH', const [], status: true)),
            ),
          ),
          Align(alignment: const Alignment(1, 0.5), child: blk(x, 'bl', x.dim(batW(x, h * 0.05)))),
          Align(
            alignment: Alignment.bottomLeft,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                blk(x, 'mc', x.dim(statW(x, 'MAX', t.maxKmh, h * 0.07, 'ci_m', CrossAxisAlignment.start))),
                SizedBox(height: h * 0.02),
                blk(x, 'vc', x.dim(statW(x, 'AVG', t.avgKmh, h * 0.07, 'ci_a', CrossAxisAlignment.start))),
              ],
            ),
          ),
          Align(
            alignment: Alignment.bottomRight,
            child: blk(x, 'tripb', x.dim(tripU(x, h * 0.06, x.mi, const ['ci_t'], const ['ci_d']))),
          ),
        ],
      ),
    );
  }

  // ---- tela 2 (Dual) -------------------------------------------------------
  // Os 5 TRIPs contam juntos; so 1 aparece (o escolhido em 'tsel').
  List<int> tripsOn(Ctx x) => [x.c.gi('tsel', 0).clamp(0, 4)];

  /// Mostra os TRIPs ligados (ou so o primeiro, quando [one] for verdadeiro).
  Widget tripU(Ctx x, double hh, bool miles, List<String> ik, List<String> dk, {bool one = false}) {
    var on = tripsOn(x);
    if (one && on.length > 1) on = [on.first];
    if (on.isEmpty) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final i in on)
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              x.lbl('TRIP ${_tn[i]}', hh * 0.4, ik: ik),
              x.seg(fmtTrip(_dst(t.trips[i], miles), x.c.gi('zt', 0), x.c.gi('odoDec', 2)), hh, ik: ik, dk: dk, dec: x.c.gd('decS', 0.7)),
            ],
          ),
      ],
    );
  }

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
            x.seg(a1.round().toString().padLeft(mm ? 6 : 5, ' '), hh),
            SizedBox(width: hh * 0.15),
            x.lbl(mm ? 'ft' : 'm', hh * 0.5),
            SizedBox(width: hh * 0.2),
            x.lbl('/', hh * 0.6),
            SizedBox(width: hh * 0.2),
            x.seg(a2.round().toString().padLeft(mm ? 5 : 6, ' '), hh * 0.62),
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
                    blk(x, 'c2', x.dim(x.seg(clockTxt, chh))),
                    SizedBox(height: w * 0.025),
                    blk(x, 'hg2', x.dim(compassW(x, w * 0.05))),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  blk(x, 't1w', x.dim(tripU(x, w * 0.04, m1, kp1, const ['ci_e'], one: true))),
                  SizedBox(height: w * 0.02),
                  blk(x, 'od1w', x.dim(odoCol(x, oh1, o1, w * 0.025, m1 ? 'mi' : 'km', ok1, const ['ci_e']))),
                ],
              ),
            ],
          ),
          SizedBox(height: h * 0.012),
          blk(x, 'alw2', x.dim(altBoth(x, w * 0.045))),
          Expanded(
            flex: 30,
            child: Align(
              alignment: Alignment.centerRight,
              child: blk(x, 'm1w', spdBlock(x, sh1, s1, w * 0.07, m1 ? 'MPH' : 'KMH', kp1, status: true)),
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
                  blk(x, 't2w', x.dim(tripU(x, w * 0.028, m2, kp2, const ['ci_e'], one: true))),
                  SizedBox(height: w * 0.01),
                  blk(x, 'od2w', x.dim(odoCol(x, oh2, o2, w * 0.02, m2 ? 'mi' : 'km', ok2, const ['ci_e']))),
                  SizedBox(height: w * 0.02),
                  blk(x, 'm2w', spdBlock(x, sh2, s2, w * 0.045, m2 ? 'MPH' : 'KMH', kp2)),
                ],
              ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [blk(x, 'wx2', x.dim(wxW(x, w * 0.04, both: true))), blk(x, 'bt2', x.dim(batW(x, w * 0.04)))],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              blk(x, 'mxw', x.dim(statBoth(x, 'MAX', t.maxKmh, w * 0.05, 'ci_m', CrossAxisAlignment.start))),
              blk(x, 'avw', x.dim(statBoth(x, 'AVG', t.avgKmh, w * 0.05, 'ci_a', CrossAxisAlignment.end))),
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
              children: [blk(x, 'c2', x.dim(clockW(x, h * 0.075))), SizedBox(height: h * 0.02), blk(x, 'hg2', x.dim(compassW(x, h * 0.075)))],
            ),
          ),
          Align(alignment: const Alignment(-0.28, -1), child: blk(x, 'alw2', x.dim(altBoth(x, h * 0.05, label: true)))),
          Align(alignment: const Alignment(0.12, -1), child: blk(x, 'wx2', x.dim(wxW(x, h * 0.05, both: true)))),
          Align(
            alignment: Alignment.topRight,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                blk(x, 'od1w', x.dim(odoCol(x, oh1, o1, h * 0.03, m1 ? 'mi' : 'km', ok1, const ['ci_e']))),
                SizedBox(height: h * 0.015),
                blk(x, 'od2w', x.dim(odoCol(x, oh2, o2, h * 0.025, m2 ? 'mi' : 'km', ok2, const ['ci_e']))),
              ],
            ),
          ),
          Align(
            alignment: const Alignment(0, -0.05),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                blk(x, 'm1w', spdBlock(x, sh1, s1, h * 0.08, m1 ? 'MPH' : 'KMH', kp1, status: true)),
                SizedBox(width: sh1 * 0.15),
                Text('/', style: TextStyle(color: x.lc, fontSize: sh1 * 0.6, fontWeight: FontWeight.w300)),
                SizedBox(width: sh1 * 0.15),
                blk(x, 'm2w', spdBlock(x, sh2, s2, h * 0.05, m2 ? 'MPH' : 'KMH', kp2)),
              ],
            ),
          ),
          Align(
            alignment: Alignment.bottomLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                blk(x, 'mxw', x.dim(statBoth(x, 'MAX', t.maxKmh, h * 0.06, 'ci_m', CrossAxisAlignment.start))),
                SizedBox(width: w * 0.04),
                blk(x, 'avw', x.dim(statBoth(x, 'AVG', t.avgKmh, h * 0.06, 'ci_a', CrossAxisAlignment.start))),
              ],
            ),
          ),
          Align(
            alignment: Alignment.bottomRight,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                blk(x, 'bt2', x.dim(batW(x, h * 0.05))),
                SizedBox(height: h * 0.06),
                blk(x, 't1w', x.dim(tripU(x, h * 0.05, m1, kp1, const ['ci_e'], one: true))),
                SizedBox(height: h * 0.01),
                blk(x, 't2w', x.dim(tripU(x, h * 0.035, m2, kp2, const ['ci_e'], one: true))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---- modo de edicao: arrastar, pincar e guias (snap) -------------------------
  static const List<List<String>> _pageBlocks = [
    ['clk', 'hg', 'ac', 'wx', 'tripb', 'oc', 'sc', 'mc', 'vc', 'bl'],
    ['c2', 't1w', 'hg2', 'od1w', 'alw2', 'm1w', 't2w', 'od2w', 'm2w', 'wx2', 'bt2', 'mxw', 'avw'],
    ['sb'],
  ];

  GlobalKey keyOf(String id) => _bk.putIfAbsent(id, () => GlobalKey());

  Rect? _rectOf(String id) {
    final c = _bk[id]?.currentContext;
    if (c == null) return null;
    final ro = c.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return null;
    final tl = ro.localToGlobal(Offset.zero);
    final br = ro.localToGlobal(Offset(ro.size.width, ro.size.height));
    return Rect.fromPoints(tl, br);
  }

  Rect _areaRect() {
    final c = _areaKey.currentContext;
    final ro = c?.findRenderObject();
    if (ro is RenderBox && ro.hasSize) {
      return ro.localToGlobal(Offset.zero) & ro.size;
    }
    return Offset.zero & MediaQuery.of(context).size;
  }

  double? _best(List<double> a, List<double> b, double thr) {
    double? m;
    for (final x in a) {
      for (final y in b) {
        final d = y - x;
        if (d.abs() <= thr && (m == null || d.abs() < m.abs())) m = d;
      }
    }
    return m;
  }

  void _dragStart(String id, String key, ScaleStartDetails d) {
    _dragId = id;
    _v0 = cfg.lay(key);
    _f0 = d.focalPoint;
    _r0 = _rectOf(id);
    gx = [];
    gy = [];
    matchId = null;
    _oth = {};
    for (final i in _pageBlocks[page]) {
      if (i == id) continue;
      final r = _rectOf(i);
      if (r != null && r.width > 2 && r.height > 2) _oth[i] = r;
    }
    final area = _areaRect();
    _axs = [area.left, area.center.dx, area.right];
    _ays = [area.top, area.center.dy, area.bottom];
    for (final r in _oth.values) {
      _axs.addAll([r.left, r.center.dx, r.right]);
      _ays.addAll([r.top, r.center.dy, r.bottom]);
    }
    _force = true;
    setState(() => selId = id);
  }

  void _dragUpdate(String id, String key, ScaleUpdateDetails d) {
    final r0 = _r0;
    if (_dragId != id || r0 == null) return;
    final k = _cw / 100;
    var dx = _v0[0] + (d.focalPoint.dx - _f0.dx) / k;
    var dy = _v0[1] + (d.focalPoint.dy - _f0.dy) / k;
    var s = (_v0[2] * d.scale).clamp(0.4, 3.0).toDouble();
    final pinch = (d.scale - 1.0).abs() > 0.001;
    Rect rect() => Rect.fromCenter(
          center: r0.center + Offset((dx - _v0[0]) * k, (dy - _v0[1]) * k),
          width: r0.width * s / _v0[2],
          height: r0.height * s / _v0[2],
        );
    var p = rect();
    var nx = <double>[];
    var ny = <double>[];
    String? mid;
    if (cfg.gb('snp', true)) {
      final others = _oth;
      final xs = _axs;
      final ys = _ays;
      final thr = 1.5 * k;
      if (pinch) {
        double? bf;
        for (final e in others.entries) {
          for (final f in [e.value.width / p.width, e.value.height / p.height]) {
            if ((f - 1).abs() < 0.04 && (bf == null || (f - 1).abs() < (bf - 1).abs())) {
              bf = f;
              mid = e.key;
            }
          }
        }
        if (bf != null) {
          s = (s * bf).clamp(0.4, 3.0).toDouble();
          p = rect();
        }
      } else {
        final ddx = _best([p.left, p.center.dx, p.right], xs, thr);
        final ddy = _best([p.top, p.center.dy, p.bottom], ys, thr);
        if (ddx != null) {
          dx += ddx / k;
          p = p.shift(Offset(ddx, 0));
        }
        if (ddy != null) {
          dy += ddy / k;
          p = p.shift(Offset(0, ddy));
        }
      }
      bool near(double a, List<double> l) => l.any((v) => (a - v).abs() < 0.8);
      nx = {for (final x in xs) if (near(x, [p.left, p.center.dx, p.right])) x.roundToDouble()}.toList();
      ny = {for (final y in ys) if (near(y, [p.top, p.center.dy, p.bottom])) y.roundToDouble()}.toList();
    }
    final sig = '${nx.join(',')}|${ny.join(',')}|$mid';
    final changed = sig != _gsig;
    if (changed && (nx.isNotEmpty || ny.isNotEmpty || mid != null)) HapticFeedback.selectionClick();
    _gsig = sig;
    gx = nx;
    gy = ny;
    matchId = mid;
    cfg.layUpdate(key, [dx, dy, s]);
    if (changed) {
      _force = true;
      setState(() {});
    }
  }

  void _dragEnd() {
    cfg.layCommit();
    setState(() {
      _dragId = null;
      gx = [];
      gy = [];
      matchId = null;
      _gsig = '';
    });
  }

  /// Envolve um bloco: aplica o ajuste salvo e, no modo de edicao, os gestos.
  Widget blk(Ctx x, String id, Widget child) {
    final key = '${_land ? 'l' : 'p'}:$id';
    final k = _cw / 100;
    Widget inner = child;
    if (editing) {
      final hot = selId == id || matchId == id;
      inner = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onScaleStart: (d) => _dragStart(id, key, d),
        onScaleUpdate: (d) => _dragUpdate(id, key, d),
        onScaleEnd: (d) => _dragEnd(),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border.all(color: hot ? const Color(0xFFFF2BD6) : x.lc, width: hot ? 2.0 : 1.0),
          ),
          child: child,
        ),
      );
    }
    return ValueListenableBuilder<int>(
      valueListenable: cfg.layTick,
      child: KeyedSubtree(key: keyOf(id), child: RepaintBoundary(child: inner)),
      builder: (c, _, ch) {
        final w = cfg.lay(key);
        return Transform.translate(
          offset: Offset(w[0] * k, w[1] * k),
          child: Transform.scale(scale: w[2], child: ch),
        );
      },
    );
  }

  // ---- tela 3 (velocidade em tela cheia, com espelho) ------------------------
  Widget _big(Ctx x, BoxConstraints bc) {
    final w = bc.maxWidth, h = bc.maxHeight;
    final txt = spdOf(x).round().toString().padLeft(3, ' ');
    final sh = math.min(h * 0.96, w * 0.96 / segWidth(txt, 1, 1, x.font));
    final ax = x.c.gi('mirrorAxis', 0);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragEnd: (d) {
        if (!editing && (d.primaryVelocity ?? 0).abs() > 200) setState(() => mirror = !mirror);
      },
      child: Center(
        child: Transform.scale(
          scaleX: (mirror && ax != 0) ? -1.0 : 1.0,
          scaleY: (mirror && ax != 1) ? -1.0 : 1.0,
          child: blk(x, 'sb', x.seg(txt, sh, big: true)),
        ),
      ),
    );
  }

  // ---- clima ------------------------------------------------------------------
  IconData _wxIcon(bool day) {
    final c = wcode ?? 0;
    if (c == 0) return day ? Icons.wb_sunny : Icons.nightlight_round;
    if (c <= 2) return day ? Icons.wb_cloudy : Icons.cloud_queue;
    if (c == 3 || c == 45 || c == 48) return Icons.cloud;
    if (c >= 95) return Icons.flash_on;
    if ((c >= 71 && c <= 77) || c == 85 || c == 86) return Icons.ac_unit;
    return Icons.umbrella;
  }

  Widget wxW(Ctx x, double hh, {bool both = false}) {
    if (!x.c.gb('wx', true)) return const SizedBox.shrink();
    final cc = tempC;
    final day = sunDay() ?? wDay ?? x.day;
    final ic = _WxIcon(cc == null ? -1 : (wcode ?? 0), day, x.lc, x.bg, hh * 1.5);
    if (cc == null) {
      return Row(mainAxisSize: MainAxisSize.min, children: [ic, SizedBox(width: hh * 0.3), x.lbl('--', hh * 0.8)]);
    }
    final f = cc * 9 / 5 + 32;
    String tv(double v) => v.round().toString().padLeft(3, ' ');
    Widget one(double v, String u, double k) => Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            x.seg(tv(v), hh * k),
            SizedBox(width: hh * 0.1),
            x.lbl('\u00B0$u', hh * 0.6 * k),
          ],
        );
    final first = x.mi ? one(f, 'F', 1.0) : one(cc, 'C', 1.0);
    final second = x.mi ? one(cc, 'C', 0.62) : one(f, 'F', 0.62);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ic,
        SizedBox(width: hh * 0.3),
        first,
        if (both) ...[
          SizedBox(width: hh * 0.2),
          x.lbl('/', hh * 0.7),
          SizedBox(width: hh * 0.2),
          second,
        ],
      ],
    );
  }

  /// Dia ou noite no local do GPS, pelos horarios de nascer e por do sol da API.
  bool? sunDay() {
    if (sunDates.isEmpty || sunUp.length != sunDates.length || sunDown.length != sunDates.length) return null;
    final nowLoc = DateTime.now().toUtc().add(Duration(seconds: wOff));
    final today = nowLoc.toIso8601String().substring(0, 10);
    final i = sunDates.indexOf(today);
    if (i < 0) return null;
    return nowLoc.isAfter(sunUp[i]) && nowLoc.isBefore(sunDown[i]);
  }

  Future<void> _weather() async {
    if (!cfg.gb('wx', true)) return;
    final lat = t.lat, lon = t.lon;
    if (lat == null || lon == null) return;
    final n = DateTime.now();
    final last = _lastW;
    if (last != null && n.difference(last).inMinutes < 15) return;
    _lastW = n;
    try {
      final uri = Uri.parse(
          'https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon&current=temperature_2m,weather_code,is_day&daily=sunrise,sunset&timezone=auto');
      final String body;
      if (kIsWeb) {
        // Navegador: HttpClient (dart:io) não existe, usamos o pacote http.
        body = (await http.get(uri).timeout(const Duration(seconds: 8))).body;
      } else {
        // Android e iPhone: igual a antes.
        final cl = HttpClient()..connectionTimeout = const Duration(seconds: 8);
        final rq = await cl.getUrl(uri);
        final rs = await rq.close();
        body = await rs.transform(utf8.decoder).join();
        cl.close();
      }
      final j = jsonDecode(body) as Map;
      final cur = j['current'] as Map;
      final off = (j['utc_offset_seconds'] as num?)?.toInt() ?? 0;
      var dates = <String>[];
      var ups = <DateTime>[];
      var downs = <DateTime>[];
      try {
        final d = j['daily'] as Map;
        final tl = List<String>.from(d['time'] as List);
        final su = List<String>.from(d['sunrise'] as List);
        final sd = List<String>.from(d['sunset'] as List);
        final u2 = [for (final e in su) DateTime.parse('${e}Z')];
        final d2 = [for (final e in sd) DateTime.parse('${e}Z')];
        dates = tl;
        ups = u2;
        downs = d2;
      } catch (_) {}
      if (mounted) {
        setState(() {
          tempC = (cur['temperature_2m'] as num).toDouble();
          wcode = (cur['weather_code'] as num).toInt();
          wDay = (cur['is_day'] as num).toInt() == 1;
          wOff = off;
          sunDates = dates;
          sunUp = ups;
          sunDown = downs;
        });
      }
    } catch (_) {
      _lastW = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([t, cfg, ph]),
      builder: (c, _) {
        if (_dragId != null && !_force && _frozen != null) return _frozen!;
        _force = false;
        final x = Ctx(cfg, ph.value, now, sunDay());
        final locked = x.c.gb('lockOn', false) && spdOf(x) > x.c.gd('lockV', 20);
        final built = Scaffold(
          backgroundColor: x.bg,
          body: SafeArea(
            child: AbsorbPointer(
              absorbing: locked && !editing,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: editing ? null : () => _settings(context),
                child: Stack(
                  key: _areaKey,
                  children: [
                    PageView(
                      controller: pc,
                      physics: editing ? const NeverScrollableScrollPhysics() : null,
                      onPageChanged: (i) => setState(() => page = i),
                      children: [
                        LayoutBuilder(builder: (c, bc) {
                          _land = bc.maxWidth > bc.maxHeight;
                          _cw = bc.maxWidth;
                          return _land ? _mainL(x, bc) : _mainP(x, bc);
                        }),
                        LayoutBuilder(builder: (c, bc) {
                          _land = bc.maxWidth > bc.maxHeight;
                          _cw = bc.maxWidth;
                          return _land ? _dualL(x, bc) : _dualP(x, bc);
                        }),
                        LayoutBuilder(builder: (c, bc) {
                          _land = bc.maxWidth > bc.maxHeight;
                          _cw = bc.maxWidth;
                          return _big(x, bc);
                        }),
                      ],
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 4,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (int i = 0; i < 3; i++)
                            Container(
                              margin: const EdgeInsets.all(3),
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(shape: BoxShape.circle, color: x.lc.withOpacity(page == i ? 1.0 : 0.35)),
                            ),
                        ],
                      ),
                    ),
                    if (editing)
                      Positioned.fill(
                        child: IgnorePointer(child: CustomPaint(painter: _GuidePainter(gx, gy, _areaRect().topLeft))),
                      ),
                    if (editing)
                      ValueListenableBuilder<double>(
                        valueListenable: barY,
                        builder: (c, y, ch) => Positioned(top: y, left: 0, right: 0, child: ch!),
                        child: Material(
                          color: const Color(0xE6101010),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.chevron_left, color: Colors.white),
                                  onPressed: page > 0 ? () => pc.animateToPage(page - 1, duration: const Duration(milliseconds: 250), curve: Curves.easeOut) : null,
                                ),
                                Text('Tela ${page + 1}/3', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.chevron_right, color: Colors.white),
                                  onPressed: page < 2 ? () => pc.animateToPage(page + 1, duration: const Duration(milliseconds: 250), curve: Curves.easeOut) : null,
                                ),
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onPanUpdate: (d) {
                                    final mx = math.max(0.0, MediaQuery.of(context).size.height - 110);
                                    barY.value = (barY.value + d.delta.dy).clamp(0.0, mx).toDouble();
                                  },
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    child: Icon(Icons.open_with, color: Color(0xFFFF2BD6)),
                                  ),
                                ),
                                TextButton(
                                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                  onPressed: () => cfg.layClear([for (final i in _pageBlocks[page]) '${_land ? 'l' : 'p'}:$i']),
                                  child: const Text('Restaurar tela', style: TextStyle(fontSize: 12)),
                                ),
                                TextButton(
                                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                  onPressed: () => cfg.layClear(null),
                                  child: const Text('Restaurar tudo', style: TextStyle(fontSize: 12)),
                                ),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(visualDensity: VisualDensity.compact),
                                  onPressed: () => setState(() {
                                    editing = false;
                                    selId = null;
                                  }),
                                  child: const Text('Concluir'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (locked)
                      Positioned(
                        top: 4,
                        left: 0,
                        right: 0,
                        child: Center(child: Icon(Icons.lock, size: 18, color: x.lc.withOpacity(0.6))),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        _frozen = built;
        return built;
      },
    );
  }

  // ---- configuracoes -------------------------------------------------------
  /// Grupo de opcoes que abre e fecha (deixa o menu mais organizado).
  Widget _sec(String titulo, IconData icone, List<Widget> filhos) => ExpansionTile(
        key: ValueKey('sec_$titulo'),
        leading: Icon(icone),
        title: Text(titulo, style: const TextStyle(fontWeight: FontWeight.w700)),
        childrenPadding: const EdgeInsets.only(bottom: 8),
        children: filhos,
      );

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

  Ctx? _ex;
  final ValueNotifier<int> _edN = ValueNotifier<int>(-1);

  Widget _col(String title, String key, Color def, {bool clearable = false, bool per = true}) {
    final x = _ex ?? Ctx(cfg);
    final k2 = per ? x.mk(key) : key;
    final c = per ? x.gcm(key, def) : cfg.gc(key, def);
    final has = per ? x.mv(key) != null : cfg.has(key);
    return ListTile(
      title: Text(title),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (clearable && has)
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Voltar ao padrão',
              onPressed: () {
                cfg.s(k2, null);
                if (per && !x.day) cfg.s(key, null);
              },
            ),
          CircleAvatar(radius: 14, backgroundColor: c),
        ],
      ),
      onTap: () async {
        final r = await pickColor(context, c, title);
        if (r != null) cfg.s(k2, r.value);
      },
    );
  }

  Future<int?> _escolherTrip(String title, {bool todos = false}) {
    final x = Ctx(cfg);
    return showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(title),
        children: [
          for (int i = 0; i < 5; i++)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, i),
              child: Text('TRIP ${_tn[i]}   -   ${_dst(t.trips[i], x.mi).toStringAsFixed(2).replaceAll('.', ',')} ${x.mi ? 'mi' : 'km'}'),
            ),
          if (todos) SimpleDialogOption(onPressed: () => Navigator.pop(c, 5), child: const Text('Todos os TRIPs')),
        ],
      ),
    );
  }

  Future<void> _zerarTrip() async {
    final i = await _escolherTrip('Qual TRIP zerar?', todos: true);
    if (i == null) return;
    final ok = await _confirmar(i >= 5 ? 'Tem certeza que quer zerar TODOS os TRIPs?' : 'Tem certeza que quer zerar o TRIP ${_tn[i]}?', ok: 'Zerar');
    if (ok) t.resetTrip(i);
  }

  Future<void> _ajustarTrip(Ctx x) async {
    final i = await _escolherTrip('Qual TRIP ajustar?');
    if (i == null || i >= 5) return;
    await _ajustar('TRIP ${_tn[i]} (${x.mi ? 'mi' : 'km'})', _dst(t.trips[i], x.mi), (v) => t.setTrip(i, v * (x.mi ? 1609.344 : 1000.0)));
  }

  Future<void> _setOdo(BuildContext context, Ctx x) async {
    final ctrl = TextEditingController(
      text: (x.mi ? t.odoM / 1609.344 : t.odoM / 1000.0).toStringAsFixed(2).replaceAll('.', ','),
    );
    final r = await showDialog<double>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Definir ODO (${x.mi ? 'mi' : 'km'})'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(helperText: 'Digite o valor total, por exemplo 43200,50'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          TextButton(
            onPressed: () {
              final v = double.tryParse(ctrl.text.trim().replaceAll(',', '.'));
              Navigator.pop(c, (v != null && v >= 0) ? v : null);
            },
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (r != null) t.setOdo(x.mi ? r * 1609.344 : r * 1000.0);
  }

  Future<String?> _texto(String title, String initial) async {
    final ctl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextField(controller: ctl, maxLength: 16, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Salvar')),
        ],
      ),
    );
  }

  Future<bool> _confirmar(String msg, {String ok = 'Excluir'}) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(msg),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text(ok)),
        ],
      ),
    );
    return r == true;
  }

  Widget _timeTile(String title, String key, int def) {
    final v = cfg.gi(key, def);
    return ListTile(
      title: Text(title),
      trailing: Text('${_two(v ~/ 60)}:${_two(v % 60)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      onTap: () async {
        final r = await showTimePicker(context: context, initialTime: TimeOfDay(hour: v ~/ 60, minute: v % 60));
        if (r != null) cfg.s(key, r.hour * 60 + r.minute);
      },
    );
  }

  Future<void> _ajustar(String title, double current, void Function(double) apply) async {
    final ctl = TextEditingController(text: current.toStringAsFixed(2).replaceAll('.', ','));
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(helperText: 'Na unidade atual'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Salvar')),
        ],
      ),
    );
    if (ok == true) {
      final v = double.tryParse(ctl.text.replaceAll(',', '.'));
      if (v != null && v >= 0) apply(v);
    }
  }

  void _settings(BuildContext context) {
    _edN.value = -1;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF111111),
      builder: (c) => FractionallySizedBox(
        heightFactor: 0.92,
        child: AnimatedBuilder(
          animation: Listenable.merge([t, cfg, _edN]),
          builder: (c, _) {
            final x = Ctx(cfg, 0.0, DateTime.now(), sunDay())..force = (_edN.value < 0 ? null : _edN.value == 1);
            _ex = x;
            return ListView(
              children: [
                if (janelaDisponivel) ...[
                  ValueListenableBuilder<bool>(
                    valueListenable: JanelaCtl.aberta,
                    builder: (c, ligada, _) => SwitchListTile(
                      secondary: const Icon(Icons.picture_in_picture_alt_outlined),
                      title: const Text('Janela flutuante'),
                      subtitle: const Text('Velocidade por cima de outros apps, como o GPS. Arraste até o X embaixo para fechar ou até o topo para voltar ao app.'),
                      value: ligada,
                      onChanged: (_) => _janelaAlternar(context),
                    ),
                  ),
                  _sec('Opções da janela flutuante', Icons.tune, [
                    _sw('Mostrar o TRIP escolhido', 'owt', true),
                    _sw('Mostrar o ODO', 'owo', false),
                    _sw('Mostrar a hora', 'owh', true),
                    _sw('Mostrar a bateria', 'owb', false),
                    _sw('Mostrar o ícone de GPS', 'owg', true),
                    _sl('Transparência do fundo', 'owO', 0.2, 1, 0.75, div: 16),
                    _sl('Tamanho da janela (dp)', 'owW', 130, 400, 200, asInt: true, div: 27),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Text('Dica: na própria janela, o gesto de pinça também muda o tamanho.', style: TextStyle(color: Colors.white54, fontSize: 12)),
                    ),
                  ]),
                ],
                _sec('Perfis', Icons.person_outline, [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (int i = 0; i < cfg.count; i++)
                          ChoiceChip(label: Text(cfg.names[i]), selected: cfg.idx == i, onSelected: (_) => cfg.switchTo(i)),
                        if (cfg.count < 5) ActionChip(label: const Text('+ Novo'), onPressed: cfg.addProfile),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        TextButton(
                          onPressed: () async {
                            final r = await _texto('Nome do perfil', cfg.names[cfg.idx]);
                            if (r != null && r.trim().isNotEmpty) cfg.rename(r.trim());
                          },
                          child: const Text('Renomear'),
                        ),
                        if (cfg.count > 1)
                          TextButton(
                            onPressed: () async {
                              final ok = await _confirmar('Excluir o perfil "${cfg.names[cfg.idx]}"?');
                              if (ok) cfg.deleteCurrent();
                            },
                            child: const Text('Excluir'),
                          ),
                      ],
                    ),
                  ),
                ]),
                _sec('Unidade', Icons.straighten, [
                  _sw('Milhas (MPH)', 'mi', false, sub: 'Altitude em pés e distâncias em milhas'),
                ]),
                _sec('Aparência e cores', Icons.palette_outlined, [
                  _seg('Fonte dos números', 'font', 0, const ['Segmentos', 'Matriz 5×8']),
                  _seg('Modo', 'mode', 0, const ['Noite', 'Dia', 'Horário', 'Sol']),
                  if (cfg.gi('mode', 0) == 3)
                    const ListTile(
                      dense: true,
                      title: Text('Sol: usa o nascer e o pôr do sol do local do GPS (precisa de internet). Sem dados, usa a faixa de horário abaixo.'),
                    ),
                  if (cfg.gi('mode', 0) >= 2) ...[
                    _timeTile('Começa o modo Dia', 'dayStart', 360),
                    _timeTile('Começa o modo Noite', 'nightStart', 1080),
                  ],
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Editar as cores do modo'),
                        const SizedBox(height: 4),
                        const Text('Noite e Dia guardam cores separadas (fundo, números, gradiente e individuais).', style: TextStyle(fontSize: 12, color: Colors.white60)),
                        const SizedBox(height: 6),
                        SegmentedButton<int>(
                          segments: const [ButtonSegment<int>(value: 0, label: Text('Noite')), ButtonSegment<int>(value: 1, label: Text('Dia'))],
                          selected: {x.day ? 1 : 0},
                          onSelectionChanged: (v) => _edN.value = v.first,
                        ),
                      ],
                    ),
                  ),
                  _col('Cor do fundo', 'bg', x.day ? const Color(0xFFC9D3B2) : Colors.black, clearable: true),
                  _seg('Esquema de cores', 'sch', x.sch, const ['Única', 'Gradiente', 'Arco-íris', 'RGB ao vivo']),
                  if (x.sch == 1) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Wrap(
                        spacing: 8,
                        children: [
                          ActionChip(label: const Text('Vice City'), onPressed: () { cfg.s(x.mk('g1'), 0xFFFF2BD6); cfg.s(x.mk('g2'), 0xFF00E5FF); }),
                          ActionChip(label: const Text('Pôr do sol'), onPressed: () { cfg.s(x.mk('g1'), 0xFFFF9A00); cfg.s(x.mk('g2'), 0xFFFF2BD6); }),
                          ActionChip(label: const Text('Oceano'), onPressed: () { cfg.s(x.mk('g1'), 0xFF00E5FF); cfg.s(x.mk('g2'), 0xFF2F5BFF); }),
                          ActionChip(label: const Text('Inverno'), onPressed: () { cfg.s(x.mk('g1'), 0xFFCFF6FF); cfg.s(x.mk('g2'), 0xFF2E7DFF); }),
                          ActionChip(label: const Text('Outono'), onPressed: () { cfg.s(x.mk('g1'), 0xFFFFB347); cfg.s(x.mk('g2'), 0xFFD2451E); }),
                          ActionChip(label: const Text('Primavera'), onPressed: () { cfg.s(x.mk('g1'), 0xFFA6F25C); cfg.s(x.mk('g2'), 0xFFFF7EB6); }),
                        ],
                      ),
                    ),
                    _col('Cor 1', 'g1', const Color(0xFFFF2BD6)),
                    _col('Cor 2', 'g2', const Color(0xFF00E5FF)),
                    _seg('Direção', 'gdir', 0, const ['Vertical', 'Horizontal', 'Diagonal']),
                  ] else if (x.rb) ...[
                    _seg('Direção', 'gdir', 0, const ['Vertical', 'Horizontal', 'Diagonal']),
                    if (x.sch == 3) _sl('Velocidade do RGB', 'rgbS', 0.05, 1, 0.15, div: 19),
                  ] else ...[
                    _col('Cor dos números', x.day ? 'cd' : 'cn', x.day ? const Color(0xFF1F2E16) : const Color(0xFF7CFF4F), per: false),
                    // Ciclo de cor: so existe no modo Noite.
                    if (!x.day) ...[
                      _sw('Ciclo de cor', 'cyc', false, sub: 'A cor única muda suavemente (só no modo Noite)'),
                      if (cfg.gb('cyc', false)) ...[
                        _seg('Tipo de cores do ciclo', 'cyp', 0, const ['Vivas', 'Neon', 'Pastel']),
                        _sl('Velocidade do ciclo', 'cyS', 0.05, 1, 0.15, div: 19),
                      ],
                    ],
                  ],
                ]),
                _sec('Brilho e destaque', Icons.light_mode_outlined, [
                  _sl('Brilho neon da velocidade', 'glB', 0, 2, 1, div: 20),
                  _sl('Brilho neon dos números pequenos', 'glS', 0, 2, 1, div: 20),
                  _sl('Opacidade das demais informações', 'op', 0.2, 1, 1, div: 16),
                  _sw('Mostrar segmentos apagados', 'ghost', true),
                  _sl('Opacidade dos segmentos apagados', 'go', 0, 0.3, 0.03, div: 30),
                ]),
                _sec('Números, TRIP e ODO', Icons.numbers, [
                  _sw('Mostrar TRIP', 'trip', true),
                  if (cfg.gb('trip', true))
                    _seg('TRIP exibido (os 5 sempre contam)', 'tsel', 0, const ['A', 'B', 'C', 'D', 'E']),
                  _seg('Casas decimais do ODO e do TRIP', 'odoDec', 2, const ['0', '1', '2']),
                  _sl('Tamanho das casas decimais', 'decS', 0.4, 1, 0.7, div: 12),
                  _sl('Zeros à esquerda do ODO', 'zo', 0, 7, 7, asInt: true, div: 7),
                  _sl('Zeros à esquerda do TRIP', 'zt', 0, 4, 0, asInt: true, div: 4),
                  if (x.sch == 0) ...[
                    _h('CORES INDIVIDUAIS (TELA 1)'),
                    _col('ODO', 'ci_o', x.base, clearable: true),
                    _col('TRIP', 'ci_t', x.base, clearable: true),
                    _col('Velocidade máxima', 'ci_m', x.base, clearable: true),
                    _col('Velocidade média', 'ci_a', x.base, clearable: true),
                    _col('Casas decimais', 'ci_d', x.base, clearable: true),
                    _h('CORES INDIVIDUAIS (TELA DUAL)'),
                    _col('MPH (velocidade e ODO)', 'ci_p', x.base, clearable: true),
                    _col('ODOs', 'ci_q', x.base, clearable: true),
                    _col('Casas decimais', 'ci_e', x.base, clearable: true),
                  ],
                ]),
                _sec('Sons e alertas', Icons.volume_up_outlined, [
                  _sw('Alerta de velocidade', 'al', false, sub: 'Toca ao passar do limite (volta a tocar só depois de baixar)'),
                  _numTile('Limite do alerta', 'lim', 80, x.mi ? 'mph' : 'km/h'),
                  _sndRow('a', 'Som do alerta'),
                  _sw('Som a cada distância (1)', 'm1on', false, sub: 'Conta pelo ODO, na unidade principal'),
                  _numTile('Distância do som 1', 'x1', 100, x.mi ? 'mi' : 'km'),
                  _sndRow('m1', 'Som 1'),
                  _sw('Som a cada distância (2)', 'm2on', false, sub: 'Se coincidir com o som 1, toca só o 2'),
                  _numTile('Distância do som 2', 'x2', 1000, x.mi ? 'mi' : 'km'),
                  _sndRow('m2', 'Som 2'),
                _sw('Som a cada distância (3)', 'm3on', false, sub: 'Se coincidir com os outros, toca só este'),
                _numTile('Distância do som 3', 'x3', 5000, x.mi ? 'mi' : 'km'),
                _sndRow('m3', 'Som 3'),
                ]),
                _sec('Trava de toque', Icons.lock_outline, [
                  _sw('Trava por velocidade', 'lockOn', false, sub: 'Bloqueia a tela acima da velocidade escolhida'),
                  _sl('Travar acima de (${x.mi ? 'mph' : 'km/h'})', 'lockV', 5, 200, 20, asInt: true, div: 39),
                ]),
                _sec('Tela cheia e clima', Icons.cloud_outlined, [
                  _seg('Espelho (deslize para cima ou para baixo na tela 3)', 'mirrorAxis', 0, const ['Vertical', 'Horizontal', 'Ambos']),
                  _sw('Mostrar clima', 'wx', true, sub: 'Usa a internet (Open-Meteo) quando conectado'),
                ]),
                _sec('Layout', Icons.dashboard_customize_outlined, [
                  ListTile(
                    title: const Text('Editar layout'),
                    subtitle: const Text('Arraste os blocos e use a pinça para mudar o tamanho'),
                    onTap: () {
                      Navigator.of(context).pop();
                      setState(() => editing = true);
                    },
                  ),
                  _sw('Guias e encaixe (snap)', 'snp', true, sub: 'Alinha com outros blocos e iguala tamanhos'),
                ]),
                _sec('Ajustar quilometragem', Icons.speed, [
                  ListTile(
                    title: const Text('Ajustar ODO'),
                    subtitle: Text('Atual: ${_dst(t.odoM, x.mi).toStringAsFixed(2).replaceAll('.', ',')} ${x.mi ? 'mi' : 'km'}'),
                    onTap: () => _ajustar('ODO (${x.mi ? 'mi' : 'km'})', _dst(t.odoM, x.mi), (v) => t.setOdo(v * (x.mi ? 1609.344 : 1000.0))),
                  ),
                  ListTile(
                    title: const Text('Ajustar TRIP'),
                    subtitle: const Text('Você escolhe qual dos 5'),
                    onTap: () => _ajustarTrip(x),
                  ),
                ]),
                _sec('Ações', Icons.build_outlined, [
                  ListTile(
                    title: const Text('Definir ODO'),
                    subtitle: const Text('Para igualar ao valor do app antigo'),
                    onTap: () => _setOdo(context, x),
                  ),
                  ListTile(
                    title: const Text('Zerar TRIP'),
                    subtitle: const Text('Pergunta qual e pede confirmação'),
                    onTap: _zerarTrip,
                  ),
                  ListTile(title: const Text('Zerar máxima e média'), onTap: t.resetMax),
                ]),
                const SizedBox(height: 24),
              ],
            );
          },
        ),
      ),
    );
  }
}
