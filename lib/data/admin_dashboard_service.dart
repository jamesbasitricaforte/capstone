import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'admin_authorization.dart';
import 'firebase_listing_service.dart';

class AdminDashboardStats {
  const AdminDashboardStats({
    required this.buyers,
    required this.vendors,
    required this.pendingVendors,
    required this.approvedVendors,
    required this.rejectedVendors,
    required this.suspendedAccounts,
    required this.listings,
    required this.activeListings,
    required this.removedListings,
    required this.orders,
    required this.pendingOrders,
    required this.completedOrders,
    required this.cancelledOrders,
    required this.reports,
    required this.pendingReports,
    required this.underReviewReports,
    required this.resolvedReports,
    required this.rejectedReports,
    required this.unresolvedReports,
    required this.reportedProducts,
    required this.registrationTrend,
  });

  final int buyers;
  final int vendors;
  final int pendingVendors;
  final int approvedVendors;
  final int rejectedVendors;
  final int suspendedAccounts;
  final int listings;
  final int activeListings;
  final int removedListings;
  final int orders;
  final int pendingOrders;
  final int completedOrders;
  final int cancelledOrders;
  final int reports;
  final int pendingReports;
  final int underReviewReports;
  final int resolvedReports;
  final int rejectedReports;
  final int unresolvedReports;
  final int reportedProducts;
  final List<AdminRegistrationPoint> registrationTrend;

  int get totalUsers => buyers + vendors;

  List<AdminChartValue> get orderStatus => [
    AdminChartValue('Pending', pendingOrders),
    AdminChartValue('Completed', completedOrders),
    AdminChartValue('Cancelled', cancelledOrders),
    AdminChartValue(
      'Other',
      orders - pendingOrders - completedOrders - cancelledOrders,
    ),
  ];

  List<AdminChartValue> get vendorStatus => [
    AdminChartValue('Pending', pendingVendors),
    AdminChartValue('Approved', approvedVendors),
    AdminChartValue('Rejected', rejectedVendors),
  ];

  factory AdminDashboardStats.fromSnapshots({
    required QuerySnapshot<Map<String, dynamic>> users,
    required QuerySnapshot<Map<String, dynamic>> listings,
    required QuerySnapshot<Map<String, dynamic>> transactions,
    required QuerySnapshot<Map<String, dynamic>> reports,
  }) {
    final userData = users.docs.map((document) => document.data()).toList();
    final vendors = userData.where((user) => user['role'] == 'Vendor').toList();
    final products = listings.docs.map((document) => document.data()).toList();
    final orders = transactions.docs
        .map((document) => document.data())
        .where((transaction) => transaction['kind'] == 'order')
        .toList();
    final reportData = reports.docs.map((document) => document.data()).toList();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final registrationTrend = List.generate(7, (index) {
      final date = today.subtract(Duration(days: 6 - index));
      return AdminRegistrationPoint(date: date, buyers: 0, vendors: 0);
    });
    final registrationCounts = <DateTime, List<int>>{
      for (final point in registrationTrend) point.date: <int>[0, 0],
    };
    for (final user in userData) {
      final createdAt = user['created_at'];
      final registeredAt = switch (createdAt) {
        Timestamp value => value.toDate(),
        DateTime value => value,
        _ => null,
      };
      if (registeredAt == null) continue;
      final localRegistration = registeredAt.toLocal();
      final date = DateTime(
        localRegistration.year,
        localRegistration.month,
        localRegistration.day,
      );
      final counts = registrationCounts[date];
      if (counts == null) continue;
      if (user['role'] == 'Buyer') {
        counts[0]++;
      } else if (user['role'] == 'Vendor') {
        counts[1]++;
      }
    }
    return AdminDashboardStats(
      buyers: userData.where((user) => user['role'] == 'Buyer').length,
      vendors: vendors.length,
      pendingVendors: vendors
          .where((user) => user['vendor_approval_status'] == 'pending')
          .length,
      approvedVendors: vendors
          .where(
            (user) =>
                (user['vendor_approval_status'] ?? 'approved') == 'approved',
          )
          .length,
      rejectedVendors: vendors
          .where((user) => user['vendor_approval_status'] == 'rejected')
          .length,
      suspendedAccounts: userData
          .where((user) => user['account_status'] == 'suspended')
          .length,
      listings: products.length,
      activeListings: products
          .where(
            (listing) =>
                listing['status'] == 'active' &&
                listing['moderation_status'] != 'removed',
          )
          .length,
      removedListings: products
          .where((listing) => listing['moderation_status'] == 'removed')
          .length,
      orders: orders.length,
      pendingOrders: orders
          .where(
            (order) => const [
              'pending_vendor_confirmation',
              'pending',
            ].contains(order['status']),
          )
          .length,
      completedOrders: orders
          .where((order) => order['status'] == 'completed')
          .length,
      cancelledOrders: orders
          .where(
            (order) =>
                const ['cancelled', 'declined'].contains(order['status']),
          )
          .length,
      reports: reportData.length,
      pendingReports: reportData
          .where(
            (report) =>
                report['status'] == null || report['status'] == 'pending',
          )
          .length,
      underReviewReports: reportData
          .where((report) => report['status'] == 'under_review')
          .length,
      resolvedReports: reportData
          .where((report) => report['status'] == 'resolved')
          .length,
      rejectedReports: reportData
          .where((report) => report['status'] == 'rejected')
          .length,
      unresolvedReports: reportData
          .where(
            (report) =>
                report['status'] == null ||
                report['status'] == 'pending' ||
                report['status'] == 'under_review',
          )
          .length,
      reportedProducts: reportData
          .where(
            (report) =>
                report['target_type'] == 'listing' &&
                (report['status'] == null ||
                    report['status'] == 'pending' ||
                    report['status'] == 'under_review'),
          )
          .length,
      registrationTrend: registrationTrend
          .map(
            (point) => AdminRegistrationPoint(
              date: point.date,
              buyers: registrationCounts[point.date]![0],
              vendors: registrationCounts[point.date]![1],
            ),
          )
          .toList(growable: false),
    );
  }
}

class AdminRegistrationPoint {
  const AdminRegistrationPoint({
    required this.date,
    required this.buyers,
    required this.vendors,
  });

  final DateTime date;
  final int buyers;
  final int vendors;

  int get total => buyers + vendors;
}

class AdminChartValue {
  const AdminChartValue(this.label, this.value);

  final String label;
  final int value;
}

enum AdminRecordType {
  buyers,
  vendors,
  listings,
  orders,
  reports,
  notifications,
  activityLogs,
}

class AdminRecordPage {
  const AdminRecordPage({
    required this.documents,
    required this.hasMore,
    required this.lastDocument,
  });

  final List<DocumentSnapshot<Map<String, dynamic>>> documents;
  final bool hasMore;
  final DocumentSnapshot<Map<String, dynamic>>? lastDocument;
}

class AdminDashboardService {
  AdminDashboardService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  late final FirebaseListingService _listingService = FirebaseListingService(
    firestore: _firestore,
    auth: _auth,
  );

  Future<Uint8List?> loadListingImage(String listingId) async {
    final document = await _firestore
        .collection('listings')
        .doc(listingId)
        .get();
    if (!document.exists) {
      throw StateError('The product listing was not found.');
    }
    final listing = await _listingService.listingFromDocument(document);
    return listing.imageBytes;
  }

  Stream<AdminDashboardStats> watchOverview() {
    final controller = StreamController<AdminDashboardStats>();
    QuerySnapshot<Map<String, dynamic>>? users;
    QuerySnapshot<Map<String, dynamic>>? listings;
    QuerySnapshot<Map<String, dynamic>>? transactions;
    QuerySnapshot<Map<String, dynamic>>? reports;
    final subscriptions = <StreamSubscription<dynamic>>[];

    void emitIfReady() {
      if (users == null ||
          listings == null ||
          transactions == null ||
          reports == null ||
          controller.isClosed) {
        return;
      }
      controller.add(
        AdminDashboardStats.fromSnapshots(
          users: users!,
          listings: listings!,
          transactions: transactions!,
          reports: reports!,
        ),
      );
    }

    subscriptions
      ..add(
        _firestore.collection('users').snapshots().listen((snapshot) {
          users = snapshot;
          emitIfReady();
        }, onError: controller.addError),
      )
      ..add(
        _firestore.collection('listings').snapshots().listen((snapshot) {
          listings = snapshot;
          emitIfReady();
        }, onError: controller.addError),
      )
      ..add(
        _firestore.collection('marketplace_transactions').snapshots().listen((
          snapshot,
        ) {
          transactions = snapshot;
          emitIfReady();
        }, onError: controller.addError),
      )
      ..add(
        _firestore.collection('marketplace_reports').snapshots().listen((
          snapshot,
        ) {
          reports = snapshot;
          emitIfReady();
        }, onError: controller.addError),
      );
    controller.onCancel = () async {
      await Future.wait(
        subscriptions.map((subscription) => subscription.cancel()),
      );
    };
    return controller.stream;
  }

  Future<AdminRecordPage> loadPage(
    AdminRecordType type, {
    DocumentSnapshot<Map<String, dynamic>>? after,
    String search = '',
    String filter = 'All',
    int pageSize = 25,
  }) async {
    final normalizedSearch = search.trim();
    if (normalizedSearch.isNotEmpty) {
      return _searchPage(type, normalizedSearch, filter, pageSize, after);
    }

    Query<Map<String, dynamic>> query = _queryFor(type, filter);
    query = query.orderBy('created_at', descending: true);
    if (after != null) query = query.startAfterDocument(after);
    final snapshot = await query.limit(pageSize + 1).get();
    final hasMore = snapshot.docs.length > pageSize;
    final documents = snapshot.docs.take(pageSize).toList(growable: false);
    return AdminRecordPage(
      documents: documents,
      hasMore: hasMore,
      lastDocument: documents.isEmpty ? null : documents.last,
    );
  }

  Query<Map<String, dynamic>> _queryFor(AdminRecordType type, String filter) {
    switch (type) {
      case AdminRecordType.buyers:
        return _firestore.collection('users').where('role', isEqualTo: 'Buyer');
      case AdminRecordType.vendors:
        final collection = _firestore.collection('users');
        if (filter == 'Pending' ||
            filter == 'Approved' ||
            filter == 'Rejected') {
          return collection
              .where('role', isEqualTo: 'Vendor')
              .where('vendor_approval_status', isEqualTo: filter.toLowerCase());
        }
        if (filter == 'Suspended') {
          return collection
              .where('role', isEqualTo: 'Vendor')
              .where('account_status', isEqualTo: 'suspended');
        }
        return collection.where('role', isEqualTo: 'Vendor');
      case AdminRecordType.listings:
        final collection = _firestore.collection('listings');
        if (filter == 'Removed') {
          return collection.where('moderation_status', isEqualTo: 'removed');
        }
        if (filter == 'Active') {
          return collection.where('status', isEqualTo: 'active');
        }
        if (filter == 'Fruits' || filter == 'Vegetables') {
          return collection.where('category', isEqualTo: filter);
        }
        return collection;
      case AdminRecordType.orders:
        final collection = _firestore
            .collection('marketplace_transactions')
            .where('kind', isEqualTo: 'order');
        if (filter == 'Pending') {
          return collection.where(
            'status',
            whereIn: const ['pending_vendor_confirmation', 'pending'],
          );
        }
        if (filter == 'Accepted') {
          return collection.where('status', isEqualTo: 'approved');
        }
        if (filter == 'Processing') {
          return collection.where('status', isEqualTo: 'processing');
        }
        if (filter == 'Completed') {
          return collection.where('status', isEqualTo: 'completed');
        }
        if (filter == 'Cancelled') {
          return collection.where(
            'status',
            whereIn: const ['cancelled', 'declined'],
          );
        }
        return collection;
      case AdminRecordType.reports:
        if (filter == 'All') {
          return _firestore.collection('marketplace_reports');
        }
        return _firestore
            .collection('marketplace_reports')
            .where('status', isEqualTo: filter.toLowerCase());
      case AdminRecordType.notifications:
        if (filter == 'Unread') {
          return _firestore
              .collection('admin_notifications')
              .where('read', isEqualTo: false);
        }
        return _firestore.collection('admin_notifications');
      case AdminRecordType.activityLogs:
        return _firestore.collection('admin_activity_logs');
    }
  }

  Future<AdminRecordPage> _searchPage(
    AdminRecordType type,
    String search,
    String filter,
    int pageSize,
    DocumentSnapshot<Map<String, dynamic>>? after,
  ) async {
    final normalized = search.toLowerCase();
    final found = <String, DocumentSnapshot<Map<String, dynamic>>>{};
    final candidates =
        <Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>>>[];

    Future<void> addById(String collection) async {
      final document = await _firestore
          .collection(collection)
          .doc(search)
          .get();
      if (document.exists && document.data() != null) {
        found[document.id] = document;
      }
    }

    switch (type) {
      case AdminRecordType.buyers:
      case AdminRecordType.vendors:
        final role = type == AdminRecordType.buyers ? 'Buyer' : 'Vendor';
        final collection = _firestore.collection('users');
        candidates.addAll(
          ['full_name', 'email', 'company_name'].map(
            (field) => collection
                .where('role', isEqualTo: role)
                .orderBy(field)
                .startAt([search])
                .endAt(['$search\uf8ff'])
                .limit(100)
                .get()
                .then((snapshot) => snapshot.docs),
          ),
        );
        await addById('users');
        break;
      case AdminRecordType.listings:
        candidates.add(
          _firestore
              .collection('listings')
              .orderBy('name')
              .startAt([search])
              .endAt(['$search\uf8ff'])
              .limit(100)
              .get()
              .then((snapshot) => snapshot.docs),
        );
        await addById('listings');
        break;
      case AdminRecordType.orders:
        await addById('marketplace_transactions');
        break;
      case AdminRecordType.reports:
        await addById('marketplace_reports');
        break;
      case AdminRecordType.notifications:
      case AdminRecordType.activityLogs:
        candidates.add(
          _queryFor(type, filter)
              .orderBy('created_at', descending: true)
              .limit(100)
              .get()
              .then((snapshot) => snapshot.docs),
        );
        break;
    }

    for (final documents in await Future.wait(candidates)) {
      for (final document in documents) {
        found[document.id] = document;
      }
    }

    var documents = found.values.where((document) {
      final data = document.data();
      if (data == null) return false;
      if (type == AdminRecordType.orders && data['kind'] != 'order') {
        return false;
      }
      if (type == AdminRecordType.buyers && data['role'] != 'Buyer') {
        return false;
      }
      if (type == AdminRecordType.vendors && data['role'] != 'Vendor') {
        return false;
      }
      if (!_matchesFilter(type, data, filter)) return false;
      return data.values.any(
        (value) => value is String && value.toLowerCase().contains(normalized),
      );
    }).toList();
    documents.sort((first, second) {
      final firstDate = _dateValue(first.data()?['created_at']);
      final secondDate = _dateValue(second.data()?['created_at']);
      return secondDate.compareTo(firstDate);
    });
    final startIndex = after == null
        ? 0
        : documents.indexWhere((document) => document.id == after.id) + 1;
    if (startIndex > 0) {
      documents = documents.skip(startIndex).toList(growable: false);
    }
    final hasMore = documents.length > pageSize;
    documents = documents.take(pageSize).toList(growable: false);
    return AdminRecordPage(
      documents: documents,
      hasMore: hasMore,
      lastDocument: documents.isEmpty ? null : documents.last,
    );
  }

  bool _matchesFilter(
    AdminRecordType type,
    Map<String, dynamic> data,
    String filter,
  ) {
    if (filter == 'All') return true;
    switch (type) {
      case AdminRecordType.vendors:
        if (filter == 'Suspended') return data['account_status'] == 'suspended';
        return (data['vendor_approval_status'] ?? 'approved') ==
            filter.toLowerCase();
      case AdminRecordType.listings:
        if (filter == 'Removed') return data['moderation_status'] == 'removed';
        if (filter == 'Active') {
          return data['status'] == 'active' &&
              data['moderation_status'] != 'removed';
        }
        return data['category'] == filter;
      case AdminRecordType.orders:
        if (filter == 'Pending') {
          return const [
            'pending_vendor_confirmation',
            'pending',
          ].contains(data['status']);
        }
        if (filter == 'Accepted') return data['status'] == 'approved';
        if (filter == 'Processing') return data['status'] == 'processing';
        if (filter == 'Completed') return data['status'] == 'completed';
        if (filter == 'Cancelled') {
          return const ['cancelled', 'declined'].contains(data['status']);
        }
        return true;
      case AdminRecordType.reports:
        return data['status'] == filter.toLowerCase();
      case AdminRecordType.notifications:
        return filter != 'Unread' || data['read'] != true;
      case AdminRecordType.buyers:
      case AdminRecordType.activityLogs:
        return true;
    }
  }

  DateTime _dateValue(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  Future<void> reviewVendor({
    required String userId,
    required String decision,
    String? reason,
  }) async {
    final admin = await _requireAdmin();
    if (decision != 'approved' && decision != 'rejected') {
      throw ArgumentError.value(
        decision,
        'decision',
        'Invalid review decision',
      );
    }
    final normalizedReason = reason?.trim() ?? '';
    if (decision == 'rejected' &&
        (normalizedReason.isEmpty || normalizedReason.length > 1000)) {
      throw ArgumentError.value(
        reason,
        'reason',
        'A rejection reason is required',
      );
    }
    final userRef = _firestore.collection('users').doc(userId);
    final profile = await userRef.get();
    final data = profile.data();
    if (!profile.exists || data?['role'] != 'Vendor') {
      throw StateError('The vendor application was not found.');
    }
    if (data?['account_status'] == 'suspended') {
      throw StateError(
        'Reactivate this vendor account before reviewing its application.',
      );
    }
    if (data?['vendor_approval_status'] != 'pending') {
      throw StateError('Only pending vendor applications can be reviewed.');
    }

    final batch = _firestore.batch();
    batch.update(userRef, {
      'vendor_approval_status': decision,
      if (decision == 'rejected')
        'vendor_rejection_reason': normalizedReason
      else
        'vendor_rejection_reason': FieldValue.delete(),
      'vendor_reviewed_at': FieldValue.serverTimestamp(),
      'vendor_reviewed_by': admin.uid,
    });
    batch.set(userRef.collection('notifications').doc(), {
      'type': 'vendor_application',
      'title': decision == 'approved'
          ? 'Vendor application approved'
          : 'Vendor application rejected',
      'message': decision == 'approved'
          ? 'Your vendor application was approved. You can now publish listings.'
          : 'Your vendor application was rejected: $normalizedReason',
      'created_at': FieldValue.serverTimestamp(),
    });
    _addActivityToBatch(
      batch,
      admin,
      action: 'vendor_$decision',
      targetType: 'user',
      targetId: userId,
      description: decision == 'approved'
          ? 'Approved a vendor application.'
          : 'Rejected a vendor application: $normalizedReason',
    );
    await batch.commit();
  }

  Future<void> setAccountStatus({
    required String userId,
    required String status,
    required String reason,
  }) async {
    final admin = await _requireAdmin();
    if (userId == admin.uid) {
      throw StateError('You cannot suspend or reactivate your own account.');
    }
    if (status != 'active' && status != 'suspended') {
      throw ArgumentError.value(status, 'status', 'Invalid account status');
    }
    final normalizedReason = reason.trim();
    if (normalizedReason.isEmpty || normalizedReason.length > 1000) {
      throw ArgumentError.value(reason, 'reason', 'A reason is required');
    }
    final userRef = _firestore.collection('users').doc(userId);
    final profile = await userRef.get();
    final data = profile.data();
    if (!profile.exists || !const ['Buyer', 'Vendor'].contains(data?['role'])) {
      throw StateError(
        'Only existing Buyer or Vendor accounts can be changed.',
      );
    }
    final role = data!['role'] as String;
    final batch = _firestore.batch();
    batch.update(userRef, {
      'account_status': status,
      'account_status_reason': normalizedReason,
      'account_status_updated_at': FieldValue.serverTimestamp(),
      'account_status_updated_by': admin.uid,
    });
    _addActivityToBatch(
      batch,
      admin,
      action: status == 'suspended'
          ? 'account_suspended'
          : 'account_reactivated',
      targetType: 'user',
      targetId: userId,
      description: '$role account set to $status: $normalizedReason',
    );
    await batch.commit();
  }

  Future<void> moderateListing({
    required String listingId,
    required String status,
    String? reason,
  }) async {
    final admin = await _requireAdmin();
    if (status != 'approved' && status != 'removed') {
      throw ArgumentError.value(status, 'status', 'Invalid moderation status');
    }
    final normalizedReason = reason?.trim() ?? '';
    if (status == 'removed' &&
        (normalizedReason.isEmpty || normalizedReason.length > 1000)) {
      throw ArgumentError.value(
        reason,
        'reason',
        'A removal reason is required',
      );
    }
    final listingRef = _firestore.collection('listings').doc(listingId);
    final listing = await listingRef.get();
    final data = listing.data();
    if (!listing.exists || data == null) {
      throw StateError('The product listing was not found.');
    }
    final wasRemoved = data['moderation_status'] == 'removed';
    if (status == 'approved' && !wasRemoved) {
      throw StateError('Only removed listings can be restored.');
    }
    final batch = _firestore.batch();
    batch.update(listingRef, {
      'moderation_status': status,
      if (status == 'removed')
        'moderation_reason': normalizedReason
      else
        'moderation_reason': FieldValue.delete(),
      'moderated_at': FieldValue.serverTimestamp(),
      'moderated_by': admin.uid,
      if (status == 'removed')
        'status_before_moderation': data['status'] ?? 'active'
      else
        'status_before_moderation': FieldValue.delete(),
    });
    _addActivityToBatch(
      batch,
      admin,
      action: status == 'removed' ? 'listing_removed' : 'listing_restored',
      targetType: 'listing',
      targetId: listingId,
      description: status == 'removed'
          ? 'Removed a product listing: $normalizedReason'
          : 'Restored a product listing.',
    );
    await batch.commit();
  }

  Future<void> updateReport({
    required String reportId,
    required String status,
    required String remark,
  }) async {
    final admin = await _requireAdmin();
    if (!const [
      'pending',
      'under_review',
      'resolved',
      'rejected',
    ].contains(status)) {
      throw ArgumentError.value(status, 'status', 'Invalid report status');
    }
    final normalizedRemark = remark.trim();
    if (normalizedRemark.length > 2000 ||
        (const ['resolved', 'rejected'].contains(status) &&
            normalizedRemark.isEmpty)) {
      throw ArgumentError.value(remark, 'remark', 'A valid remark is required');
    }
    final reportRef = _firestore
        .collection('marketplace_reports')
        .doc(reportId);
    final historyRef = reportRef.collection('history').doc();
    await _firestore.runTransaction((transaction) async {
      final report = await transaction.get(reportRef);
      if (!report.exists) {
        throw StateError('The complaint or report was not found.');
      }
      final previousStatus = report.data()?['status'] as String? ?? 'pending';
      transaction.update(reportRef, {
        'status': status,
        'admin_remark': normalizedRemark,
        'reviewed_at': FieldValue.serverTimestamp(),
        'reviewed_by': admin.uid,
        'updated_at': FieldValue.serverTimestamp(),
      });
      transaction.set(historyRef, {
        'admin_uid': admin.uid,
        'admin_email': admin.email ?? '',
        'admin_name': admin.displayName ?? initialSuperAdminName,
        'previous_status': previousStatus,
        'new_status': status,
        'remark': normalizedRemark,
        'action': 'report_status_changed',
        'created_at': FieldValue.serverTimestamp(),
      });
      _addActivityToTransaction(
        transaction,
        admin,
        action: 'report_$status',
        targetType: 'report',
        targetId: reportId,
        description:
            'Changed report status from $previousStatus to $status'
            '${normalizedRemark.isEmpty ? '' : ': $normalizedRemark'}',
      );
    });
  }

  Future<void> markNotificationRead(String notificationId) async {
    await _requireAdmin();
    await _firestore
        .collection('admin_notifications')
        .doc(notificationId)
        .update({'read': true, 'read_at': FieldValue.serverTimestamp()});
  }

  Future<User> _requireAdmin() async {
    final user = _auth.currentUser;
    if (user == null || !await hasSuperAdminAccess(user)) {
      throw StateError('Verified Super Admin access is required.');
    }
    return user;
  }

  Map<String, Object?> _activityData(
    User admin, {
    required String action,
    required String targetType,
    required String targetId,
    required String description,
  }) => {
    'admin_uid': admin.uid,
    'admin_email': admin.email ?? '',
    'admin_name': admin.displayName ?? initialSuperAdminName,
    'action': action,
    'target_type': targetType,
    'target_id': targetId,
    'description': description,
    'created_at': FieldValue.serverTimestamp(),
  };

  void _addActivityToBatch(
    WriteBatch batch,
    User admin, {
    required String action,
    required String targetType,
    required String targetId,
    required String description,
  }) {
    batch.set(
      _firestore.collection('admin_activity_logs').doc(),
      _activityData(
        admin,
        action: action,
        targetType: targetType,
        targetId: targetId,
        description: description,
      ),
    );
  }

  void _addActivityToTransaction(
    Transaction transaction,
    User admin, {
    required String action,
    required String targetType,
    required String targetId,
    required String description,
  }) {
    transaction.set(
      _firestore.collection('admin_activity_logs').doc(),
      _activityData(
        admin,
        action: action,
        targetType: targetType,
        targetId: targetId,
        description: description,
      ),
    );
  }

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> loadUserOrders(
    String userId,
  ) async {
    final snapshot = await _firestore
        .collection('marketplace_transactions')
        .where('buyer_uid', isEqualTo: userId)
        .where('kind', isEqualTo: 'order')
        .orderBy('created_at', descending: true)
        .limit(100)
        .get();
    return snapshot.docs;
  }

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> loadVendorOrders(
    String userId,
  ) async {
    final snapshot = await _firestore
        .collection('marketplace_transactions')
        .where('vendor_uid', isEqualTo: userId)
        .where('kind', isEqualTo: 'order')
        .orderBy('created_at', descending: true)
        .limit(100)
        .get();
    return snapshot.docs;
  }

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> loadUserReports(
    String userId,
  ) async {
    final snapshot = await _firestore
        .collection('marketplace_reports')
        .where('target_type', isEqualTo: 'user')
        .where('target_id', isEqualTo: userId)
        .orderBy('created_at', descending: true)
        .limit(100)
        .get();
    return snapshot.docs;
  }

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> loadVendorListings(
    String userId,
  ) async {
    final snapshot = await _firestore
        .collection('listings')
        .where('owner_uid', isEqualTo: userId)
        .orderBy('created_at', descending: true)
        .limit(100)
        .get();
    return snapshot.docs;
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchNotifications() => _firestore
      .collection('admin_notifications')
      .where('read', isEqualTo: false)
      .orderBy('created_at', descending: true)
      .snapshots();

  Stream<QuerySnapshot<Map<String, dynamic>>> watchReportHistory(
    String reportId,
  ) => _firestore
      .collection('marketplace_reports')
      .doc(reportId)
      .collection('history')
      .orderBy('created_at', descending: true)
      .snapshots();
}
