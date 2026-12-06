import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/api_service.dart';
import '../core/app_state.dart';
import '../core/formato.dart';
import '../core/inventario_repository.dart';
import '../core/ot_api.dart';
import '../core/outbox.dart';
import '../core/outbox_sync.dart';
import '../models/orden_trabajo.dart';
import '../models/solicitud_material.dart';
import 'orden_detalle_screen.dart';
import 'solicitud_screen.dart';

/// Pantalla **Órdenes de trabajo**: lista, alta desde solicitud y acceso al
/// detalle para asignar, recibir, cerrar y ver el historial.
///
/// No crea ni modifica inventario: la conciliación es read-only.
class OrdenesScreen extends StatefulWidget {
  /// Crea la pantalla; dependencias inyectables para tests.
  const OrdenesScreen({
    super.key,
    this.api,
    this.inventario,
    this.brigadasConocidas,
    this.outbox,
  });

  /// Cliente de OT; si es `null` se toma de [AppState].
  final OtApi? api;

  /// Inventario read-only; si es `null` se toma de [AppState].
  final InventarioRepository? inventario;

  /// Ids de brigadas conocidas para avisar en la solicitud.
  final Set<String>? brigadasConocidas;

  /// Cola offline; si es `null` se toma de [AppState].
  final OutboxSync? outbox;

  @override
  State<OrdenesScreen> createState() => _OrdenesScreenState();
}

class _OrdenesScreenState extends State<OrdenesScreen> {
  late final OtApi _api;
  late final InventarioRepository _inventario;
  OutboxSync? _outbox;
  AppState? _estado;
  List<OrdenTrabajo> _ordenes = const <OrdenTrabajo>[];
  bool _cargando = true;
  bool _creando = false;
  bool _reintentando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.api == null || widget.inventario == null) {
      _estado = context.read<AppState>();
    }
    _api = widget.api ?? OtApi(_estado!.api);
    _inventario = widget.inventario ?? _estado!.inventario;
    _outbox = widget.outbox ?? _estado?.outbox;
    _outbox?.addListener(_alCambiarCola);
    _cargar();
  }

  @override
  void dispose() {
    _outbox?.removeListener(_alCambiarCola);
    super.dispose();
  }

  void _alCambiarCola() {
    if (mounted) setState(() {});
  }

  Future<void> _cargar({bool reintentarCola = false}) async {
    setState(() {
      _cargando = _ordenes.isEmpty;
      _error = null;
    });
    if (reintentarCola && (_outbox?.pendientes ?? 0) > 0) {
      await _reintentarPendientes(silencioso: true);
    }
    try {
      final ordenes = await _api.listar();
      if (!mounted) return;
      setState(() => _ordenes = ordenes);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = _mensajeError(e));
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _reintentarPendientes({bool silencioso = false}) async {
    final outbox = _outbox;
    if (outbox == null || _reintentando) return;
    setState(() => _reintentando = true);
    try {
      await outbox.cargar();
      final resultado = await outbox.flush();
      if (!mounted) return;
      if (!silencioso || resultado.enviadas > 0 || resultado.huboFallo) {
        if (resultado.completo) {
          _mostrar(
            resultado.enviadas == 1
                ? 'Envío pendiente completado.'
                : '${resultado.enviadas} envíos pendientes completados.',
          );
        } else {
          _mostrar(
            'No se pudo enviar: quedan ${resultado.pendientes} pendientes. '
            'Se conservaron para reintentar.',
            error: true,
          );
        }
      }
      if (resultado.enviadas > 0) {
        await _cargar();
      }
    } catch (e) {
      if (mounted && !silencioso) _mostrar(_mensajeError(e), error: true);
    } finally {
      if (mounted) setState(() => _reintentando = false);
    }
  }

  Future<void> _abrirDetalle(OrdenTrabajo orden) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OrdenDetalleScreen(
          api: _api,
          inventario: _inventario,
          ordenId: orden.id,
          outbox: _outbox,
        ),
      ),
    );
    if (mounted) await _cargar();
  }

  Future<void> _nuevaSolicitud() async {
    final conocidas =
        widget.brigadasConocidas ??
        _estado?.brigadas.items.map((brigada) => brigada.id).toSet();
    SolicitudMaterial? enviada;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SolicitudScreen(
          enviar: (solicitud) async {
            await _api.enviarSolicitud(solicitud);
            enviada = solicitud;
          },
          encolar: _outbox?.encolarSolicitud,
          brigadasConocidas: conocidas,
        ),
      ),
    );
    if (enviada != null && mounted) {
      await _crearDesdeSolicitud(idInicial: enviada!.id);
    }
  }

  Future<void> _crearDesdeSolicitud({String? idInicial}) async {
    final id = await showDialog<String>(
      context: context,
      builder: (_) => _DialogoSolicitudId(idInicial: idInicial),
    );
    if (id == null || !mounted) return;
    setState(() => _creando = true);
    try {
      final solicitud = await _api.obtenerSolicitud(id);
      await _inventario.load();
      final orden = await _api.crearDesdeSolicitud(
        solicitud,
        _inventario.items,
      );
      if (!mounted) return;
      _mostrar('OT ${orden.folio} creada desde la solicitud $id.');
      await _cargar();
    } catch (e) {
      if (mounted) _mostrar(_mensajeError(e), error: true);
    } finally {
      if (mounted) setState(() => _creando = false);
    }
  }

  void _mostrar(String texto, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(texto),
        backgroundColor: error ? Colors.red.shade700 : null,
      ),
    );
  }

  static String _mensajeError(Object error) {
    if (error is ApiException) return error.message;
    if (error is StateError) return error.message;
    if (error is ArgumentError) return '${error.message}';
    if (error is FormatException) return error.message;
    return 'No se pudieron cargar las órdenes de trabajo.';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Órdenes de trabajo'),
        actions: <Widget>[
          IconButton(
            key: const Key('ordenes-crear-ot'),
            tooltip: 'Crear OT desde solicitud',
            onPressed: _creando ? null : () => _crearDesdeSolicitud(),
            icon: _creando
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.playlist_add),
          ),
          IconButton(
            key: const Key('ordenes-actualizar'),
            tooltip: 'Actualizar',
            onPressed: _cargando ? null : _cargar,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('ordenes-nueva-solicitud'),
        onPressed: _nuevaSolicitud,
        icon: const Icon(Icons.receipt_long_outlined),
        label: const Text('Nueva solicitud'),
      ),
      body: _cuerpo(),
    );
  }

  Widget _cuerpo() {
    final pendientes = _outbox?.pendientes ?? 0;
    return Column(
      children: <Widget>[
        if (pendientes > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: _bannerCola(pendientes),
          ),
        Expanded(child: _contenido()),
      ],
    );
  }

  Widget _bannerCola(int pendientes) {
    final errores = <String>[
      for (final entrada in _outbox?.entradas ?? const <OutboxEntry>[])
        if ((entrada.ultimoError ?? '').isNotEmpty) entrada.ultimoError!,
    ];
    return Card(
      key: const Key('ordenes-pendientes'),
      color: Colors.amber.shade100,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              pendientes == 1
                  ? '1 envío pendiente por falta de conexión.'
                  : '$pendientes envíos pendientes por falta de conexión.',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (errores.isNotEmpty)
              Text(
                'Último error: ${errores.last}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            Row(
              children: <Widget>[
                TextButton.icon(
                  key: const Key('ordenes-reintentar'),
                  onPressed: _reintentando
                      ? null
                      : () => _reintentarPendientes(),
                  icon: const Icon(Icons.sync),
                  label: const Text('Reintentar ahora'),
                ),
                if (_reintentando)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _contenido() {
    if (_cargando && _ordenes.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _ordenes.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: <Widget>[
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          Center(
            child: FilledButton(
              onPressed: _cargar,
              child: const Text('Reintentar'),
            ),
          ),
        ],
      );
    }
    if (_ordenes.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => _cargar(reintentarCola: true),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: <Widget>[
            const SizedBox(height: 80),
            const Icon(Icons.assignment_outlined, size: 56),
            const SizedBox(height: 12),
            Text(
              'No hay órdenes de trabajo.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text(
              'Crea una OT desde una solicitud o importa una desde Almacén.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _cargar(reintentarCola: true),
      child: ListView.separated(
        padding: const EdgeInsets.only(bottom: 96),
        itemCount: _ordenes.length + 1,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Text(
                '${_ordenes.length} OT · '
                '${_ordenes.where((o) => !o.estado.esFinal).length} abiertas',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            );
          }
          final orden = _ordenes[index - 1];
          return _ItemOrden(orden: orden, onTap: () => _abrirDetalle(orden));
        },
      ),
    );
  }
}

class _ItemOrden extends StatelessWidget {
  const _ItemOrden({required this.orden, required this.onTap});

  final OrdenTrabajo orden;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pendiente = orden.items.fold<int>(
      0,
      (total, item) => total + item.pendienteRecibirMilli,
    );
    final icono = orden.estado.esFinal
        ? Icons.lock_outline
        : Icons.assignment_outlined;
    return ListTile(
      key: ValueKey('orden-${orden.id}'),
      leading: Icon(icono),
      title: Text(orden.folio),
      subtitle: Text(
        'Brigada ${orden.brigadaId} · ${_etiquetaEstado(orden.estado)}\n'
        '${orden.items.length} material(es) · '
        '${formatearMilesimas(pendiente)} por recibir',
      ),
      isThreeLine: true,
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

/// Etiqueta en español del estado de una OT.
String _etiquetaEstado(EstadoOrden estado) => switch (estado) {
  EstadoOrden.solicitudRecibida => 'Solicitud recibida',
  EstadoOrden.conciliada => 'Conciliada',
  EstadoOrden.ordenCreada => 'Orden creada',
  EstadoOrden.asignacionEnviada => 'Asignación enviada',
  EstadoOrden.asignacionRecibida => 'Asignación recibida',
  EstadoOrden.recibida => 'Recibida',
  EstadoOrden.cerrada => 'Cerrada',
  EstadoOrden.parcial => 'Cierre parcial',
};

class _DialogoSolicitudId extends StatefulWidget {
  const _DialogoSolicitudId({this.idInicial});

  final String? idInicial;

  @override
  State<_DialogoSolicitudId> createState() => _DialogoSolicitudIdState();
}

class _DialogoSolicitudIdState extends State<_DialogoSolicitudId> {
  late final TextEditingController _id = TextEditingController(
    text: widget.idInicial ?? '',
  );
  String? _error;

  @override
  void dispose() {
    _id.dispose();
    super.dispose();
  }

  void _confirmar() {
    final id = _id.text.trim();
    if (id.isEmpty) {
      setState(() => _error = 'Indica el id de la solicitud.');
      return;
    }
    Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Crear OT desde solicitud'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Text(
            'Se conciliará contra el inventario read-only y se reservará lo '
            'disponible; el resto quedará pendiente.',
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('ot-solicitud-id'),
            controller: _id,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Id de la solicitud',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onSubmitted: (_) => _confirmar(),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('ot-solicitud-confirmar'),
          onPressed: _confirmar,
          child: const Text('Crear OT'),
        ),
      ],
    );
  }
}
