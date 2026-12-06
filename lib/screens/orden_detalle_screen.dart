import 'package:material_ui/material_ui.dart';

import '../core/api_service.dart';
import '../core/formato.dart';
import '../core/inventario_repository.dart';
import '../core/ot_api.dart';
import '../core/outbox_sync.dart';
import '../models/orden_trabajo.dart';
import '../models/recepcion.dart';
import 'timeline_screen.dart';

/// Pantalla **detalle de una OT** con asignación, recepción, cierre e historial.
///
/// La conciliación usa el inventario **read-only** ([InventarioRepository]);
/// Mister no escribe stock. El backend valida cantidades y persiste el evento
/// de auditoría en la misma transacción.
class OrdenDetalleScreen extends StatefulWidget {
  /// Crea la pantalla para [ordenId].
  const OrdenDetalleScreen({
    super.key,
    required this.api,
    required this.inventario,
    required this.ordenId,
    this.cerradoPor = '',
    this.outbox,
  });

  /// Cliente de OT/recepción/cierre.
  final OtApi api;

  /// Inventario read-only para conciliar la asignación.
  final InventarioRepository inventario;

  /// OT a mostrar.
  final String ordenId;

  /// Nombre de quien cierra (vacío = lo decide el servidor).
  final String cerradoPor;

  /// Cola offline: si registrar la recepción falla por red, se guarda aquí.
  final OutboxSync? outbox;

  @override
  State<OrdenDetalleScreen> createState() => _OrdenDetalleScreenState();
}

class _OrdenDetalleScreenState extends State<OrdenDetalleScreen> {
  OrdenTrabajo? _orden;
  List<Recepcion> _recepciones = const <Recepcion>[];
  bool _cargando = true;
  bool _procesando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = _orden == null;
      _error = null;
    });
    try {
      final orden = await widget.api.obtener(widget.ordenId);
      final recepciones = await widget.api.recepciones(widget.ordenId);
      if (!mounted) return;
      setState(() {
        _orden = orden;
        _recepciones = recepciones;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = _mensajeError(e));
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _ejecutar(Future<void> Function() accion) async {
    if (_procesando) return;
    setState(() => _procesando = true);
    try {
      await accion();
    } catch (e) {
      if (mounted) _mostrar(_mensajeError(e), error: true);
    } finally {
      if (mounted) setState(() => _procesando = false);
    }
  }

  Future<void> _asignar() async {
    final orden = _orden;
    if (orden == null) return;
    await _ejecutar(() async {
      await widget.inventario.load();
      final resultado = await widget.api.asignar(
        orden: orden,
        inventario: widget.inventario.items,
      );
      if (!mounted) return;
      _mostrar(
        'Asignación ${resultado.asignacion.id}: '
        '${formatearMilesimas(resultado.totalAsignadoMilli)} asignadas, '
        '${formatearMilesimas(resultado.totalPendienteMilli)} pendientes.',
      );
      await _cargar();
    });
  }

  Future<void> _registrarRecepcion() async {
    final orden = _orden;
    if (orden == null) return;
    final capturada = await showDialog<_RecepcionCapturada>(
      context: context,
      builder: (_) => _DialogoRecepcion(orden: orden),
    );
    if (capturada == null || !mounted) return;
    final payload = widget.api.payloadRecepcion(
      orden: orden,
      recibidoPor: capturada.recibidoPor,
      recibidos: capturada.recibidos,
    );
    await _ejecutar(() async {
      try {
        final recepcion = await widget.api.enviarRecepcion(payload);
        if (!mounted) return;
        _mostrar('Recepción ${recepcion.id} registrada.');
        await _cargar();
      } on ApiException catch (error) {
        final outbox = widget.outbox;
        if (!_sinRed(error) || outbox == null) rethrow;
        await outbox.cargar();
        await outbox.encolarRecepcion(payload);
        if (!mounted) return;
        _mostrar(
          'Sin conexión: recepción ${payload['id']} guardada. '
          'Se enviará al reintentar.',
        );
      }
    });
  }

  Future<void> _cerrar() async {
    final orden = _orden;
    if (orden == null) return;
    if (_recepciones.isEmpty) {
      _mostrar('Registre primero la recepción de la brigada.', error: true);
      return;
    }
    final pendiente = orden.items.fold<int>(
      0,
      (total, item) => total + item.pendienteRecibirMilli,
    );
    final parcial = await showDialog<bool>(
      context: context,
      builder: (_) => _DialogoCierre(pendienteMilli: pendiente),
    );
    if (parcial == null || !mounted) return;

    await _ejecutar(() async {
      final cierre = await widget.api.cerrar(
        orden: orden,
        recepcionId: _recepciones.last.id,
        cerradoPor: widget.cerradoPor,
        parcialExplicito: parcial,
      );
      if (!mounted) return;
      _mostrar('OT cerrada (${cierre.estado.wire}).');
      await _cargar();
    });
  }

  void _verHistorial() {
    final orden = _orden;
    if (orden == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TimelineScreen(
          titulo: 'Historial ${orden.folio}',
          cargarEventos: () => widget.api.timeline(orden.id),
          verificarCadena: widget.api.verificarCadena,
        ),
      ),
    );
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
    return 'No se pudo completar la operación.';
  }

  static bool _sinRed(ApiException error) =>
      error.statusCode == 0 &&
      (error.code == null ||
          error.code == 'network' ||
          error.code == 'timeout');

  @override
  Widget build(BuildContext context) {
    final orden = _orden;
    return Scaffold(
      appBar: AppBar(
        title: Text(orden == null ? 'Orden de trabajo' : orden.folio),
        actions: <Widget>[
          IconButton(
            key: const Key('ot-historial'),
            tooltip: 'Historial',
            onPressed: orden == null ? null : _verHistorial,
            icon: const Icon(Icons.history),
          ),
          IconButton(
            key: const Key('ot-actualizar'),
            tooltip: 'Actualizar',
            onPressed: _cargando ? null : _cargar,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _cuerpo(orden),
    );
  }

  Widget _cuerpo(OrdenTrabajo? orden) {
    if (_cargando && orden == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (orden == null) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: <Widget>[
          Text(_error ?? 'No se encontró la OT.', textAlign: TextAlign.center),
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

    final pendienteAsignar = orden.items.fold<int>(
      0,
      (total, item) => total + item.pendienteMilli,
    );
    final pendienteRecibir = orden.items.fold<int>(
      0,
      (total, item) => total + item.pendienteRecibirMilli,
    );
    final abierta = !orden.estado.esFinal;

    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            ),
          _CabeceraOrden(orden: orden),
          const SizedBox(height: 12),
          _TarjetaItems(orden: orden),
          const SizedBox(height: 12),
          _TarjetaRecepciones(recepciones: _recepciones),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              if (abierta && pendienteAsignar > 0)
                FilledButton.icon(
                  key: const Key('ot-asignar'),
                  onPressed: _procesando ? null : _asignar,
                  icon: const Icon(Icons.inventory_2_outlined),
                  label: Text(
                    'Asignar ${formatearMilesimas(pendienteAsignar)}',
                  ),
                ),
              if (abierta && pendienteRecibir > 0)
                FilledButton.tonalIcon(
                  key: const Key('ot-recepcion'),
                  onPressed: _procesando ? null : _registrarRecepcion,
                  icon: const Icon(Icons.assignment_turned_in_outlined),
                  label: const Text('Registrar recepción'),
                ),
              if (abierta && _recepciones.isNotEmpty)
                OutlinedButton.icon(
                  key: const Key('ot-cerrar'),
                  onPressed: _procesando ? null : _cerrar,
                  icon: const Icon(Icons.lock_outline),
                  label: const Text('Cerrar OT'),
                ),
              if (_procesando)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CabeceraOrden extends StatelessWidget {
  const _CabeceraOrden({required this.orden});

  final OrdenTrabajo orden;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Brigada ${orden.brigadaId}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                _EstadoChip(estado: orden.estado),
              ],
            ),
            if (orden.descripcion.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Text(orden.descripcion),
            ],
            const SizedBox(height: 8),
            Text(
              'Creada ${_fecha(orden.creadaEn)}'
              '${orden.solicitudId == null ? '' : ' · Solicitud ${orden.solicitudId}'}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            SelectableText(
              'Hash ${orden.hash}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  static String _fecha(DateTime fecha) {
    final utc = fecha.toUtc();
    String dos(int v) => v.toString().padLeft(2, '0');
    return '${utc.year}-${dos(utc.month)}-${dos(utc.day)} '
        '${dos(utc.hour)}:${dos(utc.minute)} UTC';
  }
}

class _EstadoChip extends StatelessWidget {
  const _EstadoChip({required this.estado});

  final EstadoOrden estado;

  @override
  Widget build(BuildContext context) {
    final (texto, color) = switch (estado) {
      EstadoOrden.solicitudRecibida => ('Solicitud recibida', Colors.blueGrey),
      EstadoOrden.conciliada => ('Conciliada', Colors.indigo),
      EstadoOrden.ordenCreada => ('Orden creada', Colors.indigo),
      EstadoOrden.asignacionEnviada => ('Asignación enviada', Colors.blue),
      EstadoOrden.asignacionRecibida => ('Asignación recibida', Colors.teal),
      EstadoOrden.recibida => ('Recibida', Colors.green),
      EstadoOrden.cerrada => ('Cerrada', Colors.green),
      EstadoOrden.parcial => ('Cierre parcial', Colors.orange),
    };
    return Chip(
      label: Text(texto),
      labelStyle: TextStyle(color: color, fontWeight: FontWeight.w600),
      side: BorderSide(color: color),
      visualDensity: VisualDensity.compact,
    );
  }
}

class _TarjetaItems extends StatelessWidget {
  const _TarjetaItems({required this.orden});

  final OrdenTrabajo orden;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Materiales', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final item in orden.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${item.sku} · ${item.nombre.isEmpty ? '—' : item.nombre}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      'Pedido ${formatearMilesimas(item.cantidadMilli)} '
                      '${item.unidad} · '
                      'Asignado ${formatearMilesimas(item.asignadaMilli)} · '
                      'Recibido ${formatearMilesimas(item.recibidaMilli)} · '
                      'Pendiente ${formatearMilesimas(item.pendienteMilli)} · '
                      'Por recibir '
                      '${formatearMilesimas(item.pendienteRecibirMilli)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TarjetaRecepciones extends StatelessWidget {
  const _TarjetaRecepciones({required this.recepciones});

  final List<Recepcion> recepciones;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Recepciones', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (recepciones.isEmpty)
              const Text('Sin recepción registrada.')
            else
              for (final recepcion in recepciones)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '${recepcion.id} · ${recepcion.recibidoPor.isEmpty ? '—' : recepcion.recibidoPor} · '
                    '${recepcion.completa ? 'completa' : 'parcial'} · '
                    '${_fecha(recepcion.recibidoEn)}',
                  ),
                ),
          ],
        ),
      ),
    );
  }

  static String _fecha(DateTime fecha) {
    final utc = fecha.toUtc();
    String dos(int v) => v.toString().padLeft(2, '0');
    return '${utc.year}-${dos(utc.month)}-${dos(utc.day)} '
        '${dos(utc.hour)}:${dos(utc.minute)} UTC';
  }
}

typedef _RecepcionCapturada = ({
  String recibidoPor,
  Map<String, int> recibidos,
});

class _DialogoRecepcion extends StatefulWidget {
  const _DialogoRecepcion({required this.orden});

  final OrdenTrabajo orden;

  @override
  State<_DialogoRecepcion> createState() => _DialogoRecepcionState();
}

class _DialogoRecepcionState extends State<_DialogoRecepcion> {
  final TextEditingController _por = TextEditingController();
  late final Map<String, TextEditingController> _cantidades = {
    for (final item in widget.orden.items)
      item.sku: TextEditingController(text: '0'),
  };
  String? _error;

  @override
  void dispose() {
    _por.dispose();
    for (final controlador in _cantidades.values) {
      controlador.dispose();
    }
    super.dispose();
  }

  void _recibirTodo() {
    for (final item in widget.orden.items) {
      _cantidades[item.sku]?.text = '${item.pendienteRecibirMilli}';
    }
    setState(() => _error = null);
  }

  void _confirmar() {
    final por = _por.text.trim();
    if (por.isEmpty) {
      setState(() => _error = 'Indica quién recibe.');
      return;
    }
    final recibidos = <String, int>{};
    for (final item in widget.orden.items) {
      final texto = _cantidades[item.sku]?.text.trim() ?? '';
      final cantidad = texto.isEmpty ? 0 : int.tryParse(texto);
      if (cantidad == null || cantidad < 0) {
        setState(
          () => _error =
              'La cantidad de ${item.sku} debe ser un entero ≥ 0 (milésimas).',
        );
        return;
      }
      if (cantidad > item.pendienteRecibirMilli) {
        setState(
          () => _error =
              'La cantidad de ${item.sku} excede lo pendiente '
              '(${formatearMilesimas(item.pendienteRecibirMilli)}).',
        );
        return;
      }
      if (cantidad > 0) recibidos[item.sku] = cantidad;
    }
    if (recibidos.isEmpty) {
      setState(() => _error = 'Indica al menos una cantidad recibida.');
      return;
    }
    Navigator.of(context)
        .pop<_RecepcionCapturada>((recibidoPor: por, recibidos: recibidos));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Registrar recepción'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              key: const Key('recepcion-por'),
              controller: _por,
              decoration: const InputDecoration(
                labelText: 'Recibido por',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            for (final item in widget.orden.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextField(
                  key: Key('recepcion-${item.sku}'),
                  controller: _cantidades[item.sku],
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: '${item.sku} recibido (milésimas)',
                    helperText:
                        'Pendiente ${formatearMilesimas(item.pendienteRecibirMilli)} '
                        '${item.unidad}',
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Colors.red)),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(onPressed: _recibirTodo, child: const Text('Recibir todo')),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('recepcion-confirmar'),
          onPressed: _confirmar,
          child: const Text('Registrar'),
        ),
      ],
    );
  }
}

class _DialogoCierre extends StatefulWidget {
  const _DialogoCierre({required this.pendienteMilli});

  final int pendienteMilli;

  @override
  State<_DialogoCierre> createState() => _DialogoCierreState();
}

class _DialogoCierreState extends State<_DialogoCierre> {
  bool _parcial = false;

  @override
  Widget build(BuildContext context) {
    final completo = widget.pendienteMilli == 0;
    return AlertDialog(
      title: const Text('Cerrar OT'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            completo
                ? 'La recepción está completa. La OT quedará CERRADA e inmutable.'
                : 'Quedan ${formatearMilesimas(widget.pendienteMilli)} '
                      'pendientes de recibir. El cierre parcial también es '
                      'inmutable.',
          ),
          if (!completo)
            CheckboxListTile(
              key: const Key('cierre-parcial'),
              contentPadding: EdgeInsets.zero,
              value: _parcial,
              onChanged: (valor) => setState(() => _parcial = valor ?? false),
              title: const Text('Cierre parcial explícito'),
            ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('cierre-confirmar'),
          onPressed: completo || _parcial
              ? () => Navigator.of(context).pop(_parcial)
              : null,
          child: const Text('Confirmar cierre'),
        ),
      ],
    );
  }
}
