import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/user_model.dart';
import '../services/api_service.dart';
import '../theme.dart';

/// Renewing a membership with MTN MoMo Pay, in two steps:
/// 1. Pay: the app opens the phone dialer with the MoMo Pay menu (*182*8*1#). The member
///    enters the gym's merchant code (082381), the amount and their PIN.
///    iPhones don't let apps dial codes containing * or #, so there the code is copied
///    and the member pastes it in the Phone app.
/// 2. Confirm: the member picks the plan and taps Submit. Their CF1KHills number (CF1K-1002…)
///    identifies the payment; the transaction ID from the SMS is optional but helps.
///    The gym team confirms and starts the plan.
/// Returns true when a payment was submitted.
class MomoPaymentScreen extends StatefulWidget {
  final UserModel user;
  const MomoPaymentScreen({super.key, required this.user});

  @override
  State<MomoPaymentScreen> createState() => _MomoPaymentScreenState();
}

class _MomoPaymentScreenState extends State<MomoPaymentScreen> with WidgetsBindingObserver {
  late final _phone = TextEditingController(text: widget.user.phoneNumber);
  final _reference = TextEditingController();
  final _referenceFocus = FocusNode();
  MomoInfo _info = const MomoInfo();
  bool _loading = true;
  bool _dialled = false;
  bool _sending = false;
  String? _error;
  int? _planId;

  String get _paymentCode => _info.paymentCode.isNotEmpty ? _info.paymentCode : widget.user.paymentCode;

  MembershipPlan? get _plan => _info.plans.where((p) => p.id == _planId).firstOrNull;

  bool get _isIos => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ApiService.getPaymentInfo().then((info) {
      if (!mounted) return;
      setState(() {
        _info = info;
        _loading = false;
        // Pre-select the member's current plan when it is on sale.
        final current = widget.user.membership?.plan ?? widget.user.membershipType;
        _planId = (info.plans.where((p) => p.name == current).firstOrNull ?? info.plans.firstOrNull)?.id;
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _phone.dispose();
    _reference.dispose();
    _referenceFocus.dispose();
    super.dispose();
  }

  /// Back from the MoMo menu: go straight to the reference box.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _dialled && _reference.text.isEmpty && mounted) {
      _referenceFocus.requestFocus();
    }
  }

  Future<void> _pay() async {
    final code = _info.ussd;
    if (_isIos) {
      await Clipboard.setData(ClipboardData(text: code));
      setState(() => _dialled = true);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text(
            'Dial This Code',
            style: TextStyle(color: AppColors.brand, fontWeight: FontWeight.bold),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(
                code,
                style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: 1),
              ),
              const SizedBox(height: 12),
              const Text(
                'iPhone does not allow apps to dial MoMo codes, so the code has been copied for you.\n\n'
                'Open the Phone app → Keypad, paste (or type) the code and press Call. '
                'Then come back here to enter the reference from the SMS.',
                style: TextStyle(color: Colors.white70, height: 1.4),
              ),
            ],
          ),
          actions: [ElevatedButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );
      return;
    }
    // Opens the dialer with the code filled in; the member presses Call.
    final ok = await launchUrl(Uri(scheme: 'tel', path: code)).catchError((_) => false);
    if (!mounted) return;
    setState(() => _dialled = true);
    if (!ok) {
      await Clipboard.setData(ClipboardData(text: code));
      if (mounted) showMessage(context, 'Could not open the dialer. The code $code is copied: dial it in your Phone app.', error: true);
    }
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    final ref = MomoInfo.extractReference(text);
    if (!mounted) return;
    if (ref.isEmpty) {
      showMessage(context, 'No transaction ID found. Copy the MoMo SMS (or just the ID) and tap Paste again.', error: true);
      return;
    }
    setState(() {
      _reference.text = ref;
      _error = null;
    });
  }

  Future<void> _submit() async {
    final phone = _phone.text.replaceAll(RegExp(r'[^0-9+]'), '');
    final ref = _reference.text.trim();
    if (phone.length < 9 || phone.length > 15) {
      setState(() => _error = 'Enter the MoMo phone number you paid with.');
      return;
    }
    // Optional, but when given it must look like a MoMo transaction ID.
    if (ref.isNotEmpty && !RegExp(r'^[A-Za-z0-9]{6,30}$').hasMatch(ref)) {
      setState(() => _error = "The transaction ID should be 6 to 30 letters or numbers. Leave it empty if you don't have it.");
      return;
    }
    if (_info.plans.isNotEmpty && _plan == null) {
      setState(() => _error = 'Choose the membership you paid for.');
      return;
    }
    setState(() => (_sending = true, _error = null));
    final result = await ApiService.pay(userId: widget.user.id.toString(), phone: phone, reference: ref, planId: _plan?.id);
    if (!mounted) return;
    if (result == null) {
      setState(() => (_sending = false, _error = ApiService.lastError));
      return;
    }
    showMessage(context, result['message']?.toString() ?? 'Payment sent. The gym team will confirm it soon.');
    Navigator.pop(context, true);
  }

  Widget _step(int n, String title, List<Widget> children, {bool active = true}) => Container(
    padding: const EdgeInsets.all(16),
    decoration: cardDecoration(borderOpacity: active ? 0.6 : 0.15),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            CircleAvatar(
              radius: 14,
              backgroundColor: active ? AppColors.brandStrong : AppColors.surfaceHigh,
              child: Text(
                '$n',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ...children,
      ],
    ),
  );

  Widget _infoRow(String label, String value, {bool copy = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      children: [
        SizedBox(
          width: 120,
          child: Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 13)),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
        ),
        if (copy)
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.copy, size: 18, color: AppColors.brand),
            tooltip: 'Copy',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: value));
              showMessage(context, 'Copied.');
            },
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final merchantCode = _info.merchantCode.isNotEmpty ? _info.merchantCode : MomoInfo.defaultMerchantCode;
    const muted = TextStyle(color: Colors.white70, fontSize: 13, height: 1.45);
    return Scaffold(
      appBar: AppBar(title: const Text('MoMo Pay')),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.brand))
          : SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _step(1, 'Pay With MTN MoMo', [
                    if (_paymentCode.isNotEmpty)
                      Container(
                        key: const ValueKey('momo_payment_code'),
                        padding: const EdgeInsets.fromLTRB(12, 6, 4, 10),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(color: AppColors.brand.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _infoRow('Your CF1KHills Number', _paymentCode, copy: true),
                            const Text(
                              'Your payment code: it tells the gym team the payment is from you.',
                              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    _infoRow('Dial', _info.ussd, copy: true),
                    _infoRow('Merchant Code', merchantCode, copy: true),
                    _infoRow('Pay To', _info.merchantName),
                    if (_plan != null && _plan!.priceLabel.isNotEmpty)
                      _infoRow('Amount', _plan!.priceLabel)
                    else if (_info.price.isNotEmpty && _info.plans.isEmpty)
                      _infoRow('Amount', _info.price),
                    const SizedBox(height: 6),
                    Text(
                      'Tap the button to open the MoMo Pay menu (${_info.ussd}). Enter the merchant code $merchantCode, '
                      'the amount, check the name is ${_info.merchantName}, then confirm with your MoMo PIN.',
                      style: muted,
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 50,
                      child: ElevatedButton.icon(
                        key: const ValueKey('momo_dial'),
                        onPressed: _pay,
                        icon: const Icon(Icons.dialpad),
                        label: Text(_dialled ? 'Open MoMo Pay Again' : 'Pay With MoMo'),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 14),
                  _step(2, 'Tell The Gym You Paid', active: _dialled, [
                    const Text(
                      'Choose the membership you paid for and tap Submit. If you have the MoMo SMS, you can also '
                      'add its transaction ID (copy the SMS and tap Paste). It is optional.',
                      style: muted,
                    ),
                    const SizedBox(height: 14),
                    if (_info.plans.isNotEmpty) ...[
                      DropdownButtonFormField<int>(
                        key: const ValueKey('momo_plan'),
                        initialValue: _planId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Membership',
                          prefixIcon: Icon(Icons.card_membership, color: AppColors.brand),
                        ),
                        items: [
                          for (final p in _info.plans)
                            DropdownMenuItem(
                              value: p.id,
                              child: Text(p.priceLabel.isEmpty ? p.name : '${p.name} · ${p.priceLabel}', overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (v) => setState(() => _planId = v),
                      ),
                      if (_plan != null && _plan!.summary.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6, left: 4),
                          child: Text(_plan!.summary, style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                        ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'MoMo Phone Number',
                        hintText: '+2507…',
                        prefixIcon: Icon(Icons.phone, color: AppColors.brand),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('momo_reference'),
                      controller: _reference,
                      focusNode: _referenceFocus,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      textCapitalization: TextCapitalization.characters,
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')), LengthLimitingTextInputFormatter(30)],
                      decoration: InputDecoration(
                        labelText: 'Transaction ID (Optional)',
                        prefixIcon: const Icon(Icons.receipt_long, color: AppColors.brand),
                        suffixIcon: TextButton.icon(
                          onPressed: _paste,
                          icon: const Icon(Icons.content_paste, size: 18),
                          label: const Text('Paste'),
                        ),
                      ),
                      onSubmitted: (_) => _submit(),
                    ),
                    if (_error != null) ...[const SizedBox(height: 10), Text(_error!, style: const TextStyle(color: AppColors.danger))],
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 50,
                      child: ElevatedButton(
                        onPressed: _sending ? null : _submit,
                        child: _sending
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.onBrand),
                              )
                            : const Text('Submit Payment'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'The gym team checks the payment and activates your membership.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                    ),
                  ]),
                ],
              ),
            ),
    );
  }
}
