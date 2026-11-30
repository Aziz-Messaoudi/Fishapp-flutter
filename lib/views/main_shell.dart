import 'package:material_ui/material_ui.dart';

import '../services/hatchery_controller.dart';
import 'dashboard_tab.dart';
import 'alerts_tab.dart';

class MainShell extends StatefulWidget {
  final HatcheryController controller;
  const MainShell({super.key, required this.controller});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final user = widget.controller.currentUser!;
    final unackedCount = widget.controller.alerts
        .where((a) => !a.isAcknowledged)
        .length;

    final pages = [
      DashboardTab(controller: widget.controller),
      AlertsTab(controller: widget.controller),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.controller.tank.name,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            Text(
              '${user.name} • ${user.roleLabel}',
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          Tooltip(
            message: widget.controller.connectionStatusMessage,
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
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
          Expanded(child: pages[_tabIndex]),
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
