import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../services/purchase_service.dart';
import '../theme.dart';
import '../widgets/common.dart';

class PaywallScreen extends StatefulWidget {
  const PaywallScreen({super.key, this.reason});

  /// Why the paywall opened (e.g. the free limit), shown under the subtitle.
  final String? reason;

  static Future<void> show(BuildContext context, {String? reason}) =>
      Navigator.of(context)
          .push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => PaywallScreen(reason: reason)));

  @override
  State<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends State<PaywallScreen> {
  final _iap = PurchaseService.instance;
  bool _wasPro = PurchaseService.instance.isPro;

  @override
  void initState() {
    super.initState();
    _iap.addListener(_onChange);
  }

  @override
  void dispose() {
    _iap.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (!mounted) return;
    if (_iap.isPro && !_wasPro) {
      _wasPro = true;
      HapticFeedback.heavyImpact();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.proActive)));
      Navigator.of(context).maybePop();
      return;
    }
    if (_iap.error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_iap.error == 'unavailable' ? t.storeUnavailable : _iap.error!)));
      _iap.error = null;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final price = _iap.price;
    final size = MediaQuery.sizeOf(context);
    // Short screens (folded iPhone Duo, SE): shrink the header so every benefit
    // is visible without scrolling.
    final compact = size.height < 760;
    return Scaffold(
      body: Stack(
        children: [
          Container(
            height: compact ? 270 : 340,
            decoration: const BoxDecoration(gradient: AppColors.brandGradient),
          ),
          SafeArea(
            // Wide screens (unfolded iPhone Duo, iPad): keep a readable column.
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                        key: const Key('paywall_close'),
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded, color: Colors.white),
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        children: [
                          Center(
                            child: Container(
                              width: compact ? 68 : 92,
                              height: compact ? 68 : 92,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(28),
                              ),
                              child: Icon(Icons.graphic_eq_rounded, size: compact ? 40 : 54, color: AppColors.gold),
                            ),
                          ),
                          SizedBox(height: compact ? 10 : 18),
                          Text(
                            t.proTitle,
                            textAlign: TextAlign.center,
                            style: context.text.headlineMedium?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          // The reason it opened (e.g. the free limit) replaces the subtitle: the header has a fixed height.
                          Text(
                            widget.reason ?? t.proSubtitle,
                            key: widget.reason != null ? const Key('paywall_reason') : null,
                            textAlign: TextAlign.center,
                            style: context.text.bodyLarge?.copyWith(
                              color: Colors.white.withValues(alpha: widget.reason != null ? 1 : 0.85),
                              fontWeight: widget.reason != null ? FontWeight.w700 : null,
                            ),
                          ),
                          SizedBox(height: compact ? 22 : 36),
                          AppCard(
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                            child: Column(
                              children: [
                                for (final b in t.proBenefits)
                                  Padding(
                                    padding: EdgeInsets.symmetric(vertical: compact ? 9 : 12),
                                    child: Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(4),
                                          decoration: BoxDecoration(
                                            color: AppColors.success.withValues(alpha: 0.14),
                                            shape: BoxShape.circle,
                                          ),
                                          child: const Icon(Icons.check_rounded, size: 18, color: AppColors.success),
                                        ),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: Text(
                                            b,
                                            style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
                      child: Column(
                        children: [
                          GradientButton(
                            key: const Key('paywall_buy'),
                            label: price == null ? t.unlockPro : t.unlockFor(price),
                            icon: Icons.lock_open_rounded,
                            busy: _iap.busy,
                            onTap: _iap.isPro ? null : _iap.buy,
                          ),
                          TextButton(
                            key: const Key('paywall_restore'),
                            onPressed: _iap.busy ? null : _iap.restore,
                            child: Text(t.restore),
                          ),
                          Text(
                            t.purchaseNote,
                            textAlign: TextAlign.center,
                            style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
