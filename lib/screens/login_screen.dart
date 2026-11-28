import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../main.dart';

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
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Text('Mister', style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold)),
              const SizedBox(height: 24),
              TextField(controller: url, decoration: const InputDecoration(labelText: 'Servidor')),
              TextField(controller: user, decoration: const InputDecoration(labelText: 'Usuario')),
              TextField(controller: pass, obscureText: true, decoration: const InputDecoration(labelText: 'Clave')),
              const SizedBox(height: 16),
              if (err != null) Text(err!, style: const TextStyle(color: Colors.red)),
              FilledButton(
                onPressed: loading
                    ? null
                    : () async {
                        setState(() { loading = true; err = null; });
                        final ok = await context.read<AppState>().login(url.text, user.text, pass.text);
                        if (!ok) setState(() => err = 'Login fallido');
                        setState(() => loading = false);
                      },
                child: const Text('Entrar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
