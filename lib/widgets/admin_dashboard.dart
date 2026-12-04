import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../data/admin_authorization.dart';
import '../data/admin_dashboard_service.dart';
import '../theme/app_theme.dart';
import 'profile_photo_avatar.dart';

const _adminForest = AppColors.primary;
const _adminDark = AppColors.primaryDark;
const _adminCanvas = AppColors.background;
const _adminInk = AppColors.text;
const _adminMuted = AppColors.muted;
const _adminLine = AppColors.outline;

class AdminLoginScreen extends StatefulWidget {
  const AdminLoginScreen({super.key});

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _errorMessage;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final result = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );
      final user = result.user;
      if (user == null) {
        await FirebaseAuth.instance.signOut();
        throw StateError('Firebase did not return a signed-in account.');
      }
      await user.reload();
      final refreshedUser = FirebaseAuth.instance.currentUser;
      if (refreshedUser == null) {
        throw StateError('The signed-in account could not be refreshed.');
      }
      if (refreshedUser.email?.trim() == initialSuperAdminEmail &&
          !refreshedUser.emailVerified) {
        await refreshedUser.sendEmailVerification();
        await FirebaseAuth.instance.signOut();
        throw StateError(
          'Verify your email using the link we sent, then sign in again.',
        );
      }
      if (!await hasSuperAdminAccess(refreshedUser)) {
        await FirebaseAuth.instance.signOut();
        throw StateError(
          'Only the verified Super Admin account is authorized to sign in here.',
        );
      }
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const AdminDashboardScreen()),
      );
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = _authMessage(error));
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _errorMessage = error.toString().replaceFirst('Bad state: ', ''),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _authMessage(FirebaseAuthException error) => switch (error.code) {
    'invalid-credential' ||
    'wrong-password' ||
    'user-not-found' => 'The email or password is incorrect.',
    'too-many-requests' => 'Too many attempts. Please try again later.',
    'user-disabled' => 'This Firebase Authentication account is disabled.',
    'network-request-failed' =>
      'Could not reach Firebase. Check your connection.',
    _ => error.message ?? 'Administrator sign-in failed (${error.code}).',
  };

  Future<void> _sendPasswordReset() async {
    final email = _emailController.text.trim();
    if (email.isEmpty) {
      setState(() => _errorMessage = 'Enter your email address first.');
      return;
    }
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'If an account exists for that email, a password reset link has been sent.',
          ),
        ),
      );
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = _authMessage(error));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _adminCanvas,
      appBar: AppBar(
        backgroundColor: _adminCanvas,
        title: const Text('Administrator access'),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: Card(
              color: Colors.white,
              elevation: 2,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
                side: const BorderSide(color: _adminLine),
              ),
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const CircleAvatar(
                      radius: 30,
                      backgroundColor: Color(0xFFEAF1E9),
                      child: Icon(
                        Icons.admin_panel_settings,
                        color: _adminForest,
                        size: 30,
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Admin sign in',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _adminDark,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Sign in with the allowlisted Firebase account. Super Admin access requires a verified email.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _adminMuted, height: 1.45),
                    ),
                    const SizedBox(height: 24),
                    TextField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.username],
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        prefixIcon: Icon(Icons.email_outlined),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    TextField(
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.password],
                      onSubmitted: (_) => _signIn(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          onPressed: () => setState(
                            () => _obscurePassword = !_obscurePassword,
                          ),
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _isLoading ? null : _sendPasswordReset,
                        child: const Text('Forgot password?'),
                      ),
                    ),
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 14),
                      _ErrorBanner(_errorMessage!),
                    ],
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: _isLoading ? null : _signIn,
                      icon: _isLoading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.lock_open_outlined),
                      label: Text(
                        _isLoading ? 'Verifying access…' : 'Sign in securely',
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: _adminDark,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _AdminSection {
  overview,
  statistics,
  buyers,
  vendors,
  products,
  orders,
  reports,
  notifications,
  activity,
  settings,
}

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key, this.service, this.auth});

  final AdminDashboardService? service;
  final FirebaseAuth? auth;

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  late final AdminDashboardService _service;
  late final FirebaseAuth _auth;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _notificationSubscription;
  _AdminSection _section = _AdminSection.overview;
  User? _admin;
  int _unreadNotifications = 0;
  String? _notificationError;
  String? _authorizationError;
  bool _checkingAccess = true;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? AdminDashboardService();
    _auth = widget.auth ?? FirebaseAuth.instance;
    unawaited(_verifyAccess());
  }

  Future<void> _verifyAccess() async {
    try {
      final user = _auth.currentUser;
      if (user == null || !await hasSuperAdminAccess(user)) {
        if (user != null) await _auth.signOut();
        if (!mounted) return;
        setState(() {
          _authorizationError = 'This account is not the verified Super Admin.';
          _checkingAccess = false;
        });
        return;
      }
      if (!mounted) return;
      setState(() {
        _admin = user;
        _checkingAccess = false;
      });
      _notificationSubscription = _service.watchNotifications().listen(
        (snapshot) {
          if (!mounted) return;
          setState(() {
            _unreadNotifications = snapshot.docs.length;
            _notificationError = null;
          });
        },
        onError: (Object error) {
          if (!mounted) return;
          setState(() => _notificationError = error.toString());
        },
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _authorizationError = 'Could not verify administrator access: $error';
        _checkingAccess = false;
      });
    }
  }

  @override
  void dispose() {
    unawaited(_notificationSubscription?.cancel() ?? Future<void>.value());
    super.dispose();
  }

  String get _title => switch (_section) {
    _AdminSection.overview => 'Dashboard overview',
    _AdminSection.statistics => 'Application statistics',
    _AdminSection.buyers => 'Buyer management',
    _AdminSection.vendors => 'Vendor management',
    _AdminSection.products => 'Product listings',
    _AdminSection.orders => 'Orders & transactions',
    _AdminSection.reports => 'Complaints & reports',
    _AdminSection.notifications => 'Admin notifications',
    _AdminSection.activity => 'Activity logs',
    _AdminSection.settings => 'Admin settings',
  };

  Future<void> _signOut() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out of admin?'),
        content: const Text(
          'You will return to the marketplace welcome screen.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await _auth.signOut();
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void _select(_AdminSection section) {
    setState(() => _section = section);
    if (MediaQuery.sizeOf(context).width < 900) {
      Navigator.of(context).pop();
    }
  }

  Widget _page() => switch (_section) {
    _AdminSection.overview => _OverviewPage(service: _service),
    _AdminSection.statistics => _StatisticsPage(service: _service),
    _AdminSection.buyers => _AdminRecordsPage(
      key: const ValueKey('buyers'),
      service: _service,
      type: AdminRecordType.buyers,
    ),
    _AdminSection.vendors => _AdminRecordsPage(
      key: const ValueKey('vendors'),
      service: _service,
      type: AdminRecordType.vendors,
    ),
    _AdminSection.products => _AdminRecordsPage(
      key: const ValueKey('products'),
      service: _service,
      type: AdminRecordType.listings,
    ),
    _AdminSection.orders => _AdminRecordsPage(
      key: const ValueKey('orders'),
      service: _service,
      type: AdminRecordType.orders,
    ),
    _AdminSection.reports => _AdminRecordsPage(
      key: const ValueKey('reports'),
      service: _service,
      type: AdminRecordType.reports,
    ),
    _AdminSection.notifications => _AdminRecordsPage(
      key: const ValueKey('notifications'),
      service: _service,
      type: AdminRecordType.notifications,
    ),
    _AdminSection.activity => _AdminRecordsPage(
      key: const ValueKey('activity'),
      service: _service,
      type: AdminRecordType.activityLogs,
    ),
    _AdminSection.settings => _SettingsPage(
      admin: _admin,
      notificationError: _notificationError,
      onSignOut: _signOut,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 900;
    return Scaffold(
      backgroundColor: _adminCanvas,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        title: Text(
          _title,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Tooltip(
              message: 'Unread notifications',
              child: Badge(
                isLabelVisible: _unreadNotifications > 0,
                label: Text('$_unreadNotifications'),
                child: IconButton(
                  onPressed: () => _select(_AdminSection.notifications),
                  icon: const Icon(Icons.notifications_none),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: _signOut,
            icon: const Icon(Icons.logout),
          ),
          const SizedBox(width: 8),
        ],
      ),
      drawer: compact
          ? Drawer(
              child: _AdminSidebar(
                selected: _section,
                unreadNotifications: _unreadNotifications,
                onSelect: _select,
              ),
            )
          : null,
      body: _checkingAccess
          ? const Center(child: CircularProgressIndicator())
          : _authorizationError != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ErrorBanner(_authorizationError!),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Return'),
                  ),
                ],
              ),
            )
          : Row(
              children: [
                if (!compact)
                  SizedBox(
                    width: 252,
                    child: _AdminSidebar(
                      selected: _section,
                      unreadNotifications: _unreadNotifications,
                      onSelect: _select,
                    ),
                  ),
                Expanded(
                  child: _notificationError == null
                      ? _page()
                      : Column(
                          children: [
                            _ErrorBanner(
                              'Could not load notification count: $_notificationError',
                            ),
                            Expanded(child: _page()),
                          ],
                        ),
                ),
              ],
            ),
    );
  }
}

class _AdminSidebar extends StatelessWidget {
  const _AdminSidebar({
    required this.selected,
    required this.unreadNotifications,
    required this.onSelect,
  });

  final _AdminSection selected;
  final int unreadNotifications;
  final ValueChanged<_AdminSection> onSelect;

  @override
  Widget build(BuildContext context) {
    final items = <(_AdminSection, String, IconData)>[
      (_AdminSection.overview, 'Overview', Icons.space_dashboard_outlined),
      (_AdminSection.statistics, 'Statistics', Icons.analytics_outlined),
      (_AdminSection.buyers, 'Buyers', Icons.people_outline),
      (_AdminSection.vendors, 'Vendors', Icons.storefront_outlined),
      (_AdminSection.products, 'Products', Icons.inventory_2_outlined),
      (_AdminSection.orders, 'Orders', Icons.receipt_long_outlined),
      (_AdminSection.reports, 'Complaints & reports', Icons.flag_outlined),
      (_AdminSection.notifications, 'Notifications', Icons.notifications_none),
      (_AdminSection.activity, 'Activity logs', Icons.history),
      (_AdminSection.settings, 'Settings', Icons.settings_outlined),
    ];
    return ColoredBox(
      color: Colors.white,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
              child: Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: Color(0xFFEAF1E9),
                    child: Icon(Icons.eco_outlined, color: _adminForest),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text(
                          'Local Market',
                          style: TextStyle(
                            color: _adminDark,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'ADMIN CONSOLE',
                          style: TextStyle(
                            color: _adminMuted,
                            fontSize: 10,
                            letterSpacing: 1.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: _adminLine),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                  horizontal: 10,
                ),
                children: [
                  for (final (section, label, icon) in items)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: ListTile(
                        selected: selected == section,
                        selectedColor: _adminDark,
                        selectedTileColor: const Color(0xFFEAF1E9),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        leading: Icon(icon),
                        title: Text(
                          label,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        trailing:
                            section == _AdminSection.notifications &&
                                unreadNotifications > 0
                            ? Badge(label: Text('$unreadNotifications'))
                            : null,
                        onTap: () => onSelect(section),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 1, color: _adminLine),
            const Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'Admin access requires the verified allowlisted email.',
                style: TextStyle(color: _adminMuted, fontSize: 11),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OverviewPage extends StatelessWidget {
  const _OverviewPage({required this.service});

  final AdminDashboardService service;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AdminDashboardStats>(
      stream: service.watchOverview(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _PageError(
            message: 'Could not load live dashboard data: ${snapshot.error}',
            onRetry: () {},
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final stats = snapshot.data!;
        return LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 1200
                ? 4
                : constraints.maxWidth >= 700
                ? 3
                : 2;
            final cards = <_SummaryData>[
              _SummaryData(
                'Total registered users',
                stats.totalUsers,
                Icons.groups_outlined,
                const Color(0xFFEAF1F8),
              ),
              _SummaryData(
                'Registered buyers',
                stats.buyers,
                Icons.person_outline,
                const Color(0xFFEAF1F8),
              ),
              _SummaryData(
                'Registered vendors',
                stats.vendors,
                Icons.storefront_outlined,
                const Color(0xFFEAF1E9),
              ),
              _SummaryData(
                'Pending applications',
                stats.pendingVendors,
                Icons.hourglass_top,
                const Color(0xFFFFF2DA),
              ),
              _SummaryData(
                'Approved vendors',
                stats.approvedVendors,
                Icons.verified_outlined,
                const Color(0xFFE7F4EC),
              ),
              _SummaryData(
                'Rejected applications',
                stats.rejectedVendors,
                Icons.block_outlined,
                const Color(0xFFFCE9E6),
              ),
              _SummaryData(
                'Suspended accounts',
                stats.suspendedAccounts,
                Icons.person_off_outlined,
                const Color(0xFFFCE9E6),
              ),
              _SummaryData(
                'Product listings',
                stats.listings,
                Icons.inventory_2_outlined,
                const Color(0xFFEAF1F8),
              ),
              _SummaryData(
                'Active listings',
                stats.activeListings,
                Icons.check_circle_outline,
                const Color(0xFFE7F4EC),
              ),
              _SummaryData(
                'Removed listings',
                stats.removedListings,
                Icons.remove_circle_outline,
                const Color(0xFFFCE9E6),
              ),
              _SummaryData(
                'Total orders',
                stats.orders,
                Icons.receipt_long_outlined,
                const Color(0xFFEAF1F8),
              ),
              _SummaryData(
                'Pending orders',
                stats.pendingOrders,
                Icons.pending_actions,
                const Color(0xFFFFF2DA),
              ),
              _SummaryData(
                'Completed orders',
                stats.completedOrders,
                Icons.task_alt,
                const Color(0xFFE7F4EC),
              ),
              _SummaryData(
                'Cancelled orders',
                stats.cancelledOrders,
                Icons.cancel_outlined,
                const Color(0xFFFCE9E6),
              ),
              _SummaryData(
                'Complaints & reports',
                stats.reports,
                Icons.flag_outlined,
                const Color(0xFFFFF2DA),
              ),
              _SummaryData(
                'Unresolved reports',
                stats.unresolvedReports,
                Icons.outlined_flag,
                const Color(0xFFFFF2DA),
              ),
              _SummaryData(
                'Reported products',
                stats.reportedProducts,
                Icons.report_gmailerrorred_outlined,
                const Color(0xFFFCE9E6),
              ),
            ];
            return ListView(
              padding: const EdgeInsets.all(22),
              children: [
                const Text(
                  'Marketplace at a glance',
                  style: TextStyle(
                    color: _adminDark,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 5),
                const Text(
                  'Live counts from your Firebase marketplace collections.',
                  style: TextStyle(color: _adminMuted),
                ),
                const SizedBox(height: 20),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: cards.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: constraints.maxWidth < 430 ? 1.2 : 1.65,
                  ),
                  itemBuilder: (context, index) => _SummaryCard(cards[index]),
                ),
                const SizedBox(height: 22),
                Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [
                    _StatusChart(
                      width: constraints.maxWidth < 760
                          ? constraints.maxWidth
                          : (constraints.maxWidth - 14) / 2,
                      title: 'Vendor applications',
                      values: stats.vendorStatus,
                      total: stats.vendors,
                    ),
                    _StatusChart(
                      width: constraints.maxWidth < 760
                          ? constraints.maxWidth
                          : (constraints.maxWidth - 14) / 2,
                      title: 'Orders',
                      values: stats.orderStatus,
                      total: stats.orders,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const _InfoPanel(
                  icon: Icons.payments_outlined,
                  title: 'Transactions are monitoring-only',
                  message: 'The marketplace currently records order totals and statuses but does not support payment processing. The admin console cannot change financial records.',
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _StatisticsPage extends StatelessWidget {
  const _StatisticsPage({required this.service});

  final AdminDashboardService service;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AdminDashboardStats>(
      stream: service.watchOverview(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _PageError(
            message: 'Could not load live statistics: ${snapshot.error}',
            onRetry: () {},
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final stats = snapshot.data!;
        return LayoutBuilder(
          builder: (context, constraints) {
            final chartWidth = constraints.maxWidth < 760
                ? constraints.maxWidth
                : (constraints.maxWidth - 14) / 2;
            return ListView(
              padding: const EdgeInsets.all(22),
              children: [
                const Text(
                  'Application statistics',
                  style: TextStyle(
                    color: _adminDark,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '${stats.totalUsers} registered users · ${stats.listings} listings · ${stats.orders} orders · ${stats.reports} reports',
                  style: const TextStyle(color: _adminMuted),
                ),
                const SizedBox(height: 18),
                _RegistrationTrendChart(points: stats.registrationTrend),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [
                    _StatusChart(
                      width: chartWidth,
                      title: 'Buyer-to-vendor distribution',
                      values: [
                        AdminChartValue('Buyers', stats.buyers),
                        AdminChartValue('Vendors', stats.vendors),
                      ],
                      total: stats.totalUsers,
                    ),
                    _StatusChart(
                      width: chartWidth,
                      title: 'Vendor approval',
                      values: stats.vendorStatus,
                      total: stats.vendors,
                    ),
                    _StatusChart(
                      width: chartWidth,
                      title: 'Product listings',
                      values: [
                        AdminChartValue('Active', stats.activeListings),
                        AdminChartValue('Removed', stats.removedListings),
                        AdminChartValue(
                          'Other',
                          stats.listings -
                              stats.activeListings -
                              stats.removedListings,
                        ),
                      ],
                      total: stats.listings,
                    ),
                    _StatusChart(
                      width: chartWidth,
                      title: 'Order status',
                      values: stats.orderStatus,
                      total: stats.orders,
                    ),
                    _StatusChart(
                      width: chartWidth,
                      title: 'Complaint and report status',
                      values: [
                        AdminChartValue('Pending', stats.pendingReports),
                        AdminChartValue(
                          'Under review',
                          stats.underReviewReports,
                        ),
                        AdminChartValue('Resolved', stats.resolvedReports),
                        AdminChartValue('Rejected', stats.rejectedReports),
                      ],
                      total: stats.reports,
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _RegistrationTrendChart extends StatelessWidget {
  const _RegistrationTrendChart({required this.points});

  final List<AdminRegistrationPoint> points;

  @override
  Widget build(BuildContext context) {
    final maximum = points.fold<int>(
      0,
      (highest, point) => point.total > highest ? point.total : highest,
    );
    return Card(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: _adminLine),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'User registrations · last 7 days',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            const Text(
              'Counts are based on users.created_at in Firestore.',
              style: TextStyle(color: _adminMuted, fontSize: 12),
            ),
            const SizedBox(height: 18),
            SizedBox(
              height: 150,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final point in points)
                    Expanded(
                      child: Tooltip(
                        message:
                            '${point.buyers} buyers · ${point.vendors} vendors',
                        child: Column(
                          children: [
                            Text(
                              '${point.total}',
                              style: const TextStyle(
                                color: _adminMuted,
                                fontSize: 11,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Expanded(
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  _RegistrationBar(
                                    value: point.buyers,
                                    maximum: maximum,
                                    color: _adminForest,
                                  ),
                                  const SizedBox(width: 3),
                                  _RegistrationBar(
                                    value: point.vendors,
                                    maximum: maximum,
                                    color: const Color(0xFF91A77C),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${point.date.month}/${point.date.day}',
                              style: const TextStyle(
                                color: _adminMuted,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            const Wrap(
              spacing: 18,
              children: [
                _ChartLegend(color: _adminForest, label: 'Buyers'),
                _ChartLegend(color: Color(0xFF91A77C), label: 'Vendors'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RegistrationBar extends StatelessWidget {
  const _RegistrationBar({
    required this.value,
    required this.maximum,
    required this.color,
  });

  final int value;
  final int maximum;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final height = value == 0 ? 2.0 : 8 + 68 * value / maximum;
    return Container(
      width: 9,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
      ),
    );
  }
}

class _ChartLegend extends StatelessWidget {
  const _ChartLegend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(fontSize: 12, color: _adminMuted)),
    ],
  );
}

class _SummaryData {
  const _SummaryData(this.label, this.value, this.icon, this.background);
  final String label;
  final int value;
  final IconData icon;
  final Color background;
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard(this.data);
  final _SummaryData data;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: _adminLine),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 17,
                  backgroundColor: data.background,
                  child: Icon(data.icon, color: _adminForest, size: 18),
                ),
                const Spacer(),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${data.value}',
                    style: const TextStyle(
                      color: _adminDark,
                      fontSize: 25,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Text(
              data.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _adminMuted,
                fontSize: 12,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusChart extends StatelessWidget {
  const _StatusChart({
    required this.width,
    required this.title,
    required this.values,
    required this.total,
  });

  final String title;
  final List<AdminChartValue> values;
  final int total;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Card(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: _adminLine),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 14),
              for (final item in values) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.label,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    Text(
                      '${item.value}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                LinearProgressIndicator(
                  value: total == 0 ? 0 : (item.value / total).clamp(0, 1),
                  minHeight: 7,
                  borderRadius: BorderRadius.circular(5),
                  color: _statusColor(item.label),
                  backgroundColor: const Color(0xFFEDEFEA),
                ),
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _AdminRecordsPage extends StatefulWidget {
  const _AdminRecordsPage({
    super.key,
    required this.service,
    required this.type,
  });

  final AdminDashboardService service;
  final AdminRecordType type;

  @override
  State<_AdminRecordsPage> createState() => _AdminRecordsPageState();
}

class _AdminRecordsPageState extends State<_AdminRecordsPage> {
  final _searchController = TextEditingController();
  final List<DocumentSnapshot<Map<String, dynamic>>?> _cursors = [null];
  AdminRecordPage? _page;
  Object? _error;
  bool _loading = true;
  String _filter = 'All';
  int _pageIndex = 0;
  final Set<String> _workingIds = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String get _searchHint => switch (widget.type) {
    AdminRecordType.buyers => 'Search name, email or user ID',
    AdminRecordType.vendors => 'Search name, business, email or user ID',
    AdminRecordType.listings => 'Search product name or listing ID',
    AdminRecordType.orders => 'Search order ID',
    AdminRecordType.reports => 'Search report ID or reason',
    AdminRecordType.notifications => 'Search notification',
    AdminRecordType.activityLogs => 'Search action or target ID',
  };

  List<String> get _filters => switch (widget.type) {
    AdminRecordType.vendors => const [
      'All',
      'Pending',
      'Approved',
      'Rejected',
      'Suspended',
    ],
    AdminRecordType.listings => const [
      'All',
      'Active',
      'Removed',
      'Fruits',
      'Vegetables',
    ],
    AdminRecordType.orders => const [
      'All',
      'Pending',
      'Accepted',
      'Processing',
      'Completed',
      'Cancelled',
    ],
    AdminRecordType.reports => const [
      'All',
      'Pending',
      'Under_review',
      'Resolved',
      'Rejected',
    ],
    AdminRecordType.notifications => const ['All', 'Unread'],
    _ => const ['All'],
  };

  Future<void> _load({bool reset = false}) async {
    if (reset) {
      _pageIndex = 0;
      _cursors
        ..clear()
        ..add(null);
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.service.loadPage(
        widget.type,
        after: _cursors[_pageIndex],
        search: _searchController.text,
        filter: _filter == 'Under_review' ? 'under_review' : _filter,
      );
      if (!mounted) return;
      setState(() {
        _page = page;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  void _nextPage() {
    final page = _page;
    if (page == null || !page.hasMore || page.lastDocument == null) return;
    setState(() {
      _pageIndex++;
      _cursors.add(page.lastDocument);
    });
    _load();
  }

  void _previousPage() {
    if (_pageIndex == 0) return;
    setState(() => _pageIndex--);
    _load();
  }

  Future<void> _runAction(
    String id,
    Future<void> Function() action, {
    String successMessage = 'Changes saved.',
  }) async {
    if (_workingIds.contains(id)) return;
    setState(() => _workingIds.add(id));
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(successMessage)));
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Action failed: $error')));
    } finally {
      if (mounted) setState(() => _workingIds.remove(id));
    }
  }

  Future<bool> _confirm(String title, String detail) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      ) ==
      true;

  Future<String?> _askForReason({
    required String title,
    required String label,
    required String confirmLabel,
  }) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 2,
          maxLines: 5,
          maxLength: 1000,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (controller.text.trim().isNotEmpty) {
                Navigator.pop(context, controller.text.trim());
              }
            },
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _reviewVendor(
    DocumentSnapshot<Map<String, dynamic>> document,
    String decision,
  ) async {
    String? reason;
    if (decision == 'rejected') {
      reason = await _askForReason(
        title: 'Reject vendor application',
        label: 'Reason for rejection',
        confirmLabel: 'Reject application',
      );
      if (reason == null) return;
    } else if (!await _confirm(
      'Approve vendor?',
      'This will allow the vendor to publish listings in the marketplace.',
    )) {
      return;
    }
    await _runAction(
      document.id,
      () => widget.service.reviewVendor(
        userId: document.id,
        decision: decision,
        reason: reason,
      ),
      successMessage: decision == 'approved'
          ? 'Vendor application approved.'
          : 'Vendor application rejected.',
    );
  }

  Future<void> _changeAccountStatus(
    DocumentSnapshot<Map<String, dynamic>> document,
    Map<String, dynamic> data,
  ) async {
    final suspending = data['account_status'] != 'suspended';
    final reason = await _askForReason(
      title: suspending ? 'Suspend account' : 'Reactivate account',
      label: 'Reason',
      confirmLabel: suspending ? 'Suspend account' : 'Reactivate account',
    );
    if (reason == null) return;
    await _runAction(
      document.id,
      () => widget.service.setAccountStatus(
        userId: document.id,
        status: suspending ? 'suspended' : 'active',
        reason: reason,
      ),
      successMessage: suspending
          ? 'Account suspended.'
          : 'Account reactivated.',
    );
  }

  Future<void> _moderateListing(
    DocumentSnapshot<Map<String, dynamic>> document,
    Map<String, dynamic> data,
  ) async {
    final removing = data['moderation_status'] != 'removed';
    String? reason;
    if (removing) {
      reason = await _askForReason(
        title: 'Remove product listing',
        label: 'Reason for removal',
        confirmLabel: 'Remove listing',
      );
      if (reason == null) return;
    } else if (!await _confirm(
      'Restore listing?',
      'This listing will become visible to marketplace users again.',
    )) {
      return;
    }
    await _runAction(
      document.id,
      () => widget.service.moderateListing(
        listingId: document.id,
        status: removing ? 'removed' : 'approved',
        reason: reason,
      ),
      successMessage: removing ? 'Listing removed.' : 'Listing restored.',
    );
  }

  Future<void> _openUserDetails(
    DocumentSnapshot<Map<String, dynamic>> document,
  ) async {
    final data = document.data() ?? <String, dynamic>{};
    final orderFuture = widget.service.loadUserOrders(document.id);
    final reportsFuture = widget.service.loadUserReports(document.id);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_displayUser(data)),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: ProfilePhotoAvatar(
                    radius: 46,
                    photoUrl: data['profile_photo_url'] as String?,
                    photoBytes: _imageBytes(data['profile_photo_bytes']),
                  ),
                ),
                const SizedBox(height: 12),
                _DetailGrid(data: data, documentId: document.id),
                const SizedBox(height: 16),
                FutureBuilder<
                  List<QueryDocumentSnapshot<Map<String, dynamic>>>
                >(
                  future: orderFuture,
                  builder: (context, snapshot) => _InfoPanel(
                    icon: Icons.receipt_long_outlined,
                    title: 'Order history',
                    message: snapshot.hasError
                        ? 'Could not load order history: ${snapshot.error}'
                        : snapshot.hasData
                        ? '${snapshot.data!.length} related transactions found.'
                        : 'Loading transaction history…',
                    trailing: snapshot.hasData
                        ? TextButton(
                            onPressed: () => _showOrderHistory(
                              _displayUser(data),
                              snapshot.data!,
                            ),
                            child: const Text('View'),
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 10),
                FutureBuilder<
                  List<QueryDocumentSnapshot<Map<String, dynamic>>>
                >(
                  future: reportsFuture,
                  builder: (context, snapshot) => _InfoPanel(
                    icon: Icons.flag_outlined,
                    title: 'Reports about this user',
                    message: snapshot.hasError
                        ? 'Could not load reports: ${snapshot.error}'
                        : snapshot.hasData
                        ? '${snapshot.data!.length} report(s) found.'
                        : 'Loading reports…',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _showOrderHistory(
    String title,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> documents,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$title · order history'),
        content: SizedBox(
          width: 580,
          child: documents.isEmpty
              ? const _EmptyState(message: 'No order history was found.')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final document in documents)
                      _HistoryTile(
                        title: 'Order ${document.id}',
                        subtitle:
                            '${document.data()['status'] ?? 'unknown'} · ${_formatDate(document.data()['created_at'])}',
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _openVendorDetails(
    DocumentSnapshot<Map<String, dynamic>> document,
  ) async {
    final data = document.data() ?? <String, dynamic>{};
    final listingsFuture = widget.service.loadVendorListings(document.id);
    final ordersFuture = widget.service.loadVendorOrders(document.id);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          data['company_name'] as String? ??
              data['full_name'] as String? ??
              'Vendor',
        ),
        content: SizedBox(
          width: 600,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: ProfilePhotoAvatar(
                    radius: 46,
                    photoUrl: data['profile_photo_url'] as String?,
                    photoBytes: _imageBytes(data['profile_photo_bytes']),
                    placeholderIcon: Icons.storefront_outlined,
                  ),
                ),
                const SizedBox(height: 12),
                _DetailGrid(data: data, documentId: document.id),
                const SizedBox(height: 16),
                FutureBuilder<
                  List<QueryDocumentSnapshot<Map<String, dynamic>>>
                >(
                  future: listingsFuture,
                  builder: (context, snapshot) => _InfoPanel(
                    icon: Icons.inventory_2_outlined,
                    title: 'Vendor product listings',
                    message: snapshot.hasError
                        ? 'Could not load listings: ${snapshot.error}'
                        : snapshot.hasData
                        ? '${snapshot.data!.length} listing(s) found.'
                        : 'Loading vendor listings…',
                    trailing: snapshot.hasData
                        ? TextButton(
                            onPressed: () => _showVendorListings(
                              data['company_name'] as String? ?? 'Vendor',
                              snapshot.data!,
                            ),
                            child: const Text('View'),
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 10),
                FutureBuilder<
                  List<QueryDocumentSnapshot<Map<String, dynamic>>>
                >(
                  future: ordersFuture,
                  builder: (context, snapshot) => _InfoPanel(
                    icon: Icons.receipt_long_outlined,
                    title: 'Vendor order history',
                    message: snapshot.hasError
                        ? 'Could not load order history: ${snapshot.error}'
                        : snapshot.hasData
                        ? '${snapshot.data!.length} order(s) found.'
                        : 'Loading orders…',
                    trailing: snapshot.hasData
                        ? TextButton(
                            onPressed: () => _showOrderHistory(
                              data['company_name'] as String? ?? 'Vendor',
                              snapshot.data!,
                            ),
                            child: const Text('View'),
                          )
                        : null,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _showVendorListings(
    String title,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> documents,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$title · listings'),
        content: SizedBox(
          width: 580,
          child: documents.isEmpty
              ? const _EmptyState(message: 'No product listings were found.')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final document in documents)
                      _HistoryTile(
                        title:
                            document.data()['name'] as String? ?? document.id,
                        subtitle:
                            '${document.data()['status'] ?? 'unknown'} · ${document.data()['category'] ?? 'Uncategorized'} · ${_formatDate(document.data()['created_at'])}',
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _openReport(
    DocumentSnapshot<Map<String, dynamic>> document,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (context) => _ReportReviewDialog(
        document: document,
        service: widget.service,
        onSave: (status, remark) async {
          await widget.service.updateReport(
            reportId: document.id,
            status: status,
            remark: remark,
          );
          await _load(reset: true);
        },
      ),
    );
  }

  Future<void> _openDetails(
    DocumentSnapshot<Map<String, dynamic>> document,
  ) async {
    switch (widget.type) {
      case AdminRecordType.buyers:
        await _openUserDetails(document);
        break;
      case AdminRecordType.vendors:
        await _openVendorDetails(document);
        break;
      case AdminRecordType.reports:
        await _openReport(document);
        break;
      default:
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(
              _recordTitle(
                widget.type,
                document.data() ?? const {},
                document.id,
              ),
            ),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.type == AdminRecordType.listings)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: _ListingThumbnail(
                          service: widget.service,
                          documentId: document.id,
                          data: document.data() ?? const {},
                          size: 220,
                        ),
                      ),
                    _DetailGrid(
                      data: document.data() ?? const {},
                      documentId: document.id,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          ),
        );
    }
  }

  List<Widget> _actionsFor(
    DocumentSnapshot<Map<String, dynamic>> document,
    Map<String, dynamic> data,
  ) {
    switch (widget.type) {
      case AdminRecordType.buyers:
        return [
          _smallAction(
            label: 'Details',
            icon: Icons.person_search_outlined,
            onPressed: () => _openUserDetails(document),
          ),
          _smallAction(
            label: data['account_status'] == 'suspended'
                ? 'Reactivate'
                : 'Suspend',
            icon: data['account_status'] == 'suspended'
                ? Icons.check_circle_outline
                : Icons.block_outlined,
            onPressed: () => _changeAccountStatus(document, data),
          ),
        ];
      case AdminRecordType.vendors:
        return [
          _smallAction(
            label: 'Details',
            icon: Icons.storefront_outlined,
            onPressed: () => _openVendorDetails(document),
          ),
          if ((data['vendor_approval_status'] ?? 'approved') == 'pending') ...[
            _smallAction(
              label: 'Approve',
              icon: Icons.check_circle_outline,
              onPressed: () => _reviewVendor(document, 'approved'),
            ),
            _smallAction(
              label: 'Reject',
              icon: Icons.block_outlined,
              onPressed: () => _reviewVendor(document, 'rejected'),
            ),
          ],
          _smallAction(
            label: data['account_status'] == 'suspended'
                ? 'Reactivate'
                : 'Suspend',
            icon: Icons.admin_panel_settings_outlined,
            onPressed: () => _changeAccountStatus(document, data),
          ),
        ];
      case AdminRecordType.listings:
        return [
          _smallAction(
            label: data['moderation_status'] == 'removed'
                ? 'Restore'
                : 'Remove',
            icon: data['moderation_status'] == 'removed'
                ? Icons.restore_outlined
                : Icons.delete_outline,
            onPressed: () => _moderateListing(document, data),
          ),
        ];
      case AdminRecordType.reports:
        return [
          _smallAction(
            label: 'Review',
            icon: Icons.rate_review_outlined,
            onPressed: () => _openReport(document),
          ),
          _smallAction(
            label: 'History',
            icon: Icons.history,
            onPressed: () => _showReportHistory(document.id),
          ),
        ];
      case AdminRecordType.notifications:
        if (data['read'] == true) return const [];
        return [
          _smallAction(
            label: 'Mark read',
            icon: Icons.mark_email_read_outlined,
            onPressed: () => _runAction(
              document.id,
              () => widget.service.markNotificationRead(document.id),
              successMessage: 'Notification marked as read.',
            ),
          ),
        ];
      case AdminRecordType.orders:
      case AdminRecordType.activityLogs:
        return const [];
    }
  }

  Future<void> _showReportHistory(String reportId) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Report history'),
        content: SizedBox(
          width: 560,
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: widget.service.watchReportHistory(reportId),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Text('Could not load report history: ${snapshot.error}');
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.data!.docs.isEmpty) {
                return const _EmptyState(
                  message: 'No review actions have been recorded.',
                );
              }
              return ListView(
                shrinkWrap: true,
                children: [
                  for (final event in snapshot.data!.docs)
                    _HistoryTile(
                      title:
                          '${event.data()['previous_status'] ?? 'new'} → ${event.data()['new_status'] ?? 'updated'}',
                      subtitle:
                          '${event.data()['admin_email'] ?? event.data()['admin_uid'] ?? 'Admin'} · ${_formatDate(event.data()['created_at'])}\n${event.data()['remark'] ?? ''}',
                    ),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _page?.documents ?? const [];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 390,
                child: TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _load(reset: true),
                  decoration: InputDecoration(
                    hintText: _searchHint,
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: IconButton(
                      tooltip: 'Search',
                      onPressed: () => _load(reset: true),
                      icon: const Icon(Icons.arrow_forward),
                    ),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: _adminLine),
                    ),
                  ),
                ),
              ),
              if (_filters.length > 1)
                DropdownButton<String>(
                  value: _filter,
                  items: _filters
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(value.replaceAll('_', ' ')),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() => _filter = value);
                    _load(reset: true);
                  },
                ),
              OutlinedButton.icon(
                onPressed: () => _load(reset: true),
                icon: const Icon(Icons.refresh),
                label: const Text('Refresh'),
              ),
            ],
          ),
        ),
        if (_error != null) _ErrorBanner('Could not load records: $_error'),
        Expanded(
          child: _loading && _page == null
              ? const Center(child: CircularProgressIndicator())
              : _loading
              ? const Center(child: CircularProgressIndicator())
              : rows.isEmpty
              ? const _EmptyState(
                  message: 'No records match this search or filter.',
                )
              : RefreshIndicator(
                  onRefresh: () => _load(reset: true),
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                    itemCount: rows.length,
                    itemBuilder: (context, index) {
                      final document = rows[index];
                      final data = document.data() ?? <String, dynamic>{};
                      return _RecordCard(
                        key: ValueKey(document.id),
                        service: widget.service,
                        type: widget.type,
                        document: document,
                        data: data,
                        working: _workingIds.contains(document.id),
                        actions: _actionsFor(document, data),
                        onTap: () => _openDetails(document),
                      );
                    },
                  ),
                ),
        ),
        if (!_loading && rows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text('Page ${_pageIndex + 1}'),
                const SizedBox(width: 12),
                IconButton(
                  tooltip: 'Previous page',
                  onPressed: _pageIndex > 0 ? _previousPage : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton(
                  tooltip: 'Next page',
                  onPressed: _page?.hasMore == true ? _nextPage : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _RecordCard extends StatelessWidget {
  const _RecordCard({
    super.key,
    required this.service,
    required this.type,
    required this.document,
    required this.data,
    required this.working,
    required this.actions,
    required this.onTap,
  });

  final AdminDashboardService service;
  final AdminRecordType type;
  final DocumentSnapshot<Map<String, dynamic>> document;
  final Map<String, dynamic> data;
  final bool working;
  final List<Widget> actions;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final status = _statusFor(type, data);
    return Card(
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: _adminLine),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _recordThumbnail(),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _recordTitle(type, data, document.id),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: _adminDark,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if (status != null) _StatusBadge(status),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          _recordSubtitle(type, data, document.id),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: _adminMuted,
                            fontSize: 12,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (working) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(minHeight: 2),
              ],
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    alignment: WrapAlignment.end,
                    children: actions,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _recordThumbnail() {
    if (type == AdminRecordType.buyers || type == AdminRecordType.vendors) {
      return ProfilePhotoAvatar(
        radius: 33,
        photoUrl: data['profile_photo_url'] as String?,
        photoBytes: _imageBytes(data['profile_photo_bytes']),
        placeholderIcon: type == AdminRecordType.vendors
            ? Icons.storefront_outlined
            : Icons.person_outline,
      );
    }
    if (type == AdminRecordType.listings) {
      return _ListingThumbnail(
        service: service,
        documentId: document.id,
        data: data,
      );
    }
    return _RecordIcon(type: type);
  }
}

class _ListingThumbnail extends StatefulWidget {
  const _ListingThumbnail({
    required this.service,
    required this.documentId,
    required this.data,
    this.size = 66,
  });

  final AdminDashboardService service;
  final String documentId;
  final Map<String, dynamic> data;
  final double size;

  @override
  State<_ListingThumbnail> createState() => _ListingThumbnailState();
}

class _ListingThumbnailState extends State<_ListingThumbnail> {
  Future<Uint8List?>? _imageFuture;

  @override
  void initState() {
    super.initState();
    _startImageLoad();
  }

  @override
  void didUpdateWidget(covariant _ListingThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.documentId != widget.documentId) _startImageLoad();
  }

  void _startImageLoad() {
    final hasUrl = _listingImageUrl(widget.data).isNotEmpty;
    final hasBytes =
        _imageBytes(widget.data['image_bytes'])?.isNotEmpty ?? false;
    final chunks = widget.data['image_chunk_count'];
    _imageFuture = !hasUrl && !hasBytes && chunks is int && chunks > 0
        ? widget.service.loadListingImage(widget.documentId)
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _imageBytes(widget.data['image_bytes']);
    if (bytes?.isNotEmpty == true) return _memoryImage(bytes!);

    final imageUrl = _listingImageUrl(widget.data);
    if (imageUrl.isNotEmpty) {
      return _frame(
        Image.network(
          imageUrl,
          width: widget.size,
          height: widget.size,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => _placeholder(),
        ),
      );
    }

    final imageFuture = _imageFuture;
    if (imageFuture == null) return _placeholder();
    return FutureBuilder<Uint8List?>(
      future: imageFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError) return _placeholder();
        final loadedBytes = snapshot.data;
        if (loadedBytes?.isNotEmpty == true) return _memoryImage(loadedBytes!);
        if (snapshot.connectionState != ConnectionState.done) {
          return SizedBox(
            width: widget.size,
            height: widget.size,
            child: const Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        return _placeholder();
      },
    );
  }

  Widget _memoryImage(Uint8List bytes) => _frame(
    Image.memory(
      bytes,
      width: widget.size,
      height: widget.size,
      fit: BoxFit.cover,
      errorBuilder: (context, error, stackTrace) => _placeholder(),
    ),
  );

  Widget _frame(Widget image) => ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: SizedBox(width: widget.size, height: widget.size, child: image),
  );

  Widget _placeholder() => SizedBox(
    width: widget.size,
    height: widget.size,
    child: _RecordIcon(type: AdminRecordType.listings),
  );
}

String _listingImageUrl(Map<String, dynamic> data) {
  final imageUrls = data['image_urls'];
  if (imageUrls is List && imageUrls.isNotEmpty && imageUrls.first is String) {
    return imageUrls.first as String;
  }
  return data['image_url'] as String? ?? '';
}

Uint8List? _imageBytes(Object? value) => switch (value) {
  Uint8List bytes => bytes,
  Blob blob => blob.bytes,
  List<int> bytes => Uint8List.fromList(bytes),
  _ => null,
};

class _RecordIcon extends StatelessWidget {
  const _RecordIcon({required this.type});
  final AdminRecordType type;

  @override
  Widget build(BuildContext context) {
    final icon = switch (type) {
      AdminRecordType.buyers => Icons.person_outline,
      AdminRecordType.vendors => Icons.storefront_outlined,
      AdminRecordType.listings => Icons.inventory_2_outlined,
      AdminRecordType.orders => Icons.receipt_long_outlined,
      AdminRecordType.reports => Icons.flag_outlined,
      AdminRecordType.notifications => Icons.notifications_none,
      AdminRecordType.activityLogs => Icons.history,
    };
    return CircleAvatar(
      radius: 25,
      backgroundColor: const Color(0xFFEAF1E9),
      child: Icon(icon, color: _adminForest),
    );
  }
}

class _ReportReviewDialog extends StatefulWidget {
  const _ReportReviewDialog({
    required this.document,
    required this.service,
    required this.onSave,
  });

  final DocumentSnapshot<Map<String, dynamic>> document;
  final AdminDashboardService service;
  final Future<void> Function(String status, String remark) onSave;

  @override
  State<_ReportReviewDialog> createState() => _ReportReviewDialogState();
}

class _ReportReviewDialogState extends State<_ReportReviewDialog> {
  late String _status;
  late final TextEditingController _remarkController;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final data = widget.document.data() ?? <String, dynamic>{};
    _status = data['status'] as String? ?? 'pending';
    _remarkController = TextEditingController(
      text: data['admin_remark'] as String? ?? '',
    );
  }

  @override
  void dispose() {
    _remarkController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_status, _remarkController.text.trim());
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.document.data() ?? <String, dynamic>{};
    return AlertDialog(
      title: const Text('Review complaint or report'),
      content: SizedBox(
        width: 570,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _DetailGrid(data: data, documentId: widget.document.id),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _status,
                decoration: const InputDecoration(
                  labelText: 'Status',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'pending', child: Text('Pending')),
                  DropdownMenuItem(
                    value: 'under_review',
                    child: Text('Under review'),
                  ),
                  DropdownMenuItem(value: 'resolved', child: Text('Resolved')),
                  DropdownMenuItem(value: 'rejected', child: Text('Rejected')),
                ],
                onChanged: _saving
                    ? null
                    : (value) {
                        if (value != null) setState(() => _status = value);
                      },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _remarkController,
                maxLength: 2000,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                  labelText: 'Admin remarks / action taken',
                  border: OutlineInputBorder(),
                ),
              ),
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: widget.service.watchReportHistory(widget.document.id),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return _ErrorBanner(
                      'Could not load report history: ${snapshot.error}',
                    );
                  }
                  final history = snapshot.data?.docs ?? const [];
                  if (history.isEmpty) {
                    return const Text(
                      'No previous review actions.',
                      style: TextStyle(color: _adminMuted, fontSize: 12),
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Previous actions',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      for (final event in history.take(5))
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            '${event.data()['new_status'] ?? 'updated'} · ${event.data()['admin_email'] ?? event.data()['admin_uid'] ?? 'Admin'} · ${_formatDate(event.data()['created_at'])}',
                            style: const TextStyle(
                              color: _adminMuted,
                              fontSize: 12,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                _ErrorBanner(_error!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save review'),
        ),
      ],
    );
  }
}

class _SettingsPage extends StatelessWidget {
  const _SettingsPage({
    required this.admin,
    required this.notificationError,
    required this.onSignOut,
  });

  final User? admin;
  final String? notificationError;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(22),
      children: [
        const Text(
          'Administrator settings',
          style: TextStyle(
            color: _adminDark,
            fontSize: 23,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 16),
        _InfoPanel(
          icon: Icons.verified_user_outlined,
          title: 'Trusted administrator session',
          message:
              '$initialSuperAdminName · ${admin?.email ?? 'Unknown'} · Role: $initialSuperAdminRole · UID ${admin?.uid ?? 'unavailable'}. Access is authorized by the verified email allowlist in Firestore Rules; a user profile role cannot grant access.',
        ),
        const SizedBox(height: 12),
        const _InfoPanel(
          icon: Icons.security_outlined,
          title: 'Protected operations',
          message: 'Admin operations are direct Firestore writes restricted by Firestore Rules to the verified Super Admin allowlist. Administrator changes cannot be made from a buyer or vendor account.',
        ),
        const SizedBox(height: 12),
        const _InfoPanel(
          icon: Icons.payments_outlined,
          title: 'Payments',
          message: 'There is no payment provider or payment status in the current marketplace schema. Orders are read-only here.',
        ),
        if (notificationError != null) ...[
          const SizedBox(height: 12),
          _ErrorBanner('Notification stream error: $notificationError'),
        ],
        const SizedBox(height: 20),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: onSignOut,
            icon: const Icon(Icons.logout),
            label: const Text('Sign out'),
          ),
        ),
      ],
    );
  }
}

class _DetailGrid extends StatelessWidget {
  const _DetailGrid({required this.data, required this.documentId});
  final Map<String, dynamic> data;
  final String documentId;

  @override
  Widget build(BuildContext context) {
    final entries = <MapEntry<String, String>>[
      MapEntry('Document ID', documentId),
      for (final entry in data.entries)
        if (entry.key != 'image_bytes' &&
            entry.key != 'profile_photo_bytes' &&
            entry.key != 'image_urls' &&
            entry.key != 'video_urls' &&
            entry.key != 'image_url' &&
            entry.value != null)
          MapEntry(_label(entry.key), _value(entry.value)),
    ];
    return Column(
      children: [
        for (final entry in entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 145,
                  child: Text(
                    entry.key,
                    style: const TextStyle(
                      color: _adminMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(
                  child: SelectableText(
                    entry.value,
                    style: const TextStyle(color: _adminInk, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _InfoPanel extends StatelessWidget {
  const _InfoPanel({
    required this.icon,
    required this.title,
    required this.message,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F8F5),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: _adminLine),
      ),
      child: Row(
        children: [
          Icon(icon, color: _adminForest),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Text(
                  message,
                  style: const TextStyle(
                    color: _adminMuted,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({required this.title, required this.subtitle});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    leading: const Icon(Icons.circle, size: 9, color: _adminForest),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    subtitle: Text(subtitle),
  );
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(label);
    return Container(
      margin: const EdgeInsets.only(left: 8),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label.replaceAll('_', ' '),
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.inbox_outlined, size: 42, color: _adminMuted),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: _adminMuted),
          ),
        ],
      ),
    ),
  );
}

class _PageError extends StatelessWidget {
  const _PageError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ErrorBanner(message),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    ),
  );
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFFCE9E6),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        const Icon(Icons.error_outline, color: Color(0xFF9A2E24)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: const TextStyle(color: Color(0xFF7D261E), fontSize: 12),
          ),
        ),
      ],
    ),
  );
}

Widget _smallAction({
  required String label,
  required IconData icon,
  required VoidCallback onPressed,
}) => TextButton.icon(
  onPressed: onPressed,
  icon: Icon(icon, size: 17),
  label: Text(label),
  style: TextButton.styleFrom(
    visualDensity: VisualDensity.compact,
    foregroundColor: _adminForest,
  ),
);

String _recordTitle(
  AdminRecordType type,
  Map<String, dynamic> data,
  String id,
) => switch (type) {
  AdminRecordType.buyers =>
    data['full_name'] as String? ?? data['email'] as String? ?? id,
  AdminRecordType.vendors =>
    data['company_name'] as String? ??
        data['full_name'] as String? ??
        data['email'] as String? ??
        id,
  AdminRecordType.listings => data['name'] as String? ?? id,
  AdminRecordType.orders => 'Order $id',
  AdminRecordType.reports => data['reason'] as String? ?? 'Marketplace report',
  AdminRecordType.notifications => data['title'] as String? ?? 'Notification',
  AdminRecordType.activityLogs => data['action'] as String? ?? 'Admin action',
};

String _recordSubtitle(
  AdminRecordType type,
  Map<String, dynamic> data,
  String id,
) => switch (type) {
  AdminRecordType.buyers =>
    '${data['email'] ?? 'No email'} · UID $id · Joined ${_formatDate(data['created_at'])}',
  AdminRecordType.vendors =>
    '${data['email'] ?? 'No email'} · ${data['business_type'] ?? 'Business type not set'} · Joined ${_formatDate(data['created_at'])}',
  AdminRecordType.listings =>
    '${data['category'] ?? 'Uncategorized'} · ${data['vendor'] ?? 'Unknown vendor'} · ${data['price'] ?? '—'} / ${data['unit'] ?? 'unit'} · Posted ${_formatDate(data['posted_at'] ?? data['created_at'])}',
  AdminRecordType.orders =>
    '${data['buyer_name'] ?? data['buyer_email'] ?? data['buyer_uid'] ?? 'Buyer unknown'} · ${data['listing'] is Map ? (data['listing'] as Map)['name'] ?? 'Product' : 'Product'} · ${data['quantity'] ?? '—'} item(s) · Total ${data['total'] ?? '—'} · ${_formatDate(data['created_at'])}',
  AdminRecordType.reports =>
    '${data['target_type'] ?? 'marketplace'} · ${data['target_id'] ?? 'No target'} · Submitted ${_formatDate(data['created_at'])}',
  AdminRecordType.notifications =>
    '${data['message'] ?? 'No details'} · ${_formatDate(data['created_at'])}',
  AdminRecordType.activityLogs =>
    '${data['description'] ?? 'No description'} · Target ${data['target_id'] ?? '—'} · ${_formatDate(data['created_at'])}',
};

String? _statusFor(AdminRecordType type, Map<String, dynamic> data) =>
    switch (type) {
      AdminRecordType.buyers || AdminRecordType.vendors =>
        data['account_status'] == 'suspended'
            ? 'suspended'
            : type == AdminRecordType.vendors
            ? data['vendor_approval_status'] as String? ?? 'approved'
            : 'active',
      AdminRecordType.listings =>
        data['moderation_status'] as String? ?? data['status'] as String?,
      AdminRecordType.orders => switch (data['status']) {
        'pending_vendor_confirmation' || 'pending' => 'Pending',
        'approved' => 'Accepted',
        'processing' => 'Processing',
        'completed' => 'Completed',
        'declined' || 'cancelled' => 'Cancelled',
        _ => data['status'] as String?,
      },
      AdminRecordType.reports => data['status'] as String? ?? 'pending',
      AdminRecordType.notifications => data['read'] == true ? 'read' : 'unread',
      AdminRecordType.activityLogs => data['action'] as String?,
    };

Color _statusColor(String status) {
  final normalized = status.toLowerCase();
  if (const [
    'approved',
    'accepted',
    'active',
    'completed',
    'resolved',
    'read',
  ].contains(normalized)) {
    return const Color(0xFF28744C);
  }
  if (const [
    'pending',
    'under_review',
    'unread',
    'processing',
  ].contains(normalized)) {
    return const Color(0xFF9B6700);
  }
  if (const [
    'rejected',
    'removed',
    'suspended',
    'declined',
    'cancelled',
  ].contains(normalized)) {
    return const Color(0xFF9A2E24);
  }
  return _adminMuted;
}

String _displayUser(Map<String, dynamic> data) =>
    data['full_name'] as String? ??
    data['email'] as String? ??
    'Marketplace user';

String _label(String key) => key
    .split('_')
    .map(
      (part) =>
          part.isEmpty ? part : '${part[0].toUpperCase()}${part.substring(1)}',
    )
    .join(' ');

String _value(Object? value) {
  if (value is Timestamp) return value.toDate().toLocal().toString();
  if (value is DateTime) return value.toLocal().toString();
  if (value is Map || value is List) return value.toString();
  return value.toString();
}

String _formatDate(Object? value) {
  DateTime? date;
  if (value is Timestamp) date = value.toDate();
  if (value is DateTime) date = value;
  if (date == null) return 'Date unavailable';
  final local = date.toLocal();
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '${local.year}-$month-$day $hour:$minute';
}
