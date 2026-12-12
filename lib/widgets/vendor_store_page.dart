import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../models/marketplace_trust.dart';
import '../models/produce_listing.dart';
import '../models/vendor_location.dart';
import '../models/vendor_store_profile.dart';
import '../theme/app_theme.dart';
import 'profile_photo_avatar.dart';
import 'vendor_map_view.dart';

class VendorStorePage extends StatefulWidget {
  const VendorStorePage({
    super.key,
    required this.profile,
    required this.listings,
    required this.onViewListing,
    this.onMessageVendor,
    this.trust,
    this.onReviewStore,
  });

  final VendorStoreProfile profile;
  final List<ProduceListing> listings;
  final ValueChanged<ProduceListing> onViewListing;
  final VoidCallback? onMessageVendor;
  final VendorTrustSummary? trust;
  final Future<VendorTrustSummary?> Function()? onReviewStore;

  @override
  State<VendorStorePage> createState() => _VendorStorePageState();
}

class _VendorStorePageState extends State<VendorStorePage> {
  final MapController _mapController = MapController();
  VendorTrustSummary? _trustSummary;

  @override
  void initState() {
    super.initState();
    _trustSummary = widget.trust;
  }

  Future<void> _reviewStore() async {
    final onReviewStore = widget.onReviewStore;
    if (onReviewStore == null) return;
    final updatedTrust = await onReviewStore();
    if (updatedTrust != null && mounted) {
      setState(() => _trustSummary = updatedTrust);
    }
  }

  VendorLocation? get _location {
    final latitude = widget.profile.latitude;
    final longitude = widget.profile.longitude;
    if (latitude == null ||
        longitude == null ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      return null;
    }
    return VendorLocation(
      id: widget.profile.id,
      name: widget.profile.storeName,
      address: widget.profile.address ?? '',
      businessType: widget.profile.businessType,
      latitude: latitude,
      longitude: longitude,
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final location = _location;
    return Scaffold(
      appBar: AppBar(title: Text(profile.storeName)),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ProfilePhotoAvatar(
                        radius: 27,
                        photoUrl: profile.profilePhotoUrl,
                        photoBytes: profile.profilePhotoBytes,
                        placeholderIcon: Icons.storefront_outlined,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              profile.storeName,
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            if (_hasText(profile.businessType))
                              Text(
                                profile.businessType!,
                                style: const TextStyle(color: AppColors.muted),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (widget.onMessageVendor != null) ...[
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: widget.onMessageVendor,
                        icon: const Icon(Icons.chat_bubble_outline),
                        label: const Text('Message vendor'),
                      ),
                    ),
                  ],
                  if (_hasText(profile.description)) ...[
                    const SizedBox(height: 18),
                    Text(
                      profile.description!,
                      style: const TextStyle(height: 1.5),
                    ),
                  ],
                  const SizedBox(height: 18),
                  _detail('Store owner', profile.ownerName),
                  _detail('Contact number', profile.phone),
                  _detail('Address', profile.address),
                  _detail('ZIP code', profile.zipCode),
                  if (location != null) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(
                        height: 220,
                        child: VendorMapView(
                          mapController: _mapController,
                          vendors: [location],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Location: ${location.latitude.toStringAsFixed(5)}, '
                      '${location.longitude.toStringAsFixed(5)}',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                  if (_trustSummary != null) ...[
                    const SizedBox(height: 20),
                    _StoreReviewsSection(
                      trust: _trustSummary!,
                      onReviewStore: widget.onReviewStore == null
                          ? null
                          : () => _reviewStore(),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Text(
                    'Products from this store',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
          if (widget.listings.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 32),
                child: Text(
                  'This store has no available products right now.',
                  style: TextStyle(color: AppColors.muted),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
              sliver: SliverList.separated(
                itemCount: widget.listings.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final listing = widget.listings[index];
                  return _StoreListingTile(
                    listing: listing,
                    onTap: () => widget.onViewListing(listing),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _detail(String label, String? value) {
    if (!_hasText(value)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 116,
            child: Text(label, style: const TextStyle(color: AppColors.muted)),
          ),
          Expanded(
            child: Text(
              value!,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  bool _hasText(String? value) => value?.trim().isNotEmpty == true;
}

class _StoreListingTile extends StatelessWidget {
  const _StoreListingTile({required this.listing, required this.onTap});

  final ProduceListing listing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final quantity = int.tryParse(listing.quantity) ?? 0;
    final postedAtLabel = listing.postedAtLabel;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 112,
          child: Row(
            children: [
              SizedBox(
                width: 112,
                height: double.infinity,
                child: _listingImage(),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        listing.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '${listing.priceLabel}/${listing.unit}',
                        style: const TextStyle(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        quantity > 0
                            ? '${listing.quantity} ${listing.unit} available'
                            : 'Currently unavailable',
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                      if (postedAtLabel != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          'Posted $postedAtLabel',
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Icon(Icons.chevron_right, color: AppColors.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _listingImage() {
    final bytes = listing.imageBytes;
    if (bytes != null && bytes.isNotEmpty) {
      return Image.memory(
        bytes,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => _imagePlaceholder(),
      );
    }
    if (listing.imageUrl.isNotEmpty) {
      return Image.network(
        listing.imageUrl,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => _imagePlaceholder(),
      );
    }
    return _imagePlaceholder();
  }

  Widget _imagePlaceholder() => const ColoredBox(
    color: AppColors.secondary,
    child: Center(
      child: Icon(Icons.eco_outlined, color: AppColors.muted, size: 32),
    ),
  );
}

/// Displays a vendor store's star rating, review count, and a preview of its
/// reviews. Anyone can read the reviews; signed-in buyers and vendors can rate
/// the store through [onReviewStore].
class _StoreReviewsSection extends StatelessWidget {
  const _StoreReviewsSection({
    required this.trust,
    this.onReviewStore,
  });

  final VendorTrustSummary trust;
  final VoidCallback? onReviewStore;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _RatingStars(rating: trust.averageRating, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${trust.averageRating.toStringAsFixed(1)} / 5',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  Text(
                    '${trust.reviewCount} review${trust.reviewCount == 1 ? '' : 's'}',
                    style: const TextStyle(color: AppColors.muted, fontSize: 13),
                  ),
                ],
              ),
            ),
            if (onReviewStore != null)
              OutlinedButton.icon(
                onPressed: onReviewStore,
                icon: const Icon(Icons.rate_review_outlined, size: 18),
                label: const Text('Rate this store'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (trust.reviews.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: Text(
              'No reviews yet. Be the first to rate this store.',
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),
          )
        else ...[
          ...trust.reviews.take(3).map(
            (review) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ReviewCard(review: review),
            ),
          ),
          if (trust.reviews.length > 3)
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: Text(
                'And ${1} more review(s) on the product detail page.',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ),
        ],
      ],
    );
  }
}

class _RatingStars extends StatelessWidget {
  const _RatingStars({required this.rating, this.size = 16});

  final double rating;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (index) {
        final filled = rating >= index + 0.5;
        return Icon(
          filled ? Icons.star : Icons.star_border,
          color: AppColors.primary,
          size: size,
        );
      }),
    );
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({required this.review});

  final MarketplaceReview review;

  @override
  Widget build(BuildContext context) {
    final verified = review.isVerifiedPurchase
        ? const Padding(
            padding: EdgeInsets.only(left: 4),
            child: Text(
              'Verified purchase',
              style: TextStyle(color: AppColors.primary, fontSize: 10),
            ),
          )
        : const SizedBox.shrink();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _RatingStars(rating: review.rating.toDouble(), size: 14),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    review.buyerName,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(width: 6),
                  verified,
                ],
              ),
              const SizedBox(height: 4),
              Text(
                review.comment,
                style: const TextStyle(fontSize: 13, height: 1.4),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Text(
                '${review.createdAt.day}/${review.createdAt.month}/${review.createdAt.year}',
                style: const TextStyle(color: AppColors.muted, fontSize: 11),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
