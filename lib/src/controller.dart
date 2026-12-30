part of '../route_receipt.dart';

/// The input channel, for diagnostics only.
enum ReceiptSource { link, push, localNotification, shortcut, internal }

/// Observable state of the one active request.
enum ReceiptPhase {
  /// No request is pending.
  idle,

  /// Waiting for a frame, app resume or the host's gate.
  waiting,

  /// The navigation command was issued. No matching frame yet.
  navigating,

  /// The attempt timed out. A fresh ticket requires [ReceiptController.retry].
  stalled,
}

/// The terminal reason a request completed.
enum ReceiptOutcome {
  /// The matching ready target painted and passed the post-frame checks.
  painted,

  /// A recently painted event was submitted again.
  duplicate,

  /// A newer request took precedence.
  superseded,

  /// The request reached its original deadline.
  expired,

  /// The final allowed attempt failed to produce a matching frame.
  timedOut,

  /// The app or the controller's owner cancelled the request.
  cancelled,

  /// The app denied this destination, e.g. a missing record.
  rejected,

  /// The host became ready with a different signed-in account.
  wrongScope,

  /// The synchronous navigation handler threw.
  dispatchFailed,
}

/// A result designed for instrumentation. No route, ticket, payload or IDs.
@immutable
final class RouteReceipt {
  const RouteReceipt._(this.outcome, this.source, this.attempts, this.elapsed);

  /// Reason for completion.
  final ReceiptOutcome outcome;

  /// Origin of the request.
  final ReceiptSource source;

  /// Number of navigation commands issued.
  final int attempts;

  /// Elapsed wall-clock time, including sign-in.
  final Duration elapsed;

  @override
  String toString() =>
      'RouteReceipt(${outcome.name}, ${source.name}, '
      '$attempts attempts, ${elapsed.inMilliseconds}ms)';
}

/// A single dispatch. Pass [ticket] through the route to [ReceiptTarget].
@immutable
final class RouteAttempt {
  const RouteAttempt._(this.destination, this.ticket, this.number, this.source);

  /// An application-defined canonical key, such as orders/42.
  final String destination;

  /// A correlation value. Never use it to grant access.
  final String ticket;

  /// First dispatch is number 1.
  final int number;

  /// Original channel.
  final ReceiptSource source;
}

typedef _EventKey = (String?, String, String);

class _Pending {
  _Pending(
    this.destination,
    this.eventId,
    this.scope,
    this.source,
    this.created,
    this.deadline,
  );
  final String destination;
  final String? eventId;
  final String? scope;
  final ReceiptSource source;
  final DateTime created;
  final DateTime deadline;
  final result = Completer<RouteReceipt>();
  int attempts = 0;
  RouteAttempt? attempt;
  bool stalled = false;
  _EventKey? get key => eventId == null ? null : (scope, destination, eventId!);
}

/// Coordinates the latest user navigation intent. Use one per [ReceiptHost].
///
/// Open on the UI isolate, outside build. Disposing completes pending work
/// as cancelled. All state is in memory unless the host saves [checkpoint].
final class ReceiptController extends ChangeNotifier {
  /// Configure bounded deadlines and duplicate suppression. [clock] is useful
  /// for deterministic tests and must represent wall-clock time.
  ReceiptController({
    this.lifetime = const Duration(minutes: 3),
    this.paintTimeout = const Duration(seconds: 12),
    this.maxAttempts = 3,
    this.dedupeWindow = const Duration(minutes: 2),
    this.maxRecent = 128,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    if (lifetime.inMilliseconds < 1 ||
        paintTimeout.inMilliseconds < 1 ||
        maxAttempts < 1 ||
        dedupeWindow.isNegative ||
        maxRecent < 1) {
      throw ArgumentError('Invalid deadline, attempt or deduplication limit.');
    }
  }

  /// Absolute lifetime. A retry does not extend this.
  final Duration lifetime;

  /// How long to wait for a frame after one dispatch.
  final Duration paintTimeout;

  /// Maximum number of dispatches per request, including restore.
  final int maxAttempts;

  /// How long identical event IDs are remembered after a paint.
  final Duration dedupeWindow;

  /// Upper bound on remembered events.
  final int maxRecent;
  final DateTime Function() _clock;
  final _recent = <_EventKey, DateTime>{};
  final _prefix = List.generate(
    4,
    (_) => Random().nextInt(1 << 30).toRadixString(36),
  ).join('-');
  int _serial = 0;
  bool _disposed = false;
  _ReceiptHostState? _host;
  _Pending? _pending;
  Timer? _expiry;
  Timer? _watchdog;
  RouteReceipt? _last;

  /// Current state. Listen with ListenableBuilder.
  ReceiptPhase get phase {
    final p = _pending;
    if (p == null) return ReceiptPhase.idle;
    if (p.stalled) return ReceiptPhase.stalled;
    return p.attempt == null ? ReceiptPhase.waiting : ReceiptPhase.navigating;
  }

  /// Active dispatch, cleared on timeout, cancellation or completion.
  RouteAttempt? get attempt => _pending?.attempt;

  /// Last terminal result, excluding duplicate cache hits.
  RouteReceipt? get last => _last;

  static final _path = RegExp(r'^[A-Za-z0-9_-]+(?:/[A-Za-z0-9_-]+)*$');
  static void _validate(String destination, String? eventId, String? scope) {
    if (destination.length > 256 || !_path.hasMatch(destination)) {
      throw ArgumentError('Use a canonical destination such as orders/42.');
    }
    for (final id in [scope, eventId]) {
      if (id != null &&
          (id.trim().isEmpty ||
              id.length > 256 ||
              RegExp(r'[\x00-\x1F\x7F]').hasMatch(id))) {
        throw ArgumentError('IDs must be nonblank and at most 256 characters.');
      }
    }
  }

  /// Request a destination. Use trusted internal keys, never raw links.
  ///
  /// A matching (scope, destination, eventId) in flight shares its exact
  /// future. Omit eventId for independent user actions. A different request
  /// supersedes the active one. A null scope is deliberately unscoped.
  Future<RouteReceipt> open({
    required String destination,
    String? eventId,
    String? scope,
    ReceiptSource source = ReceiptSource.internal,
  }) {
    _checkAlive();
    _validate(destination, eventId, scope);
    final now = _clock().toUtc();
    return _enqueue(
      _Pending(destination, eventId, scope, source, now, now.add(lifetime)),
      now,
    );
  }

  Future<RouteReceipt> _enqueue(_Pending p, DateTime now) {
    if (_pending != null && !_pending!.deadline.isAfter(now)) {
      _finish(ReceiptOutcome.expired, notify: false);
    }
    _recent.removeWhere((_, until) => !until.isAfter(now));
    final key = p.key;
    if (key != null) {
      if (_pending?.key == key) return _pending!.result.future;
      if (_recent.containsKey(key)) {
        _changed();
        return Future.value(
          RouteReceipt._(ReceiptOutcome.duplicate, p.source, 0, Duration.zero),
        );
      }
    }
    if (_pending != null) _finish(ReceiptOutcome.superseded, notify: false);
    _pending = p;
    _expiry = Timer(p.deadline.difference(now), () {
      if (identical(_pending, p)) _finish(ReceiptOutcome.expired);
    });
    _changed();
    return p.result.future;
  }

  /// Optional, JSON-compatible snapshot. Contains private identifiers.
  /// Store only in an appropriate app-controlled store. Never log it.
  Map<String, Object?>? get checkpoint {
    final p = _pending;
    if (p == null) return null;
    return {
      'v': 1,
      'destination': p.destination,
      'eventId': p.eventId,
      'scope': p.scope,
      'source': p.source.name,
      'attempts': p.attempts,
      'created': p.created.millisecondsSinceEpoch,
      'deadline': p.deadline.millisecondsSinceEpoch,
    };
  }

  /// Restore a trusted local checkpoint into an idle controller, after
  /// validating its destination and audience again. Invalid data throws
  /// FormatException. A restored attempt always gets a new ticket.
  Future<RouteReceipt> restore(Map<String, Object?> data) {
    _checkAlive();
    if (_pending != null) throw StateError('A newer request is pending.');
    final now = _clock().toUtc();
    late final _Pending p;
    try {
      if (data['v'] != 1 ||
          !data.containsKey('scope') ||
          !data.containsKey('eventId')) {
        throw const FormatException();
      }
      p = _Pending(
        data['destination'] as String,
        data['eventId'] as String?,
        data['scope'] as String?,
        ReceiptSource.values.byName(data['source'] as String),
        DateTime.fromMillisecondsSinceEpoch(
          data['created'] as int,
          isUtc: true,
        ),
        DateTime.fromMillisecondsSinceEpoch(
          data['deadline'] as int,
          isUtc: true,
        ),
      )..attempts = data['attempts'] as int;
      _validate(p.destination, p.eventId, p.scope);
      final span = p.deadline.difference(p.created);
      if (p.created.isAfter(now) ||
          span <= Duration.zero ||
          span > lifetime ||
          p.attempts < 0 ||
          p.attempts > maxAttempts) {
        throw const FormatException();
      }
    } catch (_) {
      throw const FormatException('Invalid route checkpoint.');
    }
    if (!p.deadline.isAfter(now) || p.attempts == maxAttempts) {
      final result = _last = RouteReceipt._(
        !p.deadline.isAfter(now)
            ? ReceiptOutcome.expired
            : ReceiptOutcome.timedOut,
        p.source,
        p.attempts,
        now.difference(p.created),
      );
      _changed();
      return Future.value(result);
    }
    return _enqueue(p, now);
  }

  /// Retry a stalled request, for example from a user-initiated retry button.
  bool retry() {
    _checkAlive();
    final p = _pending;
    if (p == null || !p.stalled || _expire(p)) return false;
    p.stalled = false;
    _changed();
    return true;
  }

  /// End the active request. Supply a ticket for callbacks from an old page.
  bool cancel({String? ticket}) {
    _checkAlive();
    if (_pending == null || (ticket != null && ticket != attempt?.ticket)) {
      return false;
    }
    _finish(ReceiptOutcome.cancelled);
    return true;
  }

  /// End a matching attempt when the app cannot show the resource.
  bool reject(String ticket) {
    _checkAlive();
    if (ticket != attempt?.ticket) return false;
    _finish(ReceiptOutcome.rejected);
    return true;
  }

  /// Forget recently painted event IDs, for example on logout.
  void clearHistory() => _recent.clear();

  void _checkAlive() {
    if (_disposed) throw StateError('ReceiptController was disposed.');
  }

  bool _expire(_Pending p) {
    if (p.deadline.isAfter(_clock().toUtc())) return false;
    _finish(ReceiptOutcome.expired);
    return true;
  }

  void _changed() {
    if (_disposed) return;
    _host?._schedule();
    notifyListeners();
  }

  void _dispatch(_ReceiptHostState host) {
    final p = _pending;
    if (p == null || _host != host || _expire(p)) return;
    if (!host.widget.ready || (p.scope != null && host.widget.scope == null)) {
      if (p.attempt != null) {
        _watchdog?.cancel();
        p.attempt = null;
        _changed();
      }
      return;
    }
    if (p.scope != null && p.scope != host.widget.scope) {
      _finish(ReceiptOutcome.wrongScope);
      return;
    }
    if (!host._resumed || p.stalled || p.attempt != null) return;
    if (p.attempts >= maxAttempts) {
      _finish(ReceiptOutcome.timedOut);
      return;
    }
    final a = p.attempt = RouteAttempt._(
      p.destination,
      '$_prefix-${++_serial}',
      ++p.attempts,
      p.source,
    );
    _watchdog = Timer(paintTimeout, () {
      if (attempt != a || _expire(p)) return;
      if (p.attempts == maxAttempts) {
        _finish(ReceiptOutcome.timedOut);
      } else {
        p.attempt = null;
        p.stalled = true;
        _changed();
      }
    });
    try {
      host.widget.onNavigate(a);
    } catch (error, stack) {
      if (attempt == a) _finish(ReceiptOutcome.dispatchFailed);
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'route_receipt',
          context: ErrorDescription('dispatching navigation'),
        ),
      );
      return;
    }
    if (attempt == a) _changed();
  }

  bool _matches(String? ticket, String destination) {
    final p = _pending;
    final host = _host;
    return p != null &&
        ticket != null &&
        ticket == p.attempt?.ticket &&
        destination == p.destination &&
        host != null &&
        host._resumed &&
        host.widget.ready &&
        (p.scope == null || p.scope == host.widget.scope);
  }

  void _painted(String ticket, String destination) {
    if (!_matches(ticket, destination) || _expire(_pending!)) return;
    _finish(ReceiptOutcome.painted);
  }

  void _finish(ReceiptOutcome outcome, {bool notify = true}) {
    final p = _pending!;
    _expiry?.cancel();
    _watchdog?.cancel();
    _pending = null;
    final now = _clock().toUtc();
    final key = p.key;
    if (outcome == ReceiptOutcome.painted &&
        key != null &&
        dedupeWindow > Duration.zero) {
      _recent[key] = now.add(dedupeWindow);
      if (_recent.length > maxRecent) _recent.remove(_recent.keys.first);
    }
    final elapsed = now.difference(p.created);
    final result = _last = RouteReceipt._(
      outcome,
      p.source,
      p.attempts,
      elapsed.isNegative ? Duration.zero : elapsed,
    );
    p.result.complete(result);
    if (notify) _changed();
  }

  @override
  void dispose() {
    _disposed = true;
    _host = null;
    if (_pending != null) _finish(ReceiptOutcome.cancelled, notify: false);
    _recent.clear();
    super.dispose();
  }
}
