import 'dart:async';

import 'package:flutter/material.dart';

import '../data/actividades_local.dart';
import '../data/diagnosticos_local.dart';
import '../state/actividades_offline.dart';
import '../state/borradores_campo.dart';
import '../state/chat_parcelas_sync.dart';
import '../state/diagnosticos_offline.dart';
import '../state/envio_borradores_campo.dart';
import '../state/terreno_store.dart';
import '../theme/agrovida_format.dart';
import '../theme/agrovida_motion.dart';
import '../widgets/agrovida_badge.dart';
import '../widgets/descartar_envio.dart';
import 'diagnostico_page.dart';
import 'mensajes/observaciones_pendientes_page.dart';

typedef _EnvioDescartable = ({
  String titulo,
  String detalle,
  Future<bool> Function() descartar,
});

class PendientesCuenta extends StatelessWidget {
  const PendientesCuenta({
    super.key,
    required this.cantidad,
    required this.onOpen,
  });

  final int cantidad;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      leading: const Icon(Icons.cloud_sync_outlined),
      title: const Text('Trabajo sin internet'),
      subtitle: Text(
        cantidad == 0
            ? 'Datos guardados en este teléfono'
            : '$cantidad registros por revisar o enviar',
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onOpen,
    ),
  );
}

class TrabajoSinInternetPage extends StatefulWidget {
  const TrabajoSinInternetPage({
    super.key,
    required this.terrenoStore,
    required this.borradores,
    required this.actividades,
    required this.diagnosticos,
    this.chatParcelas,
    this.envioBorradores,
    required this.onOpenTerrainDrafts,
    required this.onOpenActivities,
  });

  final TerrenoStore terrenoStore;
  final BorradoresCampo? borradores;
  final ActividadesOffline? actividades;
  final DiagnosticosOffline? diagnosticos;
  final ChatParcelasSync? chatParcelas;
  final EnvioBorradoresCampo? envioBorradores;
  final VoidCallback onOpenTerrainDrafts;
  final VoidCallback onOpenActivities;

  @override
  State<TrabajoSinInternetPage> createState() => _TrabajoSinInternetPageState();
}

class _TrabajoSinInternetPageState extends State<TrabajoSinInternetPage> {
  bool _actualizando = false;

  @override
  void initState() {
    super.initState();
    unawaited(widget.chatParcelas?.sincronizar());
  }

  Future<void> _actualizar() async {
    if (_actualizando || widget.terrenoStore.sincronizando) return;
    setState(() => _actualizando = true);
    try {
      await Future.wait([
        widget.terrenoStore.refrescar(),
        if (widget.actividades case final actividades?)
          actividades.sincronizar(),
        if (widget.diagnosticos case final diagnosticos?)
          diagnosticos.sincronizar(),
        if (widget.envioBorradores case final envio?) envio.sincronizar(),
      ]);
      await widget.chatParcelas?.sincronizar();
    } finally {
      if (mounted) setState(() => _actualizando = false);
    }
  }

  Future<void> _descartarEnvio() async {
    final actividades = widget.actividades;
    final diagnosticos = widget.diagnosticos;
    final chat = widget.chatParcelas;
    final cambiosPorActividad = <String, List<CambioActividadPendiente>>{};
    for (final cambio in actividades?.cambiosPendientes ?? const []) {
      (cambiosPorActividad[cambio.actividadId.toLowerCase()] ??= []).add(
        cambio,
      );
    }
    final opciones = <_EnvioDescartable>[
      if (actividades != null)
        for (final entrada in cambiosPorActividad.entries)
          (
            titulo:
                actividades.actividad(entrada.key)?.titulo ??
                'Actividad no disponible',
            detalle: entrada.value
                .map((cambio) => cambio.accion.label)
                .join(', '),
            descartar: () => actividades.descartarCambios(entrada.key),
          ),
      if (diagnosticos != null)
        for (final registro in diagnosticos.guardados)
          if (registro.estado != EstadoDiagnosticoLocal.sincronizado &&
              registro.estado != EstadoDiagnosticoLocal.enviando)
            (
              titulo: 'Diagnóstico de ${registro.upload.parcelaNombre}',
              detalle:
                  '${registro.estado.etiqueta} · ${AgroVidaFormat.fechaYHora(registro.upload.capturedAt)}',
              descartar: () => diagnosticos.descartar(registro.id),
            ),
      if (chat != null)
        for (final observacion in chat.observacionesPendientes)
          (
            titulo: observacion.datos.titulo,
            detalle:
                'Observación de ${observacion.parcelaNombre} · ${AgroVidaFormat.fechaYHora(observacion.guardadaEn)}',
            descartar: () => chat.descartarObservacion(observacion),
          ),
    ];
    if (opciones.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No hay envíos disponibles para descartar.'),
        ),
      );
      return;
    }
    final envio = await showDialog<_EnvioDescartable>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Elegí el envío que querés descartar'),
        children: [
          for (final opcion in opciones)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(opcion),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(opcion.titulo),
                  Text(
                    opcion.detalle,
                    style: Theme.of(dialogContext).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
    if (envio != null && mounted) {
      await confirmarDescarteEnvio(
        context,
        titulo: envio.titulo,
        descartar: envio.descartar,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.terrenoStore;
    final borradores = widget.borradores;
    final actividades = widget.actividades;
    final diagnosticos = widget.diagnosticos;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Trabajo sin internet')),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: Listenable.merge([
            store,
            borradores,
            actividades,
            diagnosticos,
            widget.chatParcelas,
          ]),
          builder: (context, _) {
            final ultima = store.lastSyncedAt;
            final mensaje = store.syncMessage;
            final sinConexion = mensaje?.startsWith('Sin conexión') ?? false;
            final actualizar = _actualizando || store.sincronizando;
            final cambiosActividades = actividades?.cantidadPendientes ?? 0;
            final rechazados = actividades?.cantidadRechazados ?? 0;
            final observacionesPendientes =
                widget.chatParcelas?.cantidadObservacionesPendientes ?? 0;
            final registros =
                diagnosticos?.guardados ?? const <DiagnosticoGuardado>[];
            final pendientes = registros.where(
              (registro) =>
                  registro.estado != EstadoDiagnosticoLocal.sincronizado,
            );
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                AgroVidaEntrance(
                  child: Card(
                    color: theme.colorScheme.surfaceContainerLow,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 10,
                        children: [
                          AgroVidaBadge(
                            label: sinConexion
                                ? 'Sin conexión'
                                : 'Datos en el teléfono',
                            icon: sinConexion
                                ? Icons.cloud_off_outlined
                                : Icons.offline_pin_outlined,
                            tone: sinConexion
                                ? AgroVidaBadgeTone.neutral
                                : AgroVidaBadgeTone.brand,
                          ),
                          Text(
                            '${store.terrenos.length} parcelas disponibles',
                            style: theme.textTheme.titleMedium,
                          ),
                          if (ultima != null)
                            Text(
                              'Última descarga · ${AgroVidaFormat.fechaYHora(ultima)}',
                            ),
                          if (mensaje != null) Text(mensaje),
                          if (actualizar) const LinearProgressIndicator(),
                          OutlinedButton.icon(
                            onPressed: actualizar ? null : _actualizar,
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('Actualizar datos'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (borradores != null) ...[
                  const SizedBox(height: 24),
                  Text('Borradores', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        if (borradores.error case final mensaje?)
                          ListTile(title: Text(mensaje)),
                        ListTile(
                          leading: const Icon(Icons.edit_location_alt_outlined),
                          title: const Text('Borradores de terrenos'),
                          subtitle: Text(
                            borradores.terrenos.firstOrNull?.terreno.nombre ??
                                'Continúa una edición o publica un terreno con internet.',
                          ),
                          trailing: Text('${borradores.terrenos.length}'),
                          onTap: widget.onOpenTerrainDrafts,
                        ),
                        if (actividades != null) ...[
                          const Divider(),
                          ListTile(
                            leading: const Icon(Icons.edit_note_outlined),
                            title: const Text('Borradores de actividades'),
                            trailing: Text('${borradores.actividades.length}'),
                            onTap: widget.onOpenActivities,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                Text(
                  'Cola de sincronización',
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                if (cambiosActividades > 0 ||
                    pendientes.isNotEmpty ||
                    observacionesPendientes > 0)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _descartarEnvio,
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Descartar envíos'),
                    ),
                  ),
                if (cambiosActividades == 0 &&
                    pendientes.isEmpty &&
                    observacionesPendientes == 0)
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.check_circle_outline),
                      title: Text('Sin envíos pendientes'),
                    ),
                  ),
                if (observacionesPendientes > 0) ...[
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.note_alt_outlined),
                      title: const Text('Observaciones de campo'),
                      subtitle: Text(
                        observacionesPendientes == 1
                            ? '1 pendiente de sincronizar'
                            : '$observacionesPendientes pendientes de sincronizar',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => ObservacionesPendientesPage(
                            sincronizacion: widget.chatParcelas!,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if (cambiosActividades > 0) ...[
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      leading: const Icon(Icons.assignment_outlined),
                      title: const Text('Cambios de actividades'),
                      subtitle: Text(
                        rechazados == 0
                            ? '$cambiosActividades pendientes de sincronizar'
                            : '${cambiosActividades - rechazados} pendientes · $rechazados por revisar',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: widget.onOpenActivities,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if (diagnosticos != null)
                  for (final registro in pendientes.take(3))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          leading: const Icon(Icons.document_scanner_outlined),
                          title: Text(registro.upload.parcelaNombre),
                          subtitle: Text(registro.estado.etiqueta),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => mostrarDiagnosticosGuardados(
                            context,
                            diagnosticos,
                          ),
                        ),
                      ),
                    ),
                if (diagnosticos != null && registros.isNotEmpty)
                  TextButton(
                    onPressed: () =>
                        mostrarDiagnosticosGuardados(context, diagnosticos),
                    child: const Text('Ver diagnósticos guardados'),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
