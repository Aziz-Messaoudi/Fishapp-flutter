import 'package:fishapp/services/hatchery_controller.dart';
import 'package:fishapp/views/dashboard_tab.dart';
import 'package:fishapp/views/login_screen.dart';
import 'package:fishapp/views/main_shell.dart';
import 'package:fishapp/views/register_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('login card stays readable on a wide browser viewport', (
    tester,
  ) async {
    setViewport(tester, const Size(1440, 900));
    final controller = HatcheryController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(home: LoginScreen(controller: controller)),
    );

    expect(
      tester.getSize(find.byType(Card).first).width,
      lessThanOrEqualTo(480),
    );
  });

  testWidgets('registration card stays readable on a wide browser viewport', (
    tester,
  ) async {
    setViewport(tester, const Size(1440, 900));
    final controller = HatcheryController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(home: RegisterScreen(controller: controller)),
    );

    expect(
      tester.getSize(find.byType(Card).first).width,
      lessThanOrEqualTo(480),
    );
  });

  testWidgets('main browser layout fits a narrow viewport', (tester) async {
    setViewport(tester, const Size(320, 800));
    final controller = HatcheryController()
      ..currentUser = StaffMember(
        name: 'Technician',
        email: 'tech@example.com',
        role: StaffRole.technician,
      )
      ..isConnected = true;
    controller.tanks.add(controller.tank);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(home: MainShell(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Alertes & Incidents'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard content is capped on a wide browser viewport', (
    tester,
  ) async {
    setViewport(tester, const Size(1440, 900));
    final controller = HatcheryController()
      ..currentUser = StaffMember(
        name: 'Technician',
        email: 'tech@example.com',
        role: StaffRole.technician,
      )
      ..isConnected = true;
    controller.tanks.add(controller.tank);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(home: MainShell(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.byType(DashboardTab)).width,
      lessThanOrEqualTo(1200),
    );
  });

  testWidgets('meal planning and manual control have a dedicated tab', (
    tester,
  ) async {
    setViewport(tester, const Size(390, 844));
    final controller = HatcheryController()
      ..currentUser = StaffMember(
        name: 'Technician',
        email: 'tech@example.com',
        role: StaffRole.technician,
      )
      ..isConnected = true;
    controller.tanks.add(controller.tank);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(home: MainShell(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Planning des repas'), findsNothing);
    await tester.tap(find.text('Repas & Contrôle'));
    await tester.pumpAndSettle();
    expect(find.text('Planning des repas'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Contrôle Manuel Actionneur'),
      400,
      scrollable: find.byType(Scrollable).first,
    );

    expect(find.text('Contrôle Manuel Actionneur'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
