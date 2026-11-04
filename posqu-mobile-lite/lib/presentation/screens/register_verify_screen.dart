import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_text_field.dart';
import '../../data/repositories/auth_repository_impl.dart';

class RegisterVerifyScreen extends ConsumerStatefulWidget {
  final String email;
  final bool emailSent;

  const RegisterVerifyScreen({
    super.key,
    required this.email,
    this.emailSent = true,
  });

  @override
  ConsumerState<RegisterVerifyScreen> createState() => _RegisterVerifyScreenState();
}

class _RegisterVerifyScreenState extends ConsumerState<RegisterVerifyScreen> {
  late final TextEditingController _emailController;
  bool _resending = false;
  bool _checking = false;
  int _cooldown = 0;
  Timer? _cooldownTimer;
  String? _infoMessage;
  bool _infoIsError = false;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.email);
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _emailController.dispose();
    super.dispose();
  }

  String get _email => _emailController.text.trim();

  bool get _emailValid => _email.isNotEmpty && _email.contains('@');

  void _setInfo(String message, {bool error = false}) {
    setState(() {
      _infoMessage = message;
      _infoIsError = error;
    });
  }

  void _startCooldown([int seconds = 60]) {
    _cooldownTimer?.cancel();
    setState(() => _cooldown = seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldown <= 1) {
        timer.cancel();
        setState(() => _cooldown = 0);
      } else {
        setState(() => _cooldown--);
      }
    });
  }

  Future<void> _openMailApp() async {
    // Urutan: deep-link inbox umum → handler email default → webmail.
    final candidates = <Uri>[
      Uri.parse('googlegmail://'),
      Uri.parse('ms-outlook://'),
      Uri.parse('mailto:'),
    ];
    for (final uri in candidates) {
      try {
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
          return;
        }
      } catch (_) {
        // Lanjut ke kandidat berikutnya.
      }
    }
    try {
      await launchUrl(
        Uri.parse('https://mail.google.com'),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      if (mounted) _setInfo('Tidak dapat membuka aplikasi email.', error: true);
    }
  }

  Future<void> _resend() async {
    if (_resending || _cooldown > 0) return;
    if (!_emailValid) {
      _setInfo('Masukkan email yang valid terlebih dahulu.', error: true);
      return;
    }
    setState(() => _resending = true);

    final result = await ref.read(authRepositoryProvider).resendVerification(_email);

    if (!mounted) return;
    setState(() => _resending = false);
    result.fold(
      (failure) => _setInfo(failure.message, error: true),
      (_) {
        _setInfo('Email verifikasi dikirim ulang ke $_email.');
        _startCooldown();
      },
    );
  }

  Future<void> _checkVerified() async {
    if (_checking) return;
    if (!_emailValid) {
      _setInfo('Masukkan email yang valid terlebih dahulu.', error: true);
      return;
    }
    setState(() => _checking = true);

    final result = await ref.read(authRepositoryProvider).isEmailVerified(_email);

    if (!mounted) return;
    setState(() => _checking = false);

    result.fold(
      (failure) => _setInfo(failure.message, error: true),
      (verified) {
        if (verified) {
          _showVerifiedDialog();
        } else {
          _setInfo(
            'Email belum terverifikasi. Buka link verifikasi di inbox Anda, lalu coba lagi.',
            error: true,
          );
        }
      },
    );
  }

  Future<void> _showVerifiedDialog() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Email Terverifikasi'),
        content: const Text('Akun Anda sudah aktif. Silakan masuk untuk mulai menggunakan POSQU.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    context.go('/login?verified=1');
  }

  void _backToLogin() {
    context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: _backToLogin,
        ),
        title: const Text('Verifikasi Email'),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.mark_email_read_outlined,
                    size: 72,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Cek Email Anda',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Kami telah mengirim link verifikasi ke email di bawah. '
                    'Klik link tersebut untuk mengaktifkan akun Anda.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 24),
                  if (!widget.emailSent) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.warning_amber_outlined,
                            size: 18,
                            color: colorScheme.onErrorContainer,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Email verifikasi gagal dikirim otomatis. '
                              'Gunakan tombol "Kirim Ulang Email" di bawah.',
                              style: TextStyle(
                                fontSize: 13,
                                color: colorScheme.onErrorContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  AppTextField(
                    label: 'Email',
                    hint: 'Masukkan email terdaftar',
                    prefixIcon: Icons.email_outlined,
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    validator: (v) {
                      final value = v?.trim() ?? '';
                      if (value.isEmpty) return 'Email wajib diisi';
                      if (!value.contains('@')) return 'Format email tidak valid';
                      return null;
                    },
                  ),
                  if (_infoMessage != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _infoIsError
                            ? colorScheme.errorContainer
                            : colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            _infoIsError
                                ? Icons.error_outline
                                : Icons.info_outline,
                            size: 18,
                            color: _infoIsError
                                ? colorScheme.onErrorContainer
                                : colorScheme.onSecondaryContainer,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _infoMessage!,
                              style: TextStyle(
                                fontSize: 13,
                                color: _infoIsError
                                    ? colorScheme.onErrorContainer
                                    : colorScheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  AppButton(
                    label: 'Buka Email',
                    icon: Icons.mail_outline,
                    onPressed: _openMailApp,
                  ),
                  const SizedBox(height: 12),
                  AppButton(
                    label: _cooldown > 0
                        ? 'Kirim Ulang ($_cooldown dtk)'
                        : 'Kirim Ulang Email',
                    type: ButtonType.secondary,
                    loading: _resending,
                    onPressed: (_resending || _cooldown > 0) ? null : _resend,
                  ),
                  const SizedBox(height: 12),
                  AppButton(
                    label: 'Saya Sudah Verifikasi',
                    type: ButtonType.secondary,
                    loading: _checking,
                    onPressed: _checking ? null : _checkVerified,
                  ),
                  const SizedBox(height: 20),
                  Center(
                    child: TextButton(
                      onPressed: _backToLogin,
                      child: const Text('Kembali ke halaman masuk'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
