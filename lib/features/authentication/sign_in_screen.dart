import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../app/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../universities/tenant.dart';
import 'auth_repository.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key, this.universityId});
  final String? universityId;
  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  bool _signUp = false;
  bool _obscure = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final repo = ref.read(authRepositoryProvider);
    try {
      if (_signUp) {
        final immediate = await repo.signUp(_email.text, _password.text, _name.text);
        if (!mounted) return;
        if (!immediate) showInfo(context, 'Check your email to confirm your address, then sign in.');
        if (!immediate) setState(() => _signUp = false);
      } else {
        await repo.signIn(_email.text, _password.text);
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final unis = ref.watch(publicUniversitiesProvider).valueOrNull ?? [];
    final uni = unis.where((u) => u.id == widget.universityId).firstOrNull;
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => context.go('/select-university')),
        title: const Text('Sign in'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: ListView(padding: const EdgeInsets.all(OmniSpace.lg), children: [
            if (uni != null) ...[
              OmniCard(
                child: Row(children: [
                  const Icon(Icons.account_balance),
                  const SizedBox(width: 12),
                  Expanded(child: Text(uni.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                  if (uni.isDemo) const DemoBadge(),
                ]),
              ),
              const SizedBox(height: OmniSpace.md),
            ],
            Text(_signUp ? 'Create your account' : 'Verify your identity',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            const Text(
              'Use your university email. Membership is confirmed separately by your university.',
              style: TextStyle(color: OmniColors.onSurfaceVariant),
            ),
            const SizedBox(height: OmniSpace.lg),
            Form(
              key: _form,
              child: Column(children: [
                if (_signUp) ...[
                  TextFormField(
                    controller: _name,
                    decoration: const InputDecoration(labelText: 'Full name'),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter your name' : null,
                  ),
                  const SizedBox(height: 12),
                ],
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  decoration: const InputDecoration(labelText: 'University email'),
                  validator: (v) => (v == null || !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v.trim())) ? 'Enter a valid email' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _password,
                  obscureText: _obscure,
                  autofillHints: const [AutofillHints.password],
                  decoration: InputDecoration(
                    labelText: 'Password',
                    suffixIcon: IconButton(
                      icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                      tooltip: _obscure ? 'Show password' : 'Hide password',
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                  validator: (v) => (v == null || v.length < (_signUp ? 10 : 1)) ? (_signUp ? 'Use at least 10 characters' : 'Enter your password') : null,
                ),
              ]),
            ),
            const SizedBox(height: OmniSpace.md),
            BusyButton(label: _signUp ? 'Create account' : 'Sign in', onPressed: _submit),
            if (!_signUp && uni != null && uni.ssoEnabled) ...[
              const SizedBox(height: 8),
              BusyButton(
                outlined: true,
                icon: Icons.vpn_key,
                label: 'Continue with ${uni.shortName} SSO',
                onPressed: () async {
                  try {
                    await ref.read(authRepositoryProvider).signInWithSso(uni.ssoDomain!);
                  } catch (e) {
                    if (mounted) showError(context, e);
                  }
                },
              ),
            ],
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              TextButton(onPressed: () => setState(() => _signUp = !_signUp), child: Text(_signUp ? 'I already have an account' : 'Create an account')),
              if (!_signUp)
                TextButton(
                  onPressed: () async {
                    final email = _email.text.trim();
                    if (email.isEmpty) return showInfo(context, 'Enter your email first.');
                    try {
                      await ref.read(authRepositoryProvider).sendPasswordReset(email);
                      if (mounted) showInfo(context, 'If that account exists, a reset link has been sent.');
                    } catch (e) {
                      if (mounted) showError(context, e);
                    }
                  },
                  child: const Text('Forgot password?'),
                ),
            ]),
          ]),
        ),
      ),
    );
  }
}
