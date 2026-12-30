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
