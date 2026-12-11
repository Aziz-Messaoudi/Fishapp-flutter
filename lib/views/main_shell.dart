import 'package:material_ui/material_ui.dart';

import '../services/hatchery_controller.dart';
import 'dashboard_tab.dart';
import 'alerts_tab.dart';
import 'feeding_controls_tab.dart';

class MainShell extends StatefulWidget {
  final HatcheryController controller;
  const MainShell({super.key, required this.controller});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _tabIndex = 0;

  Future<void> _createInvite() async {
    final emailController = TextEditingController();
    var role = 'technician';
    try {
      final invite = await showDialog<Map<String, String>>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Inviter un employé'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: emailController,
                  keyboardType: TextInputType.emailAddress,
                  maxLength: 254,
                  decoration: const InputDecoration(
                    labelText: 'E-mail professionnel',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: role,
                  decoration: const InputDecoration(labelText: 'Rôle'),
                  items: const [
                    DropdownMenuItem(
                      value: 'technician',
                      child: Text('Technicien'),
                    ),
                    DropdownMenuItem(
                      value: 'manager',
                      child: Text('Gestionnaire'),
                    ),
                    DropdownMenuItem(
                      value: 'biologist',
                      child: Text('Biologiste'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) setDialogState(() => role = value);
                  },
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Annuler'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, {
                  'email': emailController.text,
                  'role': role,
                }),
                child: const Text('Créer le code'),
              ),
            ],
          ),
        ),
      );
      if (invite == null) return;

      final code = await widget.controller.createInvite(
        email: invite['email']!,
        role: invite['role']!,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Code créé'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Envoyez ce code à la personne invitée. Il expire dans 24 heures '
                'et ne sera plus affiché.',
              ),
              const SizedBox(height: 12),
              SelectableText(
                code,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.5,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Fermer'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Impossible de créer l’invitation : $error')),
        );
      }
    } finally {
      emailController.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCompact = MediaQuery.sizeOf(context).width < 600;
    final user = widget.controller.currentUser!;
    final unackedCount = widget.controller.alerts
        .where((a) => !a.isAcknowledged)
        .length;

    final pages = [
      DashboardTab(controller: widget.controller),
      FeedingControlsTab(controller: widget.controller),
      AlertsTab(controller: widget.controller),
    ];

    return Scaffold(
      appBar: AppBar(
        titleSpacing: isCompact ? 8 : null,
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.controller.tank.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            if (!isCompact)
              Text(
                '${user.name} • ${user.roleLabel}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
          ],
        ),
        actions: [
          if (user.role == StaffRole.manager)
            IconButton(
              tooltip: 'Inviter un employé',
              onPressed: _createInvite,
              icon: const Icon(Icons.person_add_alt_1),
            ),
          Tooltip(
            message: widget.controller.connectionStatusMessage,
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
              padding: EdgeInsets.symmetric(
                horizontal: isCompact ? 8 : 10,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: widget.controller.isConnected
                    ? Colors.green.withValues(alpha: 0.15)
                    : Colors.red.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.circle,
                    size: 10,
                    color: widget.controller.isConnected
                        ? Colors.green
                        : Colors.red,
                  ),
                  const SizedBox(width: 6),
                  if (!isCompact)
                    Text(
                      widget.controller.isConnected
                          ? 'FIRESTORE OK'
                          : 'CLOUD HORS LIGNE',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: widget.controller.isConnected
                            ? Colors.green[800]
                            : Colors.red[800],
                      ),
                    ),
                ],
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Déconnexion',
            onPressed: widget.controller.logout,
          ),
        ],
      ),
      body: Column(
        children: [
          if (!widget.controller.isConnected)
            MaterialBanner(
              content: Text(
                widget.controller.firestoreError ??
                    widget.controller.connectionStatusMessage,
              ),
              actions: [
                TextButton(
                  onPressed: widget.controller.isConnecting
                      ? null
                      : widget.controller.startRealtimeSync,
                  child: Text(
                    widget.controller.isConnecting
                        ? 'CONNEXION...'
                        : 'RÉESSAYER',
                  ),
                ),
              ],
            ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1200),
                child: pages[_tabIndex],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'Supervision',
          ),
          const NavigationDestination(
            icon: Icon(Icons.restaurant_menu_outlined),
            selectedIcon: Icon(Icons.restaurant_menu),
            label: 'Repas & Contrôle',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: unackedCount > 0,
              label: Text('$unackedCount'),
              child: const Icon(Icons.notifications_outlined),
            ),
            selectedIcon: const Icon(Icons.notifications),
            label: 'Alertes & Incidents',
          ),
        ],
      ),
    );
  }
}
