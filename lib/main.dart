import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:sqflite/sqflite.dart' show databaseFactory;
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart' show databaseFactoryFfiWeb;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'services/vektor_service.dart';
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

  VektorController(this.service);

  List get messages => service.messages;
  get currentSession => service.currentSession;
  get model => service.localModel;
  String get modeId => service.currentModeId;
  EngineMode get engineMode => service.engineMode;
  bool get isThinking => service.isThinking;
  List<ThinkStep> get thinkingSteps => service.thinkingSteps;

  Future<void> send(String text) async {
    notifyListeners(); // show thinking immediately
    try {
      await service.send(text);
    } finally {
      notifyListeners();
    }
  }

  void cancel() {
    service.cancel();
    notifyListeners();
  }

  Future<void> setMode(String id) async {
    await service.setMode(id);
    notifyListeners();
  }

  Future<void> setEngineMode(EngineMode m) async {
    await service.setEngineMode(m);
    notifyListeners();
  }

  Future<void> newChat({String? mode}) async {
    await service.newChat(mode: mode);
    notifyListeners();
  }

  Future<void> switchSession(s) async {
    await service.switchSession(s);
    notifyListeners();
  }

  Future<void> deleteSession(String id) async {
    await service.deleteSession(id);
    notifyListeners();
  }

  Future<void> feedbackOnLast({required bool positive}) async {
    await service.feedbackOnLast(positive: positive);
    notifyListeners();
  }

  Future listSessions() => service.listSessions();
  Future createExportZip() => service.createExportZip();
  Future shareZip(file) => service.shareZip(file);
}
