import 'package:material_ui/material_ui.dart';

import '../models/audit_event.dart';

/// Pantalla **Historial/timeline de una OT** + estado de la cadena (CL.3).
///
/// Solo lectura: ordena los eventos por `seq`, muestra el estado de la cadena
/// SHA-256 y **no** ofrece editar ni borrar. Los datos se inyectan para que la
/// pantalla no dependa del servidor (misma vista en app y tests).
class TimelineScreen extends StatefulWidget {
  /// Crea la pantalla.
  const TimelineScreen({
    super.key,
    required this.cargarEventos,
    required this.verificarCadena,
    this.titulo = 'Historial de la OT',
  });

  /// Carga los eventos de la OT (append-only).
  final Future<List<AuditEvent>> Function() cargarEventos;

  /// Verifica la cadena; devuelve `{valid, events, firstBrokenSeq?}`.
  final Future<Map<String, Object?>> Function() verificarCadena;

  /// Título visible.
  final String titulo;

  @override
  State<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends State<TimelineScreen> {
  bool _cargando = true;
  String? _error;
  List<AuditEvent> _eventos = const <AuditEvent>[];
  Map<String, Object?>? _cadena;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final eventos = await widget.cargarEventos();
      final cadena = await widget.verificarCadena();
      final ordenados = List<AuditEvent>.of(eventos)
        ..sort((a, b) => a.seq.compareTo(b.seq));
      if (!mounted) return;
      setState(() {
        _eventos = ordenados;
        _cadena = cadena;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudo cargar el historial. Intente de nuevo.';
      });
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.titulo),
        actions: <Widget>[
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _cargando ? null : _cargar,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(onRefresh: _cargar, child: _cuerpo(context)),
    );
  }

  Widget _cuerpo(BuildContext context) {
    if (_cargando) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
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
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        _InsigniaCadena(cadena: _cadena),
        const SizedBox(height: 12),
        if (_eventos.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Text('La OT no tiene eventos.', textAlign: TextAlign.center),
          )
        else
          for (final evento in _eventos) _EventoTile(evento: evento),
      ],
    );
  }
}

class _InsigniaCadena extends StatelessWidget {
  const _InsigniaCadena({required this.cadena});

  final Map<String, Object?>? cadena;

  @override
  Widget build(BuildContext context) {
    final valida = cadena?['valid'] == true;
    final eventos = cadena?['events'] ?? 0;
    final roto = cadena?['firstBrokenSeq'];
    final color = valida ? Colors.green : Colors.red;
    final texto = valida
        ? 'Cadena verificada · $eventos evento(s)'
        : 'Cadena rota${roto == null ? '' : ' en #$roto'} · no editable';
    return Card(
      child: ListTile(
        leading: Icon(
          valida ? Icons.verified_outlined : Icons.gpp_bad_outlined,
          color: color,
        ),
        title: Text(texto),
        subtitle: const Text('SHA-256 append-only; corrección = evento nuevo'),
      ),
    );
  }
}

class _EventoTile extends StatelessWidget {
  const _EventoTile({required this.evento});

  final AuditEvent evento;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: CircleAvatar(child: Text('${evento.seq}')),
        title: Text(evento.action),
        subtitle: Text(
          '${evento.occurredAt.toIso8601String()} · '
          '${evento.entityType}/${evento.entityId}'
          '${evento.actorName.isEmpty ? '' : ' · ${evento.actorName}'}',
        ),
        trailing: Tooltip(
          message: 'Hash ${evento.hash}',
          child: const Icon(Icons.link, size: 18),
        ),
      ),
    );
  }
}
