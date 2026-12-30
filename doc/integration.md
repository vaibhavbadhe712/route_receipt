# Integrating Route Receipt

## Pick one owner for each input

A single controller belongs to one UI isolate and one host. Initialize it
before waiting for bootstrap work. Attach a ready gate after authentication,
onboarding and router setup. A matching account is an extra check, never a
substitute for authorizing server data. Never show private details while
permission is unknown.

- **Push taps**. Subscribe to FirebaseMessaging.onMessageOpenedApp and also
  consume getInitialMessage once. Listen early. A later user action should win
  over a slow initial lookup. If other channels are enabled, share the same
  arrival counter across them.
- **Local notifications**. Read getNotificationAppLaunchDetails at startup.
  Use onDidReceiveNotificationResponse when the app is running. Use a unique
  occurrence ID for repeated alarms. A reusable local notification ID alone
  can accidentally suppress a later, intentional open.
- **HTTPS links**. Either let Flutter own deep links or use a plugin as the
  owner. When app_links takes ownership, follow Flutter's opt-out instructions
  for the default mobile handler. Keep domain association files and OS setup
  in the host app. Record an intent once at ingestion, outside redirect loops.
- **Background isolates**. Do not call a UI controller from a background
  callback. Persist a validated, limited event if necessary. Only route a
  deliberate user action, not each incoming message.

## Firebase example

The demo includes OrderIngress, a strict mapper at example/lib/ingress.dart.
The following is an adapter recipe for an existing Firebase app. It is not
a dependency of route_receipt. Call after Firebase.initializeApp and keep
the subscription for the lifetime of the host. Start the UI independently.

```dart
// Imports: dart:async, firebase_messaging, route_receipt and your own OrderIngress.
int newerActions = 0;
bool disposed = false;
late final StreamSubscription<RemoteMessage> taps;

void accept(RemoteMessage m) {
  final result = ingress.notification(m.data, messageId: m.messageId);
  if (result == null) return;
  // Record the result once per request if multiple adapters coalesce.
  // The controller also exposes last and phase for UI diagnostics.
}

Future<void> startTapListener() async {
  final marker = newerActions;
  taps = FirebaseMessaging.onMessageOpenedApp.listen((message) {
    if (disposed) return;
    newerActions++;
    accept(message);
  });
  final launch = await FirebaseMessaging.instance.getInitialMessage();
  if (!disposed && launch != null && newerActions == marker) accept(launch);
}

Future<void> stopTapListener() async {
  disposed = true;
  await taps.cancel();
}
```

Own errors from the Firebase calls and the stream in the app. Increment the
same counter before user-driven link and shortcut requests. Correlate duplicate
sources only when they carry the same stable event ID and audience. Avoid
logging raw message data. Re-check account access when loading every order.

## Navigator and go_router

With Navigator use a page constructor or route arguments. Obtain the navigator
key only once it has mounted. The handler returns synchronously.

```dart
onNavigate: (a) {
  final navigator = navigatorKey.currentState!;
  navigator.push<void>(MaterialPageRoute<void>(
    builder: (_) => OrderPage(orderId: a.destination.split('/').last,
                              ticket: a.ticket),
  ));
},
```

For go_router use the example's extra string and page key. A matching URL may
be reused. Keep a distinct page key per attempt or correctly handle updated
arguments in didUpdateWidget. The target must receive the ticket from that
specific invocation. Do not look it up from the controller at paint time.

If the route is nested, set ready only when the app knows the outer route and
branch are active. Account for dialogs hosted on a root navigator, nested tabs
and custom overlays. A child of a RepaintBoundary may be cached. Where a
fresh paint matters, include the branch visibility in the ready value.

## Restart recovery

Checkpoint support is opt-in. Persist only small opaque identifiers in storage
appropriate for the app's data. Do not persist raw URLs, credentials, tokens
or message bodies. The map includes a scope, event ID and destination, so it
can still be sensitive.

1. Save controller.checkpoint whenever pending state changes. Serialize async
   writes and remove the stored value when it becomes null. Checkpointing
   only on pause is unreliable because shutdown events can be skipped.
2. Load before accepting new work, or give a more recent tap priority. Validate
   schema, trust boundary, destination allowlist, audience and user intent.
   Ask the user to resume if automatically reopening could surprise them.
3. Call controller.restore(data) once on an idle controller. Attach a result
   observer without blocking runApp. Clear corrupt or obsolete data on a
   FormatException. Explicitly scoped requests wait for the same account.
4. Cancel and remove stored work before signing out. On process death between
   a paint and deletion, a previous request may replay. Use idempotent view
   navigation. Never authorize a purchase, payment or mutation from a ticket.

A checkpoint uses wall-clock time. Changing the clock can invalidate it.
A new attempt consumes the original budget. Persisted deduplication history,
encrypted storage and multi-isolate ordering belong to the application.

## References

- [Flutter mobile deep linking](https://docs.flutter.dev/ui/navigation/deep-linking)
- [Firebase interaction handling](https://firebase.google.com/docs/cloud-messaging/flutter/get-started#handling_interaction)
- [Local notification launch details](https://pub.dev/packages/flutter_local_notifications)
- [go_router](https://pub.dev/packages/go_router)
- [App Links setup](https://pub.dev/packages/app_links)
