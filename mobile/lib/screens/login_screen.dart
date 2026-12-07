import 'package:flutter/material.dart';

import '../models/carebook_models.dart';
import '../services/carebook_api.dart';
import '../theme/carebook_theme.dart';

class LoginScreen extends StatefulWidget {
  final CareBookRepository api;
  final void Function(UserSession session) onLoggedIn;
  final Future<void> Function() onOpenServerConfig;

  const LoginScreen({
    super.key,
    required this.api,
    required this.onLoggedIn,
    required this.onOpenServerConfig,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController(text: 'patient01@carebook.com');
  final _passwordController = TextEditingController(text: 'CareBook@123');
  final _confirmPasswordController = TextEditingController();

  bool _isSignUp = false;
  String _selectedRoleHint = 'patient';
  bool _obscurePassword = true;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _selectRoleToggle(String role) {
    setState(() {
      _selectedRoleHint = role;
      _error = null;
      _emailController.text =
          role == 'doctor' ? 'doctor01@carebook.com' : 'patient01@carebook.com';
      _passwordController.text = 'CareBook@123';
    });
  }

  void _fillDemo(String email, String role) {
    setState(() {
      _isSignUp = false;
      _selectedRoleHint = role;
      _emailController.text = email;
      _passwordController.text = 'CareBook@123';
      _error = null;
    });
  }

  Future<void> _submit() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (_isSignUp) {
      final name = _nameController.text.trim();
      final phone = _phoneController.text.trim();
      final confirm = _confirmPasswordController.text;
      if (name.length < 2) {
        setState(() => _error = 'Please enter your full name.');
        return;
      }
      if (!email.contains('@')) {
        setState(() => _error = 'Please enter a valid email address.');
        return;
      }
      if (phone.length < 8) {
        setState(() => _error = 'Please enter a valid phone number.');
        return;
      }
      if (password.length < 6) {
        setState(() => _error = 'Password must be at least 6 characters.');
        return;
      }
      if (password != confirm) {
        setState(() => _error = 'Passwords do not match.');
        return;
      }

      setState(() {
        _loading = true;
        _error = null;
      });
      try {
        final session = await widget.api.register(
          name: name,
          email: email,
          phone: phone,
          password: password,
        );
        if (!mounted) return;
        widget.onLoggedIn(session);
      } catch (e) {
        if (!mounted) return;
        setState(() => _error = e.toString());
      } finally {
        if (mounted) setState(() => _loading = false);
      }
      return;
    }

    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = 'Please enter a valid email address.');
      return;
    }
    if (password.isEmpty) {
      setState(() => _error = 'Please enter your password.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final session = await widget.api.login(email: email, password: password);
      if (!mounted) return;
      widget.onLoggedIn(session);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _handleGoogleSignIn() async {
    final emailCtrl = TextEditingController(text: 'aayushkrprasad1007@gmail.com');
    final nameCtrl = TextEditingController(text: 'Aayush Prasad');

    final picked = await showDialog<(String, String)?>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            CircleAvatar(
              radius: 14,
              backgroundColor: Color(0xFFEA4335),
              child: Text('G', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
            ),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Sign in with Google',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Demo Google account picker (requires Google Cloud OAuth Client ID for production Google One Tap).',
              style: TextStyle(fontSize: 11, color: CareBookColors.textMuted),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('google-name-input'),
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Google Display Name'),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('google-email-input'),
              controller: emailCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Google Email'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            key: const Key('google-confirm-btn'),
            style: FilledButton.styleFrom(backgroundColor: CareBookColors.primary),
            onPressed: () => Navigator.pop(ctx, (emailCtrl.text.trim(), nameCtrl.text.trim())),
            child: const Text('Continue'),
          ),
        ],
      ),
    );

    if (picked == null || !mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final session = await widget.api.googleLogin(email: picked.$1, name: picked.$2);
      if (!mounted) return;
      widget.onLoggedIn(session);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: ActionChip(
                  avatar: Icon(
                    widget.api.isDemoMode ? Icons.science_outlined : Icons.cloud_done_outlined,
                    size: 16,
                    color: CareBookColors.primary,
                  ),
                  label: Text(
                    widget.api.modeLabel,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: CareBookColors.primary,
                    ),
                  ),
                  backgroundColor: CareBookColors.primarySoft,
                  side: BorderSide.none,
                  onPressed: () async {
                    await widget.onOpenServerConfig();
                    if (mounted) setState(() {});
                  },
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: Container(
                  width: 66,
                  height: 66,
                  decoration: BoxDecoration(
                    color: CareBookColors.primary,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: CareBookColors.primary.withValues(alpha: 0.25),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: const Icon(Icons.monitor_heart, color: Colors.white, size: 34),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'CareBook',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  color: CareBookColors.primary,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Doctor Appointment Made Easy',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: CareBookColors.textMuted),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: CareBookColors.primarySoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    _RoleToggleButton(
                      label: 'Login',
                      selected: !_isSignUp,
                      onTap: () {
                        setState(() {
                          _isSignUp = false;
                          _error = null;
                          _emailController.text = _selectedRoleHint == 'doctor'
                              ? 'doctor01@carebook.com'
                              : 'patient01@carebook.com';
                          _passwordController.text = 'CareBook@123';
                        });
                      },
                    ),
                    _RoleToggleButton(
                      label: 'Register',
                      selected: _isSignUp,
                      onTap: () {
                        setState(() {
                          _isSignUp = true;
                          _error = null;
                          _emailController.clear();
                          _passwordController.clear();
                        });
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (!_isSignUp)
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: CareBookColors.scaffold,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: CareBookColors.border),
                  ),
                  child: Row(
                    children: [
                      _RoleToggleButton(
                        label: 'Patient',
                        selected: _selectedRoleHint == 'patient',
                        onTap: () => _selectRoleToggle('patient'),
                      ),
                      _RoleToggleButton(
                        label: 'Doctor',
                        selected: _selectedRoleHint == 'doctor',
                        onTap: () => _selectRoleToggle('doctor'),
                      ),
                    ],
                  ),
                ),
              if (_isSignUp) ...[
                TextField(
                  key: const Key('signup-name-input'),
                  controller: _nameController,
                  decoration: const InputDecoration(
                    labelText: 'Full Name',
                    prefixIcon: Icon(Icons.person_outline, size: 20),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('signup-phone-input'),
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Phone Number',
                    prefixIcon: Icon(Icons.phone_outlined, size: 20),
                  ),
                ),
                const SizedBox(height: 12),
              ] else
                const SizedBox(height: 16),
              TextField(
                key: const Key('login-email-input'),
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Email',
                  prefixIcon: Icon(Icons.email_outlined, size: 20),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('login-password-input'),
                controller: _passwordController,
                obscureText: _obscurePassword,
                decoration: InputDecoration(
                  labelText: 'Password',
                  prefixIcon: const Icon(Icons.lock_outline, size: 20),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                      size: 20,
                    ),
                    onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
              ),
              if (_isSignUp) ...[
                const SizedBox(height: 12),
                TextField(
                  key: const Key('signup-confirm-input'),
                  controller: _confirmPasswordController,
                  obscureText: _obscurePassword,
                  decoration: const InputDecoration(
                    labelText: 'Confirm Password',
                    prefixIcon: Icon(Icons.lock_reset_outlined, size: 20),
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: CareBookColors.cancelledSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      color: CareBookColors.cancelledRed,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                height: 48,
                child: FilledButton(
                  key: const Key('login-submit-button'),
                  style: FilledButton.styleFrom(
                    backgroundColor: CareBookColors.primary,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _loading ? null : _submit,
                  child: _loading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : Text(
                          _isSignUp ? 'Create Patient Account' : 'Login',
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                ),
              ),
              const SizedBox(height: 14),
              const Row(
                children: [
                  Expanded(child: Divider()),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Text('OR', style: TextStyle(fontSize: 11, color: CareBookColors.textMuted)),
                  ),
                  Expanded(child: Divider()),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 46,
                child: OutlinedButton(
                  key: const Key('google-signin-btn'),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: CareBookColors.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _loading ? null : _handleGoogleSignIn,
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CircleAvatar(
                        radius: 11,
                        backgroundColor: Color(0xFFEA4335),
                        child: Text(
                          'G',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      SizedBox(width: 10),
                      Text(
                        'Continue with Google',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: CareBookColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                key: const Key('toggle-auth-mode-btn'),
                onPressed: () {
                  setState(() {
                    _isSignUp = !_isSignUp;
                    _error = null;
                    if (_isSignUp) {
                      _emailController.clear();
                      _passwordController.clear();
                    } else {
                      _emailController.text = 'patient01@carebook.com';
                      _passwordController.text = 'CareBook@123';
                    }
                  });
                },
                child: Text(
                  _isSignUp
                      ? 'Already have an account? Login'
                      : 'New patient? Create an account',
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: CareBookColors.scaffold,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: CareBookColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Demo Accounts (Tap to fill)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: CareBookColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _DemoRow(
                      icon: Icons.person_outline,
                      label: 'Patient: patient01@carebook.com',
                      onTap: () => _fillDemo('patient01@carebook.com', 'patient'),
                    ),
                    const SizedBox(height: 6),
                    _DemoRow(
                      icon: Icons.person_outline,
                      label: 'Patient 2: patient02@carebook.com',
                      onTap: () => _fillDemo('patient02@carebook.com', 'patient'),
                    ),
                    const SizedBox(height: 6),
                    _DemoRow(
                      icon: Icons.medical_services_outlined,
                      label: 'Doctor: doctor01@carebook.com',
                      onTap: () => _fillDemo('doctor01@carebook.com', 'doctor'),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Password: CareBook@123  (Role is verified server-side)',
                      style: TextStyle(fontSize: 11, color: CareBookColors.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleToggleButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _RoleToggleButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            color: selected ? CareBookColors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected ? Colors.white : CareBookColors.textMuted,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}

class _DemoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _DemoRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
        child: Row(
          children: [
            Icon(icon, size: 16, color: CareBookColors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: CareBookColors.textPrimary,
                ),
              ),
            ),
            const Text(
              'Use',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: CareBookColors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
