import 'dart:typed_data';

/// A public comment attached to a marketplace listing.
///
/// Comments are readable by everyone (including guests) and can be written by
/// signed-in buyer and vendor accounts. They are intentionally separate from
/// [MarketplaceReview]: reviews rate a vendor store, while comments discuss a
/// specific product/listing.
class ListingComment {
  const ListingComment({
    required this.id,
    required this.listingId,
    required this.authorUid,
    required this.authorName,
    required this.authorRole,
    required this.text,
    required this.createdAt,
    this.authorPhotoUrl,
    this.authorPhotoBytes,
  });

  final String id;
  final String listingId;
  final String authorUid;
  final String authorName;
  final String authorRole;
  final String text;
  final DateTime createdAt;
  final String? authorPhotoUrl;
  final Uint8List? authorPhotoBytes;

  bool get isVendor => authorRole == 'Vendor';
}
