import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receipt_lab/ingress.dart';
import 'package:receipt_lab/main.dart';
import 'package:receipt_lab/quick_start.dart' show QuickStart;
import 'package:route_receipt/route_receipt.dart';

Future<void> launch(
  WidgetTester t, {
  Size screen = const Size(1200, 900),
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = screen;
  addTearDown(t.view.reset);
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await t.pumpWidget(const ReceiptLab());
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, String text) async {
  final f = find.text(text);
  await t.ensureVisible(f);
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> finishLoad(WidgetTester t) async {
  await t.pump(const Duration(seconds: 1));
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'README quick start confirms an order and works again after Back',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(const QuickStart());
      await t.pumpAndSettle();
      final c = t.widget<ReceiptHost>(find.byType(ReceiptHost)).controller;
      for (var i = 0; i < 2; i++) {
        final previous = c.last;
        await tap(t, 'Open order #42');
        expect(find.text('Order #42'), findsOneWidget);
        expect(c.last?.outcome, ReceiptOutcome.painted);
        expect(identical(c.last, previous), isFalse);
        await t.pageBack();
        await t.pumpAndSettle();
        expect(find.text('Open order #42'), findsOneWidget);
      }
    },
  );

  test('only canonical HTTPS order paths on the demo origin are accepted', () {
    final c = ReceiptController();
    final input = OrderIngress(c);
    for (final url in [
      'http://shop.example.com/orders/42',
      'https://user@shop.example.com/orders/42',
      'https://shop.example.com:8443/orders/42',
      'https://shop.example.com.evil.test/orders/42',
      'https://shop.example.com/orders/42?redirect=x',
      'https://shop.example.com/orders/42#x',
      'https://shop.example.com/orders/4%2f2',
      'https://shop.example.com/orders/0',
      'https://shop.example.com/orders/42/delete',
    ]) {
      expect(input.link(Uri.parse(url)), isNull);
    }
    expect(
      input.link(Uri.parse('https://shop.example.com/orders/42')),
      isNotNull,
    );
    expect(c.checkpoint!['destination'], 'orders/42');
    c.dispose();
  });

  test('unrecognized push data cannot replace an existing request', () {
    final c = ReceiptController();
    final input = OrderIngress(c);
    const valid = {'type': 'order', 'order': '42', 'audience': 'alice'};
    input.notification(valid, messageId: 'm1');
    expect(input.notification({...valid, 'type': 'execute'}), isNull);
    expect(input.notification({...valid, 'order': '3/4'}), isNull);
    expect(input.notification({...valid, 'audience': ''}), isNull);
    expect(input.notification(valid, messageId: ' '), isNull);
    expect(c.checkpoint!['eventId'], 'm1');
    c.dispose();
  });

  testWidgets(
    'tap before login waits, then go_router delivers the correct order',
    (t) async {
      await launch(t);
      await tap(t, 'Login required');
      expect(find.text('Waiting'), findsOneWidget);
      await tap(t, 'Sign in as Alice');
      expect(find.text('Painted'), findsNothing);
      await finishLoad(t);
      expect(find.text('Order #42'), findsOneWidget);
      expect(find.text('Painted'), findsOneWidget);
      await tap(t, 'Reset');
      expect(find.text('Idle'), findsOneWidget);
    },
  );

  testWidgets('two callbacks share one go_router dispatch on a small display', (
    t,
  ) async {
    await launch(t, screen: const Size(360, 800));
    await tap(t, 'Duplicate taps');
    await finishLoad(t);
    expect(find.text('Both taps share one request.'), findsOneWidget);
    expect(find.text('Painted'), findsOneWidget);
    expect(find.text('1'), findsNWidgets(2));
  });

  testWidgets(
    'retry at the same URL uses a fresh ticket and the right record',
    (t) async {
      await launch(t);
      await tap(t, 'Wrong order');
      await finishLoad(t);
      expect(find.text('Order #41'), findsOneWidget);
      expect(find.text('Painted'), findsNothing);
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      await tap(t, 'Retry order #42');
      await finishLoad(t);
      expect(find.text('Order #42'), findsOneWidget);
      expect(find.text('Painted'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
    },
  );

  testWidgets('a different audience gets no go_router command', (t) async {
    await launch(t);
    await tap(t, 'Account switch');
    expect(find.text('Blocked'), findsOneWidget);
    expect(find.text('Order #42'), findsNothing);
    expect(find.text('0'), findsNWidgets(2));
  });
}
