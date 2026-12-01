import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final url = TextEditingController(text: 'http://192.168.1.10:8787');
  final user = TextEditingController();
  final pass = TextEditingController();
  bool loading = false;
  String? err;

  @override
  void dispose() {
    url.dispose();
    user.dispose();
    pass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Mister',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'El tercero entre la brigada y Almacén',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 24),
                TextField(
                  key: const Key('login-servidor'),
                  controller: url,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(labelText: 'Servidor'),
                ),
                TextField(
                  key: const Key('login-usuario'),
                  controller: user,
                  decoration: const InputDecoration(labelText: 'Usuario'),
                ),
                TextField(
                  key: const Key('login-clave'),
                  controller: pass,
                  obscureText: true,
                  onSubmitted: (_) => _entrar(),
                  decoration: const InputDecoration(labelText: 'Clave'),
                ),
                const SizedBox(height: 16),
                if (err != null)
                  Text(
                    err!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.red),
                  ),
                FilledButton(
                  key: const Key('login-entrar'),
                  onPressed: loading ? null : _entrar,
                  child: loading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Entrar'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _entrar() async {
    if (loading) return;
    setState(() {
      loading = true;
      err = null;
    });
    final state = context.read<AppState>();
    final ok = await state.login(url.text, user.text, pass.text);
    if (!mounted) return;
    setState(() {
      loading = false;
      err = ok ? null : (state.lastError ?? 'Login fallido');
    });
  }
}
