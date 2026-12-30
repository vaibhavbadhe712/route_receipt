part of '../route_receipt.dart';

/// Confirms a request after the matching, ready subtree has painted in a
/// resumed app on the current, fully entered nearest modal route.
///
/// Set [ready] to false while the requested content is loading, unauthorized,
/// covered by an app overlay, or in an inactive nested branch. This detects
/// Flutter paint, not pixel visibility, raster completion or user attention.
class ReceiptTarget extends StatefulWidget {
  /// Wrap real content with this widget. A missing ticket is a normal visit.
  const ReceiptTarget({
    super.key,
    required this.controller,
    required this.ticket,
    required this.destination,
    required this.ready,
    required this.child,
  });

  /// Controller attached to the application's [ReceiptHost].
  final ReceiptController controller;

  /// Ticket forwarded from the route arguments. Never read the latest ticket
  /// from the controller here. It could belong to a different dispatch.
  final String? ticket;

  /// Canonical key computed from the record being displayed.
  final String destination;

  /// Whether this exact record is loaded, authorized and in the active branch.
  final bool ready;

  /// Real destination UI.
  final Widget child;

  @override
  State<ReceiptTarget> createState() => _ReceiptTargetState();
}

class _ReceiptTargetState extends State<ReceiptTarget> {
  Animation<double>? _transition;
  ModalRoute<dynamic>? _route;
  int _revision = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    final animation = _route?.animation;
    if (animation != _transition) {
      _transition?.removeStatusListener(_status);
      _transition = animation;
      _transition?.addStatusListener(_status);
    }
  }

  void _status(AnimationStatus status) {
    if (mounted) setState(() {});
  }

  bool get _eligible =>
      widget.ready &&
      _route?.isCurrent == true &&
      (_transition == null || _transition!.isCompleted) &&
      widget.controller._matches(widget.ticket, widget.destination);

  @override
  void dispose() {
    _transition?.removeStatusListener(_status);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = TickerMode.valuesOf(context).enabled;
    return ListenableBuilder(
      listenable: widget.controller,
      child: widget.child,
      builder: (context, child) {
        final revision = ++_revision;
        return _PaintProbe(
          onPaint: enabled && _eligible
              ? () {
                  if (mounted && revision == _revision && _eligible) {
                    widget.controller._painted(
                      widget.ticket!,
                      widget.destination,
                    );
                  }
                }
              : null,
          child: child!,
        );
      },
    );
  }
}

class _PaintProbe extends SingleChildRenderObjectWidget {
  const _PaintProbe({required this.onPaint, required super.child});
  final VoidCallback? onPaint;

  @override
  _RenderProbe createRenderObject(BuildContext context) =>
      _RenderProbe(onPaint);

  @override
  void updateRenderObject(BuildContext context, _RenderProbe renderObject) {
    renderObject.callback = onPaint;
  }
}

class _RenderProbe extends RenderProxyBox {
  _RenderProbe(this._callback);
  VoidCallback? _callback;

  set callback(VoidCallback? next) {
    if (next == _callback) return;
    _callback = next;
    if (next != null) markNeedsPaint();
  }

  // A cached repaint boundary may update even when its ancestors are hidden.
  bool get _ancestorsAllowPaint {
    RenderObject node = this;
    while (node.parent != null) {
      final parent = node.parent!;
      if (!parent.paintsChild(node)) return false;
      node = parent;
    }
    return true;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    final callback = _callback;
    if (callback == null || size.isEmpty || child == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached &&
          callback == _callback &&
          hasSize &&
          !size.isEmpty &&
          _ancestorsAllowPaint) {
        callback();
      }
    });
  }
}
