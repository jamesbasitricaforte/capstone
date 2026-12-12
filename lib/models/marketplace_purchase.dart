import 'produce_listing.dart';

enum MarketplacePaymentMethod { cashOnPickup, gcash }

/// Payment selection attached to an order.
///
/// The app does not connect to a live payment provider yet, so GCash is a
/// manual e-wallet flow: the buyer records the GCash reference number and the
/// vendor verifies it before pickup. Cash on pickup remains available.
class MarketplacePayment {
  const MarketplacePayment.cashOnPickup()
    : method = MarketplacePaymentMethod.cashOnPickup,
      referenceNumber = null,
      payerNumber = null;

  const MarketplacePayment.gcash({
    required this.referenceNumber,
    this.payerNumber,
  }) : method = MarketplacePaymentMethod.gcash;

  factory MarketplacePayment.fromJson(Map<String, dynamic>? json) {
    if (json?['payment_method'] == 'gcash') {
      return MarketplacePayment.gcash(
        referenceNumber: json?['payment_reference'] as String?,
        payerNumber: json?['payment_payer_number'] as String?,
      );
    }
    return const MarketplacePayment.cashOnPickup();
  }

  final MarketplacePaymentMethod method;
  final String? referenceNumber;
  final String? payerNumber;

  bool get isGcash => method == MarketplacePaymentMethod.gcash;

  String get methodLabel => isGcash ? 'GCash e-wallet' : 'Cash on pickup';

  String get paymentStatus =>
      isGcash ? 'pending_verification' : 'pay_on_pickup';

  String get summaryLabel => isGcash
      ? 'GCash · Ref ${referenceNumber?.trim().isNotEmpty == true ? referenceNumber!.trim() : '—'}'
      : 'Cash on pickup';

  String get statusLabel =>
      isGcash ? 'For GCash verification' : 'Pay on pickup';

  Map<String, dynamic> toJson() => {
    'payment_method': isGcash ? 'gcash' : 'cash_on_pickup',
    'payment_status': paymentStatus,
    'payment_reference': isGcash ? referenceNumber?.trim() : null,
    'payment_payer_number': isGcash ? payerNumber?.trim() : null,
  };
}

class MarketplaceCartItem {
  const MarketplaceCartItem({
    required this.listing,
    required this.quantity,
    this.unitPrice,
    this.vendorUid,
    this.orderDocumentId,
    this.status = '',
  });

  factory MarketplaceCartItem.fromJson(Map<String, dynamic> json) =>
      MarketplaceCartItem(
        listing: ProduceListing.fromJson(
          json['listing'] as Map<String, dynamic>,
        ),
        quantity: (json['quantity'] as num).toInt(),
        unitPrice: (json['unit_price'] as num?)?.toInt(),
        vendorUid: json['vendor_uid'] as String?,
        orderDocumentId: json['order_document_id'] as String?,
        status: json['status'] as String? ?? '',
      );

  final ProduceListing listing;
  final int quantity;
  final int? unitPrice;
  final String? vendorUid;
  final String? orderDocumentId;
  final String status;

  int get subtotal => (unitPrice ?? listing.price) * quantity;
}

class ProduceReservation {
  const ProduceReservation({
    required this.id,
    required this.listing,
    required this.quantity,
    required this.buyerEmail,
    required this.createdAt,
    this.totalAmount,
  });

  factory ProduceReservation.fromJson(Map<String, dynamic> json) =>
      ProduceReservation(
        id: json['id'].toString(),
        listing: ProduceListing.fromJson(
          json['listing'] as Map<String, dynamic>,
        ),
        quantity: (json['quantity'] as num).toInt(),
        buyerEmail: json['buyer_email'] as String? ?? '',
        createdAt: DateTime.parse(json['created_at'] as String),
        totalAmount: (json['total'] as num?)?.toInt(),
      );

  final String id;
  final ProduceListing listing;
  final int quantity;
  final String buyerEmail;
  final DateTime createdAt;
  final int? totalAmount;

  int get total => totalAmount ?? listing.price * quantity;
}

class ProduceOrder {
  const ProduceOrder({
    required this.id,
    required this.items,
    required this.buyerEmail,
    required this.createdAt,
    this.totalAmount,
    this.status = 'placed',
    this.buyerUid,
    this.payment = const MarketplacePayment.cashOnPickup(),
  });

  factory ProduceOrder.fromJson(Map<String, dynamic> json) => ProduceOrder(
    id: json['id'].toString(),
    items: (json['items'] as List<dynamic>)
        .map(
          (item) => MarketplaceCartItem.fromJson(item as Map<String, dynamic>),
        )
        .toList(),
    buyerEmail: json['buyer_email'] as String? ?? '',
    createdAt: DateTime.parse(json['created_at'] as String),
    totalAmount: (json['total'] as num?)?.toInt(),
    status: json['status'] as String? ?? 'placed',
    buyerUid: json['buyer_uid'] as String?,
    payment: MarketplacePayment.fromJson(json),
  );

  final String id;
  final List<MarketplaceCartItem> items;
  final String buyerEmail;
  final DateTime createdAt;
  final int? totalAmount;
  final String status;
  final String? buyerUid;
  final MarketplacePayment payment;

  int get total =>
      totalAmount ?? items.fold(0, (sum, item) => sum + item.subtotal);
}
