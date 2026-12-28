import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show OtpType, UserAttributes;

import '../../core/api.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/illustrations.dart';
import '../../core/widgets/widgets.dart';
import 'session.dart';

/// Shown while the session is being read, and when it cannot be.
class StartScreen extends ConsumerWidget {
  const StartScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    return Scaffold(
      body: SafeArea(
        child: s.hasError && !s.isLoading
            ? MessageView.error(s.error!, onRetry: () => ref.refresh(sessionProvider.future).then((_) {}, onError: (_) {}))
            : const LoadingView(),
      ),
    );
  }
}

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context);
    final d = (w.height * 0.54).clamp(260.0, 620.0);
    return Scaffold(
      body: Stack(
        children: [
          Positioned(
            top: w.height * 0.09,
            right: -d * 0.42,
            child: ExcludeSemantics(
              child: PlanetArt(seed: 90211, classification: 'temperate', water: 58, size: d),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                child: ContentWidth(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight, minWidth: double.infinity),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(Space.page, Space.l, Space.page, Space.l),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('epoch', style: Type.title.copyWith(letterSpacing: -0.6)),
                          SizedBox(height: box.maxHeight * 0.4),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('One universe.\nMillions of possibilities.', style: Type.display),
                              const SizedBox(height: Space.m),
                              Text(
                                'Found a civilization on a planet of your own. It keeps growing while you are away.',
                                style: Type.body.copyWith(color: Tone.textSoft),
                              ),
                              const SizedBox(height: Space.xl),
                              EpochButton('Register', onPressed: () => context.go('/welcome/register')),
                              const SizedBox(height: Space.s),
                              EpochButton('Sign in', tone: ButtonTone.quiet, onPressed: () => context.go('/welcome/sign-in')),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared page frame for forms: title at the top, action pinned above the keyboard.
class FormPage extends StatelessWidget {
  const FormPage({super.key, required this.title, this.intro, required this.children, required this.action, this.footer, this.step, this.showBack = true});
  final String title;
  final String? intro;
  final List<Widget> children;
  final Widget action;
  final Widget? footer;
  final double? step;
  final bool showBack;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      automaticallyImplyLeading: showBack,
      titleSpacing: showBack ? 0 : Space.page,
      title: step == null ? null : SizedBox(width: 120, child: Meter(step!)),
    ),
    body: SafeArea(
      child: ContentWidth(
        child: AutofillGroup(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(Space.page, Space.s, Space.page, Space.xl),
                  children: [
                    Text(title, style: Type.display),
                    if (intro != null) ...[const SizedBox(height: Space.s), Text(intro!, style: Type.body.copyWith(color: Tone.textSoft))],
                    const SizedBox(height: Space.xl),
                    ...children,
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.page, Space.s, Space.page, Space.m),
                child: Column(mainAxisSize: MainAxisSize.min, children: [action, ?footer]),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
String? _checkPassword(String v) =>
    v.length >= 10 && v.contains(RegExp('[A-Za-z]')) && v.contains(RegExp('[0-9]')) ? null : 'Use at least 10 characters, with letters and numbers.';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});
  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _email = TextEditingController(), _password = TextEditingController();
  String? _emailError, _passwordError;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    setState(() {
      _emailError = _emailPattern.hasMatch(email) ? null : 'Enter a valid email address.';
      _passwordError = _checkPassword(_password.text);
    });
    if (_emailError != null || _passwordError != null) return;
    try {
      final r = await ref.read(supabaseProvider).auth.signUp(email: email, password: _password.text);
      if (r.session == null && mounted) context.go('/welcome/verify', extra: email);
    } catch (e) {
      if (mounted) setState(() => _emailError = AppError.from(e).message);
    }
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: 'Register',
    intro: 'We will email you a code to confirm the address. It is never shown to other players.',
    action: EpochButton('Continue', onPressed: _submit),
    footer: TextAction('By continuing you agree to the community guidelines', color: Tone.textSoft, onTap: () => context.push('/guidelines')),
    children: [
      Field(
        label: 'Email',
        controller: _email,
        error: _emailError,
        onChanged: (_) => _emailError == null ? null : setState(() => _emailError = null),
        autofocus: true,
        keyboard: TextInputType.emailAddress,
        autofill: const [AutofillHints.email],
        action: TextInputAction.next,
      ),
      const SizedBox(height: Space.l),
      Field(
        label: 'Password',
        controller: _password,
        error: _passwordError,
        onChanged: (_) => _passwordError == null ? null : setState(() => _passwordError = null),
        helper: 'At least 10 characters, with letters and numbers.',
        obscure: true,
        autofill: const [AutofillHints.newPassword],
        onSubmitted: (_) => _submit(),
      ),
    ],
  );
}

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});
  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _email = TextEditingController(), _password = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    if (!_emailPattern.hasMatch(email) || _password.text.isEmpty) {
      return setState(() => _error = 'Enter your email and password.');
    }
    final auth = ref.read(supabaseProvider).auth;
    try {
      await auth.signInWithPassword(email: email, password: _password.text);
      TextInput.finishAutofillContext();
    } catch (e) {
      final error = AppError.from(e);
      if (error.code == 'email_not_confirmed') {
        await auth.resend(type: OtpType.signup, email: email).then((_) {}, onError: (_) {});
        if (mounted) context.go('/welcome/verify', extra: email);
        return;
      }
      if (mounted) setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: 'Sign in',
    action: EpochButton('Sign in', onPressed: _submit),
    footer: TextAction('Forgot your password?', onTap: () => context.go('/welcome/recover')),
    children: [
      Field(
        label: 'Email',
        controller: _email,
        autofocus: true,
        keyboard: TextInputType.emailAddress,
        autofill: const [AutofillHints.email],
        action: TextInputAction.next,
      ),
      const SizedBox(height: Space.l),
      Field(
        label: 'Password',
        controller: _password,
        error: _error,
        onChanged: (_) => _error == null ? null : setState(() => _error = null),
        obscure: true,
        autofill: const [AutofillHints.password],
        onSubmitted: (_) => _submit(),
      ),
    ],
  );
}

class _CodeField extends StatelessWidget {
  const _CodeField({required this.controller, this.error, this.onComplete});
  final TextEditingController controller;
  final String? error;
  final VoidCallback? onComplete;
  @override
  Widget build(BuildContext context) => Field(
    label: 'Six-digit code',
    controller: controller,
    error: error,
    autofocus: true,
    keyboard: TextInputType.number,
    autofill: const [AutofillHints.oneTimeCode],
    formatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
    onChanged: (v) => v.length == 6 ? onComplete?.call() : null,
  );
}

class VerifyScreen extends ConsumerStatefulWidget {
  const VerifyScreen({super.key, required this.email});
  final String email;
  @override
  ConsumerState<VerifyScreen> createState() => _VerifyScreenState();
}

class _VerifyScreenState extends ConsumerState<VerifyScreen> {
  final _code = TextEditingController();
  String? _error;
  bool _sending = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_sending) return;
    if (_code.text.length != 6) return setState(() => _error = 'Enter all six digits.');
    _sending = true;
    try {
      await ref.read(supabaseProvider).auth.verifyOTP(email: widget.email, token: _code.text, type: OtpType.signup);
    } catch (e) {
      if (mounted) setState(() => _error = AppError.from(e).message);
    } finally {
      _sending = false;
    }
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: 'Check your email',
    intro: 'Enter the code sent to ${widget.email}.',
    action: EpochButton('Confirm', onPressed: _submit),
    footer: TextAction(
      'Send a new code',
      onTap: () => attempt(
        context,
        () => ref.read(supabaseProvider).auth.resend(type: OtpType.signup, email: widget.email),
        success: 'A new code is on its way.',
      ),
    ),
    children: [_CodeField(controller: _code, error: _error, onComplete: _submit)],
  );
}

class RecoverScreen extends ConsumerStatefulWidget {
  const RecoverScreen({super.key});
  @override
  ConsumerState<RecoverScreen> createState() => _RecoverScreenState();
}

class _RecoverScreenState extends ConsumerState<RecoverScreen> {
  final _email = TextEditingController(), _code = TextEditingController(), _password = TextEditingController();
  bool _sent = false, _verified = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!_emailPattern.hasMatch(_email.text.trim())) return setState(() => _error = 'Enter a valid email address.');
    try {
      await ref.read(supabaseProvider).auth.resetPasswordForEmail(_email.text.trim());
      if (mounted) {
        setState(() {
          _sent = true;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = AppError.from(e).message);
    }
  }

  Future<void> _reset() async {
    final bad = _checkPassword(_password.text);
    if (_code.text.length != 6 && !_verified) return setState(() => _error = 'Enter all six digits.');
    if (bad != null) return setState(() => _error = bad);
    final auth = ref.read(supabaseProvider).auth;
    // Verifying the code signs in and moves this screen away, so keep what is needed first.
    final password = _password.text;
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (!_verified) {
        await auth.verifyOTP(email: _email.text.trim(), token: _code.text, type: OtpType.recovery);
        _verified = true;
      }
      await auth.updateUser(UserAttributes(password: password));
      messenger.showSnackBar(const SnackBar(content: Text('Your password has been changed.')));
    } catch (e) {
      final message = AppError.from(e).message;
      if (mounted) {
        setState(() => _error = message);
      } else {
        messenger.showSnackBar(SnackBar(content: Text('Your password was not changed. $message')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => _sent
      ? FormPage(
          title: 'Set a new password',
          intro: 'If ${_email.text.trim()} is registered, a code is on its way.',
          action: EpochButton('Change password', onPressed: _reset),
          children: [
            _CodeField(controller: _code),
            const SizedBox(height: Space.l),
            Field(
              label: 'New password',
              controller: _password,
              error: _error,
              onChanged: (_) => _error == null ? null : setState(() => _error = null),
              helper: 'At least 10 characters, with letters and numbers.',
              obscure: true,
              autofill: const [AutofillHints.newPassword],
            ),
          ],
        )
      : FormPage(
          title: 'Recover your account',
          intro: 'We will email you a code.',
          action: EpochButton('Send code', onPressed: _send),
          children: [
            Field(
              label: 'Email',
              controller: _email,
              error: _error,
              onChanged: (_) => _error == null ? null : setState(() => _error = null),
              autofocus: true,
              keyboard: TextInputType.emailAddress,
              autofill: const [AutofillHints.email],
            ),
          ],
        );
}
