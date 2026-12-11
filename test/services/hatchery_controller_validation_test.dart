import 'package:flutter_test/flutter_test.dart';
import 'package:fishapp/services/hatchery_controller.dart';

void main() {
  group('HatcheryController input validation', () {
    test(
      'rejects unsupported alert levels before accessing Firebase',
      () async {
        final controller = HatcheryController();
        addTearDown(controller.dispose);

        await expectLater(
          controller.createAlert(level: 'INFO', message: 'Test alert'),
          throwsArgumentError,
        );
      },
    );

    test('rejects empty and oversized alert messages', () async {
      final controller = HatcheryController();
      addTearDown(controller.dispose);

      await expectLater(
        controller.createAlert(level: 'WARNING', message: '  '),
        throwsArgumentError,
      );
      await expectLater(
        controller.createAlert(level: 'WARNING', message: 'a' * 501),
        throwsArgumentError,
      );
    });

    test('rejects tank settings outside Firestore limits', () async {
      final controller = HatcheryController();
      addTearDown(controller.dispose);

      await expectLater(
        controller.createTank('a' * 101, 'AUTO'),
        throwsArgumentError,
      );
      await expectLater(
        controller.createTank('Tank', 'm' * 51),
        throwsArgumentError,
      );
    });
  });
}
