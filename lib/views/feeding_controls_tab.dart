import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/feeding_meal.dart';
import '../services/hatchery_controller.dart';

class FeedingControlsTab extends StatefulWidget {
  final HatcheryController controller;

  const FeedingControlsTab({super.key, required this.controller});

  @override
  State<FeedingControlsTab> createState() => _FeedingControlsTabState();
}

class _FeedingControlsTabState extends State<FeedingControlsTab> {
  HatcheryController get controller => widget.controller;
  DateTime _selectedDay = DateTime.now();
  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  DateTime get _weekStart {
    final day = DateTime(
      _selectedDay.year,
      _selectedDay.month,
      _selectedDay.day,
    );
    return day.subtract(Duration(days: day.weekday - DateTime.monday));
  }

  Future<void> _saveMealPlan(List<FeedingMeal> meals) async {
    try {
      await controller.saveFeedingPlan(_selectedDay, meals);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Impossible d\'enregistrer le planning : $error'),
          ),
        );
      }
    }
  }

  Future<void> _editMealTime(int index, String currentTime) async {
    final parts = currentTime.split(':');
    final selectedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.parse(parts[0]),
        minute: int.parse(parts[1]),
      ),
    );
    if (selectedTime == null) return;

    final meals = controller.feedingPlanFor(_selectedDay).toList();
    final meal = meals[index];
    meals[index] = FeedingMeal(
      time:
          '${selectedTime.hour.toString().padLeft(2, '0')}:'
          '${selectedTime.minute.toString().padLeft(2, '0')}',
      cancelled: meal.cancelled,
    );
    meals.sort((a, b) => a.time.compareTo(b.time));
    await _saveMealPlan(meals);
  }

  Future<void> _addMeal() async {
    final selectedTime = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 12, minute: 0),
    );
    if (selectedTime == null) return;

    final meals = controller.feedingPlanFor(_selectedDay).toList()
      ..add(
        FeedingMeal(
          time:
              '${selectedTime.hour.toString().padLeft(2, '0')}:'
              '${selectedTime.minute.toString().padLeft(2, '0')}',
        ),
      )
      ..sort((a, b) => a.time.compareTo(b.time));
    await _saveMealPlan(meals);
  }

  Future<void> _removeMeal(int index) async {
    final meals = controller.feedingPlanFor(_selectedDay).toList()
      ..removeAt(index);
    await _saveMealPlan(meals);
  }

  Future<void> _setMealCancelled(int index, bool cancelled) async {
    final meals = controller.feedingPlanFor(_selectedDay).toList();
    final meal = meals[index];
    meals[index] = FeedingMeal(time: meal.time, cancelled: cancelled);
    await _saveMealPlan(meals);
  }

  List<_MealStatus> _mealStatuses(List<FeedingMeal> meals) {
    final selectedDate = DateTime(
      _selectedDay.year,
      _selectedDay.month,
      _selectedDay.day,
    );
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (selectedDate.isBefore(today)) {
      return meals
          .map(
            (meal) =>
                meal.cancelled ? _MealStatus.cancelled : _MealStatus.passed,
          )
          .toList();
    }
    if (selectedDate.isAfter(today)) {
      return meals
          .map(
            (meal) =>
                meal.cancelled ? _MealStatus.cancelled : _MealStatus.upcoming,
          )
          .toList();
    }

    final scheduledTimes = meals.map((meal) {
      final parts = meal.time.split(':');
      return DateTime(
        selectedDate.year,
        selectedDate.month,
        selectedDate.day,
        int.parse(parts[0]),
        int.parse(parts[1]),
      );
    }).toList();
    var nextIndex = -1;
    for (var index = 0; index < meals.length; index++) {
      if (!meals[index].cancelled && scheduledTimes[index].isAfter(now)) {
        nextIndex = index;
        break;
      }
    }
    return List.generate(meals.length, (index) {
      final meal = meals[index];
      if (meal.cancelled) return _MealStatus.cancelled;
      if (!scheduledTimes[index].isAfter(now)) return _MealStatus.passed;
      return index == nextIndex ? _MealStatus.next : _MealStatus.upcoming;
    });
  }

  DateTime _scheduledDateTime(String time) {
    final parts = time.split(':');
    return DateTime(
      _selectedDay.year,
      _selectedDay.month,
      _selectedDay.day,
      int.parse(parts[0]),
      int.parse(parts[1]),
    );
  }

  String _countdownLabel(DateTime scheduledTime) {
    final remaining = scheduledTime.difference(DateTime.now());
    final minutes = (remaining.inSeconds + 59) ~/ 60;
    final hours = minutes ~/ 60;
    final remainingMinutes = minutes % 60;
    if (hours > 0) return 'Dans $hours h $remainingMinutes min';
    return 'Dans $minutes min';
  }

  String _statusLabel(_MealStatus status) => switch (status) {
    _MealStatus.cancelled => 'Annulé',
    _MealStatus.passed => 'Passé',
    _MealStatus.next => 'Prochain',
    _MealStatus.upcoming => 'À venir',
  };

  Color _statusColor(_MealStatus status) => switch (status) {
    _MealStatus.cancelled => Colors.grey,
    _MealStatus.passed => Colors.blueGrey,
    _MealStatus.next => Colors.blue,
    _MealStatus.upcoming => Colors.orange,
  };

  String _timeLabel(String time) {
    final parts = time.split(':');
    return '${parts[0]}:${parts[1]}';
  }

  Widget _feedingPlanCard() {
    final meals = controller.feedingPlanFor(_selectedDay);
    final statuses = _mealStatuses(meals);
    final nextMealIndex = statuses.indexOf(_MealStatus.next);
    final isToday = DateUtils.isSameDay(_selectedDay, DateTime.now());
    const weekdayNames = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Planning des repas',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: 'Ajouter un repas',
                  onPressed: _addMeal,
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ],
            ),
            Text(
              '${_selectedDay.day.toString().padLeft(2, '0')}/'
              '${_selectedDay.month.toString().padLeft(2, '0')}/'
              '${_selectedDay.year} · Dose indicative : 20 g/m³ par repas',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 12),
            if (isToday)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFE0F2FE),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.schedule, color: Color(0xFF0369A1)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            nextMealIndex >= 0
                                ? 'Prochain repas · ${meals[nextMealIndex].time}'
                                : meals.isEmpty
                                ? 'Aucun repas programmé aujourd’hui'
                                : meals.every((meal) => meal.cancelled)
                                ? 'Tous les repas sont annulés'
                                : 'Tous les repas du jour sont passés',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF0369A1),
                            ),
                          ),
                          if (nextMealIndex >= 0)
                            Text(
                              _countdownLabel(
                                _scheduledDateTime(meals[nextMealIndex].time),
                              ),
                              style: const TextStyle(fontSize: 12),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: List.generate(7, (index) {
                  final day = _weekStart.add(Duration(days: index));
                  final isSelected = DateUtils.isSameDay(day, _selectedDay);
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(
                        '${weekdayNames[index]} ${day.day.toString().padLeft(2, '0')}',
                      ),
                      selected: isSelected,
                      onSelected: (_) => setState(() => _selectedDay = day),
                    ),
                  );
                }),
              ),
            ),
            const Divider(height: 20),
            if (meals.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('Aucun repas prévu pour cette journée.'),
              )
            else
              ...List.generate(meals.length, (index) {
                final meal = meals[index];
                final status = statuses[index];
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    radius: 16,
                    backgroundColor: const Color(0xFFE0F2FE),
                    child: Text(
                      '${index + 1}',
                      style: const TextStyle(
                        color: Color(0xFF0369A1),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  title: Text(
                    'Repas ${index + 1} · ${_timeLabel(meal.time)}',
                    style: TextStyle(
                      decoration: meal.cancelled
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        meal.cancelled
                            ? 'Repas annulé'
                            : 'Cible : 20 g/m³ · ajuster au volume du bassin',
                      ),
                      const SizedBox(height: 4),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          _statusLabel(status),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                          ),
                        ),
                        backgroundColor: _statusColor(status),
                        padding: EdgeInsets.zero,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ],
                  ),
                  trailing: Wrap(
                    spacing: 0,
                    children: [
                      IconButton(
                        tooltip: 'Modifier l’heure',
                        onPressed: () => _editMealTime(index, meal.time),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Options du repas',
                        onSelected: (action) {
                          if (action == 'cancel') {
                            _setMealCancelled(index, true);
                          } else if (action == 'restore') {
                            _setMealCancelled(index, false);
                          } else if (action == 'delete') {
                            _removeMeal(index);
                          }
                        },
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: meal.cancelled ? 'restore' : 'cancel',
                            child: Text(
                              meal.cancelled
                                  ? 'Rétablir le repas'
                                  : 'Annuler le repas',
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'delete',
                            child: Text('Supprimer définitivement'),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
            const SizedBox(height: 4),
            const Text(
              'Le statut suit l’heure prévue et ne confirme pas la distribution. '
              'N1 : volume à confirmer avant de calculer les grammes.',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmAndSend(
    BuildContext context,
    String actuator,
    String action,
    String label,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmation Opérateur'),
        content: Text(
          'Voulez-vous vraiment exécuter la commande suivante ?\n\n'
          '• Bassin : ${controller.tank.name}\n'
          '• Actionneur : $actuator\n'
          '• Action : $label\n'
          '• Validité : 30 secondes (QoS 1)',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirmer l\'envoi'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await controller.sendActuatorCommand(actuator, action);
      } catch (error) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Impossible d\'envoyer la commande : $error'),
            ),
          );
        }
      }
    }
  }

  Widget _manualControlCard() {
    final isOperator = controller.currentUser?.isOperator ?? false;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Contrôle Manuel Actionneur',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                Chip(
                  label: Text(
                    isOperator ? 'OPÉRATEUR' : 'LECTURE SEULE',
                    style: const TextStyle(fontSize: 11),
                  ),
                  backgroundColor: isOperator
                      ? Colors.blue.withValues(alpha: 0.15)
                      : Colors.grey.withValues(alpha: 0.2),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (!isOperator)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'Votre rôle ne permet pas d\'actionner les équipements. Connectez-vous en tant que Technicien.',
                  style: TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.red[700],
                    ),
                    onPressed: isOperator
                        ? () => _confirmAndSend(
                            context,
                            'feeder',
                            'CLOSE',
                            'ARRÊT NOURRISSAGE',
                          )
                        : null,
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: const Text('Fermer Feeder'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.green[700],
                    ),
                    onPressed: isOperator
                        ? () => _confirmAndSend(
                            context,
                            'feeder',
                            'OPEN',
                            'OUVERTURE FEEDER',
                          )
                        : null,
                    icon: const Icon(Icons.play_circle_outline),
                    label: const Text('Ouvrir Feeder'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.grey[100],
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Journal ACK : ${controller.lastCommandAck}',
                style: TextStyle(fontSize: 12, color: Colors.grey[800]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _feedingPlanCard(),
        const SizedBox(height: 12),
        _manualControlCard(),
      ],
    );
  }
}

enum _MealStatus { cancelled, passed, next, upcoming }
