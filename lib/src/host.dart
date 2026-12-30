part of '../route_receipt.dart';

/// Attaches a controller to the UI lifecycle. Place above the router, or
/// around the child of MaterialApp.builder. Attach one host per controller.
class ReceiptHost extends StatefulWidget {
  /// [onNavigate] must issue a synchronous command. Do asynchronous
  /// initialization before opening [ready], or on the target screen.
  const ReceiptHost({
    super.key,
    required this.controller,
    required this.ready,
    required this.onNavigate,
    this.scope,
    required this.child,
  });

  /// Controller owned by the app.
  final ReceiptController controller;

  /// True once bootstrap, authentication and other app gates allow routing.
  final bool ready;

  /// Current account key. A scoped request waits while this is null.
  final String? scope;

  /// Start navigation, forwarding the ticket, without awaiting a pop.
  final void Function(RouteAttempt attempt) onNavigate;

  /// Application subtree.
  final Widget child;

  @override
  State<ReceiptHost> createState() => _ReceiptHostState();
}

class _ReceiptHostState extends State<ReceiptHost> with WidgetsBindingObserver {
  bool _scheduled = false;
  bool get _resumed =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void _attach() {
    final c = widget.controller;
    c._checkAlive();
    if (c._host != null) {
      throw StateError('Use one ReceiptHost per controller.');
    }
    c._host = this;
    _schedule();
  }

  void _detach(ReceiptController c) {
    if (c._host != this) return;
    c._host = null;
    // A replacement host must never accept an old widget's frame.
    if (c.attempt != null) {
      c._watchdog?.cancel();
      c._pending!.attempt = null;
      scheduleMicrotask(c._changed);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attach();
  }

  @override
  void didUpdateWidget(ReceiptHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _detach(oldWidget.controller);
      _attach();
    } else if (oldWidget.ready != widget.ready ||
        oldWidget.scope != widget.scope) {
      _schedule();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Wake existing paint probes when the app regains focus. A background
    // transition alone must not push a second copy of an in-flight route.
    widget.controller._changed();
  }

  void _schedule() {
    if (!mounted || _scheduled || widget.controller._pending == null) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) widget.controller._dispatch(this);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _detach(widget.controller);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
