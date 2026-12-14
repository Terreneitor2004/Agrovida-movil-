import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/auth_repository.dart';
import '../data/chat_local_repository.dart';
import '../data/chat_parcela_api.dart';
import '../models/chat_local.dart';
import '../models/grupo_chat_parcela.dart';
import '../models/observacion_campo.dart';
import '../models/terreno.dart';

typedef ObservacionPendiente = ({
  String clientPublicId,
  String cuentaPublicId,
  String parcelaNombre,
  ObservacionCampo datos,
  DateTime guardadaEn,
});

class ChatParcelasSync extends ChangeNotifier {
  ChatParcelasSync({
    required this.usuario,
    required this._terrenos,
    ChatParcelaApi? api,
    ChatLocalRepository Function(String)? crearRepositorio,
    this._actualizarParcelas,
  }) : _api = api ?? ChatParcelaApi(),
       _crearRepositorio =
           crearRepositorio ??
           ((id) => ChatLocalRepository(parcelaPublicId: id));

  final AuthenticatedUser usuario;
  final Iterable<Terreno> Function() _terrenos;
  final ChatParcelaApi _api;
  final ChatLocalRepository Function(String) _crearRepositorio;
  final Future<void> Function()? _actualizarParcelas;
  final _repositorios = <String, ChatLocalRepository>{};
  final _abiertos = <String>{};
  final _avisos = <String, String>{};
  final _observacionesPendientes =
      <String, Map<String, ObservacionPendiente>>{};
  Timer? _reloj;
  bool _enPrimerPlano = true;
  Future<void>? _enCurso;
  bool _cerrado = false;
  bool _sesionRechazada = false;
  bool _descartando = false;

  bool get _tieneSesion => usuario.accessToken.trim().isNotEmpty;
  bool get _sincronizacionActiva =>
      !_cerrado && _enPrimerPlano && _tieneSesion && !_sesionRechazada;
  bool get _puedeSincronizar => _sincronizacionActiva && !_descartando;

  String? aviso(String parcela) => !_tieneSesion || _sesionRechazada
      ? 'Vuelve a iniciar sesión para sincronizar el chat.'
      : _avisos[parcela];

  ChatLocalRepository repositorio(String parcela) =>
      _repositorios.putIfAbsent(parcela, () => _crearRepositorio(parcela));

  int get cantidadObservacionesPendientes => _observacionesPendientes.values
      .fold(0, (total, ids) => total + ids.length);

  int observacionesPendientesEn(String parcela) =>
      _observacionesPendientes[parcela]?.length ?? 0;

  List<ObservacionPendiente> get observacionesPendientes =>
      [for (final parcela in _observacionesPendientes.values) ...parcela.values]
        ..sort((a, b) => b.guardadaEn.compareTo(a.guardadaEn));

  Future<void> guardarObservacion(
    GrupoChatParcela grupo,
    ObservacionCampo observacion,
  ) async {
    final guardados = await repositorio(grupo.publicId).guardarObservacion(
      cuentaPublicId: grupo.cuenta.publicId,
      destinatarios: grupo.destinatarios,
      observacion: observacion,
    );
    _cambiarPendientesObservacion(grupo.publicId, {
      ...?_observacionesPendientes[grupo.publicId],
      ..._observacionesDe(grupo, guardados),
    });
  }

  Map<String, ObservacionPendiente> _observacionesDe(
    GrupoChatParcela grupo,
    Iterable<MensajeChat> mensajes,
  ) => {
    for (final mensaje in mensajes)
      if (mensaje.observacion case final observacion?)
        mensaje.clientPublicId: (
          clientPublicId: mensaje.clientPublicId,
          cuentaPublicId: mensaje.remitentePublicId,
          parcelaNombre: grupo.nombre,
          datos: observacion,
          guardadaEn: mensaje.creadoEn,
        ),
  };

  void _cambiarPendientesObservacion(
    String parcela,
    Map<String, ObservacionPendiente> observaciones,
  ) {
    if (_cerrado ||
        mapEquals(observaciones, _observacionesPendientes[parcela] ?? {})) {
      return;
    }
    if (observaciones.isEmpty) {
      _observacionesPendientes.remove(parcela);
    } else {
      _observacionesPendientes[parcela] = observaciones;
    }
    notifyListeners();
  }

  void _confirmarObservaciones(String parcela, Set<String> ids) {
    final pendientes = _observacionesPendientes[parcela];
    if (pendientes != null) {
      _cambiarPendientesObservacion(parcela, {
        for (final pendiente in pendientes.entries)
          if (!ids.contains(pendiente.key)) pendiente.key: pendiente.value,
      });
    }
  }

  Future<bool> descartarObservacion(ObservacionPendiente observacion) async {
    if (_cerrado || _descartando || !usuario.puedeCrearObservaciones) {
      return false;
    }
    _descartando = true;
    try {
      await _enCurso;
      final parcela = observacion.datos.parcelaPublicId;
      final id = observacion.clientPublicId;
      final pendiente = _observacionesPendientes[parcela]?[id];
      if (_cerrado || pendiente == null) return false;
      final descartada = await repositorio(parcela).descartarObservacion(
        cuentaPublicId: pendiente.cuentaPublicId,
        clientPublicId: id,
      );
      if (descartada) _confirmarObservaciones(parcela, {id});
      return descartada;
    } finally {
      _descartando = false;
    }
  }

  void activar(bool enPrimerPlano) {
    _enPrimerPlano = enPrimerPlano;
    _reloj?.cancel();
    _reloj = null;
    if (_sincronizacionActiva) {
      _reloj = Timer.periodic(
        const Duration(seconds: 15),
        (_) => unawaited(sincronizar()),
      );
    }
    unawaited(sincronizar());
  }

  Future<void> abrir(String parcela) {
    _abiertos.add(parcela);
    return sincronizar();
  }

  void cerrar(String parcela) => _abiertos.remove(parcela);

  Future<void> sincronizar() {
    if (_cerrado ||
        _descartando ||
        !_enPrimerPlano ||
        (!_puedeSincronizar && !usuario.puedeCrearObservaciones)) {
      return Future.value();
    }
    return _enCurso ??= _sincronizar().whenComplete(() => _enCurso = null);
  }

  Future<void> _sincronizar() async {
    var grupos = _grupos();
    final pendientes = <String, List<MensajeChat>>{};
    if (usuario.puedeCrearObservaciones) {
      for (final grupo in grupos.values) {
        if (_cerrado) return;
        try {
          final cola = await repositorio(
            grupo.publicId,
          ).pendientesServidor(grupo.cuenta.publicId);
          pendientes[grupo.publicId] = cola;
          _cambiarPendientesObservacion(
            grupo.publicId,
            _observacionesDe(grupo, cola),
          );
        } on Exception {
          // Conserva el conteo anterior si la copia local no se pudo leer.
        }
      }
    }
    if (!_puedeSincronizar) return;

    final actualizarParcelas = _actualizarParcelas;
    if (actualizarParcelas != null &&
        grupos.values.any(
          (grupo) =>
              grupo.tieneCicloActivo == null &&
              observacionesPendientesEn(grupo.publicId) > 0,
        )) {
      try {
        await actualizarParcelas();
        grupos = _grupos();
      } on Exception {
        // Los borradores se enviarán cuando se pueda verificar su ciclo.
      }
    }

    final ordenados = {..._abiertos.where(grupos.containsKey), ...grupos.keys};
    for (final parcela in ordenados) {
      if (!_puedeSincronizar ||
          !await _sincronizarGrupo(grupos[parcela]!, pendientes[parcela])) {
        break;
      }
    }
  }

  Map<String, GrupoChatParcela> _grupos() {
    final trabajador = ContactoChat.desdeDatos(
      usuario.workerPublicId,
      usuario.displayName,
    );
    if (trabajador == null) return const {};
    final login = ContactoChat.desdeDatos(
      usuario.publicId,
      usuario.displayName,
    );
    final grupos = _terrenos()
        .map(
          (terreno) => GrupoChatParcela.paraTrabajador(
            terreno,
            trabajador,
            cuentaLogin: login,
          ),
        )
        .nonNulls;
    return {for (final grupo in grupos) grupo.publicId: grupo};
  }

  Future<bool> _sincronizarGrupo(
    GrupoChatParcela grupo,
    List<MensajeChat>? pendientes,
  ) async {
    final parcela = grupo.publicId;
    final cuenta = grupo.cuenta.publicId;
    final local = repositorio(parcela);
    var cambio = false;
    String? aviso;
    var continuar = true;
    var envioTextoNoDisponible = false;
    var envioObservacionesNoDisponible = false;
    try {
      for (final pendiente
          in pendientes ?? await local.pendientesServidor(cuenta)) {
        if (!_puedeSincronizar) break;
        final esObservacion = pendiente.observacion != null;
        if (esObservacion &&
            (!usuario.puedeCrearObservaciones ||
                grupo.tieneCicloActivo != true)) {
          continue;
        }
        if (esObservacion
            ? envioObservacionesNoDisponible
            : envioTextoNoDisponible) {
          continue;
        }
        try {
          final guardado = await _api.enviar(
            usuario: usuario,
            parcelaPublicId: parcela,
            mensaje: pendiente,
          );
          if (await local.guardarServidor(cuenta, [guardado])) cambio = true;
          if (esObservacion) {
            _confirmarObservaciones(parcela, {pendiente.clientPublicId});
          }
        } on ChatParcelaApiException catch (error) {
          if (esObservacion && error.estado != 401) {
            envioObservacionesNoDisponible =
                error.estado != 400 && error.estado != 422;
            continue;
          }
          if (!esObservacion && (error.estado == 404 || error.estado == 405)) {
            envioTextoNoDisponible = true;
            aviso =
                'El envío de mensajes de texto no está disponible. Los mensajes siguen guardados.';
            continue;
          }
          if (error.estado != 400 && error.estado != 422) {
            rethrow;
          }
          aviso = error.mensaje;
        } on FormatException {
          if (!esObservacion) rethrow;
        } on Exception {
          if (!esObservacion) rethrow;
          envioObservacionesNoDisponible = true;
        }
      }
      if (_puedeSincronizar && _abiertos.contains(parcela)) {
        final mensajes = await _api.listar(
          usuario: usuario,
          parcelaPublicId: parcela,
        );
        if (await local.guardarServidor(cuenta, mensajes)) cambio = true;
        _confirmarObservaciones(parcela, {
          for (final mensaje in mensajes)
            if (mensaje.observacion != null && mensaje.esDe(cuenta))
              mensaje.clientPublicId,
        });
      }
    } on ChatParcelaApiException catch (error) {
      aviso = error.mensaje;
      if (error.estado == 401) {
        _sesionRechazada = true;
        _reloj?.cancel();
      }
      continuar = error.estado == 403 || error.estado == 404;
    } on FormatException {
      aviso = 'El servidor devolvió mensajes con un formato inesperado.';
    } on Exception {
      aviso = 'No se pudo sincronizar el chat. Se reintentará automáticamente.';
      continuar = false;
    } finally {
      final anterior = _avisos[parcela];
      if (aviso == null) {
        _avisos.remove(parcela);
      } else {
        _avisos[parcela] = aviso;
      }
      if (!_cerrado && (cambio || aviso != anterior)) notifyListeners();
    }
    return continuar;
  }

  @override
  void dispose() {
    _cerrado = true;
    _reloj?.cancel();
    _api.dispose();
    super.dispose();
  }
}
