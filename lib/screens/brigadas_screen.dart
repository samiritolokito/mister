import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/api_service.dart';
import '../core/app_state.dart';
import '../core/brigada_repository.dart';
import '../models/brigada.dart';

/// Pantalla **Brigadas**: lista, detalle, CRUD local y sync con Almacén.
///
/// El store es propio de Mister: crear/editar/desactivar **no** escribe en
/// Almacén; el sync es solo lectura (`GET /api/brigades`).
class BrigadasScreen extends StatefulWidget {
  /// Crea la pantalla; [repository] inyectable para tests.
  const BrigadasScreen({super.key, this.repository});

  /// Repositorio local; si es `null` se toma de [AppState].
  final BrigadaRepository? repository;

  @override
  State<BrigadasScreen> createState() => _BrigadasScreenState();
}

class _BrigadasScreenState extends State<BrigadasScreen> {
  late final BrigadaRepository _repo;
  final TextEditingController _busqueda = TextEditingController();
  bool _sincronizando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? context.read<AppState>().brigadas;
  }

  @override
  void dispose() {
    _busqueda.dispose();
    super.dispose();
  }

  Future<void> _sincronizar() async {
    setState(() {
      _sincronizando = true;
      _error = null;
    });
    try {
      await _repo.sync();
    } on ApiException catch (e) {
      _error = e.message;
    } finally {
      if (mounted) setState(() => _sincronizando = false);
    }
  }

  Future<void> _abrirFormulario({Brigada? brigada}) async {
    final resultado = await showDialog<Brigada>(
      context: context,
      builder: (_) => _FormularioBrigada(brigada: brigada),
    );

    if (resultado == null || !mounted) return;
    if (brigada == null) {
      _repo.add(resultado);
    } else {
      _repo.update(resultado);
    }
    setState(() {});
  }

  Future<void> _verDetalle(Brigada brigada) async {
    final accion = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(brigada.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _fila('Responsable', brigada.supervisorName),
            _fila('Contacto', brigada.phone),
            _fila('Notas', brigada.notes),
            _fila('Origen', brigada.origen),
            _fila('Id en Almacén', brigada.almacenId),
            _fila('Estado', brigada.isActive ? 'Activa' : 'Inactiva'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('editar'),
            child: const Text('Editar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('alternar'),
            child: Text(brigada.isActive ? 'Desactivar' : 'Activar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (accion == 'editar') {
      await _abrirFormulario(brigada: brigada);
    } else if (accion == 'alternar') {
      _repo.update(brigada.copyWith(isActive: !brigada.isActive));
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final visibles = _repo.buscar(_busqueda.text);
    final error = _error ?? _repo.lastError?.message;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Brigadas'),
        actions: [
          IconButton(
            key: const Key('brigadas-sincronizar'),
            tooltip: 'Sincronizar con Almacén',
            icon: _sincronizando
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync),
            onPressed: _sincronizando ? null : _sincronizar,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        key: const Key('brigadas-nueva'),
        tooltip: 'Nueva brigada',
        onPressed: () => _abrirFormulario(),
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: TextField(
              key: const Key('brigadas-busqueda'),
              controller: _busqueda,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Buscar brigada',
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
                Expanded(
                  child: Text(
                    _estadoSync(_repo.syncEn),
                    key: const Key('brigadas-estado-sync'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                Text(
                  '${_repo.items.length} en total',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          if (error != null)
            Container(
              width: double.infinity,
              color: Colors.orange.shade100,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                'Sin conexión: $error. Mostrando datos locales.',
                style: const TextStyle(color: Colors.black87),
              ),
            ),
          Expanded(
            child: visibles.isEmpty
                ? ListView(
                    children: const [
                      SizedBox(height: 120),
                      Center(child: Text('Sin brigadas que mostrar')),
                    ],
                  )
                : ListView.separated(
                    itemCount: visibles.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final brigada = visibles[index];
                      return _ItemBrigada(
                        brigada: brigada,
                        onTap: () => _verDetalle(brigada),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  static String _estadoSync(DateTime? syncEn) {
    if (syncEn == null) return 'Sin sincronizar';
    final utc = syncEn.toUtc();
    String dos(int v) => v.toString().padLeft(2, '0');
    return 'Sincronizado ${dos(utc.hour)}:${dos(utc.minute)}:${dos(utc.second)} UTC';
  }

  static Widget _fila(String etiqueta, String? valor) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text('$etiqueta: ${valor == null || valor.isEmpty ? '—' : valor}'),
  );
}

/// Formulario de alta/edición de brigada (diálogo con estado propio).
class _FormularioBrigada extends StatefulWidget {
  const _FormularioBrigada({this.brigada});

  final Brigada? brigada;

  @override
  State<_FormularioBrigada> createState() => _FormularioBrigadaState();
}

class _FormularioBrigadaState extends State<_FormularioBrigada> {
  late final TextEditingController _nombre = TextEditingController(
    text: widget.brigada?.name ?? '',
  );
  late final TextEditingController _responsable = TextEditingController(
    text: widget.brigada?.supervisorName ?? '',
  );
  late final TextEditingController _contacto = TextEditingController(
    text: widget.brigada?.phone ?? '',
  );
  late final TextEditingController _notas = TextEditingController(
    text: widget.brigada?.notes ?? '',
  );

  String? _error;

  @override
  void dispose() {
    _nombre.dispose();
    _responsable.dispose();
    _contacto.dispose();
    _notas.dispose();
    super.dispose();
  }

  void _guardar() {
    final name = _nombre.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'El nombre es obligatorio');
      return;
    }

    final actual = widget.brigada;
    final Brigada resultado;
    if (actual == null) {
      resultado = Brigada(
        id: 'local-${DateTime.now().microsecondsSinceEpoch}',
        name: name,
        supervisorName: _nulo(_responsable.text),
        phone: _nulo(_contacto.text),
        notes: _notas.text.trim(),
        createdAt: DateTime.now().toUtc(),
      );
    } else {
      resultado = actual.copyWith(
        name: name,
        supervisorName: _nulo(_responsable.text),
        phone: _nulo(_contacto.text),
        notes: _notas.text.trim(),
      );
    }

    Navigator.of(context).pop(resultado);
  }

  static String? _nulo(String texto) {
    final t = texto.trim();
    return t.isEmpty ? null : t;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.brigada == null ? 'Nueva brigada' : 'Editar brigada'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('brigada-nombre'),
              controller: _nombre,
              decoration: const InputDecoration(
                labelText: 'Nombre *',
                isDense: true,
              ),
            ),
            TextField(
              key: const Key('brigada-responsable'),
              controller: _responsable,
              decoration: const InputDecoration(
                labelText: 'Responsable',
                isDense: true,
              ),
            ),
            TextField(
              key: const Key('brigada-contacto'),
              controller: _contacto,
              decoration: const InputDecoration(
                labelText: 'Contacto',
                isDense: true,
              ),
            ),
            TextField(
              key: const Key('brigada-notas'),
              controller: _notas,
              decoration: const InputDecoration(
                labelText: 'Notas',
                isDense: true,
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: const TextStyle(color: Colors.red)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('brigada-guardar'),
          onPressed: _guardar,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}

class _ItemBrigada extends StatelessWidget {
  const _ItemBrigada({required this.brigada, required this.onTap});

  final Brigada brigada;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final contacto = brigada.supervisorName ?? brigada.phone;
    final subtitulo = [
      if (contacto != null && contacto.isNotEmpty) contacto,
      brigada.esDeAlmacen ? 'Almacén' : 'Mister',
      if (!brigada.isActive) 'Inactiva',
    ].join(' · ');

    return ListTile(
      key: ValueKey('brigada-${brigada.id}'),
      leading: Icon(
        brigada.isActive ? Icons.groups_outlined : Icons.group_off_outlined,
        color: brigada.isActive ? null : Colors.grey,
      ),
      title: Text(brigada.name),
      subtitle: Text(subtitulo),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}
