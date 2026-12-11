import 'package:material_ui/material_ui.dart';

import '../models/alert.dart';
import '../services/hatchery_controller.dart';

class AlertsTab extends StatelessWidget {
  final HatcheryController controller;
  const AlertsTab({super.key, required this.controller});

  Future<void> _createAlert(BuildContext context) async {
    final messageController = TextEditingController();
    var level = 'WARNING';
    try {
      final message = await showDialog<String>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setState) => AlertDialog(
            title: const Text('Créer une alerte'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: level,
                  decoration: const InputDecoration(labelText: 'Niveau'),
                  items: const [
                    DropdownMenuItem(value: 'WARNING', child: Text('WARNING')),
                    DropdownMenuItem(
                      value: 'CRITICAL',
                      child: Text('CRITICAL'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => level = value);
                  },
                ),
                TextField(
                  controller: messageController,
                  maxLength: 500,
                  decoration: const InputDecoration(labelText: 'Message'),
                  autofocus: true,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Annuler'),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, messageController.text),
                child: const Text('Créer'),
              ),
            ],
          ),
        ),
      );
      if (message == null) return;
      await controller.createAlert(level: level, message: message);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Impossible de créer l\'alerte : $error')),
        );
      }
    } finally {
      messageController.dispose();
    }
  }

  Future<void> _deleteAlert(BuildContext context, AlertItem alert) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Supprimer l\'alerte ?'),
        content: Text(alert.message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await controller.deleteAlert(alert);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Impossible de supprimer l\'alerte : $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: controller.alerts.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final createButton = FilledButton.icon(
                      onPressed: () => _createAlert(context),
                      icon: const Icon(Icons.add),
                      label: const Text('Créer une alerte'),
                    );
                    final testButton = OutlinedButton(
                      onPressed: () async {
                        try {
                          await controller.simulateAlert();
                        } catch (error) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Impossible de créer l\'alerte test : $error',
                                ),
                              ),
                            );
                          }
                        }
                      },
                      child: const Text('Alerte test'),
                    );
                    if (constraints.maxWidth < 480) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          createButton,
                          const SizedBox(height: 8),
                          testButton,
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: createButton),
                        const SizedBox(width: 8),
                        Expanded(child: testButton),
                      ],
                    );
                  },
                ),
                if (controller.alerts.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Text('Aucune alerte enregistrée'),
                  ),
              ],
            ),
          );
        }

        final alert = controller.alerts[index - 1];
        return Card(
          color: alert.isAcknowledged ? Colors.white : Colors.red[50],
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Chip(
                      label: Text(
                        alert.level,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                        ),
                      ),
                      backgroundColor: alert.level == 'CRITICAL'
                          ? Colors.red
                          : Colors.orange,
                    ),
                    Expanded(
                      child: Text(
                        '${alert.sentAt.hour.toString().padLeft(2, '0')}:${alert.sentAt.minute.toString().padLeft(2, '0')}:${alert.sentAt.second.toString().padLeft(2, '0')}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Supprimer l\'alerte',
                      onPressed:
                          controller.currentUser?.role == StaffRole.manager
                          ? () => _deleteAlert(context, alert)
                          : null,
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  alert.message,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                if (!alert.isAcknowledged)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () async {
                        try {
                          await controller.acknowledgeAlert(alert);
                        } catch (error) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Impossible d\'acquitter l\'alerte : $error',
                                ),
                              ),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.check),
                      label: const Text('Acquitter l\'alerte (Stop Escalade)'),
                    ),
                  )
                else ...[
                  Text(
                    'Acquittée par ${alert.acknowledgedBy}',
                    style: const TextStyle(color: Colors.green, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: alert.realCause,
                    decoration: const InputDecoration(
                      labelText: 'Diagnostic post-incident (Cause réelle)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'REAL',
                        child: Text('Anomalie réelle confirmée'),
                      ),
                      DropdownMenuItem(
                        value: 'FALSE',
                        child: Text('Fausse alerte (Reflet/Ombre)'),
                      ),
                      DropdownMenuItem(
                        value: 'SENSOR',
                        child: Text('Défaut capteur / Caméra'),
                      ),
                      DropdownMenuItem(
                        value: 'ACTUATOR',
                        child: Text('Défaut actionneur Feeder'),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        controller.recordIncidentCause(alert, val).catchError((
                          Object error,
                        ) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Impossible d\'enregistrer le diagnostic : $error',
                                ),
                              ),
                            );
                          }
                        });
                      }
                    },
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
