import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'core/api_service.dart';
import 'screens/login_screen.dart';
import 'screens/dashboard_screen.dart';

void main() {
  runApp(const MisterApp());
}

class MisterApp extends StatelessWidget {
  const MisterApp({super.key});
  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => AppState(),
      child: MaterialApp(
        title: 'Mister',
        theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.indigo),
        home: const Root(),
      ),
    );
  }
}

class AppState extends ChangeNotifier {
  final api = ApiService();
  bool ready = false;
  bool authed = false;
  Future<void> init() async {
    await api.load();
    authed = api.token != null;
    ready = true;
    notifyListeners();
  }

  Future<bool> login(String url, String user, String pass) async {
    api.baseUrl = url;
    final r = await api.post('/api/auth/login', {
      'username': user,
      'password': pass,
      'deviceName': 'Mister mobile',
    });
    if (r.statusCode != 200) return false;
    final d = jsonDecode(r.body);
    api.token = d['token'];
    await api.save();
    authed = true;
    notifyListeners();
    return true;
  }

  Future<void> logout() async {
    await api.clear();
    authed = false;
    notifyListeners();
  }
}

class Root extends StatefulWidget {
  const Root({super.key});
  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> {
  @override
  void initState() {
    super.initState();
    context.read<AppState>().init();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    if (!s.ready) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return s.authed ? const DashboardScreen() : const LoginScreen();
  }
}
