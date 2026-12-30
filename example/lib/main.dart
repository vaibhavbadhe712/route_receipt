import 'dart:async';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:route_receipt/route_receipt.dart';
import 'ingress.dart';

void main() => runApp(const ReceiptLab());

const ink = Color(0xff102D30);
const muted = Color(0xff52676A);
const green = Color(0xff087661);
const lime = Color(0xffCEFA84);
const line = Color(0xffDCE5E2);
const pale = Color(0xffF3F7F4);
const amber = Color(0xff93481C);

const cases = [
  (
    Icons.lock_open_rounded,
    'Login required',
    'Hold the tap until sign-in finishes.',
  ),
  (
    Icons.copy_all_rounded,
    'Duplicate taps',
    'Send the same notification twice.',
  ),
  (
    Icons.sync_problem_rounded,
    'Wrong order',
    'Load #41 first, then retry for #42.',
  ),
  (
    Icons.person_off_outlined,
    'Account switch',
    'Try to open Alice’s order as Bob.',
  ),
];

class ReceiptLab extends StatefulWidget {
  const ReceiptLab({super.key});
  @override
  State<ReceiptLab> createState() => _ReceiptLabState();
}

class _ReceiptLabState extends State<ReceiptLab> {
  final c = ReceiptController(paintTimeout: const Duration(seconds: 3));
  late final input = OrderIngress(c);
  int? selected;
  int run = 0;
  int commands = 0;
  bool ready = true;
  String? scope = 'alice';
  String? wrongTicket;
  bool coalesced = false;

  late final router = GoRouter(
    initialLocation: '/',
    overridePlatformDefaultLocation: true,
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const _Surface(
          icon: Icons.notifications_none_rounded,
          title: 'Waiting for a tap',
          message: 'Choose a scenario to send an order notification.',
        ),
      ),
      GoRoute(
        path: '/orders/:id',
        pageBuilder: (context, state) {
          final ticket = state.extra is String ? state.extra as String : null;
          return CustomTransitionPage<void>(
            key: ValueKey(ticket ?? state.uri.path),
            transitionDuration: const Duration(milliseconds: 280),
            reverseTransitionDuration: Duration.zero,
            transitionsBuilder: (_, animation, _, child) =>
                FadeTransition(opacity: animation, child: child),
            child: _Order(
              controller: c,
              ticket: ticket,
              order: state.pathParameters['id']!,
              wrong: ticket != null && ticket == wrongTicket,
            ),
          );
        },
      ),
    ],
  );

  @override
  void dispose() {
    router.dispose();
    c.dispose();
    super.dispose();
  }

  void reset() {
    c.cancel();
    c.clearHistory();
    router.go('/');
    setState(() {
      selected = null;
      ready = true;
      commands = 0;
      scope = 'alice';
      wrongTicket = null;
      coalesced = false;
    });
  }

  void start(int index) {
    reset();
    setState(() {
      selected = index;
      ready = index != 0;
      scope = index == 0
          ? null
          : index == 3
          ? 'bob'
          : 'alice';
      run++;
    });
    const payload = {'type': 'order', 'order': '42', 'audience': 'alice'};
    final first = input.notification(payload, messageId: 'tap-$run');
    if (index == 1) {
      coalesced = identical(
        first,
        input.notification(payload, messageId: 'tap-$run'),
      );
    }
  }

  void navigate(RouteAttempt a) {
    setState(() {
      commands++;
      wrongTicket = selected == 2 && a.number == 1 ? a.ticket : null;
    });
    router.go('/${a.destination}', extra: a.ticket);
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Route Receipt',
    debugShowCheckedModeBanner: false,
    routerConfig: router,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: green),
      scaffoldBackgroundColor: pale,
    ),
    builder: (context, child) => ReceiptHost(
      controller: c,
      ready: ready,
      scope: scope,
      onNavigate: navigate,
      child: Scaffold(
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, b) {
              final narrow = b.maxWidth < 840;
              final edge = narrow ? 16.0 : 40.0;
              final lab = ListenableBuilder(
                listenable: c,
                builder: (context, _) => panel(child!, narrow),
              );
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(edge, narrow ? 16 : 28, edge, 22),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1000),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                color: ink,
                                borderRadius: BorderRadius.all(
                                  Radius.circular(12),
                                ),
                              ),
                              child: Padding(
                                padding: EdgeInsets.all(9),
                                child: Icon(
                                  Icons.done_all_rounded,
                                  color: lime,
                                  size: 23,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Route Receipt',
                                style: TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -.7,
                                  color: ink,
                                ),
                              ),
                            ),
                            if (!narrow)
                              const Flexible(
                                child: Text(
                                  'Flutter  /  go_router     •     v0.1.0',
                                  style: TextStyle(color: muted, fontSize: 14),
                                ),
                              ),
                            if (!narrow) const SizedBox(width: 24),
                            TextButton.icon(
                              onPressed: reset,
                              icon: const Icon(Icons.refresh_rounded, size: 19),
                              label: const Text('Reset'),
                            ),
                          ],
                        ),
                        SizedBox(height: narrow ? 18 : 26),
                        const Divider(height: 1, color: line),
                        SizedBox(height: narrow ? 22 : 38),
                        if (narrow) ...[
                          intro(true),
                          const SizedBox(height: 18),
                          lab,
                        ] else
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 10, child: intro(false)),
                              const SizedBox(width: 48),
                              Expanded(flex: 11, child: lab),
                            ],
                          ),
                        SizedBox(height: narrow ? 20 : 36),
                        const Divider(height: 1, color: line),
                        const SizedBox(height: 16),
                        const Wrap(
                          spacing: 18,
                          runSpacing: 7,
                          children: [
                            Text(
                              'Built by Vaibhav Badhe',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: ink,
                              ),
                            ),
                            Text(
                              'Simulated inputs  /  Real Flutter routing and paint checks',
                              style: TextStyle(fontSize: 13, color: muted),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ),
  );

  Widget intro(bool narrow) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (!narrow) ...[
        const Text(
          'INTERACTIVE DEMO',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 2,
            color: green,
          ),
        ),
        const SizedBox(height: 12),
      ],
      Text(
        'Did the right screen open?',
        style: TextStyle(
          color: ink,
          fontSize: narrow ? 28 : 46,
          height: 1.08,
          fontWeight: FontWeight.w800,
          letterSpacing: narrow ? -.9 : -1.8,
        ),
      ),
      SizedBox(height: narrow ? 14 : 16),
      if (!narrow) ...[
        const Text(
          'Send a tap for order #42. A receipt needs the matching record to finish loading and paint.',
          style: TextStyle(color: muted, fontSize: 16, height: 1.45),
        ),
        const SizedBox(height: 22),
      ],
      if (narrow)
        LayoutBuilder(
          builder: (context, b) => Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (int i = 0; i < cases.length; i++)
                SizedBox(
                  width: b.maxWidth < 303 ? b.maxWidth : (b.maxWidth - 8) / 2,
                  child: option(i, true),
                ),
            ],
          ),
        )
      else
        for (int i = 0; i < cases.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: option(i, false),
          ),
    ],
  );

  Widget option(int i, bool narrow) {
    final active = selected == i;
    final item = cases[i];
    return Material(
      color: active ? const Color(0xffE3F4EB) : Colors.white,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: active ? green : line, width: active ? 1.5 : 1),
        borderRadius: BorderRadius.circular(15),
      ),
      child: InkWell(
        onTap: () => start(i),
        borderRadius: BorderRadius.circular(15),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: narrow ? 10 : 16,
            vertical: 13,
          ),
          child: Row(
            children: [
              Icon(
                item.$1,
                color: active ? green : muted,
                size: narrow ? 18 : 23,
              ),
              SizedBox(width: narrow ? 7 : 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.$2,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: ink,
                        fontSize: narrow ? 13 : 16,
                      ),
                    ),
                    if (!narrow)
                      Text(
                        item.$3,
                        style: const TextStyle(color: muted, fontSize: 13.5),
                      ),
                  ],
                ),
              ),
              if (!narrow)
                Icon(
                  active
                      ? Icons.radio_button_checked
                      : Icons.arrow_forward_rounded,
                  size: 19,
                  color: active ? green : muted,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget panel(Widget navigator, bool narrow) {
    final result = selected == null || c.phase != ReceiptPhase.idle
        ? null
        : c.last;
    final stalled = c.phase == ReceiptPhase.stalled;
    final ok = result?.outcome == ReceiptOutcome.painted;
    final blocked = result?.outcome == ReceiptOutcome.wrongScope;
    final label = selected == null
        ? 'Idle'
        : ok
        ? 'Painted'
        : blocked
        ? 'Blocked'
        : stalled
        ? 'No match'
        : result?.outcome.name ?? (ready ? 'Routing' : 'Waiting');
    final detail = selected == null
        ? 'No navigation request yet.'
        : ok
        ? 'Order #42 painted in ${result!.elapsed.inMilliseconds} ms.'
        : blocked
        ? 'Account mismatch. No route was opened.'
        : stalled
        ? 'Order #41 cannot confirm a request for #42.'
        : result != null
        ? 'Request ended. Select a scenario to try again.'
        : !ready
        ? 'The request is waiting for Alice to sign in.'
        : 'Waiting for a matching frame of order #42.';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: ink,
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [
          BoxShadow(
            color: Color(0x18102D30),
            blurRadius: 28,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.all(narrow ? 15 : 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.terminal_rounded, size: 21, color: lime),
                const SizedBox(width: 9),
                const Expanded(
                  child: Text(
                    'Live route',
                    style: TextStyle(
                      fontSize: 16,
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  selected == null ? '/' : '/orders/42',
                  style: const TextStyle(
                    color: Color(0xffC3D9D5),
                    fontSize: 14,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            ClipRRect(
              borderRadius: BorderRadius.circular(17),
              child: SizedBox(
                height: narrow ? 218 : 258,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    navigator,
                    if (!ready)
                      _Surface(
                        icon: Icons.lock_outline_rounded,
                        title: 'Sign in to continue',
                        message: 'Your order link is on hold.',
                        action: FilledButton(
                          onPressed: () => setState(() {
                            ready = true;
                            scope = 'alice';
                          }),
                          child: const Text('Sign in as Alice'),
                        ),
                      ),
                    if (blocked)
                      const _Surface(
                        icon: Icons.gpp_good_outlined,
                        title: 'Account mismatch',
                        message: 'Bob is signed in. This tap belongs to Alice.',
                      ),
                    if (stalled)
                      _Surface(
                        icon: Icons.sync_problem_rounded,
                        title: 'Wrong order loaded',
                        message: 'Expected #42. Received #41.',
                        action: FilledButton(
                          onPressed: c.retry,
                          child: const Text('Retry order #42'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 22),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Receipt',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: narrow ? 18 : 21,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: ok
                        ? lime
                        : blocked || stalled
                        ? const Color(0xffffd4a8)
                        : const Color(0xffDCEAE7),
                    borderRadius: BorderRadius.circular(50),
                  ),
                  child: Text(
                    label,
                    style: const TextStyle(
                      color: ink,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Text(
              detail,
              style: const TextStyle(
                fontSize: 15,
                height: 1.45,
                color: Color(0xffD7E7E4),
              ),
            ),
            if (coalesced)
              const Padding(
                padding: EdgeInsets.only(top: 5),
                child: Text(
                  'Both taps share one request.',
                  style: TextStyle(color: lime, fontSize: 14),
                ),
              ),
            const SizedBox(height: 18),
            const Divider(color: Color(0xff375553), height: 1),
            const SizedBox(height: 15),
            Row(
              children: [
                metric(
                  'Taps',
                  selected == null
                      ? 0
                      : selected == 1
                      ? 2
                      : 1,
                ),
                metric('Commands', commands),
                metric('Receipts', ok ? 1 : 0),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget metric(String label, int value) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$value',
          style: const TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 13, color: Color(0xffB4CDCA)),
        ),
      ],
    ),
  );
}

class _Order extends StatefulWidget {
  const _Order({
    required this.controller,
    required this.ticket,
    required this.order,
    required this.wrong,
  });
  final ReceiptController controller;
  final String? ticket;
  final String order;
  final bool wrong;
  @override
  State<_Order> createState() => _OrderState();
}

class _OrderState extends State<_Order> {
  Timer? load;
  String? actual;
  @override
  void initState() {
    super.initState();
    // Simulates a repository completing, never a navigation delay.
    load = Timer(
      const Duration(milliseconds: 900),
      () => setState(() => actual = widget.wrong ? '41' : widget.order),
    );
  }

  @override
  void dispose() {
    load?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ReceiptTarget(
    controller: widget.controller,
    ticket: widget.ticket,
    destination: 'orders/${actual ?? 'pending'}',
    ready: actual != null,
    child: actual == null
        ? const _Surface(
            icon: Icons.hourglass_top_rounded,
            title: 'Loading order…',
            message: 'The route opened. The record is still loading.',
          )
        : _Surface(
            icon: widget.wrong
                ? Icons.warning_amber_rounded
                : Icons.inventory_2_outlined,
            title: 'Order #$actual',
            message: widget.wrong
                ? 'This is the wrong record. No receipt yet.'
                : 'Ready for pickup  ·  2 items',
          ),
  );
}

class _Surface extends StatelessWidget {
  const _Surface({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.white,
    child: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(13),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: const BoxDecoration(
                color: Color(0xffE1F5E9),
                shape: BoxShape.circle,
              ),
              child: Padding(
                padding: const EdgeInsets.all(13),
                child: Icon(icon, color: green, size: 27),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 22,
                letterSpacing: -.5,
                fontWeight: FontWeight.w800,
                color: ink,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: muted, fontSize: 14),
            ),
            if (action != null) ...[const SizedBox(height: 12), action!],
          ],
        ),
      ),
    ),
  );
}
