import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';

/// Pantalla **Cuenta**: sesión actual, servidor y cierre de sesión.
class CuentaScreen extends StatelessWidget {
  /// Crea la pantalla.
  const CuentaScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final estado = context.watch<AppState>();
    final usuario =
        estado.user?['username'] ??
        estado.user?['name'] ??
        estado.user?['id'] ??
        'Usuario';

    return Scaffold(
      appBar: AppBar(title: const Text('Cuenta')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            leading: const Icon(Icons.person_outline),
            title: Text(usuario.toString()),
            subtitle: Text('Rol: ${estado.role ?? 'sin rol'}'),
          ),
          ListTile(
            leading: const Icon(Icons.dns_outlined),
            title: const Text('Servidor'),
            subtitle: Text(estado.api.baseUrl ?? '—'),
          ),
          ListTile(
            leading: const Icon(Icons.verified_user_outlined),
            title: const Text('Sesión'),
            subtitle: Text(estado.authed ? 'Activa' : 'Cerrada'),
          ),
          const Divider(height: 32),
          const Text(
            'Mister es el tercero entre la brigada y Almacén. '
            'El inventario es de solo lectura y el cierre es inmutable.',
            style: TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            key: const Key('cuenta-logout'),
            onPressed: () => context.read<AppState>().logout(),
            icon: const Icon(Icons.logout),
            label: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );
  }
}
