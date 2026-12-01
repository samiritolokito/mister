import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/api_service.dart';
import '../core/app_state.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  Map<String, dynamic>? data;
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final r = await context.read<AppState>().api.get('/api/dashboard');
      final decoded = jsonDecode(r.body);
      if (mounted) {
        setState(() {
          data = decoded is Map<String, dynamic>
              ? decoded
              : <String, dynamic>{};
          loading = false;
        });
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 401) {
        await context.read<AppState>().expire();
        return;
      }
      setState(() {
        error = e.message;
        loading = false;
      });
    } on FormatException {
      if (mounted) {
        setState(() {
          error = 'Respuesta no válida del servidor';
          loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mister - Dashboard'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => context.read<AppState>().logout(),
          ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (error != null)
                    Text(error!, style: const TextStyle(color: Colors.red)),
                  Text('OTs por estado: ${data?['workOrdersByStatus']}'),
                  Text('Despachos hoy: ${data?['dispatchesToday']}'),
                  Text(
                    'Alertas stock: ${(data?['stockAlerts'] as List?)?.length ?? 0}',
                  ),
                ],
              ),
            ),
    );
  }
}
