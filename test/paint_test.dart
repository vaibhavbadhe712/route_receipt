import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:route_receipt/route_receipt.dart';

const order = 'orders/42';

class Harness {
  Harness({ReceiptController? controller})
    : c = controller ?? ReceiptController();
  final ReceiptController c;
  final nav = GlobalKey<NavigatorState>();
  final sent = <RouteAttempt>[];
  final body = ValueNotifier<Widget>(const SizedBox());
  bool ready = true;
  String? scope;
  void Function(RouteAttempt)? handler;

  Widget target({
    String? ticket,
    String destination = order,
    bool loaded = true,
    bool offstage = false,
    bool ticking = true,
    double size = 80,
  }) {
    return Offstage(
      offstage: offstage,
      child: Center(
        child: TickerMode(
          enabled: ticking,
          child: ReceiptTarget(
            controller: c,
            ticket: ticket ?? sent.last.ticket,
            destination: destination,
            ready: loaded,
            child: SizedBox.square(
              dimension: size,
              child: const ColoredBox(color: Color(0xff0072ff)),
            ),
          ),
        ),
      ),
    );
  }

  PageRouteBuilder<void> route(Widget child, {bool opaque = true}) =>
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => child,
        opaque: opaque,
        transitionDuration: const Duration(milliseconds: 250),
        reverseTransitionDuration: const Duration(milliseconds: 250),
      );

  Future<void> mount(WidgetTester t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpWidget(
      ReceiptHost(
        controller: c,
        ready: ready,
        scope: scope,
        onNavigate: (a) {
          sent.add(a);
          handler?.call(a);
        },
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Navigator(
            key: nav,
            onGenerateRoute: (_) => route(
              ValueListenableBuilder<Widget>(
                valueListenable: body,
                builder: (_, w, _) => w,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    c.dispose();
    body.dispose();
  }
}

void main() {
  testWidgets('cold request waits for login and correctly scoped account', (
    t,
  ) async {
    final h = Harness()..ready = false;
    final r = h.c.open(destination: order, scope: 'alice');
    await h.mount(t);
    expect(h.sent, isEmpty);
    h.ready = true;
    await h.mount(t);
    expect(h.sent, isEmpty);
    h.scope = 'alice';
    await h.mount(t);
    expect(h.sent, hasLength(1));
    expect(h.c.phase, ReceiptPhase.navigating);
    h.body.value = h.target();
    await t.pump();
    expect(h.c.last?.outcome, ReceiptOutcome.painted);
    expect((await r).attempts, 1);
    await h.close(t);
  });

  testWidgets('a different user never receives the navigation command', (
    t,
  ) async {
    final h = Harness()..scope = 'bob';
    h.c.open(destination: order, scope: 'alice');
    await h.mount(t);
    expect(h.sent, isEmpty);
    expect(h.c.last?.outcome, ReceiptOutcome.wrongScope);
    await h.close(t);
  });

  testWidgets('a scope switch blocks a pending paint in that frame', (t) async {
    final h = Harness()..scope = 'alice';
    h.c.open(destination: order, scope: 'alice');
    await h.mount(t);
    h.body.value = h.target();
    h.scope = 'bob';
    await h.mount(t);
    expect(h.c.last?.outcome, ReceiptOutcome.wrongScope);
    await h.close(t);
  });

  testWidgets('route command is insufficient without a matching ready paint', (
    t,
  ) async {
    final h = Harness();
    h.c.open(destination: order);
    await h.mount(t);
    for (final w in [
      h.target(loaded: false),
      h.target(ticket: 'wrong'),
      h.target(destination: 'orders/43'),
      h.target(ticking: false),
      h.target(size: 0),
      h.target(offstage: true),
    ]) {
      h.body.value = w;
      await t.pump();
      expect(h.c.last, isNull);
    }
    h.body.value = h.target();
    await t.pump();
    expect(h.c.last?.outcome, ReceiptOutcome.painted);
    await h.close(t);
  });

  testWidgets('does not count an offstage subtree just because it was built', (
    t,
  ) async {
    final h = Harness();
    h.c.open(destination: order);
    await h.mount(t);
    final hidden = ValueNotifier(true);
    h.body.value = ValueListenableBuilder<bool>(
      valueListenable: hidden,
      child: h.target(),
      builder: (_, value, child) => Offstage(offstage: value, child: child),
    );
    await t.pumpAndSettle();
    expect(h.c.last, isNull);
    hidden.value = false;
    await t.pumpAndSettle();
    expect(h.c.last?.outcome, ReceiptOutcome.painted);
    await h.close(t);
    hidden.dispose();
  });

  testWidgets('pushed route waits for entrance completion, not for pop', (
    t,
  ) async {
    final h = Harness();
    await h.mount(t);
    h.handler = (a) => h.nav.currentState!.push(h.route(h.target()));
    h.c.open(destination: order);
    await t.pump();
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(h.c.last, isNull);
    await t.pumpAndSettle();
    expect(h.c.last?.outcome, ReceiptOutcome.painted);
    expect(h.nav.currentState!.canPop(), isTrue);
    await h.close(t);
  });

  testWidgets('a nonopaque route covering the target suppresses confirmation', (
    t,
  ) async {
    final h = Harness();
    h.c.open(destination: order);
    await h.mount(t);
    h.nav.currentState!.push(h.route(const SizedBox(), opaque: false));
    await t.pumpAndSettle();
    h.body.value = h.target();
    await t.pumpAndSettle();
    expect(h.c.last, isNull);
    h.nav.currentState!.pop();
    await t.pumpAndSettle();
    expect(h.c.last?.outcome, ReceiptOutcome.painted);
    await h.close(t);
  });

  testWidgets('inactive app neither dispatches nor confirms until resumed', (
    t,
  ) async {
    final h = Harness();
    await h.mount(t);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    h.c.open(destination: order);
    await t.pump();
    expect(h.sent, isEmpty);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(h.sent, hasLength(1));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    h.body.value = h.target();
    await t.pump();
    expect(h.c.last, isNull);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(h.sent, hasLength(1));
    expect(h.c.last?.outcome, ReceiptOutcome.painted);
    await h.close(t);
  });

  testWidgets('a timeout stops the ticket, manual retry creates a fresh one', (
    t,
  ) async {
    final h = Harness(
      controller: ReceiptController(paintTimeout: const Duration(seconds: 1)),
    );
    h.c.open(destination: order);
    await h.mount(t);
    final old = h.sent.single.ticket;
    await t.pump(const Duration(seconds: 1));
    expect(h.c.phase, ReceiptPhase.stalled);
    expect(h.c.retry(), isTrue);
    await t.pump();
    expect(h.sent.last.ticket, isNot(old));
    expect(h.c.cancel(ticket: old), isFalse);
    expect(h.c.reject(old), isFalse);
    h.body.value = h.target(ticket: old);
    await t.pump();
    expect(h.c.last, isNull);
    h.body.value = h.target();
    await t.pump();
    expect(h.c.last?.outcome, ReceiptOutcome.painted);
    expect(h.c.last?.attempts, 2);
    await h.close(t);
  });

  testWidgets('attempt budget terminates without an automatic retry loop', (
    t,
  ) async {
    final h = Harness(
      controller: ReceiptController(
        maxAttempts: 2,
        paintTimeout: const Duration(seconds: 2),
      ),
    );
    h.c.open(destination: order);
    await h.mount(t);
    await t.pump(const Duration(seconds: 3));
    expect(h.sent, hasLength(1));
    expect(h.c.retry(), isTrue);
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    expect(h.c.last?.outcome, ReceiptOutcome.timedOut);
    expect(h.c.retry(), isFalse);
    await h.close(t);
  });

  testWidgets('late paint cannot complete a newer tap to the same screen', (
    t,
  ) async {
    final h = Harness();
    final first = h.c.open(destination: order, eventId: 'm1');
    await h.mount(t);
    h.body.value = h.target();
    h.c.open(destination: order, eventId: 'm2');
    await t.pump();
    expect((await first).outcome, ReceiptOutcome.superseded);
    expect(h.c.phase, ReceiptPhase.navigating);
    expect(h.sent, hasLength(2));
    h.body.value = h.target();
    await t.pump();
    expect(h.c.last?.outcome, ReceiptOutcome.painted);
    await h.close(t);
  });

  testWidgets(
    'deduplication is bounded, time limited and does not eject newer work',
    (t) async {
      var now = DateTime.utc(2026);
      final h = Harness(
        controller: ReceiptController(clock: () => now, maxRecent: 1),
      );
      Future<RouteReceipt> open(String id) =>
          h.c.open(destination: order, eventId: id);
      open('one');
      await h.mount(t);
      h.body.value = h.target();
      await t.pump();
      open('two');
      final hit = await open('one');
      expect(hit.outcome, ReceiptOutcome.duplicate);
      await t.pump();
      expect(h.sent, hasLength(2));
      h.body.value = h.target();
      await t.pump();
      open('one');
      await t.pump();
      expect(h.sent, hasLength(3));
      h.c.cancel();
      now = now.add(const Duration(minutes: 3));
      open('two');
      await t.pump();
      expect(h.sent, hasLength(4));
      await h.close(t);
    },
  );

  testWidgets('failed records can be retried with the same event ID', (
    t,
  ) async {
    final h = Harness();
    h.c.open(destination: order, eventId: '1');
    await h.mount(t);
    expect(h.c.reject(h.sent.last.ticket), isTrue);
    expect(h.c.last?.outcome, ReceiptOutcome.rejected);
    h.c.open(destination: order, eventId: '1');
    await t.pump();
    expect(h.sent, hasLength(2));
    await h.close(t);
  });

  testWidgets('a synchronous router exception is observable and terminal', (
    t,
  ) async {
    final h = Harness()..handler = (_) => throw StateError('missing route');
    h.c.open(destination: order);
    await h.mount(t);
    expect(t.takeException(), isA<StateError>());
    expect(h.c.last?.outcome, ReceiptOutcome.dispatchFailed);
    await h.close(t);
  });

  testWidgets('restart keeps the attempt budget but rotates the ticket', (
    t,
  ) async {
    final h = Harness();
    h.c.open(destination: order);
    await h.mount(t);
    final saved = h.c.checkpoint!;
    await h.close(t);
    final next = Harness();
    next.c.restore(saved);
    await next.mount(t);
    expect(next.sent.single.number, 2);
    expect(next.sent.single.ticket, isNot(h.sent.single.ticket));
    await next.close(t);
  });
}
