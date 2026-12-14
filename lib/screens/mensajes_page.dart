import 'dart:async';

import 'package:flutter/material.dart';

import '../data/auth_repository.dart';
import '../models/chat_local.dart';
import '../models/grupo_chat_parcela.dart';
import '../state/chat_parcelas_sync.dart';
import '../state/terreno_store.dart';
import '../widgets/app_section_header.dart';
import 'mensajes/chat_conversacion_page.dart';
import 'mensajes/observacion_campo_dialog.dart';
import 'mensajes/observaciones_pendientes_page.dart';

part 'mensajes/mensajes_observacion.dart';

enum _AccionObservaciones { nueva, pendientes }

class MensajesPage extends StatefulWidget {
  const MensajesPage({
    super.key,
    required this.authenticatedUser,
    required this.onOpenAccount,
    this.terrenoStore,
    this.chatParcelasSync,
  });

  final AuthenticatedUser authenticatedUser;
  final VoidCallback onOpenAccount;
  final TerrenoStore? terrenoStore;
  final ChatParcelasSync? chatParcelasSync;

  @override
  State<MensajesPage> createState() => _MensajesPageState();
}

class _MensajesPageState extends State<MensajesPage> {
  final _busqueda = TextEditingController();
  bool _creandoObservacion = false;

  ContactoChat? get _cuenta => ContactoChat.desdeDatos(
    widget.authenticatedUser.publicId,
    widget.authenticatedUser.displayName,
  );

  ContactoChat? get _cuentaGrupo => ContactoChat.desdeDatos(
    widget.authenticatedUser.workerPublicId,
    widget.authenticatedUser.displayName,
  );

  @override
  void didUpdateWidget(covariant MensajesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.authenticatedUser.publicId !=
        widget.authenticatedUser.publicId) {
      _busqueda.clear();
    }
  }

  @override
  void dispose() {
    _busqueda.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cuenta = _cuenta;
    final cuentaGrupo = _cuentaGrupo;
    final sincronizacion = widget.chatParcelasSync;
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          AppSectionHeader(
            title: 'Mensajes',
            user: widget.authenticatedUser,
            onOpenAccount: widget.onOpenAccount,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('messages-search-field'),
                    controller: _busqueda,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      hintText: 'Buscar grupo de parcela',
                      prefixIcon: Icon(Icons.search_rounded),
                      contentPadding: EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                if (widget.terrenoStore case final store?)
                  ListenableBuilder(
                    listenable: store,
                    builder: (context, _) => IconButton(
                      tooltip: 'Actualizar grupos de parcelas',
                      onPressed: store.cargando || store.sincronizando
                          ? null
                          : store.refrescar,
                      icon: const Icon(Icons.refresh),
                    ),
                  ),
                if (cuenta != null &&
                    cuentaGrupo != null &&
                    sincronizacion != null &&
                    widget.authenticatedUser.puedeCrearObservaciones)
                  ListenableBuilder(
                    listenable: sincronizacion,
                    builder: (context, _) {
                      final pendientes =
                          sincronizacion.cantidadObservacionesPendientes;
                      return PopupMenuButton<_AccionObservaciones>(
                        key: const ValueKey('messages-observations-menu'),
                        tooltip: 'Observaciones',
                        icon: Badge(
                          isLabelVisible: pendientes > 0,
                          label: Text('$pendientes'),
                          child: const Icon(Icons.note_alt_outlined),
                        ),
                        onSelected: (accion) {
                          switch (accion) {
                            case _AccionObservaciones.nueva:
                              unawaited(_elegirParcelaObservacion());
                            case _AccionObservaciones.pendientes:
                              unawaited(_abrirObservacionesPendientes());
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: _AccionObservaciones.nueva,
                            child: Text('Nueva observación'),
                          ),
                          PopupMenuItem(
                            value: _AccionObservaciones.pendientes,
                            child: Text('Pendientes de sincronizar'),
                          ),
                        ],
                      );
                    },
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                widget.terrenoStore,
                sincronizacion,
              ]),
              builder: (context, _) {
                if (cuenta == null || cuentaGrupo == null) {
                  return const _EmptyMessagesState(
                    hasSearch: false,
                    avisoGrupos:
                        'Vuelve a iniciar sesión para identificar tu cuenta en Mensajes.',
                  );
                }
                final filtro = _busqueda.text.trim().toLowerCase();
                final grupos = _grupos(cuentaGrupo, filtro);
                if (grupos.isEmpty) {
                  return _EmptyMessagesState(
                    hasSearch: filtro.isNotEmpty,
                    avisoGrupos: _avisoGrupos(cuentaGrupo),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  itemCount: grupos.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) => _GrupoParcelaTile(
                    grupo: grupos[index],
                    pendientes:
                        sincronizacion?.observacionesPendientesEn(
                          grupos[index].publicId,
                        ) ??
                        0,
                    onTap: () => _abrirGrupo(grupos[index]),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  List<GrupoChatParcela> _grupos(ContactoChat? cuenta, String filtro) {
    if (cuenta == null) return const [];
    final grupos = <String, GrupoChatParcela>{};
    for (final terreno in widget.terrenoStore?.terrenos ?? const []) {
      final grupo = GrupoChatParcela.paraTrabajador(
        terreno,
        cuenta,
        cuentaLogin: _cuenta,
      );
      if (grupo != null && grupo.nombre.toLowerCase().contains(filtro)) {
        grupos[grupo.publicId] = grupo;
      }
    }
    return grupos.values.toList(growable: false);
  }

  Future<void> _abrirGrupo(GrupoChatParcela grupo) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ChatGrupoParcelaPage(
          grupo: grupo,
          cuenta: grupo.cuenta,
          sincronizacion: widget.chatParcelasSync,
        ),
      ),
    );
  }

  String? _avisoGrupos(ContactoChat cuenta) {
    final store = widget.terrenoStore;
    if (store == null) return null;
    if (store.cargando || store.sincronizando) {
      return 'Actualizando grupos de parcelas…';
    }
    if (store.syncMessage case final error?) return error;
    if (store.error case final error?) return error;
    if (!widget.authenticatedUser.esAdministrador ||
        store.lastSyncedAt == null) {
      return null;
    }

    final usuarioId = ContactoChat.normalizarId(
      widget.authenticatedUser.publicId,
    );
    if (usuarioId != null &&
        usuarioId != cuenta.publicId &&
        store.terrenos.any(
          (terreno) =>
              ContactoChat.normalizarId(terreno.creador?.publicId) == usuarioId,
        )) {
      return 'El UUID de login del creador debe venir en el campo creadoPor.';
    }
    if (store.terrenos.any(
      (terreno) =>
          ContactoChat.normalizarId(terreno.creador?.publicId) == null &&
          ContactoChat.normalizarId(terreno.creadoPorUsuarioPublicId) == null,
    )) {
      return 'Algunas parcelas llegaron sin información de su creador.';
    }
    return null;
  }
}

class _GrupoParcelaTile extends StatelessWidget {
  const _GrupoParcelaTile({
    required this.grupo,
    required this.pendientes,
    required this.onTap,
  });

  final GrupoChatParcela grupo;
  final int pendientes;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final estadoCiclo = switch (grupo.tieneCicloActivo) {
      true => '',
      false => ' · requiere ciclo activo',
      null => ' · ciclo por verificar',
    };
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        leading: const CircleAvatar(child: Icon(Icons.groups_outlined)),
        title: Text(
          grupo.nombre,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        subtitle: Text(
          [
            'Grupo de parcela · ${grupo.miembros.length} integrantes',
            if (pendientes > 0)
              pendientes == 1
                  ? '1 observación pendiente$estadoCiclo'
                  : '$pendientes observaciones pendientes$estadoCiclo',
          ].join('\n'),
        ),
        isThreeLine: pendientes > 0,
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}

class _EmptyMessagesState extends StatelessWidget {
  const _EmptyMessagesState({required this.hasSearch, this.avisoGrupos});

  final bool hasSearch;
  final String? avisoGrupos;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 24, 32, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 68,
              height: 68,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                hasSearch ? Icons.search_off_rounded : Icons.groups_outlined,
                size: 31,
                color: colors.primary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              hasSearch
                  ? 'No hay grupos que coincidan'
                  : 'Todavía no hay grupos',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              hasSearch
                  ? 'Prueba con otro nombre de parcela.'
                  : avisoGrupos ?? 'Aquí aparecen los grupos de tus parcelas.',
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
