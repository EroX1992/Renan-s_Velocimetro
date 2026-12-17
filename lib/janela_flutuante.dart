part of 'main.dart';

// ===========================================================================
// JANELA FLUTUANTE (so Android)
// Mostra a velocidade por cima de outros apps (por exemplo o GPS do Uber).
//
// Como funciona: o app principal continua lendo o GPS e, a cada meio segundo,
// manda os numeros prontos para a janela (shareData). A janela roda num motor
// Flutter separado (overlayMain) e so desenha o que recebe.
// ===========================================================================

/// Ponto de entrada da janela flutuante (o plugin procura exatamente este nome).
@pragma('vm:entry-point')
void overlayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(debugShowCheckedModeBanner: false, home: _JanelaUI()));
}

/// A janela flutuante so existe no Android nativo (nao no iPhone nem no navegador).
bool get janelaDisponivel => !kIsWeb && Platform.isAndroid;

/// Altura da janela (em dp) para uma largura [w] e [extras] linhas a mais (TRIP, ODO, rodape).
int janelaAltura(double w, int extras) => (w * (0.58 + 0.17 * extras)).round();

/// Quantas linhas extras a janela mostra, conforme as opcoes ligadas.
int janelaExtras(bool trip, bool odo, bool rodape) => (trip ? 1 : 0) + (odo ? 1 : 0) + (rodape ? 1 : 0);

/// Controle da janela, usado pelo app principal.
class JanelaCtl {
  /// Verdadeiro enquanto a janela esta aberta.
  static final ValueNotifier<bool> aberta = ValueNotifier<bool>(false);

  /// Abre a janela. Devolve false se faltar a permissao "Exibir sobre outros apps".
  static Future<bool> abrir(Cfg cfg) async {
    if (!janelaDisponivel) return false;
    try {
      var ok = await FlutterOverlayWindow.isPermissionGranted();
      if (!ok) {
        // Abre a tela do Android para o usuario liberar; ele liga de novo depois.
        await FlutterOverlayWindow.requestPermission();
        return false;
      }
      if (await FlutterOverlayWindow.isActive()) {
        aberta.value = true;
        return true;
      }
      final w = cfg.gd('owW', 200.0).clamp(130.0, 400.0).toDouble();
      final ex = janelaExtras(cfg.gb('owt', true), cfg.gb('owo', false), cfg.gb('owh', true) || cfg.gb('owb', false) || cfg.gb('owg', true));
      await FlutterOverlayWindow.showOverlay(
        enableDrag: true,
        overlayTitle: 'SpeedHUD',
        overlayContent: 'Janela flutuante ativa',
        width: w.round(),
        height: janelaAltura(w, ex),
      );
      aberta.value = true;
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Fecha a janela.
  static Future<void> fechar() async {
    try {
      await FlutterOverlayWindow.closeOverlay();
    } catch (_) {}
    aberta.value = false;
  }

  /// Traz o app principal para a frente (usado pelo botao quadrado da janela).
  static Future<void> trazerApp() async {
    try {
      await const AndroidIntent(
        action: 'android.intent.action.MAIN',
        category: 'android.intent.category.LAUNCHER',
        package: 'com.renan.velocimetro',
        flags: <int>[Flag.FLAG_ACTIVITY_NEW_TASK, Flag.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED],
      ).launch();
    } catch (_) {}
  }
}

/// Desenho da janela flutuante (roda no motor separado).
class _JanelaUI extends StatefulWidget {
  const _JanelaUI();

  @override
  State<_JanelaUI> createState() => _JanelaUIState();
}

class _JanelaUIState extends State<_JanelaUI> {
  Map<String, dynamic> d = {};
  StreamSubscription<dynamic>? _sub;
  double larg = 200; // largura atual em dp
  double _base = 200; // largura no inicio do gesto de pinca
  int _ext = -1; // linhas extras atuais (para reajustar a altura)
  int _ultResize = 0;
  bool _primeira = true;

  @override
  void initState() {
    super.initState();
    _sub = FlutterOverlayWindow.overlayListener.listen((e) {
      if (e is! Map || e.containsKey('cmd')) return;
      final m = Map<String, dynamic>.from(e);
      if (_primeira && m['w'] is num) {
        larg = (m['w'] as num).toDouble();
        _primeira = false;
      }
      final ex = janelaExtras(m['st'] == true, m['so'] == true, m['sh'] == true || m['sb'] == true || m['sg'] == true);
      if (mounted) setState(() => d = m);
      if (ex != _ext) {
        _ext = ex;
        _aplicarTamanho(false);
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  /// Muda o tamanho da janela do Android; [salvar] avisa o app para guardar a largura.
  Future<void> _aplicarTamanho(bool salvar) async {
    try {
      await FlutterOverlayWindow.resizeOverlay(larg.round(), janelaAltura(larg, _ext < 0 ? 0 : _ext), true);
      if (salvar) await FlutterOverlayWindow.shareData({'cmd': 'tam', 'w': larg});
    } catch (_) {}
  }

  void _mudar(double delta) {
    larg = (larg + delta).clamp(130.0, 400.0).toDouble();
    _aplicarTamanho(true);
    setState(() {});
  }

  Future<void> _fechar() async {
    try {
      await FlutterOverlayWindow.shareData({'cmd': 'fechou'});
      await FlutterOverlayWindow.closeOverlay();
    } catch (_) {}
  }

  Future<void> _voltar() async {
    try {
      await FlutterOverlayWindow.shareData({'cmd': 'abrir'});
    } catch (_) {}
  }

  Widget _btn(IconData i, VoidCallback f) => GestureDetector(
        onTap: f,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(6)),
            child: Icon(i, size: 15, color: Colors.white),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final cor = Color((d['c'] is int) ? d['c'] as int : 0xFF7CFF4F);
    final fonte = (d['f'] is int) ? d['f'] as int : 0;
    final op = (d['op'] is num) ? (d['op'] as num).toDouble() : 0.75;
    final g = (d['g'] is int) ? d['g'] as int : 0;
    final corGps = g == 3
        ? const Color(0xFF2EE66B)
        : g == 2
            ? const Color(0xFFFFEB3B)
            : g == 1
                ? const Color(0xFFFF9800)
                : cor.withOpacity(0.25);
    final rodape = d['sh'] == true || d['sb'] == true || d['sg'] == true;
    final lbl = TextStyle(color: cor, fontSize: 11, fontWeight: FontWeight.w600);

    final conteudo = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Seg((d['v'] ?? '  0').toString(), h: 60, color: cor, font: fonte),
            const SizedBox(width: 6),
            Text((d['u'] ?? 'km/h').toString(), style: TextStyle(color: cor, fontSize: 16, fontWeight: FontWeight.w700)),
          ],
        ),
        if (d['st'] == true) ...[
          const SizedBox(height: 6),
          Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${d['tl'] ?? 'TRIP'}  ', style: lbl),
            Seg((d['tr'] ?? '').toString(), h: 22, color: cor, font: fonte),
          ]),
        ],
        if (d['so'] == true) ...[
          const SizedBox(height: 6),
          Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('ODO  ', style: lbl),
            Seg((d['od'] ?? '').toString(), h: 22, color: cor, font: fonte, dec: 0.7),
          ]),
        ],
        if (rodape) ...[
          const SizedBox(height: 6),
          Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
            if (d['sg'] == true) ...[Icon(Icons.satellite_alt, size: 18, color: corGps), const SizedBox(width: 8)],
            if (d['sh'] == true) ...[Seg((d['h'] ?? '--:--').toString(), h: 20, color: cor, font: fonte), const SizedBox(width: 8)],
            if (d['sb'] == true) ...[
              Text('${d['b'] ?? '--'}%', style: lbl.copyWith(fontSize: 13)),
              const SizedBox(width: 4),
              _BattIcon((d['b'] is int) ? d['b'] as int : -1, d['ch'] == true, 16),
            ],
          ]),
        ],
      ],
    );

    return Material(
      color: Colors.transparent,
      child: GestureDetector(
        // Pinca com dois dedos muda o tamanho. (Arrastar com um dedo move a janela.)
        onScaleStart: (_) => _base = larg,
        onScaleUpdate: (s) {
          if (s.pointerCount < 2) return;
          final agora = DateTime.now().millisecondsSinceEpoch;
          if (agora - _ultResize < 80) return;
          _ultResize = agora;
          larg = (_base * s.scale).clamp(130.0, 400.0).toDouble();
          _aplicarTamanho(false);
          setState(() {});
        },
        onScaleEnd: (_) => _aplicarTamanho(true),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(op.clamp(0.2, 1.0)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: cor.withOpacity(0.35)),
          ),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 26, 8, 6),
                child: Center(child: FittedBox(fit: BoxFit.contain, child: conteudo)),
              ),
              // Canto superior esquerdo: diminuir e aumentar a janela.
              Positioned(top: 0, left: 0, child: Row(children: [_btn(Icons.remove, () => _mudar(-20)), _btn(Icons.add, () => _mudar(20))])),
              // Canto superior direito: quadrado (voltar ao app) e X (fechar).
              Positioned(top: 0, right: 0, child: Row(children: [_btn(Icons.crop_square, _voltar), _btn(Icons.close, _fechar)])),
            ],
          ),
        ),
      ),
    );
  }
}
