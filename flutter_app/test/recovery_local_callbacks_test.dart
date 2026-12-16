import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:notes_ecosistema/src/domain/recovery_journal.dart';

void main() {
  test(
    'preexisting callback prevents snapshot and delays pending recovery',
    () async {
      final gate = RecoveryExecutionGate();
      final pendingIo = Completer<void>();
      final evidence = <String>[];
      final callback = gate.runLocal(() async {
        await pendingIo.future;
        evidence.add('local write and editor launch');
      }, unavailable: () => fail('local callback should be admitted'));
      final recovery = Object();
      expect(gate.tryBegin(recovery), isFalse);
      var idle = false;
      final afterIdle = gate.idle.then((_) => idle = true);
      expect(idle, isFalse);
      expect(evidence, isEmpty);
      pendingIo.complete();
      await callback;
      await afterIdle;
      expect(gate.tryBegin(recovery), isTrue);
      evidence.add('snapshot');
      gate.end(recovery);
      expect(evidence, ['local write and editor launch', 'snapshot']);
    },
  );

  for (final phase in ['snapshot', 'restore', 'rollback', 'pending recovery']) {
    test('new callbacks do not queue during $phase', () async {
      final gate = RecoveryExecutionGate();
      final recovery = Object();
      expect(gate.tryBegin(recovery), isTrue);
      var invoked = false;
      final allowed = await gate.runLocal(() async {
        invoked = true;
        return true;
      }, unavailable: () => false);
      expect(allowed, isFalse);
      gate.end(recovery);
      await gate.idle;
      expect(invoked, isFalse);
    });
  }

  test('recovery waits for every previously admitted callback', () async {
    final gate = RecoveryExecutionGate();
    final firstWork = Completer<void>();
    final secondWork = Completer<void>();
    final recovery = Object();
    final first = gate.runLocal(() => firstWork.future,
        unavailable: () => fail('first callback declined'));
    final second = gate.runLocal(() => secondWork.future,
        unavailable: () => fail('second callback declined'));
    firstWork.complete();
    await first;
    expect(gate.tryBegin(recovery), isFalse);
    secondWork.complete();
    await second;
    expect(gate.tryBegin(recovery), isTrue);
    gate.end(recovery);
  });

  test(
    'an error releases the local lease and preserves the original error',
    () async {
      final gate = RecoveryExecutionGate();
      final error = StateError('synthetic write failure');
      await expectLater(
        gate.runLocal<void>(
          () async => throw error,
          unavailable: () => fail('local callback should be admitted'),
        ),
        throwsA(same(error)),
      );
      final recovery = Object();
      expect(gate.tryBegin(recovery), isTrue);
      gate.end(recovery);
    },
  );
}
