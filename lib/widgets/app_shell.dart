import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../screens/brigadas_screen.dart';
import '../screens/cuenta_screen.dart';
import '../screens/dashboard_screen.dart';
import '../screens/inventario_screen.dart';
import '../screens/ordenes_screen.dart';

/// Contenedor responsive de la app autenticada.
///
/// - Pantallas angostas: [NavigationBar] inferior (móvil).
/// - Pantallas anchas (≥ 900 px): [NavigationRail] lateral (escritorio).
///
/// Mantiene el estado de cada sección con [IndexedStack].
class AppShell extends StatefulWidget {
  /// Crea el shell.
  const AppShell({super.key});

  /// Ancho a partir del cual se usa [NavigationRail].
  static const double anchoRail = 900;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _indice = 0;

  static const List<Widget> _paginas = <Widget>[
    DashboardScreen(),
    InventarioScreen(),
    OrdenesScreen(),
    BrigadasScreen(),
    CuentaScreen(),
  ];

  /// Icono con un contador de envíos offline pendientes (PL.2).
  Widget _iconoPendientes(IconData icono, int pendientes) => Badge(
    isLabelVisible: pendientes > 0,
    label: Text('$pendientes'),
    child: Icon(icono),
  );

  List<NavigationDestination> _destinosBarra(int pendientes) =>
      <NavigationDestination>[
        const NavigationDestination(
          icon: Icon(Icons.dashboard_outlined),
          selectedIcon: Icon(Icons.dashboard),
          label: 'Panel',
        ),
        const NavigationDestination(
          icon: Icon(Icons.inventory_2_outlined),
          selectedIcon: Icon(Icons.inventory_2),
          label: 'Inventario',
        ),
        NavigationDestination(
          icon: _iconoPendientes(Icons.assignment_outlined, pendientes),
          selectedIcon: _iconoPendientes(Icons.assignment, pendientes),
          label: 'OT',
        ),
        const NavigationDestination(
          icon: Icon(Icons.groups_outlined),
          selectedIcon: Icon(Icons.groups),
          label: 'Brigadas',
        ),
        const NavigationDestination(
          icon: Icon(Icons.person_outline),
          selectedIcon: Icon(Icons.person),
          label: 'Cuenta',
        ),
      ];

  List<NavigationRailDestination> _destinosRail(int pendientes) =>
      <NavigationRailDestination>[
        const NavigationRailDestination(
          icon: Icon(Icons.dashboard_outlined),
          selectedIcon: Icon(Icons.dashboard),
          label: Text('Panel'),
        ),
        const NavigationRailDestination(
          icon: Icon(Icons.inventory_2_outlined),
          selectedIcon: Icon(Icons.inventory_2),
          label: Text('Inventario'),
        ),
        NavigationRailDestination(
          icon: _iconoPendientes(Icons.assignment_outlined, pendientes),
          selectedIcon: _iconoPendientes(Icons.assignment, pendientes),
          label: const Text('OT'),
        ),
        const NavigationRailDestination(
          icon: Icon(Icons.groups_outlined),
          selectedIcon: Icon(Icons.groups),
          label: Text('Brigadas'),
        ),
        const NavigationRailDestination(
          icon: Icon(Icons.person_outline),
          selectedIcon: Icon(Icons.person),
          label: Text('Cuenta'),
        ),
      ];

  void _seleccionar(int indice) => setState(() => _indice = indice);

  @override
  Widget build(BuildContext context) {
    final outbox = context.read<AppState>().outbox;
    return ListenableBuilder(
      listenable: outbox,
      builder: (context, _) {
        final pendientes = outbox.pendientes;
        return LayoutBuilder(
          builder: (context, constraints) {
            final cuerpo = IndexedStack(index: _indice, children: _paginas);

            if (constraints.maxWidth < AppShell.anchoRail) {
              return Scaffold(
                body: cuerpo,
                bottomNavigationBar: NavigationBar(
                  selectedIndex: _indice,
                  onDestinationSelected: _seleccionar,
                  destinations: _destinosBarra(pendientes),
                ),
              );
            }

            return Scaffold(
              body: Row(
                children: [
                  NavigationRail(
                    selectedIndex: _indice,
                    onDestinationSelected: _seleccionar,
                    labelType: NavigationRailLabelType.all,
                    leading: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Icon(Icons.local_shipping_outlined, size: 28),
                    ),
                    destinations: _destinosRail(pendientes),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: cuerpo),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
