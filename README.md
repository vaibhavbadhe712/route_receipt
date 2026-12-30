# Route Receipt

**Did your Flutter app open the right screen?**

A customer taps a notification for order **42**. Login finishes and the URL
changes to `/orders/42`, but the screen still shows cached order **41**.
Route Receipt waits for the widget displaying order **42** to paint. If it
never does, you can offer a retry.

Use it with Navigator or go_router. The core depends only on Flutter. There
is no backend, tracking service or notification provider to configure.

[Quick start](#quick-start) · [Working examples](#run-the-examples) ·
[Firebase and links](https://github.com/vaibhavbadhe712/route_receipt/blob/main/doc/integration.md) ·
[Report an issue](https://github.com/vaibhavbadhe712/route_receipt/issues)

## Install

```sh
flutter pub add route_receipt
```

```dart
import 'package:route_receipt/route_receipt.dart';
```

## Quick start

### Try a complete app first

For a fresh project on Flutter 3.47.6 or 3.50.4, run the following commands.
The example uses the Material UI package. The receipt controller itself needs
only Flutter.

```sh
flutter create receipt_tour
cd receipt_tour
flutter pub add route_receipt material_ui
```

<details>
<summary><b>Copy this complete example into lib/main.dart</b></summary>

```dart
import 'package:material_ui/material_ui.dart';
import 'package:route_receipt/route_receipt.dart';

void main() => runApp(const QuickStart());

class QuickStart extends StatefulWidget {
  const QuickStart({super.key});

  @override
  State<QuickStart> createState() => _QuickStartState();
}

class _QuickStartState extends State<QuickStart> {
  final receipts = ReceiptController();
  final nav = GlobalKey<NavigatorState>();

  @override
  void dispose() {
    receipts.dispose();
    super.dispose();
  }

  Future<void> openOrder() async {
    final receipt = await receipts.open(destination: 'orders/42');
    debugPrint('Result: ${receipt.outcome.name}');
  }

  @override
  Widget build(BuildContext context) => ReceiptHost(
    controller: receipts,
    ready: true, // Use your actual bootstrap and sign-in state here.
    onNavigate: (a) {
      nav.currentState!
          .push<void>(
            MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                appBar: AppBar(title: const Text('Order details')),
                body: ReceiptTarget(
                  controller: receipts,
                  ticket: a.ticket,
                  destination: 'orders/42', // ID of the record on screen.
                  ready: true, // Change to true when authorized data is ready.
                  child: const Center(child: Text('Order #42')),
                ),
              ),
            ),
          )
          .then((_) => receipts.cancel(ticket: a.ticket));
    },
    child: MaterialApp(
      navigatorKey: nav,
      home: Scaffold(
        body: Center(
          child: FilledButton(
            onPressed: openOrder,
            child: const Text('Open order #42'),
          ),
        ),
      ),
    ),
  );
}
```

</details>

Run `flutter run -d chrome`, press **Open order #42** and look for
`Result: painted` in the console. Press Back and try again. You can also
[run the sample directly from this repository](#run-the-examples).

## Add receipts to an existing app

Keep your existing router. The host decides **when to navigate**, the
controller tracks **what was requested**, and the target checks **what
actually loaded**.

### 1. Wrap the app once

Create one controller in your app's State and dispose it with that State.
Here, `router` is your existing GoRouter.

```dart
final receipts = ReceiptController();

// Inside build()
return ReceiptHost(
  controller: receipts,
  ready: isSignedIn, // Use true if your app is ready and has no login.
  scope: accountId,  // Omit this for public destinations.
  onNavigate: (a) => router.go('/${a.destination}', extra: a.ticket),
  child: MaterialApp.router(routerConfig: router),
);
```

### 2. Open a destination

Call this from a notification tap, a validated link or a button. Use a
canonical key without a leading slash. Give each real event a distinct ID.
Omit `eventId` for independent button presses.

```dart
final result = await receipts.open(
  destination: 'orders/42',
  scope: 'alice',
  eventId: 'message-298',
  source: ReceiptSource.push,
);
debugPrint(result.outcome.name); // painted, expired, wrongScope, ...
```

If the same event is reported twice while pending, both calls share one
Future. Never block app startup or sign-in by waiting for that Future.
The scope must match the host's signed-in account.

### 3. Wrap the loaded content

Forward the ticket through your route. For go_router read it from
`state.extra` in the route builder and pass it to your details page. If you
already use extras, carry the ticket alongside your existing data.

```dart
// Inside your order page. The repository must authorize this record.
if (order == null) return const LoadingView();

return ReceiptTarget(
  controller: receipts,
  ticket: ticket, // The String? passed from this route's state.extra.
  destination: 'orders/${order.id}', // Use the ID that actually loaded.
  ready: !isLoading && isActiveBranch,
  child: OrderDetails(order: order),
);
```

**Common mistake** — Copying the requested ID into the target can incorrectly
confirm stale data. Derive the key from the record on screen. Never read
the latest global ticket from an unrelated page.

## Run the examples

The examples use Flutter 3.47.6 or 3.50.4. No Firebase credentials are needed.

```sh
git clone https://github.com/vaibhavbadhe712/route_receipt.git
cd route_receipt/example
flutter pub get
flutter run -d chrome -t lib/quick_start.dart
```

Press **Open order #42**. The console prints `Result: painted` before you go
back. This [complete Navigator sample](https://github.com/vaibhavbadhe712/route_receipt/blob/main/example/lib/quick_start.dart)
is the simplest starting point. It uses the example app's Material UI dependency.

For the interactive go_router lab, stop the first run and run
`flutter run -d chrome` from the same folder.

| Try this | What to look for |
| --- | --- |
| Login required | One tap waits until you sign in as Alice. |
| Duplicate taps | Two callbacks share one navigation and one receipt. |
| Wrong order | Order 41 cannot confirm 42. Press **Retry order #42** after three seconds. |
| Account switch | Bob gets no navigation command for Alice's order. |

The demo simulates incoming taps, login and data loading. Routing and paint
checks run in Flutter.

## Timeouts, cancellation and retries

Use a ListenableBuilder with `receipts` to display a retry button when
`receipts.phase == ReceiptPhase.stalled`. Call `receipts.retry()` on a user
action. Each attempt has a new ticket, so a late response from the old page
cannot confirm the new request. Use a fresh page key or handle updated route
arguments when retrying the same URL.

| Outcome | Meaning |
| --- | --- |
| `painted` | Matching ready content painted on the current route. |
| `duplicate` | This event was already confirmed recently. |
| `superseded` | A newer distinct request took priority. |
| `wrongScope` | The signed-in account did not match the request. |
| `rejected` | The app called `reject(ticket)`, for example for a missing order. |
| `cancelled` | The app cancelled the request or disposed the controller. |
| `expired` | The original lifetime elapsed, including time spent logging in. |
| `timedOut` | All permitted attempts were used. |
| `dispatchFailed` | The synchronous navigation handler threw. |

Defaults are one active request, 12 seconds per paint attempt, three attempts,
a three-minute total lifetime and two-minute deduplication for up to 128
completed event keys. A new distinct tap supersedes an earlier request but
cannot undo a navigation command already issued.

Call `cancel(ticket: ticket)` when a page is abandoned. On logout call
`cancel()`, `clearHistory()` and clear any saved checkpoint. Call
`receipts.dispose()` when its owner is disposed. Use `checkpoint` and
`restore()` with app-owned persistence if you need restart recovery.
[Integration guide](https://github.com/vaibhavbadhe712/route_receipt/blob/main/doc/integration.md)
covers startup races, local notifications and storage.

## Scope and limits

A receipt records a matching Flutter paint with the app resumed, a current
nearest modal route, completed entrance animation, enabled ticker and a
nonempty render box. Set `ready` conservatively for overlays, nested
navigators and inactive tabs. Your app still owns data access and OS setup.

A paint cannot establish pixel visibility, user attention, exactly-once
execution or success of a business operation. A missed platform callback
cannot be recovered here. The package sends no analytics.

Created by [Vaibhav Badhe](https://vaibhavbadhe.vercel.app/) · MIT license
