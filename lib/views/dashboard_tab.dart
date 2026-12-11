import 'package:material_ui/material_ui.dart';

import '../models/tank.dart';
import '../services/hatchery_controller.dart';

class DashboardTab extends StatefulWidget {
  final HatcheryController controller;
  const DashboardTab({super.key, required this.controller});

  @override
  State<DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<DashboardTab> {
  HatcheryController get controller => widget.controller;
  Widget _waterTemperatureCard() {
    final temperature = controller.waterTemperatureC;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const CircleAvatar(
              backgroundColor: Color(0xFFE0F2FE),
              child: Icon(Icons.thermostat, color: Color(0xFF0369A1)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Température de l’eau',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    temperature == null
                        ? 'Aucune donnée capteur'
                        : 'Mise à jour : ${controller.waterTemperatureUpdatedAt?.toLocal().toString().split('.').first ?? 'inconnue'}',
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ],
              ),
            ),
            Text(
              temperature == null
                  ? '-- °C'
                  : '${temperature.toStringAsFixed(1)} °C',
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0369A1),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editTank(BuildContext context, [Tank? tank]) async {
    final nameController = TextEditingController(text: tank?.name ?? '');
    final modeController = TextEditingController(
      text: tank?.mode ?? 'AUTO (Vision)',
    );
    try {
      final values = await showDialog<List<String>>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            tank == null ? 'Ajouter un bassin' : 'Modifier le bassin',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                maxLength: 100,
                decoration: const InputDecoration(labelText: 'Nom'),
                autofocus: true,
              ),
              TextField(
                controller: modeController,
                maxLength: 50,
                decoration: const InputDecoration(labelText: 'Mode'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, [
                nameController.text,
                modeController.text,
              ]),
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      );
      if (values == null) return;
      if (tank == null) {
        await controller.createTank(values[0], values[1]);
      } else {
        await controller.updateTank(tank, values[0], values[1]);
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Impossible d\'enregistrer le bassin : $error'),
          ),
        );
      }
    } finally {
      nameController.dispose();
      modeController.dispose();
    }
  }

  Future<void> _deleteTank(BuildContext context) async {
    final tank = controller.tank;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Supprimer le bassin ?'),
        content: Text('Le bassin « ${tank.name} » sera supprimé.'),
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
      await controller.deleteTank(tank);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Impossible de supprimer le bassin : $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isManager = controller.currentUser?.role == StaffRole.manager;
    final isDistributing =
        controller.feederStatus.contains('DISTRIBUTE') ||
        controller.feederStatus.contains('OPEN');

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Bassins enregistrés',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButton<Tank>(
                        value: controller.tank,
                        isExpanded: true,
                        items: controller.tanks
                            .map(
                              (tank) => DropdownMenuItem(
                                value: tank,
                                child: Text(
                                  tank.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (tank) {
                          if (tank != null) controller.selectTank(tank.id);
                        },
                      ),
                    ),
                    IconButton(
                      tooltip: 'Ajouter un bassin',
                      onPressed: isManager ? () => _editTank(context) : null,
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                    IconButton(
                      tooltip: 'Modifier le bassin',
                      onPressed: isManager
                          ? () => _editTank(context, controller.tank)
                          : null,
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    IconButton(
                      tooltip: 'Supprimer le bassin',
                      onPressed: !isManager || controller.tanks.length <= 1
                          ? null
                          : () => _deleteTank(context),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Alevins Détectés',
                        style: TextStyle(fontSize: 13, color: Colors.grey),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${controller.currentFishCount}',
                        style: const TextStyle(
                          fontSize: 36,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0369A1),
                        ),
                      ),
                      const Text(
                        'Inférence NCNN Temps Réel',
                        style: TextStyle(fontSize: 11, color: Colors.blue),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        controller.lastFirestoreUpdateAt == null
                            ? 'Aucune donnée Firestore reçue'
                            : 'Mise à jour cloud: ${controller.lastFirestoreUpdateAt!.toLocal().toString().split('.').first}',
                        style: const TextStyle(
                          fontSize: 10,
                          color: Colors.grey,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'État Nourrisseur',
                        style: TextStyle(fontSize: 13, color: Colors.grey),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        controller.feederStatus,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: isDistributing
                              ? Colors.green
                              : Colors.orange[800],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Mode : ${controller.tank.mode}',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _waterTemperatureCard(),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Tendance de densité (30 derniers relevés)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 120,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: SparklinePainter(controller.countHistory),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class SparklinePainter extends CustomPainter {
  final List<ReadingPoint> points;
  SparklinePainter(this.points);

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = Colors.grey.withValues(alpha: 0.2)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, size.height),
      gridPaint,
    );
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      gridPaint,
    );

    if (points.length < 2) return;

    final maxVal = points
        .map((e) => e.count)
        .reduce((a, b) => a > b ? a : b)
        .clamp(10, 100);
    final stepX = size.width / (points.length - 1);

    final path = Path();
    for (int i = 0; i < points.length; i++) {
      final x = i * stepX;
      final y = size.height - (points[i].count / maxVal) * (size.height - 10);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    final linePaint = Paint()
      ..color = const Color(0xFF0369A1)
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, linePaint);
  }

  @override
  bool shouldRepaint(covariant SparklinePainter oldDelegate) => true;
}
