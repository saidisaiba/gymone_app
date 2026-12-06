import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../app_session.dart';
import '../models/user_model.dart';
import '../services/api_service.dart';
import '../services/local_db.dart' show dayKey;
import '../theme.dart';
import '../widgets/app_logo.dart';

/// First sign-in: members confirm their phone number and birthdate and choose their own
/// password before they can use the app. There is no way around it except signing out.
class CompleteProfileScreen extends StatefulWidget {
  final UserModel user;
  const CompleteProfileScreen({super.key, required this.user});

  @override
  State<CompleteProfileScreen> createState() => _CompleteProfileScreenState();
}

class _CompleteProfileScreenState extends State<CompleteProfileScreen> {
  final _form = GlobalKey<FormState>();
  late final _phone = TextEditingController(text: widget.user.phoneNumber);
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  DateTime? _birthdate;
  bool _saving = false;
  bool _obscure = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _birthdate = DateTime.tryParse(widget.user.birthdate);
  }

  @override
  void dispose() {
    for (final c in [_phone, _current, _new, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickBirthdate() async {
    final now = DateTime.now();
    final latest = DateTime(now.year - 10, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthdate ?? DateTime(now.year - 25, 1, 1),
      firstDate: DateTime(1920),
      lastDate: latest,
      initialDatePickerMode: DatePickerMode.year,
      helpText: 'Select Your Birthdate',
    );
    if (picked != null) setState(() => _birthdate = picked);
  }

  Future<void> _save() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    if (_birthdate == null) {
      setState(() => _error = 'Select your birthdate.');
      return;
    }
    setState(() => _saving = true);
    final user = await ApiService.completeProfile(
      phone: _phone.text.trim(),
      birthdate: dayKey(_birthdate!),
      currentPassword: _current.text,
      newPassword: _new.text,
    );
    if (!mounted) return;
    if (user == null) {
      setState(() {
        _saving = false;
        _error = ApiService.lastError;
      });
      return;
    }
    showMessage(context, 'Your profile is up to date. Welcome! 💪');
    openDashboard(user);
  }

  InputDecoration _decoration(String label, IconData icon, {Widget? suffix}) =>
      InputDecoration(labelText: label, prefixIcon: Icon(icon, color: AppColors.brand), suffixIcon: suffix);

  @override
  Widget build(BuildContext context) {
    final eye = IconButton(
      icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility, color: AppColors.textMuted),
      onPressed: () => setState(() => _obscure = !_obscure),
    );
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Complete Your Profile'),
          automaticallyImplyLeading: false,
          actions: [TextButton(onPressed: () => signOut(), child: const Text('Log Out'))],
        ),
        body: SafeArea(
          child: Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Center(child: AppLogo(size: 80)),
                const SizedBox(height: 16),
                Text(
                  'Welcome, ${widget.user.name.split(' ').first}!',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Before you start, please confirm your phone number and birthdate and choose your own password.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textMuted, height: 1.4),
                ),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: _decoration('Phone Number', Icons.phone).copyWith(hintText: '+250788123456'),
                  validator: (v) {
                    final digits = (v ?? '').replaceAll(RegExp(r'[^0-9+]'), '');
                    return digits.length < 9 || digits.length > 15 ? 'Enter a valid phone number.' : null;
                  },
                ),
                const SizedBox(height: 14),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: _pickBirthdate,
                  child: InputDecorator(
                    decoration: _decoration('Birthdate', Icons.cake_outlined),
                    child: Text(
                      _birthdate == null ? 'Tap to select' : DateFormat('d MMMM yyyy').format(_birthdate!),
                      style: TextStyle(color: _birthdate == null ? AppColors.textMuted : Colors.white, fontSize: 16),
                    ),
                  ),
                ),
                const Padding(padding: EdgeInsets.symmetric(vertical: 18), child: Divider(color: AppColors.border)),
                TextFormField(
                  controller: _current,
                  obscureText: _obscure,
                  decoration: _decoration('Current Password', Icons.lock_outline, suffix: eye),
                  validator: (v) => (v ?? '').isEmpty ? 'Enter your current password.' : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _new,
                  obscureText: _obscure,
                  decoration: _decoration('New Password', Icons.lock_reset),
                  validator: (v) {
                    final p = v ?? '';
                    if (p.length < 8) return 'Use at least 8 characters.';
                    if (p == _current.text) return 'Choose a password different from your current one.';
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _confirm,
                  obscureText: _obscure,
                  decoration: _decoration('Confirm New Password', Icons.lock_reset),
                  validator: (v) => v != _new.text ? 'The passwords do not match.' : null,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.danger.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.danger.withValues(alpha: 0.5)),
                    ),
                    child: Text(_error!, style: const TextStyle(color: Colors.white)),
                  ),
                ],
                const SizedBox(height: 24),
                SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.onBrand))
                        : const Text('SAVE AND CONTINUE'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
