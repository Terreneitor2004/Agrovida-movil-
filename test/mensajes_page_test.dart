import 'package:agrovida_movil/data/auth_repository.dart';
import 'package:agrovida_movil/data/chat_local_repository.dart';
import 'package:agrovida_movil/data/parcela_repository.dart';
import 'package:agrovida_movil/data/terreno_repository.dart';
import 'package:agrovida_movil/models/asignado_parcela.dart';
import 'package:agrovida_movil/models/chat_local.dart';
import 'package:agrovida_movil/models/chat_parcela.dart';
import 'package:agrovida_movil/models/grupo_chat_parcela.dart';
import 'package:agrovida_movil/models/observacion_campo.dart';
import 'package:agrovida_movil/models/terreno.dart';
import 'package:agrovida_movil/screens/mensajes/observacion_campo_dialog.dart';
import 'package:agrovida_movil/screens/mensajes_page.dart';
import 'package:agrovida_movil/state/chat_parcelas_sync.dart';
import 'package:agrovida_movil/state/terreno_store.dart';
import 'package:agrovida_movil/theme/agrovida_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'el supervisor guarda y consulta observaciones pendientes desde el menú',
    (tester) async {
      const trabajadorId = '35ecf44e-cdba-40e6-8f07-f5d9deb2ec9e';
      AuthenticatedUser usuarioConRol(String rol) => AuthenticatedUser(
        publicId: 'd64bfccd-d5d7-4fc1-96a9-0eac7d56370a',
        workerPublicId: trabajadorId,
        username: 'andree',
        email: '',
        names: 'Andree',
        lastNames: 'Sánchez',
        role: rol,
      );
      final usuario = usuarioConRol('Supervisor');
      const norteId = 'dd32d047-9b46-4439-8de3-684e8d934807';
      const surId = '21daadfc-0bee-4d4b-83d5-9f7ebc24fdf9';
      final norte = Terreno(
        parcelaPublicId: norteId,
        trabajadorPublicId: usuario.workerPublicId,
        creadoPorUsuarioPublicId: _otraCuentaId,
        tieneCicloActivo: true,
        trabajadoresAsignados: const [
          AsignadoParcela(publicId: trabajadorId, nombre: 'Andree Sánchez'),
        ],
        nombre: 'Lote Norte',
        propietario: 'Finca verde',
        latitud: 14.63,
        longitud: -90.50,
        creadoEn: DateTime(2026, 12, 5),
      );
      final store = TerrenoStore(
        _ParcelasGuardadas([
          Terreno.fromMap({...norte.toMap(), 'tiene_ciclo_activo': 0}),
          Terreno.fromMap({
            ...norte
                .copyWith(parcelaPublicId: surId, nombre: 'Lote Sur')
                .toMap(),
            'tiene_ciclo_activo': null,
          }),
        ]),
      );
      addTearDown(store.dispose);
      await store.configurarTrabajador(
        workerPublicId: usuario.workerPublicId,
        esAdministrador: usuario.esAdministrador,
      );
      for (final rol in ['Trabajador', 'Administrador']) {
        final otroUsuario = usuarioConRol(rol);
        final otroSync = ChatParcelasSync(
          usuario: otroUsuario,
          terrenos: () => store.terrenos,
        );
        addTearDown(otroSync.dispose);
        await tester.pumpWidget(
          _app(
            user: otroUsuario,
            terrenoStore: store,
            chatParcelasSync: otroSync,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Lote Norte'), findsOneWidget);
        expect(find.text('Lote Sur'), findsOneWidget);
        expect(find.byTooltip('Observaciones'), findsNothing);
        expect(find.byIcon(Icons.person_add_alt_1_outlined), findsNothing);
      }
      final repositorios = <String, _ObservacionesEnMemoria>{};
      final sincronizacion = ChatParcelasSync(
        usuario: usuario,
        terrenos: () => store.terrenos,
        crearRepositorio: (id) =>
            repositorios.putIfAbsent(id, _ObservacionesEnMemoria.new),
      );
      addTearDown(sincronizacion.dispose);

      await tester.pumpWidget(
        _app(
          user: usuario,
          terrenoStore: store,
          chatParcelasSync: sincronizacion,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.person_add_alt_1_outlined), findsNothing);
      expect(find.byTooltip('Crear observación en Lote Sur'), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('messages-search-field')),
        'Lote Sur',
      );
      await tester.pumpAndSettle();
      expect(find.text('Lote Norte'), findsNothing);
      await tester.tap(find.byTooltip('Observaciones'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nueva observación'));
      await tester.pumpAndSettle();

      final selector = find.byType(AlertDialog);
      final sinCiclo = find.descendant(
        of: selector,
        matching: find.widgetWithText(ListTile, 'Lote Norte'),
      );
      expect(tester.widget<ListTile>(sinCiclo).onTap, isNull);
      await tester.tap(
        find.descendant(of: selector, matching: find.text('Lote Sur')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Parcela · Lote Sur'), findsOneWidget);
      expect(
        find.textContaining('se confirme un ciclo activo'),
        findsOneWidget,
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Título'),
        'Revisión del sector sur',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Descripción'),
        'Hay hojas dañadas.',
      );
      await tester.tap(find.text('Guardar observación'));
      await tester.pumpAndSettle();

      expect(find.text('Mensajes'), findsOneWidget);
      expect(find.text('Observación guardada en el teléfono.'), findsOneWidget);
      expect(find.textContaining('1 observación pendiente'), findsOneWidget);
      expect(repositorios[norteId]?.guardados ?? [], isEmpty);
      expect(
        repositorios[surId]!.guardados.single.observacion?.parcelaPublicId,
        surId,
      );
      expect(
        repositorios[surId]!.guardados.single.remitentePublicId,
        usuario.workerPublicId,
      );

      await tester.tap(find.byTooltip('Observaciones'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pendientes de sincronizar'));
      await tester.pumpAndSettle();
      expect(find.text('Observaciones pendientes'), findsOneWidget);
      expect(find.text('Lote Sur · General'), findsOneWidget);
      await tester.tap(find.text('Revisión del sector sur'));
      await tester.pumpAndSettle();
      expect(find.text('Hay hojas dañadas.'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      final repo = repositorios[surId]!;
      final pendiente = repo.guardados.single;
      final fecha = DateTime.utc(2026, 12, 8);
      const observacionRemota = ObservacionCampo(
        parcelaPublicId: surId,
        titulo: 'Observación remota',
        texto: 'Revisada desde la web.',
        categoria: CategoriaObservacionCampo.general,
        requiereAtencion: false,
      );
      repo.historial.addAll([
        MensajeGrupoChat(
          enviosCercanos: [],
          servidor: MensajeChatServidor(
            publicId: 'ab79b274-02a2-4c82-aad7-b6459dd88880',
            clientPublicId: '35ebd4a4-4768-45ad-a00a-6ccbccaa747a',
            parcelaPublicId: surId,
            texto: observacionRemota.texto,
            enviadoEn: fecha,
            remitenteUsuarioId: _otraCuentaId,
            remitenteTrabajadorId: _otraCuentaId,
            remitenteNombre: 'Lucía Pérez',
            observacion: ObservacionChatServidor(
              publicId: '555e8400-e29b-41d4-a716-446655440000',
              datos: observacionRemota,
              estado: 'NUEVA',
              observadaEn: fecha,
            ),
          ),
        ),
        MensajeGrupoChat(
          enviosCercanos: [
            MensajeChat(
              clientPublicId: 'a4f3ccaa-9cb7-466a-be23-f6da91e6ca35',
              remitentePublicId: usuario.workerPublicId,
              destinatario: pendiente.destinatario,
              texto: 'Mensaje de texto del grupo',
              creadoEn: fecha,
            ),
          ],
        ),
      ]);
      await tester.enterText(
        find.byKey(const ValueKey('messages-search-field')),
        '',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lote Sur'));
      await tester.pumpAndSettle();
      expect(find.text('Mensaje de texto del grupo'), findsOneWidget);
      expect(find.text('Revisión del sector sur'), findsNothing);
      expect(find.text('Hay hojas dañadas.'), findsNothing);
      expect(find.text('Observación remota'), findsNothing);
      expect(find.text('Revisada desde la web.'), findsNothing);
      expect(find.text('Observación guardada en el teléfono.'), findsNothing);
      expect(find.byTooltip('Observaciones'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('registra una observación para la parcela abierta', (
    tester,
  ) async {
    const parcela = 'dd32d047-9b46-4439-8de3-684e8d934807';
    Map<String, Object?>? enviado;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: TextButton(
                onPressed: () => mostrarFormularioObservacion(
                  context,
                  parcelaPublicId: parcela,
                  parcelaNombre: 'Lote Norte',
                  guardar: (observacion) async {
                    enviado = observacion.toJson();
                  },
                ),
                child: const Text('Crear observación'),
              ),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('Crear observación'));
    await tester.pumpAndSettle();
    expect(find.text('Parcela · Lote Norte'), findsOneWidget);
    await tester.tap(find.text('Guardar observación'));
    await tester.pumpAndSettle();
    expect(find.text('Escribe el título.'), findsOneWidget);
    expect(enviado, isNull);

    await tester.tap(find.text('General'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sanidad').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Título'),
      'Hojas con manchas',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Descripción'),
      'Revisar la orilla norte.',
    );
    final atencion = find.byType(SwitchListTile);
    await tester.ensureVisible(atencion);
    await tester.pumpAndSettle();
    await tester.tap(atencion);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(atencion).value, isTrue);
    await tester.tap(find.text('Guardar observación'));
    await tester.pumpAndSettle();
    expect(enviado, {
      'parcelaPublicId': parcela,
      'titulo': 'Hojas con manchas',
      'texto': 'Revisar la orilla norte.',
      'categoria': 'SANIDAD',
      'requiereAtencion': true,
    });
    expect(find.text('Guardar observación'), findsNothing);
  });

  testWidgets(
    'reconoce al creador por el UUID de login y excluye parcelas ajenas',
    (tester) async {
      const admin = AuthenticatedUser(
        publicId: 'd64bfccd-d5d7-4fc1-96a9-0eac7d56370a',
        workerPublicId: '35ecf44e-cdba-40e6-8f07-f5d9deb2ec9e',
        username: 'andree',
        email: '',
        names: 'Andree',
        lastNames: 'Sánchez',
        role: 'Administrador',
      );
      const trabajadora = AsignadoParcela(
        publicId: '21fa8f58-7024-4601-9c5f-61ee8aaaf72f',
        nombre: 'Lucía Pérez',
        rol: 'Trabajador',
      );
      final terreno = Terreno(
        parcelaPublicId: 'dd32d047-9b46-4439-8de3-684e8d934807',
        trabajadorPublicId: admin.workerPublicId,
        creadoPorUsuarioPublicId: admin.publicId,
        trabajadoresAsignados: const [trabajadora],
        nombre: 'Lote Norte',
        propietario: 'Finca verde',
        latitud: 14.63,
        longitud: -90.50,
        creadoEn: DateTime(2026, 12, 5),
      );
      final ajeno = Terreno(
        parcelaPublicId: '21daadfc-0bee-4d4b-83d5-9f7ebc24fdf9',
        trabajadorPublicId: admin.workerPublicId,
        trabajadoresAsignados: const [trabajadora],
        nombre: 'Lote Sur',
        propietario: 'Finca verde',
        latitud: 14.63,
        longitud: -90.50,
        creadoEn: DateTime(2026, 12, 5),
      );
      final servidor = _ParcelasRemotas([ajeno]);
      final store = TerrenoStore(_ParcelasGuardadas(const []));
      addTearDown(store.dispose);
      await store.configurarTrabajador(
        workerPublicId: admin.workerPublicId,
        esAdministrador: true,
        remoteRepository: servidor,
      );

      await tester.pumpWidget(_app(user: admin, terrenoStore: store));
      await tester.pumpAndSettle();
      expect(
        find.text('Algunas parcelas llegaron sin información de su creador.'),
        findsOneWidget,
      );

      servidor.parcelas = [terreno, ajeno];
      await tester.tap(find.byTooltip('Actualizar grupos de parcelas'));
      await tester.pumpAndSettle();
      expect(find.text('Lote Norte'), findsOneWidget);
      expect(find.text('Grupo de parcela · 2 integrantes'), findsOneWidget);
      expect(find.text('Lote Sur'), findsNothing);

      final grupoAdmin = GrupoChatParcela.paraTrabajador(
        terreno,
        ContactoChat(publicId: admin.workerPublicId, nombre: admin.displayName),
        cuentaLogin: ContactoChat(
          publicId: admin.publicId,
          nombre: admin.displayName,
        ),
      )!;
      final grupoAsignado = GrupoChatParcela.paraTrabajador(
        terreno.copyWith(trabajadorPublicId: trabajadora.publicId),
        ContactoChat(
          publicId: trabajadora.publicId,
          nombre: trabajadora.nombre,
        ),
      )!;
      expect(grupoAdmin.cuenta.publicId, admin.publicId);
      expect(grupoAsignado.cuenta.publicId, trabajadora.publicId);
      expect(grupoAsignado.creadorId, grupoAdmin.cuenta.publicId);
      expect(
        grupoAsignado.miembros.map((persona) => persona.publicId),
        unorderedEquals(grupoAdmin.miembros.map((persona) => persona.publicId)),
      );
    },
  );

  testWidgets(
    'Mensajes muestra grupos sin acceso a conversaciones individuales',
    (tester) async {
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();

      expect(find.text('Mensajes'), findsOneWidget);
      expect(find.text('Buscar grupo de parcela'), findsOneWidget);
      expect(find.text('Todavía no hay grupos'), findsOneWidget);
      expect(find.text('No leídos'), findsNothing);
      expect(find.byTooltip('Nueva conversación'), findsNothing);
      expect(find.byIcon(Icons.person_add_alt_1_outlined), findsNothing);
    },
  );
}

const _otraCuentaId = '10d016a6-a6f5-4cad-97a1-fea690b635de';
const _user = AuthenticatedUser(
  publicId: 'd64bfccd-d5d7-4fc1-96a9-0eac7d56370a',
  workerPublicId: '35ecf44e-cdba-40e6-8f07-f5d9deb2ec9e',
  username: 'andree',
  email: 'andree@finca.com',
  names: 'Andree',
  lastNames: 'Sánchez',
  role: 'Administrador',
);
Widget _app({
  AuthenticatedUser user = _user,
  TerrenoStore? terrenoStore,
  ChatParcelasSync? chatParcelasSync,
}) => MaterialApp(
  theme: AgroVidaTheme.light,
  home: Scaffold(
    body: MensajesPage(
      authenticatedUser: user,
      onOpenAccount: () {},
      terrenoStore: terrenoStore,
      chatParcelasSync: chatParcelasSync,
    ),
  ),
);

class _ParcelasGuardadas extends Fake implements TerrenoRepository {
  _ParcelasGuardadas(this.terrenos);

  final List<Terreno> terrenos;

  @override
  Future<List<Terreno>> obtenerTodos() async => terrenos;
}

class _ParcelasRemotas implements ParcelaSyncRepository {
  _ParcelasRemotas(this.parcelas);

  List<Terreno> parcelas;

  @override
  Future<ParcelasListadoResult> listar({
    required String workerPublicId,
  }) async => ParcelasListadoResult(isSuccess: true, parcelas: parcelas);
}

class _ObservacionesEnMemoria extends Fake implements ChatLocalRepository {
  final guardados = <MensajeChat>[];
  final historial = <MensajeGrupoChat>[];

  @override
  Future<List<MensajeChat>> guardarObservacion({
    required String cuentaPublicId,
    required Iterable<ContactoChat> destinatarios,
    required ObservacionCampo observacion,
  }) async {
    guardados.addAll([
      for (final persona in destinatarios)
        MensajeChat(
          clientPublicId: '8ba038fa-316b-4d7f-85b4-bc5c515ea54a',
          remitentePublicId: cuentaPublicId,
          destinatario: persona,
          texto: observacion.texto,
          creadoEn: DateTime.utc(2026, 12, 8),
          observacion: observacion,
        ),
    ]);
    return guardados;
  }

  @override
  Future<List<MensajeChat>> pendientesServidor(String cuentaPublicId) async =>
      List.of(guardados);

  @override
  Future<List<MensajeGrupoChat>> listarGrupo(String cuentaPublicId) async => [
    ...historial,
    if (guardados.isNotEmpty) MensajeGrupoChat(enviosCercanos: guardados),
  ];
}
