// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:sqflite/sqflite.dart' show databaseFactory;
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart' show databaseFactoryFfiWeb;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart' show XFile;
import 'core/local_model.dart';
import 'core/memory.dart';
import 'services/vektor_service.dart';
import 'services/voice_service.dart';
import 'ui/screens/chat_screen.dart';
import 'ui/theme/vektor_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    databaseFactory = databaseFactoryFfiWeb;
  }
  if (!kIsWeb) {
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: VektorColors.bg,
    ));
  }
  runApp(const VektorApp());
}

class VektorApp extends StatelessWidget {
  const VektorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Vektor',
      debugShowCheckedModeBanner: false,
      theme: buildVektorTheme(),
      home: const _Bootstrap(),
    );
  }
}

class _Bootstrap extends StatefulWidget {
  const _Bootstrap();

  @override
  State<_Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<_Bootstrap> {
  VektorService? _svc;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final s = VektorService();
      await s.init();
      if (mounted) setState(() => _svc = s);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Scaffold(
        backgroundColor: VektorColors.bg,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Ошибка запуска:\n$_error',
              style: const TextStyle(color: VektorColors.error),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    if (_svc == null) {
      return const Scaffold(
        backgroundColor: VektorColors.bg,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Vektor',
                style: TextStyle(
                  fontSize: 28,
                  fontFamily: 'serif',
                  fontWeight: FontWeight.w600,
                  color: VektorColors.text,
                ),
              ),
              SizedBox(height: 16),
              SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: VektorColors.accent,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return ChangeNotifierProvider(
      create: (_) => VektorController(_svc!),
      child: const ChatScreen(),
    );
  }
}

class VektorController extends ChangeNotifier {
  final VektorService service;
  bool _disposed = false;

  VektorController(this.service) {
    service.onUpdate = _safeNotify;
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    service.onUpdate = null;
    super.dispose();
  }

  List<ChatMessage> get messages => service.messages;
  ChatSession? get currentSession => service.currentSession;
  LocalVektorModel get model => service.localModel;
  String get modeId => service.currentModeId;
  EngineMode get engineMode => service.engineMode;
  bool get isThinking => service.isThinking;
  List<ThinkStep> get thinkingSteps => service.thinkingSteps;

  bool get webSearchOn => service.webSearchOn;
  VoiceService get voice => service.voice;

  void toggleWebSearch() {
    service.webSearchOn = !service.webSearchOn;
    _safeNotify();
  }

  Future<ChatMessage> sendRaw(String text, {List<String> images = const [], String? modeOverride}) async {
    try {
      return await service.send(
        text,
        imagesB64: images,
        webSearch: service.webSearchOn,
        modeOverride: modeOverride,
      );
    } finally {
      _safeNotify();
    }
  }

  Future<void> send(String text, {List<String> images = const []}) async {
    try {
      await service.send(text, imagesB64: images, webSearch: service.webSearchOn);
    } finally {
      _safeNotify();
    }
  }

  void cancel() {
    service.cancel();
    _safeNotify();
  }

  Future<void> setMode(String id) async {
    await service.setMode(id);
    _safeNotify();
  }

  Future<void> setEngineMode(EngineMode m) async {
    await service.setEngineMode(m);
    _safeNotify();
  }

  Future<void> newChat({String? mode}) async {
    await service.newChat(mode: mode);
    _safeNotify();
  }

  Future<void> switchSession(ChatSession s) async {
    await service.switchSession(s);
    _safeNotify();
  }

  Future<void> deleteSession(String id) async {
    await service.deleteSession(id);
    _safeNotify();
  }

  Future<void> feedbackOnLast({required bool positive}) async {
    await service.feedbackOnLast(positive: positive);
    _safeNotify();
  }

  Future<void> addLocalMessage(ChatMessage message) => service.addLocalMessage(message);

  Future<List<ChatSession>> listSessions() => service.listSessions();
  Future<XFile> createExportZip() => service.createExportZip();
  Future<void> shareZip(XFile file) => service.shareZip(file);
}
