import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:panchayat_post/core/routes/app_routes.dart';
import 'package:panchayat_post/core/widgets/responsive_layout.dart';
import 'package:panchayat_post/features/auth/data/auth_service.dart';
import 'package:panchayat_post/features/subscription/data/subscription_service.dart';
import 'package:panchayat_post/features/subscription/domain/models/account_status.dart';
import 'package:panchayat_post/features/subscription/presentation/widgets/razorpay_checkout_helper.dart';
import 'package:url_launcher/url_launcher.dart';

class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key});

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen>
    with WidgetsBindingObserver {
  final SubscriptionService _subService = SubscriptionService.instance;
  final RazorpayCheckoutHelper _razorpay = RazorpayCheckoutHelper();

  bool _isLoading = true;
  bool _isProcessing = false;
  String? _error;

  List<SubscriptionPlan> _plans = const [];
  PaymentSettings _paymentSettings = const PaymentSettings();
  AccountStatus? _accountStatus;
  List<Map<String, dynamic>> _history = const [];

  SubscriptionPlan? _activeOrderPlan;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _razorpay.init(
      onSuccess: _onRazorpaySuccess,
      onError: _onRazorpayError,
      onExternalWallet: _onExternalWallet,
    );
    _loadData();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _subService.fetchLimits().then((fresh) {
        if (mounted && fresh != null) {
          setState(() => _accountStatus = fresh);
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _razorpay.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final overview = await _subService.fetchPlansAndSettings();
      final freshLimits = await _subService.fetchLimits();
      SubscriptionOverview? statusOverview;
      try {
        statusOverview = await _subService.fetchStatus();
      } catch (error, stackTrace) {
        debugPrint('Could not load subscription status: $error\n$stackTrace');
      }

      if (!mounted) return;
      setState(() {
        _plans = overview.plans;
        _paymentSettings = overview.paymentSettings;
        _accountStatus =
            freshLimits ??
            statusOverview?.accountStatus ??
            overview.accountStatus;
        _history = statusOverview?.history ?? const [];
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _refreshAfterPurchase() async {
    await _subService.fetchLimits(throwOnError: true);
    final statusOverview = await _subService.fetchStatus();
    await AuthService().getCurrentUser(refreshRemote: true);
    if (mounted) {
      setState(() {
        _accountStatus =
            statusOverview.accountStatus ?? _subService.currentStatus;
        _history = statusOverview.history;
      });
    }
  }

  Future<void> _startRazorpayCheckout(SubscriptionPlan plan) async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);
    _activeOrderPlan = plan;

    try {
      final order = await _subService.createRazorpayOrder(plan.id);
      final user = await AuthService().getCurrentUser();

      final options = <String, dynamic>{
        'key': order.keyId.isNotEmpty
            ? order.keyId
            : _paymentSettings.razorpayKeyId,
        'amount': order.amount,
        'currency': order.currency,
        'name': 'Panchayat Post',
        'description': plan.subscriptionName,
        'order_id': order.orderId,
        'prefill': {
          'name': user?.effectiveDisplayName ?? '',
          'contact': user?.username ?? '',
        },
        'theme': {'color': '#7654C8'},
      };
      if ((options['key'] as String).trim().isEmpty ||
          order.orderId.trim().isEmpty ||
          order.amount <= 0) {
        throw const FormatException(
          'The server returned incomplete Razorpay checkout details.',
        );
      }
      _razorpay.open(options);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      _showSnack(e.toString(), isError: true);
    }
  }

  Future<void> _onRazorpaySuccess(
    String? orderId,
    String? paymentId,
    String? signature,
  ) async {
    final plan = _activeOrderPlan;
    if (plan == null) {
      if (mounted) setState(() => _isProcessing = false);
      return;
    }

    try {
      final verifiedStatus = await _subService.verifyRazorpayPurchase(
        subscriptionId: plan.id,
        orderId: orderId ?? '',
        paymentId: paymentId ?? '',
        signature: signature ?? '',
      );
      try {
        await _refreshAfterPurchase();
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _accountStatus = verifiedStatus ?? _subService.currentStatus;
          _isProcessing = false;
        });
        _showSnack(
          'Payment verified, but account refresh failed: $e',
          isError: true,
        );
        return;
      }
      if (!mounted) return;
      setState(() => _isProcessing = false);
      _showSnack(
        '${plan.subscriptionName} activated! VIP posts & limits are now unlocked.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      _showSnack(e.toString(), isError: true);
    }
  }

  void _onRazorpayError(String? message) {
    if (!mounted) return;
    setState(() => _isProcessing = false);
    final msg = message?.trim();
    _showSnack(
      msg != null && msg.isNotEmpty
          ? 'Payment failed: $msg'
          : 'Payment was cancelled or failed.',
      isError: true,
    );
  }

  void _onExternalWallet(String? walletName) {
    if (!mounted) return;
    setState(() => _isProcessing = false);
    _showSnack('External wallet selected: ${walletName ?? ''}');
  }

  Future<void> _openUpiManualDialog(SubscriptionPlan plan) async {
    final controller = TextEditingController();
    final upiId = _paymentSettings.upiId;
    final upiName = _paymentSettings.upiName;

    final submitted = await showAdaptiveModalSheet<bool>(
      context: context,
      isScrollControlled: true,
      desktopMaxWidth: 520.0,
      backgroundColor: Colors.white,
      builder: (ctx) {
        bool submitting = false;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.account_balance_wallet_rounded,
                        color: Color(0xFF7654C8),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Pay ₹${plan.subscriptionAmount} via UPI',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _paymentSettings.paymentNote,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (upiId.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  upiName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  upiId,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF7654C8),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Copy UPI ID',
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: upiId));
                              _showSnack('UPI ID copied');
                            },
                            icon: const Icon(Icons.copy_rounded, size: 19),
                          ),
                          TextButton(
                            onPressed: () async {
                              final uri = Uri.parse(
                                'upi://pay?pa=${Uri.encodeComponent(upiId)}'
                                '&pn=${Uri.encodeComponent(upiName)}'
                                '&am=${plan.subscriptionAmount}'
                                '&cu=${_paymentSettings.currency}'
                                '&tn=${Uri.encodeComponent(plan.subscriptionName)}',
                              );
                              await launchUrl(
                                uri,
                                mode: LaunchMode.externalApplication,
                              );
                            },
                            child: const Text('Pay App'),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: controller,
                    decoration: InputDecoration(
                      labelText: 'UPI Transaction Reference / UTR ID',
                      hintText: 'e.g. 412345678901',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF7654C8),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: submitting
                          ? null
                          : () async {
                              final ref = controller.text.trim();
                              if (ref.isEmpty) {
                                _showSnack(
                                  'Please enter your UPI transaction reference.',
                                  isError: true,
                                );
                                return;
                              }
                              setSheetState(() => submitting = true);
                              try {
                                final msg = await _subService
                                    .submitUpiManualPurchase(
                                      subscriptionId: plan.id,
                                      transactionRef: ref,
                                    );
                                if (ctx.mounted) Navigator.of(ctx).pop(true);
                                _showSnack(msg);
                              } catch (e) {
                                setSheetState(() => submitting = false);
                                _showSnack(e.toString(), isError: true);
                              }
                            },
                      child: submitting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'Submit for Verification',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (submitted == true) {
      await _refreshAfterPurchase();
    }
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError
            ? const Color(0xFFDC2626)
            : const Color(0xFF16A34A),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pendingUpi = _history
        .where(
          (h) =>
              h['paymentMethod'] == 'upi_manual' &&
              h['paymentStatus'] == 'pending',
        )
        .toList();

    final isDesktop = isDesktopViewport(context);

    return Scaffold(
      backgroundColor: const Color(0xFFFAF9FC),
      appBar: isDesktop
          ? null
          : AppBar(
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFF252238),
              elevation: 0.5,
              title: const Text(
                'Plans & Upgrade',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
      body: DesktopNavigationShell(
        selectedIndex: -1,
        activeRouteName: AppRoutes.subscription,
        maxContentWidth: 1080.0,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isDesktop)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24.0,
                  vertical: 14.0,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(
                    bottom: BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                ),
                child: Row(
                  children: [
                    if (Navigator.of(context).canPop()) ...[
                      IconButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back_rounded),
                        tooltip: 'Back',
                      ),
                      const SizedBox(width: 6.0),
                    ],
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Plans & Upgrade',
                            style: TextStyle(
                              fontSize: 20.0,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF252238),
                            ),
                          ),
                          Text(
                            'Unlock unlimited posters, custom frames & priority export',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            ElevatedButton(
                              onPressed: _loadData,
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _loadData,
                      child: ListView(
                        padding: EdgeInsets.all(isDesktop ? 24.0 : 16.0),
                        children: [
                          if (_accountStatus != null)
                            _buildStatusCard(_accountStatus!),
                          if (pendingUpi.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            _buildPendingUpiBanner(pendingUpi.first),
                          ],
                          const SizedBox(height: 18),
                          const Text(
                            'Choose a Plan',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF252238),
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (_plans.isEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 32),
                              child: Center(
                                child: Text('No subscription plans available.'),
                              ),
                            )
                          else if (isDesktop)
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final cols = constraints.maxWidth >= 920
                                    ? 3
                                    : 2;
                                const spacing = 16.0;
                                final cardWidth =
                                    (constraints.maxWidth -
                                        spacing * (cols - 1)) /
                                    cols;
                                return Wrap(
                                  spacing: spacing,
                                  runSpacing: spacing,
                                  children: _plans
                                      .map(
                                        (p) => SizedBox(
                                          width: cardWidth,
                                          child: _buildPlanCard(p),
                                        ),
                                      )
                                      .toList(),
                                );
                              },
                            )
                          else
                            ..._plans.map(_buildPlanCard),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusCard(AccountStatus status) {
    final isVip = status.isSubscribed;
    final end = status.subscriptionEndDate;
    final endText = end != null
        ? 'Valid till ${end.day.toString().padLeft(2, '0')}/${end.month.toString().padLeft(2, '0')}/${end.year}'
        : null;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isVip
              ? const [Color(0xFF7654C8), Color(0xFF5B3AA8)]
              : const [Color(0xFF334155), Color(0xFF1E293B)],
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isVip ? Icons.workspace_premium_rounded : Icons.person_rounded,
                color: isVip ? const Color(0xFFFBBF24) : Colors.white70,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Current Plan: ${status.planName}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  status.remainingLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            [
              ?endText,
              'Daily limit: ${status.dailyLimitLabel}',
              status.canAccessRestricted
                  ? 'VIP templates unlocked'
                  : 'VIP templates locked',
              status.watermarkEnabled ? 'Watermark active' : 'No watermark',
            ].join(' • '),
            style: const TextStyle(color: Colors.white70, fontSize: 12.5),
          ),
        ],
      ),
    );
  }

  Widget _buildPendingUpiBanner(Map<String, dynamic> pending) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFF59E0B)),
      ),
      child: Row(
        children: [
          const Icon(Icons.hourglass_top_rounded, color: Color(0xFFB45309)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'UPI payment (Ref: ${pending['transactionRef'] ?? ''}) is pending admin approval.',
              style: const TextStyle(
                color: Color(0xFF92400E),
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlanCard(SubscriptionPlan plan) {
    final creditsLabel = plan.creditsLabel;
    final durationLabel =
        '${plan.subscriptionDuration} ${plan.subscriptionDuration == 1 ? 'Month' : 'Months'}';

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: plan.isPopular
              ? const Color(0xFF7654C8)
              : const Color(0xFFECEAF0),
          width: plan.isPopular ? 1.8 : 1,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  plan.subscriptionName,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF252238),
                  ),
                ),
              ),
              if (plan.isPopular)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEE8FA),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    'MOST POPULAR',
                    style: TextStyle(
                      color: Color(0xFF7654C8),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '₹${plan.subscriptionAmount}',
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF7654C8),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '/ $durationLabel • $creditsLabel',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: Color(0xFF64748B),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          if (plan.description.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              plan.description,
              style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
            ),
          ],
          if (plan.features.isNotEmpty) ...[
            const SizedBox(height: 10),
            ...plan.features.map(
              (f) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    const Icon(
                      Icons.check_circle_rounded,
                      size: 16,
                      color: Color(0xFF16A34A),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        f,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF334155),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (!_paymentSettings.enabled)
            const Text(
              'Payments are currently disabled by admin.',
              style: TextStyle(color: Color(0xFFDC2626), fontSize: 12.5),
            )
          else
            Row(
              children: [
                if (_paymentSettings.supportsRazorpay)
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF7654C8),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _isProcessing
                          ? null
                          : () => _startRazorpayCheckout(plan),
                      icon: const Icon(Icons.payment_rounded, size: 18),
                      label: const Text(
                        'Pay Online',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                if (_paymentSettings.supportsRazorpay &&
                    _paymentSettings.supportsUpiManual)
                  const SizedBox(width: 10),
                if (_paymentSettings.supportsUpiManual)
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF7654C8),
                        side: const BorderSide(color: Color(0xFF7654C8)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _isProcessing
                          ? null
                          : () => _openUpiManualDialog(plan),
                      icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                      label: const Text(
                        'Pay via UPI',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
