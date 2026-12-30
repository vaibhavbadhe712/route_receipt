import 'package:route_receipt/route_receipt.dart';

/// Example app boundary. Only support a narrowly defined order detail route.
/// The real host must still authorize every record on its backend.
final class OrderIngress {
  OrderIngress(this.controller);
  final ReceiptController controller;
  static final _id = RegExp(r'^[1-9][0-9]{0,11}$');

  Future<RouteReceipt>? link(Uri uri) {
    if (uri.scheme != 'https' ||
        uri.host != 'shop.example.com' ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    final parts = uri.pathSegments;
    if (parts.length != 2 ||
        parts.first != 'orders' ||
        !_id.hasMatch(parts.last)) {
      return null;
    }
    // This URL carries no account. Wait for auth in the host and then
    // check permission when fetching the order.
    return controller.open(
      destination: 'orders/${parts.last}',
      source: ReceiptSource.link,
    );
  }

  Future<RouteReceipt>? notification(
    Map<String, dynamic> data, {
    String? messageId,
  }) {
    final id = data['order'];
    final audience = data['audience'];
    if (data['type'] != 'order' ||
        id is! String ||
        !_id.hasMatch(id) ||
        audience is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(audience)) {
      return null;
    }
    if (messageId != null &&
        (messageId.trim().isEmpty ||
            messageId.length > 256 ||
            RegExp(r'[\x00-\x1F\x7F]').hasMatch(messageId))) {
      return null;
    }
    return controller.open(
      destination: 'orders/$id',
      scope: audience,
      eventId: messageId,
      source: ReceiptSource.push,
    );
  }
}
