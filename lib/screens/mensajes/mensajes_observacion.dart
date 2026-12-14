// ignore_for_file: invalid_use_of_protected_member

part of '../mensajes_page.dart';

extension _MensajesObservacion on _MensajesPageState {
  Future<void> _elegirParcelaObservacion() async {
    final login = _cuenta?.publicId;
    final cuenta = _cuentaGrupo;
    if (!widget.authenticatedUser.puedeCrearObservaciones ||
        login == null ||
        cuenta == null ||
        _creandoObservacion) {
      return;
    }
    final elegida = await showDialog<GrupoChatParcela>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Parcela de la observación'),
        scrollable: true,
        content: ListenableBuilder(
          listenable: Listenable.merge([widget.terrenoStore]),
          builder: (context, _) {
            final grupos = _grupos(cuenta, '');
            if (grupos.isEmpty) {
              return const Text('Todavía no tienes parcelas disponibles.');
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: grupos
                  .map((grupo) {
                    final disponible =
                        grupo.destinatarios.isNotEmpty &&
                        grupo.impedimentoObservacion == null;
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(grupo.nombre),
                      subtitle: Text(switch (grupo.tieneCicloActivo) {
                        true => 'Ciclo activo',
                        false => 'Requiere ciclo activo',
                        null => 'Ciclo por verificar',
                      }),
                      enabled: disponible,
                      onTap: disponible
                          ? () => Navigator.of(dialogContext).pop(grupo)
                          : null,
                    );
                  })
                  .toList(growable: false),
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancelar'),
          ),
        ],
      ),
    );
    if (!mounted ||
        elegida == null ||
        _cuenta?.publicId != login ||
        _cuentaGrupo?.publicId != cuenta.publicId) {
      return;
    }
    await _crearObservacion(elegida);
  }

  Future<void> _abrirObservacionesPendientes() async {
    final sincronizacion = widget.chatParcelasSync;
    if (sincronizacion == null ||
        !widget.authenticatedUser.puedeCrearObservaciones) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            ObservacionesPendientesPage(sincronizacion: sincronizacion),
      ),
    );
  }

  Future<void> _crearObservacion(GrupoChatParcela grupo) async {
    final login = _cuenta?.publicId;
    final cuenta = _cuentaGrupo;
    final sincronizacion = widget.chatParcelasSync;
    if (!widget.authenticatedUser.puedeCrearObservaciones ||
        login == null ||
        cuenta == null ||
        sincronizacion == null ||
        _creandoObservacion) {
      return;
    }
    if (grupo.impedimentoObservacion case final mensaje?) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(mensaje)));
      return;
    }

    setState(() => _creandoObservacion = true);
    try {
      var guardada = false;
      await mostrarFormularioObservacion(
        context,
        parcelaPublicId: grupo.publicId,
        parcelaNombre: grupo.nombre,
        cicloActivoConfirmado: grupo.tieneCicloActivo == true,
        guardar: (observacion) async {
          if (!mounted ||
              _cuenta?.publicId != login ||
              _cuentaGrupo?.publicId != cuenta.publicId ||
              widget.chatParcelasSync != sincronizacion) {
            throw ArgumentError('La sesión cambió. Vuelve a abrir Mensajes.');
          }
          if (!widget.authenticatedUser.puedeCrearObservaciones) {
            throw ArgumentError(
              'Solo un supervisor puede crear observaciones.',
            );
          }
          final vigente = _grupos(cuenta, '')
              .where((candidato) => candidato.publicId == grupo.publicId)
              .firstOrNull;
          final destinatarios = vigente?.destinatarios;
          if (vigente == null ||
              destinatarios == null ||
              destinatarios.isEmpty) {
            throw ArgumentError(
              'El grupo de esta parcela ya no está disponible.',
            );
          }
          if (vigente.impedimentoObservacion case final mensaje?) {
            throw ArgumentError(mensaje);
          }
          await sincronizacion.guardarObservacion(vigente, observacion);
          guardada = true;
        },
      );
      if (mounted && _cuenta?.publicId == login && guardada) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Observación guardada en el teléfono.')),
        );
        unawaited(sincronizacion.sincronizar());
      }
    } finally {
      if (mounted) setState(() => _creandoObservacion = false);
    }
  }
}
