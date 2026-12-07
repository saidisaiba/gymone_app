import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/user_model.dart';
import '../services/api_service.dart';
import '../theme.dart';

/// Renewing a membership with MTN MoMo Pay, in two steps:
/// 1. Pay: the app opens the phone dialer with the MoMo Pay code of the gym
///    (*182*8*1*<merchant code>#). The member follows the MoMo menu (amount, PIN).
///    iPhones don't let apps dial codes containing * or #, so there the code is copied
///    and the member pastes it in the Phone app.
/// 2. Confirm: the member enters the transaction ID from the MoMo SMS (a Paste button
///    picks it out of the copied SMS). The gym team confirms and activates the membership.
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

  bool get _isIos => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ApiService.getPaymentInfo().then((info) {
      if (mounted) setState(() => (_info = info, _loading = false));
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
          title: const Text('Dial This Code', style: TextStyle(color: AppColors.brand, fontWeight: FontWeight.bold)),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            SelectableText(code, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: 1)),
            const SizedBox(height: 12),
            const Text(
              'iPhone does not allow apps to dial MoMo codes, so the code has been copied for you.\n\n'
              'Open the Phone app → Keypad, paste (or type) the code and press Call. '
              'Then come back here to enter the reference from the SMS.',
              style: TextStyle(color: Colors.white70, height: 1.4),
            ),
          ]),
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
    if (!RegExp(r'^[A-Za-z0-9]{6,30}$').hasMatch(ref)) {
      setState(() => _error = 'Enter the transaction ID from the MoMo SMS (letters and numbers only).');
      return;
    }
    setState(() => (_sending = true, _error = null));
    final result = await ApiService.pay(userId: widget.user.id.toString(), phone: phone, reference: ref);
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
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            CircleAvatar(
              radius: 14,
              backgroundColor: active ? AppColors.brandStrong : AppColors.surfaceHigh,
              child: Text('$n', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold))),
          ]),
          const SizedBox(height: 12),
          ...children,
        ]),
      );

  Widget _infoRow(String label, String value, {bool copy = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          SizedBox(width: 120, child: Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 13))),
          Expanded(child: Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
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
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final hasCode = _info.merchantCode.isNotEmpty;
    const muted = TextStyle(color: Colors.white70, fontSize: 13, height: 1.45);
    return Scaffold(
      appBar: AppBar(title: const Text('MoMo Pay')),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.brand))
          : SafeArea(
              child: ListView(padding: const EdgeInsets.all(16), children: [
                _step(1, 'Pay With MTN MoMo', [
                  _infoRow('Pay To', _info.merchantName),
                  if (hasCode) _infoRow('Merchant Code', _info.merchantCode, copy: true),
                  if (_info.price.isNotEmpty) _infoRow('Amount', _info.price),
                  const SizedBox(height: 6),
                  Text(
                    hasCode
                        ? 'Tap the button to open the MoMo Pay menu (${_info.ussd}). Enter the amount, check the name is '
                            '${_info.merchantName}, then confirm with your MoMo PIN.'
                        : 'Tap the button to open the MoMo Pay menu (${_info.ussd}). Enter the gym\'s merchant code '
                            '(ask the front desk), the amount, then confirm with your MoMo PIN.',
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
                _step(2, 'Enter The Payment Reference', active: _dialled, [
                  const Text(
                    'After paying you receive an SMS from MTN MoMo with the transaction ID. '
                    'Copy the SMS (or just the ID) and tap Paste, or type the ID.',
                    style: muted,
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'MoMo Phone Number', hintText: '+2507…', prefixIcon: Icon(Icons.phone, color: AppColors.brand)),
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
                      labelText: 'Transaction ID (From The SMS)',
                      prefixIcon: const Icon(Icons.receipt_long, color: AppColors.brand),
                      suffixIcon: TextButton.icon(onPressed: _paste, icon: const Icon(Icons.content_paste, size: 18), label: const Text('Paste')),
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(_error!, style: const TextStyle(color: AppColors.danger)),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 50,
                    child: ElevatedButton(
                      onPressed: _sending ? null : _submit,
                      child: _sending
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.onBrand))
                          : const Text('Submit Payment'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text('The gym team checks the payment and activates your membership.',
                      textAlign: TextAlign.center, style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                ]),
              ]),
            ),
    );
  }
}
