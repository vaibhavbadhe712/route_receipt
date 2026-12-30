import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:route_receipt/route_receipt.dart';

void main() {
  test(
    'same event from two channels shares the exact in-flight Future',
    () async {
      final c = ReceiptController();
      final a = c.open(
        destination: 'order/42',
        eventId: 'm1',
        source: ReceiptSource.push,
      );
      final b = c.open(
        destination: 'order/42',
        eventId: 'm1',
        source: ReceiptSource.link,
      );
      expect(identical(a, b), isTrue);
      expect(c.phase, ReceiptPhase.waiting);
      expect(c.cancel(), isTrue);
      expect((await b).outcome, ReceiptOutcome.cancelled);
      expect((await a).source, ReceiptSource.push);
      c.dispose();
    },
  );

  test(
    'distinct destinations, scopes and deliberate repeats supersede',
    () async {
      final c = ReceiptController();
      final first = c.open(destination: 'item/1', eventId: 'same', scope: 'a');
      final second = c.open(destination: 'item/1', eventId: 'same', scope: 'b');
      final third = c.open(destination: 'item/2', eventId: 'same', scope: 'b');
      final fourth = c.open(destination: 'item/2');
      final fifth = c.open(destination: 'item/2');
      for (final r in [first, second, third, fourth]) {
        expect((await r).outcome, ReceiptOutcome.superseded);
      }
      c.dispose();
      expect((await fifth).outcome, ReceiptOutcome.cancelled);
      expect(() => c.open(destination: 'new'), throwsStateError);
    },
  );

  test(
    'malformed identifiers fail before replacing a valid pending intent',
    () async {
      final c = ReceiptController();
      final first = c.open(destination: 'order/42');
      for (final bad in [
        '',
        '../admin',
        'order//42',
        'https://example.org',
        '/order/1',
        'orders/1?q=x',
        'o/%2f',
        'x' * 257,
      ]) {
        expect(() => c.open(destination: bad), throwsArgumentError);
      }
      expect(() => c.open(destination: 'a', scope: '  '), throwsArgumentError);
      expect(
        () => c.open(destination: 'a', eventId: 'a\nb'),
        throwsArgumentError,
      );
      expect(c.checkpoint!['destination'], 'order/42');
      c.dispose();
      expect((await first).outcome, ReceiptOutcome.cancelled);
    },
  );

  test('invalid runtime limits fail in release too', () {
    expect(() => ReceiptController(maxAttempts: 0), throwsArgumentError);
    expect(
      () => ReceiptController(lifetime: Duration.zero),
      throwsArgumentError,
    );
    expect(
      () => ReceiptController(paintTimeout: Duration.zero),
      throwsArgumentError,
    );
    expect(() => ReceiptController(maxRecent: 0), throwsArgumentError);
    expect(
      () => ReceiptController(dedupeWindow: const Duration(seconds: -1)),
      throwsArgumentError,
    );
  });

  test('absolute expiry also applies while no host is mounted', () {
    fakeAsync((time) {
      final c = ReceiptController(
        lifetime: const Duration(seconds: 3),
        clock: () => DateTime.utc(2026).add(time.elapsed),
      );
      c.open(
        destination: 'secret/1',
        eventId: 'sensitive-id',
        scope: 'test-user',
      );
      time.elapse(const Duration(seconds: 3));
      expect(c.last!.outcome, ReceiptOutcome.expired);
      expect(c.last!.elapsed.inSeconds, 3);
      expect(
        c.last.toString(),
        isNot(contains(RegExp('secret|sensitive|test-user'))),
      );
      expect(c.checkpoint, isNull);
      expect(c.retry(), isFalse);
      c.dispose();
    });
  });

  test('JSON checkpoint keeps original deadline across a restart', () {
    fakeAsync((time) {
      ReceiptController make() => ReceiptController(
        lifetime: const Duration(seconds: 10),
        clock: () => DateTime.utc(2026).add(time.elapsed),
      );
      final a = make();
      a.open(destination: 'order/1', eventId: 'msg', scope: 'alice');
      final data = jsonDecode(jsonEncode(a.checkpoint)) as Map<String, dynamic>;
      time.elapse(const Duration(seconds: 7));
      a.dispose();
      final b = make();
      b.restore(data);
      expect(b.checkpoint, data);
      expect(() => b.restore(data), throwsStateError);
      time.elapse(const Duration(seconds: 3));
      expect(b.last!.outcome, ReceiptOutcome.expired);
      b.dispose();
      final c = make();
      c.restore(data);
      expect(c.last!.outcome, ReceiptOutcome.expired);
      expect(c.phase, ReceiptPhase.idle);
      c.dispose();
    });
  });

  test('bad or downgraded checkpoints fail closed', () {
    final c = ReceiptController();
    c.open(destination: 'a', scope: 'a');
    final data = c.checkpoint!;
    c.cancel();
    for (final invalid in [
      {...data, 'v': 2},
      {...data, 'source': 'unknown'},
      {...data, 'attempts': -1},
      {...data, 'deadline': 0},
      {...data, 'scope': 45},
      {...data}..remove('scope'),
      {...data, 'destination': '../orders'},
      <String, Object?>{},
    ]) {
      expect(() => c.restore(invalid), throwsFormatException);
    }
    c.dispose();
  });
}
