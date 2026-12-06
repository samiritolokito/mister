import 'package:material_ui/material_ui.dart';

import '../core/api_service.dart';
import '../core/formato.dart';
import '../core/hashing.dart';
import '../core/solicitud_parser.dart';
import '../models/solicitud_item.dart';
import '../models/solicitud_material.dart';

/// Pantalla **Recepción de solicitud** (SO.2).
///
/// Importa `mister.solicitud` v1 pegado como archivo/QR o captura una
/// solicitud **manual**, la valida con SO.1 y la envía con [enviar] (BE.4).
///
/// El contenido se trata como datos: nunca se ejecuta. Las cantidades son
/// enteras en milésimas (`int`); un decimal se rechaza. UI en español.
class SolicitudScreen extends StatefulWidget {
  /// Crea la pantalla. [enviar] se inyecta (normalmente `POST /api/solicitudes`).
  const SolicitudScreen({
    super.key,
    required this.enviar,
    this.encolar,
    this.brigadasConocidas,
  });

  /// Envía la solicitud validada al backend de Mister.
  final Future<void> Function(SolicitudMaterial solicitud) enviar;

  /// Guarda la solicitud en la cola offline cuando falla la red.
  ///
  /// Devuelve `true` si se agregó; `false` si ya estaba en cola.
  final Future<bool> Function(SolicitudMaterial solicitud)? encolar;

  /// Ids de brigadas conocidas (BR.3). Si se omiten, no se avisa.
  final Set<String>? brigadasConocidas;

  @override
  State<SolicitudScreen> createState() => _SolicitudScreenState();
}

class _SolicitudScreenState extends State<SolicitudScreen> {
  final TextEditingController _json = TextEditingController();
  final TextEditingController _archivo = TextEditingController();
  final TextEditingController _solicitudId = TextEditingController();
  final TextEditingController _brigadaId = TextEditingController();
  final TextEditingController _sku = TextEditingController();
  final TextEditingController _nombre = TextEditingController();
  final TextEditingController _unidad = TextEditingController();
  final TextEditingController _cantidad = TextEditingController();

  OrigenSolicitud _origen = OrigenSolicitud.archivo;
  SolicitudMaterial? _solicitud;
  String? _error;
  String? _aviso;
  String? _exito;
  bool _enviando = false;

  @override
  void dispose() {
    for (final controlador in <TextEditingController>[
      _json,
      _archivo,
      _solicitudId,
      _brigadaId,
      _sku,
      _nombre,
      _unidad,
      _cantidad,
    ]) {
      controlador.dispose();
    }
    super.dispose();
  }

  void _revisar() {
    setState(() {
      _error = null;
      _aviso = null;
      _exito = null;
      _solicitud = null;
    });
    try {
      final solicitud = _origen == OrigenSolicitud.manual
          ? _manual()
          : parseSolicitud(
              _json.text,
              archivoOrigen: _archivo.text.trim().isEmpty
                  ? null
                  : _archivo.text.trim(),
              origen: _origen,
            );
      setState(() {
        _solicitud = solicitud;
        final conocidas = widget.brigadasConocidas;
        if (conocidas != null && !conocidas.contains(solicitud.brigadaId)) {
          _aviso =
              'La brigada "${solicitud.brigadaId}" no está registrada todavía.';
        }
      });
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  SolicitudMaterial _manual() {
    final solicitudId = _solicitudId.text.trim();
    final brigadaId = _brigadaId.text.trim();
    final sku = _sku.text.trim();
    final cantidadTexto = _cantidad.text.trim();
    if (solicitudId.isEmpty) {
      throw const FormatException('El id de la solicitud es obligatorio.');
    }
    if (brigadaId.isEmpty) {
      throw const FormatException('La brigada es obligatoria.');
    }
    if (sku.isEmpty) {
      throw const FormatException('El SKU es obligatorio.');
    }
    final cantidad = int.tryParse(cantidadTexto);
    if (cantidad == null || cantidad < 0) {
      throw const FormatException(
        'La cantidad debe ser un entero en milésimas (≥ 0).',
      );
    }
    final items = <SolicitudItem>[
      SolicitudItem(
        sku: sku,
        nombre: _nombre.text.trim(),
        unidad: _unidad.text.trim(),
        cantidadMilli: cantidad,
        notas: _json.text.trim(),
      ),
    ];
    final ahora = DateTime.now().toUtc();
    return SolicitudMaterial(
      id: solicitudId,
      brigadaId: brigadaId,
      origen: OrigenSolicitud.manual,
      estado: 'recibida',
      items: items,
      creadaEn: ahora,
      hash: computeDocumentHash(<String, Object?>{
        'id': solicitudId,
        'brigadaId': brigadaId,
        'origen': OrigenSolicitud.manual.wire,
        'estado': 'recibida',
        'items': [for (final item in items) item.toJson()],
        'creadaEn': ahora.toIso8601String(),
      }),
    );
  }

  Future<void> _enviar() async {
    final solicitud = _solicitud;
    if (solicitud == null) return;
    setState(() {
      _enviando = true;
      _error = null;
      _exito = null;
    });
    try {
      await widget.enviar(solicitud);
      if (!mounted) return;
      setState(() => _exito = 'Solicitud ${solicitud.id} enviada.');
    } on ApiException catch (error) {
      final encolar = widget.encolar;
      if (encolar != null && error.statusCode == 0) {
        try {
          final agregada = await encolar(solicitud);
          if (!mounted) return;
          setState(
            () => _exito = agregada
                ? 'Sin conexión: solicitud ${solicitud.id} guardada para '
                      'envío posterior.'
                : 'La solicitud ${solicitud.id} ya estaba en la cola de envío.',
          );
          return;
        } catch (_) {
          // Si tampoco se puede guardar, se muestra el error genérico.
        }
      }
      if (!mounted) return;
      setState(
        () => _error = 'No se pudo enviar la solicitud. Intente de nuevo.',
      );
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = 'No se pudo enviar la solicitud. Intente de nuevo.',
      );
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Recepción de solicitud')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          DropdownButtonFormField<OrigenSolicitud>(
            initialValue: _origen,
            decoration: const InputDecoration(
              labelText: 'Origen',
              border: OutlineInputBorder(),
            ),
            items: const <DropdownMenuItem<OrigenSolicitud>>[
              DropdownMenuItem(
                value: OrigenSolicitud.archivo,
                child: Text('Archivo'),
              ),
              DropdownMenuItem(value: OrigenSolicitud.qr, child: Text('QR')),
              DropdownMenuItem(
                value: OrigenSolicitud.manual,
                child: Text('Manual'),
              ),
            ],
            onChanged: (valor) {
              if (valor == null) return;
              setState(() {
                _origen = valor;
                _solicitud = null;
                _error = null;
                _aviso = null;
                _exito = null;
              });
            },
          ),
          const SizedBox(height: 12),
          if (_origen == OrigenSolicitud.manual)
            ..._camposManuales()
          else
            ..._camposJson(),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _revisar,
            icon: const Icon(Icons.fact_check_outlined),
            label: const Text('Revisar solicitud'),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 12),
            _Mensaje(texto: _error!, color: Colors.red),
          ],
          if (_aviso != null) ...<Widget>[
            const SizedBox(height: 12),
            _Mensaje(texto: _aviso!, color: Colors.orange),
          ],
          if (_exito != null) ...<Widget>[
            const SizedBox(height: 12),
            _Mensaje(texto: _exito!, color: Colors.green),
          ],
          if (_solicitud != null) ...<Widget>[
            const SizedBox(height: 16),
            _VistaPrevia(solicitud: _solicitud!),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _enviando ? null : _enviar,
              child: Text(_enviando ? 'Enviando…' : 'Enviar solicitud'),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _camposJson() => <Widget>[
    TextField(
      controller: _json,
      minLines: 6,
      maxLines: 12,
      decoration: const InputDecoration(
        labelText: 'Contenido de la solicitud (JSON)',
        hintText: 'Pegue aquí el contenido de mister.solicitud v1',
        border: OutlineInputBorder(),
      ),
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _archivo,
      decoration: const InputDecoration(
        labelText: 'Archivo de origen (opcional)',
        border: OutlineInputBorder(),
      ),
    ),
  ];

  List<Widget> _camposManuales() => <Widget>[
    TextField(
      controller: _solicitudId,
      decoration: const InputDecoration(
        labelText: 'Id de la solicitud',
        border: OutlineInputBorder(),
      ),
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _brigadaId,
      decoration: const InputDecoration(
        labelText: 'Brigada',
        border: OutlineInputBorder(),
      ),
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _sku,
      decoration: const InputDecoration(
        labelText: 'SKU',
        border: OutlineInputBorder(),
      ),
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _nombre,
      decoration: const InputDecoration(
        labelText: 'Nombre (opcional)',
        border: OutlineInputBorder(),
      ),
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _unidad,
      decoration: const InputDecoration(
        labelText: 'Unidad (opcional)',
        border: OutlineInputBorder(),
      ),
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _cantidad,
      keyboardType: TextInputType.number,
      decoration: const InputDecoration(
        labelText: 'Cantidad en milésimas',
        helperText: 'Entero ≥ 0 (p. ej. 48000 = 48 unidades)',
        border: OutlineInputBorder(),
      ),
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _json,
      minLines: 2,
      maxLines: 4,
      decoration: const InputDecoration(
        labelText: 'Notas (opcional)',
        border: OutlineInputBorder(),
      ),
    ),
  ];
}

class _Mensaje extends StatelessWidget {
  const _Mensaje({required this.texto, required this.color});

  final String texto;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(texto, style: TextStyle(color: color));
  }
}

class _VistaPrevia extends StatelessWidget {
  const _VistaPrevia({required this.solicitud});

  final SolicitudMaterial solicitud;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Solicitud ${solicitud.id}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text('Brigada: ${solicitud.brigadaId}'),
            Text('Origen: ${solicitud.origen.wire}'),
            Text('Hash: ${solicitud.hash}'),
            const Divider(height: 20),
            for (final item in solicitud.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '${item.sku} · ${item.nombre.isEmpty ? '—' : item.nombre} · '
                  '${formatearMilesimas(item.cantidadMilli)} ${item.unidad}',
                ),
              ),
          ],
        ),
      ),
    );
  }
}
