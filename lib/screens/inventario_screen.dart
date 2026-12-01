import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/formato.dart';
import '../core/inventario_repository.dart';
import '../models/inventario_item.dart';

/// Pantalla **Inventario** (read-only).
///
/// Lista el espejo de Almacén con búsqueda, filtro de alertas, pull-to-refresh
/// y estado de sincronización. **No** escribe stock ni reserva: solo lee.
class InventarioScreen extends StatefulWidget {
  /// Crea la pantalla; [repository] inyectable para tests.
  const InventarioScreen({super.key, this.repository});

  /// Repositorio read-only; si es `null` se toma de [AppState].
  final InventarioRepository? repository;

  @override
  State<InventarioScreen> createState() => _InventarioScreenState();
}

class _InventarioScreenState extends State<InventarioScreen> {
  late final InventarioRepository _repo;
  final TextEditingController _busqueda = TextEditingController();
  bool _soloAlertas = false;
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? context.read<AppState>().inventario;
    _cargar();
  }

  @override
  void dispose() {
    _busqueda.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() => _cargando = true);
    await _repo.load();
    if (!mounted) return;
    setState(() => _cargando = false);
  }

  List<InventarioItem> get _visibles {
    final items = _repo.buscar(_busqueda.text);
    if (!_soloAlertas) return items;
    return items.where((item) => item.bajoMinimo).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final visibles = _visibles;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Inventario'),
        actions: [
          IconButton(
            key: const Key('inventario-refrescar'),
            tooltip: 'Sincronizar',
            icon: const Icon(Icons.refresh),
            onPressed: _cargando ? null : _cargar,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: TextField(
              key: const Key('inventario-busqueda'),
              controller: _busqueda,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Buscar por SKU o nombre',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                FilterChip(
                  key: const Key('inventario-filtro-alertas'),
                  label: const Text('Solo alertas'),
                  selected: _soloAlertas,
                  onSelected: (value) => setState(() => _soloAlertas = value),
                ),
                const SizedBox(width: 12),
                Expanded(child: _EstadoSync(repo: _repo)),
              ],
            ),
          ),
          if (_repo.lastError != null)
            Container(
              width: double.infinity,
              color: Colors.orange.shade100,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                'Sin conexión: ${_repo.lastError}. Mostrando datos en caché.',
                style: const TextStyle(color: Colors.black87),
              ),
            ),
          Expanded(
            child: _cargando && _repo.items.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _cargar,
                    child: visibles.isEmpty
                        ? ListView(
                            children: const [
                              SizedBox(height: 120),
                              Center(child: Text('Sin inventario que mostrar')),
                            ],
                          )
                        : ListView.separated(
                            itemCount: visibles.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final item = visibles[index];
                              return _ItemInventario(item: item);
                            },
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _ItemInventario extends StatelessWidget {
  const _ItemInventario({required this.item});

  final InventarioItem item;

  @override
  Widget build(BuildContext context) {
    final titulo = item.nombre.isEmpty ? item.sku : item.nombre;
    final detalle =
        'SKU ${item.sku} · ${item.unidad}\n'
        'Disponible ${formatearMilesimas(item.disponibleMilli)} · '
        'Reservado ${formatearMilesimas(item.reservadoMilli)} · '
        'Mín ${formatearMilesimas(item.minStockMilli)} · '
        'Stock ${formatearMilesimas(item.stockMilli)}';

    return ListTile(
      key: ValueKey(
        'inventario-${item.productId.isEmpty ? item.sku : item.productId}',
      ),
      leading: Icon(
        item.bajoMinimo
            ? Icons.warning_amber_rounded
            : Icons.inventory_2_outlined,
        color: item.bajoMinimo ? Colors.orange : null,
      ),
      title: Text(titulo),
      subtitle: Text(detalle),
      isThreeLine: true,
      trailing: item.bajoMinimo
          ? const Text(
              'Bajo mínimo',
              style: TextStyle(color: Colors.orange, fontSize: 12),
            )
          : null,
    );
  }
}

class _EstadoSync extends StatelessWidget {
  const _EstadoSync({required this.repo});

  final InventarioRepository repo;

  @override
  Widget build(BuildContext context) {
    final syncEn = repo.syncEn;
    final texto = syncEn == null
        ? 'Sin sincronizar'
        : 'Sincronizado ${_hora(syncEn)}';
    return Text(
      texto,
      key: const Key('inventario-estado-sync'),
      textAlign: TextAlign.end,
      style: Theme.of(context).textTheme.bodySmall,
    );
  }

  static String _hora(DateTime fecha) {
    final utc = fecha.toUtc();
    String dos(int v) => v.toString().padLeft(2, '0');
    return '${dos(utc.hour)}:${dos(utc.minute)}:${dos(utc.second)} UTC';
  }
}
