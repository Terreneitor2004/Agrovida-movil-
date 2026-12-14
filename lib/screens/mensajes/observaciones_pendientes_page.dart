import 'dart:async';

import 'package:flutter/material.dart';

import '../../state/chat_parcelas_sync.dart';
import '../../theme/agrovida_format.dart';
import '../../widgets/descartar_envio.dart';

class ObservacionesPendientesPage extends StatefulWidget {
  const ObservacionesPendientesPage({super.key, required this.sincronizacion});

  final ChatParcelasSync sincronizacion;

  @override
  State<ObservacionesPendientesPage> createState() =>
      _ObservacionesPendientesPageState();
}

class _ObservacionesPendientesPageState
    extends State<ObservacionesPendientesPage> {
  bool _actualizando = false;

  @override
  void initState() {
    super.initState();
    unawaited(widget.sincronizacion.sincronizar());
  }

  Future<void> _actualizar() async {
    if (_actualizando) return;
    setState(() => _actualizando = true);
    try {
      await widget.sincronizacion.sincronizar();
    } finally {
      if (mounted) setState(() => _actualizando = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Observaciones pendientes'),
      actions: [
        IconButton(
          tooltip: 'Reintentar sincronización',
          onPressed: _actualizando ? null : _actualizar,
          icon: const Icon(Icons.sync_rounded),
        ),
      ],
    ),
    body: SafeArea(
      top: false,
      child: ListenableBuilder(
        listenable: widget.sincronizacion,
        builder: (context, _) {
          final pendientes = widget.sincronizacion.observacionesPendientes;
          if (pendientes.isEmpty) {
            return const Center(
              child: Text('No hay observaciones pendientes.'),
            );
          }
          return Column(
            children: [
              if (_actualizando) const LinearProgressIndicator(),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: pendientes.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final pendiente = pendientes[index];
                    final observacion = pendiente.datos;
                    return Card(
                      child: ExpansionTile(
                        key: ValueKey(pendiente.clientPublicId),
                        leading: const Icon(Icons.cloud_upload_outlined),
                        title: Text(observacion.titulo),
                        subtitle: Text(
                          '${pendiente.parcelaNombre} · ${observacion.categoria.nombre}',
                        ),
                        expandedCrossAxisAlignment: CrossAxisAlignment.start,
                        childrenPadding: const EdgeInsets.fromLTRB(
                          16,
                          0,
                          16,
                          16,
                        ),
                        children: [
                          Text(observacion.texto),
                          const SizedBox(height: 8),
                          Text(
                            'Guardada el ${AgroVidaFormat.fechaYHora(pendiente.guardadaEn)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (observacion.requiereAtencion)
                            const Text('Requiere atención'),
                          TextButton.icon(
                            onPressed: () => confirmarDescarteEnvio(
                              context,
                              titulo: observacion.titulo,
                              descartar: () => widget.sincronizacion
                                  .descartarObservacion(pendiente),
                            ),
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('Descartar envío'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
