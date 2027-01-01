import 'package:flutter/material.dart';

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:azaman/services/account_setup_check.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/sso_service.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/widgets/entry/entry_card_deck.dart';
import 'package:azaman/widgets/google_logo.dart';
import 'package:azaman/widgets/legal_links_line.dart';
import 'package:azaman/router/pending_deep_link.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';

class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key});

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> {
  final _deckKey = GlobalKey<EntryCardDeckState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _isLoading = false;
  String? _errorMessage;
  String _passwordText = "";
  final _storage = const FlutterSecureStorage();

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _signUp() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();
    final confirmPassword = _confirmPasswordController.text.trim();

    // Validation
    if (email.isEmpty || password.isEmpty) {
      setState(() => _errorMessage = 'Please fill in all required fields.');
      return;
    }

    if (password != confirmPassword) {
      setState(() => _errorMessage = 'Passwords do not match.');
      return;
    }

    if (password.length < 8) {
      setState(() => _errorMessage = 'Password must be at least 8 characters.');
      return;
    }
    if (!RegExp(r"[A-Z]").hasMatch(password) ||
        !RegExp(r"[0-9]").hasMatch(password) ||
        !RegExp(r'[!@#$%^&*(),.?":{}|<>]').hasMatch(password)) {
      setState(
        () => _errorMessage =
            "Password needs an uppercase letter, a number and a special character.",
      );
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      // Use the API client for consistent error handling
      final response = await apiClient.post('/auth/register', {
        'automaticHandle': true,
        if (PendingDeepLink.referralCode != null)
          'referredByCode': PendingDeepLink.referralCode,
        'email': email,
        'password': password,
      }, requireAuth: false);

      if (!mounted) return;
      final data = jsonDecode(response.body);
      if (data['success'] != true) {
        setState(
          () => _errorMessage = data['message'] ?? 'Registration failed.',
        );
        return;
      }
      // Registration already issues the session. Do not log in a second time.
      final user = User.fromJson({
        ...data['user'] as Map<String, dynamic>,
        'token': data['token'] ?? data['accessToken'],
      });
      if (user.token.isEmpty || data['user']['id'] == null || user.id.isEmpty) {
        context.go(AzRoutes.login);
        return;
      }
      await _storage.write(key: 'auth_token', value: user.token);
      await _storage.write(
        key: 'refresh_token',
        value: data['refreshToken']?.toString(),
      );
      await _storage.write(key: 'user_id', value: user.id);
      await _storage.write(key: 'user_role', value: user.role.toLowerCase());
      if (!mounted) return;
      final status = await ref.read(authProvider).setSessionFromLogin(user);
      if (!mounted) return;
      final signedIn = status == AuthStatus.authenticated;
      if (signedIn) {
        await keepEntryCard(ref);
        if (!mounted) return;
        _deckKey.currentState?.sendHome();
      }
      context.go(signedIn ? AzRoutes.shell : AzRoutes.login);
    } on ApiException catch (e) {
      if (mounted) setState(() => _errorMessage = plainError(e));
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Network error. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: colors.textPrimary),
        title: Text(
          'Create Account',
          style: TextStyle(
            color: colors.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            EntryCardDeck(key: _deckKey, busy: _isLoading),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 16),
                    Text(
                      'Join Azaman',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'You can change your display name in Settings.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 32),

                    if (_errorMessage != null)
                      Container(
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: colors.danger.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: colors.danger.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          _errorMessage!,
                          style: TextStyle(color: colors.danger),
                          textAlign: TextAlign.center,
                        ),
                      ),

                    TextField(
                      controller: _emailController,
                      style: TextStyle(color: colors.textPrimary),
                      keyboardType: TextInputType.emailAddress,
                      decoration: InputDecoration(
                        labelText: 'Email',
                        labelStyle: TextStyle(color: colors.textTertiary),
                        prefixIcon: Icon(
                          HugeIconsStroke.mail01,
                          color: colors.textTertiary,
                        ),
                        filled: true,
                        fillColor: colors.card,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: colors.accent.withValues(alpha: 0.5),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _passwordController,
                      style: TextStyle(color: colors.textPrimary),
                      obscureText: true,
                      onChanged: (v) => setState(() => _passwordText = v),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        labelStyle: TextStyle(color: colors.textTertiary),
                        prefixIcon: Icon(
                          HugeIconsStroke.lockKey,
                          color: colors.textTertiary,
                        ),
                        filled: true,
                        fillColor: colors.card,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: colors.accent.withValues(alpha: 0.5),
                          ),
                        ),
                        helperText:
                            '8+ characters, uppercase, number and symbol',
                        helperStyle: TextStyle(
                          color: colors.textTertiary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    if (_passwordText.isNotEmpty)
                      _PasswordStrengthBar(password: _passwordText),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _confirmPasswordController,
                      style: TextStyle(color: colors.textPrimary),
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: 'Confirm Password',
                        labelStyle: TextStyle(color: colors.textTertiary),
                        prefixIcon: Icon(
                          HugeIconsStroke.lockKey,
                          color: colors.textTertiary,
                        ),
                        filled: true,
                        fillColor: colors.card,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: colors.accent.withValues(alpha: 0.5),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 32),

                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 52),
                      child: ElevatedButton(
                        onPressed: _isLoading ? null : _signUp,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colors.accent,
                          foregroundColor: colors.isDark
                              ? Colors.black
                              : Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 0,
                        ),
                        child: _isLoading
                            ? AzTurning(
                                size: 22,
                                color: colors.isDark
                                    ? Colors.black
                                    : Colors.white,
                              )
                            : Text(
                                'Create Account',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                  color: colors.isDark
                                      ? Colors.black
                                      : Colors.white,
                                ),
                              ),
                      ),
                    ),

                    const SizedBox(height: 24),

                    // ── SSO (Phase F) ────────────────────────────────────────────
                    //
                    // Same SsoService that the login screen uses. Backend treats
                    // /api/auth/sso as register-or-login: existing email returns
                    // login session; unseen email auto-creates the account. So
                    // exposing the SSO buttons here is functionally identical
                    // to wiring them on the login screen.
                    Row(
                      children: [
                        Expanded(child: Divider(color: colors.divider)),
                        Flexible(
                          flex: 4,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Text(
                              'or sign up with',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.textTertiary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                        Expanded(child: Divider(color: colors.divider)),
                      ],
                    ),
                    const SizedBox(height: 18),

                    _ssoButton(
                      colors: colors,
                      label: 'Continue with Apple',
                      icon: Icons.apple,
                      iconColor: Colors.white,
                      bgColor: Colors.black,
                      borderColor: Colors.white.withValues(alpha: 0.15),
                      onTap: () => _signUpWithSso(SsoProvider.apple),
                    ),
                    const SizedBox(height: 12),
                    _ssoButton(
                      colors: colors,
                      label: 'Continue with Google',
                      leading: const GoogleLogo(size: 22),
                      bgColor: Colors.white,
                      borderColor: Colors.transparent,
                      onTap: () => _signUpWithSso(SsoProvider.google),
                    ),

                    const SizedBox(height: 24),

                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Already have an account? ',
                          style: TextStyle(color: colors.textSecondary),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.standard,
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: () {
                            Navigator.pop(context);
                          },
                          child: Text(
                            'Log In',
                            style: TextStyle(
                              color: colors.accent,
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 40),

                    const LegalLinksLine(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── SSO HANDLER (Phase F) ─────────────────────────────────────────────
  // Mirrors LoginScreen — backend's /api/auth/sso auto-creates accounts
  // for unseen emails so a single handler covers sign-up + sign-in.
  Future<void> _signUpWithSso(SsoProvider provider) async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final svc = ref.read(ssoServiceProvider);
      // A code from an /invite/ link goes with the sign-up.
      final referredByCode = PendingDeepLink.referralCode;
      final SsoResult result = provider == SsoProvider.google
          ? await svc.signInWithGoogle(ref, referredByCode: referredByCode)
          : await svc.signInWithApple(ref, referredByCode: referredByCode);

      if (!mounted) return;
      final setup = await pendingAccountSetup(
        ref.read(apiClientProvider),
        fresh: result.isNewUser,
        owner: result.user.id,
      );
      if (!mounted) return;
      await keepEntryCard(ref);
      if (!mounted) return;
      if (setup == null) _deckKey.currentState?.sendHome();
      context.go(
        setup == null ? AzRoutes.shell : AzRoutes.onboarding,
        extra: setup,
      );
      ScaffoldMessenger.of(context).showSnackBar(
        azMessage(
          result.fullMessage,
          kind: result.referralApplied == false
              ? AzMessageKind.plain
              : AzMessageKind.done,
        ),
      );
    } on SsoCancelledException {
      return;
    } on SsoNotConfiguredException catch (e) {
      _showSsoNotConfiguredDialog(e.provider);
    } on SsoException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _errorMessage = 'We could not sign you in. Please try again.',
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showSsoNotConfiguredDialog(SsoProvider provider) {
    final colors = ref.read(themeProvider).colors;
    final providerLabel = provider == SsoProvider.google ? 'Google' : 'Apple';
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(HugeIconsStroke.informationCircle, color: colors.accent),
            const SizedBox(width: 10),
            Text(
              '$providerLabel Sign-In',
              style: TextStyle(color: colors.textPrimary, fontSize: 17),
            ),
          ],
        ),
        content: Text(
          '$providerLabel Sign-In requires a build with the Firebase Auth '
          'SDK and the $providerLabel provider plugin configured. The '
          'wiring is in place — sign up with email and password for now, '
          'and SSO will activate once the next build ships.',
          style: TextStyle(color: colors.textSecondary, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'OK',
              style: TextStyle(
                color: colors.accent,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ssoButton({
    required AzamanColors colors,
    required String label,
    IconData? icon,
    Color? iconColor,
    Widget? leading,
    required Color bgColor,
    required Color borderColor,
    required VoidCallback onTap,
  }) {
    assert(icon != null || leading != null);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 50),
      child: OutlinedButton(
        onPressed: _isLoading ? null : onTap,
        style: OutlinedButton.styleFrom(
          backgroundColor: bgColor,
          foregroundColor: bgColor.computeLuminance() > 0.5
              ? Colors.black87
              : Colors.white,
          side: BorderSide(color: borderColor, width: 1),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 0,
          padding: const EdgeInsets.symmetric(vertical: 14),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            leading ?? Icon(icon!, size: 22, color: iconColor),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.2,
                  color: bgColor.computeLuminance() > 0.5
                      ? Colors.black87
                      : Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PasswordStrengthBar extends StatelessWidget {
  final String password;
  const _PasswordStrengthBar({required this.password});
  int get _score {
    int s = 0;
    if (password.length >= 8) s++;
    if (RegExp(r"[A-Z]").hasMatch(password)) s++;
    if (RegExp(r"[0-9]").hasMatch(password)) s++;
    if (RegExp(r'[!@#$%^&*(),.?":{}|<>]').hasMatch(password)) s++;
    return s;
  }

  @override
  Widget build(BuildContext context) {
    final labels = ["Too weak", "Weak", "Fair", "Strong", "Very strong"];
    final score = _score;
    final clr = score <= 1
        ? const Color(0xFFEF4444)
        : score == 2
        ? const Color(0xFFF59E0B)
        : const Color(0xFF10B981);
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: List.generate(
              4,
              (i) => Expanded(
                child: Container(
                  height: 4,
                  margin: EdgeInsets.only(right: i < 3 ? 4 : 0),
                  decoration: BoxDecoration(
                    color: i < score ? clr : const Color(0xFFE5E7EB),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            labels[score],
            style: TextStyle(
              color: clr,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
