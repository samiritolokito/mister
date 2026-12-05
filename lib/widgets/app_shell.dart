import 'package:material_ui/material_ui.dart';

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

  static const List<NavigationDestination> _destinosBarra =
      <NavigationDestination>[
        NavigationDestination(
          icon: Icon(Icons.dashboard_outlined),
          selectedIcon: Icon(Icons.dashboard),
          label: 'Panel',
        ),
        NavigationDestination(
          icon: Icon(Icons.inventory_2_outlined),
          selectedIcon: Icon(Icons.inventory_2),
          label: 'Inventario',
        ),
        NavigationDestination(
          icon: Icon(Icons.assignment_outlined),
          selectedIcon: Icon(Icons.assignment),
          label: 'OT',
        ),
        NavigationDestination(
          icon: Icon(Icons.groups_outlined),
          selectedIcon: Icon(Icons.groups),
          label: 'Brigadas',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          selectedIcon: Icon(Icons.person),
          label: 'Cuenta',
        ),
      ];

  static const List<NavigationRailDestination> _destinosRail =
      <NavigationRailDestination>[
        NavigationRailDestination(
          icon: Icon(Icons.dashboard_outlined),
          selectedIcon: Icon(Icons.dashboard),
          label: Text('Panel'),
        ),
        NavigationRailDestination(
          icon: Icon(Icons.inventory_2_outlined),
          selectedIcon: Icon(Icons.inventory_2),
          label: Text('Inventario'),
        ),
        NavigationRailDestination(
          icon: Icon(Icons.assignment_outlined),
          selectedIcon: Icon(Icons.assignment),
          label: Text('OT'),
        ),
        NavigationRailDestination(
          icon: Icon(Icons.groups_outlined),
          selectedIcon: Icon(Icons.groups),
          label: Text('Brigadas'),
        ),
        NavigationRailDestination(
          icon: Icon(Icons.person_outline),
          selectedIcon: Icon(Icons.person),
          label: Text('Cuenta'),
        ),
      ];

  void _seleccionar(int indice) => setState(() => _indice = indice);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cuerpo = IndexedStack(index: _indice, children: _paginas);

        if (constraints.maxWidth < AppShell.anchoRail) {
          return Scaffold(
            body: cuerpo,
            bottomNavigationBar: NavigationBar(
              selectedIndex: _indice,
              onDestinationSelected: _seleccionar,
              destinations: _destinosBarra,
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
                destinations: _destinosRail,
              ),
              const VerticalDivider(width: 1),
              Expanded(child: cuerpo),
            ],
          ),
        );
      },
    );
  }
}
