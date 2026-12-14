import 'package:flutter/material.dart';

Future<void> confirmarDescarteEnvio(
  BuildContext context, {
  required String titulo,
  required Future<bool> Function() descartar,
}) async {
  final confirmado = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('¿Descartar este envío?'),
      content: Text('Se quitará «$titulo» de la cola de este teléfono.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Volver'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Descartar'),
        ),
      ],
    ),
  );
  if (confirmado != true || !context.mounted) return;
  final progreso = ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text('Quitando envío de la cola…'),
      duration: Duration(seconds: 20),
    ),
  );
  String mensaje;
  try {
    mensaje = await descartar()
        ? 'Envío retirado de la cola.'
        : 'El envío ya cambió de estado. Revisa la cola.';
  } on Exception {
    mensaje = 'No se pudo quitar el envío de la cola.';
  } finally {
    progreso.close();
  }
  if (context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(mensaje)));
  }
}
