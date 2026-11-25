import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/google_sign_in_service.dart';
import '../services/apple_sign_in_service.dart';
import 'package:flutter_facebook_auth/flutter_facebook_auth.dart';
import '../services/locale_controller.dart';
import '../services/age_verification.dart';
import '../services/age_verification_service.dart';

import 'forgot_password_page.dart';
import 'splash_page.dart';
import 'email_verification_page.dart';
import '../l10n/app_texts.dart';
import '../widgets/keyboard_safe_body.dart';
import '../widgets/keyboard_dismiss.dart';
import '../widgets/password_visibility_button.dart';
import '../widgets/remdy_keyboard_caps.dart';
import 'terms_page.dart';
import 'privacy_page.dart';
import '../services/auth_terms_gate.dart';
import '../services/pending_group_code.dart';
import '../services/auth_error_text.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _emailC = TextEditingController();
  final _passC = TextEditingController();
  final _confirmC = TextEditingController();
  final _inviteCodeC = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final locale = WidgetsBinding.instance.platformDispatcher.locale;
    final nextCode = '${locale.languageCode}_${locale.countryCode ?? ''}';

    if (_loadedLocaleCode == nextCode) return;
    _loadedLocaleCode = nextCode;

    AppTexts.load(locale).then((_) {
      if (mounted) setState(() {});
    });
  }

  bool _isLogin = true;
  bool _loading = false;

  bool _hidePass = true;
  bool _hideConfirm = true;

  bool _rememberMe = true;
  DateTime? _signupBirthDate;
  bool _termsAccepted = false;
  bool _showInviteField = false;
  String _loadedLocaleCode = '';

  static const String _testEmail = 'diaswillian35@gmail.com';
  static const String _testPass = '123456';

  @override
  void initState() {
    super.initState();
    _bootLoginPage();
  }

  Future<void> _bootLoginPage() async {
    await _loadRemembered();
  }

  @override
  void dispose() {
    _emailC.dispose();
    _passC.dispose();
    _confirmC.dispose();
    _inviteCodeC.dispose();
    super.dispose();
  }

  void _toast(String message, {bool success = false}) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              success ? Icons.check_circle : Icons.info_outline,
              color: Colors.white,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        backgroundColor: success
            ? const Color(0xFF16A34A)
            : const Color(0xFF313A5F),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  bool _isValidEmail(String email) {
    final e = email.trim();
    if (e.isEmpty) return false;

    final rx = RegExp(r'^[a-zA-Z0-9._%+\-]+@[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}$');
    return rx.hasMatch(e);
  }

  Future<void> _loadRemembered() async {
    final sp = await SharedPreferences.getInstance();
    final remember = sp.getBool('remember_me') ?? true;
    final savedEmail = sp.getString('remember_email') ?? '';

    if (!mounted) return;
    setState(() {
      _rememberMe = remember;
      if (remember && savedEmail.isNotEmpty) {
        _emailC.text = savedEmail;
      }
    });
  }

  Future<void> _saveRemembered() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setBool('remember_me', _rememberMe);

    if (_rememberMe) {
      await sp.setString('remember_email', _emailC.text.trim());
    } else {
      await sp.remove('remember_email');
    }
  }

  final GoogleSignInService _googleSignInService = GoogleSignInService();
  final AppleSignInService _appleSignInService = AppleSignInService();

  Future<void> _clearStaleSession() async {
    await _googleSignInService.signOutSilently();
  }

  String _generateInviteCode(String name, String uid) {
    final clean = name
        .trim()
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9 ]'), '')
        .replaceAll(RegExp(r'\s+'), '-');

    final base = clean.isEmpty ? 'REMDY' : clean.split('-').first;
    final short = uid.substring(0, 4).toUpperCase();

    return '$base-$short';
  }

  Future<void> _ensureUserDoc(User user, {required bool isNewUser}) async {
    final ref = FirebaseFirestore.instance.collection('users').doc(user.uid);
    final snap = await ref.get();

    final email = (user.email ?? _emailC.text.trim()).trim().toLowerCase();
    final displayName = ((user.displayName ?? '').trim().isNotEmpty)
        ? (user.displayName ?? '').trim()
        : ((snap.data()?['name'] ?? '').toString().trim());
    ;
    final profilePhotoUrl = (user.photoURL ?? '').trim();

    if (!snap.exists) {
      await ref.set({
        'uid': user.uid,
        'email': email,
        'name': displayName,
        // Manter ambos: cards leem photoUrl; Functions usam profilePhotoUrl.
        'photoUrl': profilePhotoUrl,
        'profilePhotoUrl': profilePhotoUrl,
        'inviteCode': _generateInviteCode(displayName, user.uid),
        'countryCode': '',
        'homeCountryCode': '',
        'countryLocked': false,
        'isPremium': false,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'lastSeenAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return;
    }

    final d = snap.data() ?? {};

    final Map<String, dynamic> patch = {
      'uid': user.uid,
      'email': email,
      'updatedAt': FieldValue.serverTimestamp(),
      'lastSeenAt': FieldValue.serverTimestamp(),
    };

    if (displayName.isNotEmpty) patch['name'] = displayName;
    if (profilePhotoUrl.isNotEmpty) {
      patch['profilePhotoUrl'] = profilePhotoUrl;
      if ((d['photoUrl'] ?? '').toString().trim().isEmpty) {
        patch['photoUrl'] = profilePhotoUrl;
      }
    }

    if (d['homeCountryCode'] == null) patch['homeCountryCode'] = '';
    if (d['countryCode'] == null) patch['countryCode'] = '';
    if (d['countryLocked'] == null) patch['countryLocked'] = false;
    // isPremium é concedido somente pelo servidor (RevenueCat webhook/sync)

    final currentInviteCode = (d['inviteCode'] ?? '').toString().trim();
    if (currentInviteCode.isEmpty) {
      patch['inviteCode'] = _generateInviteCode(displayName, user.uid);
    }

    await ref.set(patch, SetOptions(merge: true));
  }

  Future<void> _goToApp() async {
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const SplashPage()),
      (_) => false,
    );
  }

  /// Grava o código (puro ou link) para a prévia abrir depois do cadastro.
  /// Campo vazio segue o login. Texto inválido interrompe e avisa.
  Future<bool> _acceptInviteField({bool announceSaved = false}) async {
    final raw = _inviteCodeC.text.trim();
    if (raw.isEmpty) return true;
    final code = PendingGroupCodeLogic.codeFromUserInput(raw);
    if (code == null) {
      _toast(AppTexts.current.get('have_invite_code_invalid'));
      return false;
    }
    await PendingGroupCodeStore.save(code);
    if (announceSaved && mounted) {
      _toast(AppTexts.current.get('have_invite_code_saved'), success: true);
    }
    return true;
  }

  Future<void> _submitEmailPass() async {
    final email = _emailC.text.trim().toLowerCase();
    final pass = _passC.text;

    if (_loading) return;

    if (email.isEmpty) {
      return _toast(AppTexts.current.get('login_email_required'));
    }
    if (!_isValidEmail(email)) {
      return _toast(AppTexts.current.get('login_email_invalid'));
    }
    if (pass.length < 6) {
      return _toast(AppTexts.current.get('login_password_min_length'));
    }

    final termsReject = AuthTermsGate.rejectReason(
      termsAccepted: _termsAccepted,
    );
    if (termsReject != null) {
      return _toast(AppTexts.current.get(termsReject));
    }

    if (!_isLogin) {
      final confirm = _confirmC.text;
      if (confirm.trim() != pass.trim()) {
        return _toast(AppTexts.current.get('login_passwords_mismatch'));
      }
      final birth = _signupBirthDate;
      if (birth == null)
        return _toast(AppTexts.current.get('age_date_required'));
      if (!AgeVerification.isReasonable(birth, DateTime.now())) {
        return _toast(AppTexts.current.get('age_date_invalid'));
      }
      if (!AgeVerification.isAdult(birth, DateTime.now())) {
        return _toast(AppTexts.current.get('age_underage_blocked'));
      }
    }

    if (!await _acceptInviteField()) return;

    setState(() => _loading = true);

    try {
      await _clearStaleSession();

      UserCredential cred;

      if (_isLogin) {
        cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: email,
          password: pass,
        );

        final user = cred.user;
        if (user == null) {
          _toast(AppTexts.current.get('auth_error_login_failed'));
          return;
        }

        await user.reload();
        final freshUser = FirebaseAuth.instance.currentUser;

        await _ensureUserDoc(freshUser ?? user, isNewUser: false);
        await _maybeLinkPendingApple(freshUser ?? user);
      } else {
        cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: email,
          password: pass,
        );

        final user = cred.user;
        if (user == null) {
          _toast(AppTexts.current.get('auth_error_signup_failed'));
          return;
        }
        await FirebaseAuth.instance.setLanguageCode(
          AppTexts.current.locale.languageCode,
        );

        try {
          // A Function cria/atualiza users/{uid} com a prova canônica antes de
          // qualquer acesso interno. Se falhar, desfaz o Auth recém-criado.
          await AgeVerificationService.confirm(dateOfBirth: _signupBirthDate!);
        } catch (_) {
          await user.delete();
          rethrow;
        }
        await user.sendEmailVerification();
        await _ensureUserDoc(user, isNewUser: true);
        await _maybeLinkPendingApple(user);

        if (!mounted) return;

        FocusManager.instance.primaryFocus?.unfocus();
        await Future<void>.delayed(Duration.zero);
        if (!mounted) return;

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const EmailVerificationPage()),
        );

        return;
      }

      await _saveRemembered();
      await _goToApp();
      return;
    } on FirebaseAuthException catch (e) {
      _toast(authErrorText(e, source: AuthErrorSource.password));
    } catch (_) {
      _toast(AppTexts.current.get('auth_error_unexpected'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _togglePassword(TextEditingController controller, bool hidden) {
    PasswordFieldCursor.toggle(
      controller: controller,
      applyToggle: () {
        setState(() {
          if (identical(controller, _passC)) {
            _hidePass = !hidden;
          } else {
            _hideConfirm = !hidden;
          }
        });
      },
    );
  }

  Future<void> _loginGoogle() async {
    if (_loading) return;
    final termsReject = AuthTermsGate.rejectReason(
      termsAccepted: _termsAccepted,
    );
    if (termsReject != null) {
      return _toast(AppTexts.current.get(termsReject));
    }
    if (!await _acceptInviteField()) return;
    setState(() => _loading = true);

    try {
      final outcome = await _googleSignInService.signIn();
      if (!mounted) return;

      if (outcome.isCancelled) {
        return;
      }
      if (!outcome.isSuccess || outcome.userCredential == null) {
        _toast(
          outcome.userMessage ??
              AppTexts.current.get('auth_error_google_generic'),
        );
        return;
      }

      final cred = outcome.userCredential!;
      final user = cred.user;
      if (user == null) {
        _toast(AppTexts.current.get('auth_error_google_empty_user'));
        return;
      }

      final isNewUser = cred.additionalUserInfo?.isNewUser == true;
      await _ensureUserDoc(user, isNewUser: isNewUser);

      if (user.email != null && user.email!.trim().isNotEmpty) {
        _emailC.text = user.email!.trim();
      }

      await _maybeLinkPendingApple(user);
      await _saveRemembered();
      await _goToApp();
      return;
    } catch (_) {
      // Nunca deixar o app fechar: qualquer falha vira toast.
      if (mounted) {
        _toast(AppTexts.current.get('auth_error_google_generic'));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loginTest() async {
    if (_loading) return;
    final termsReject = AuthTermsGate.rejectReason(
      termsAccepted: _termsAccepted,
    );
    if (termsReject != null) {
      return _toast(AppTexts.current.get(termsReject));
    }
    if (!await _acceptInviteField()) return;

    setState(() => _loading = true);
    try {
      final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _testEmail,
        password: _testPass,
      );

      final user = cred.user;
      if (user != null) {
        await _ensureUserDoc(user, isNewUser: false);
      }

      _emailC.text = _testEmail;
      await _saveRemembered();
      await _goToApp();
      return;
    } on FirebaseAuthException catch (e) {
      _toast(authErrorText(e, source: AuthErrorSource.password));
      _toast(
        AppTexts.current
            .get('login_test_hint')
            .replaceAll('{email}', _testEmail),
      );
    } catch (_) {
      _toast(AppTexts.current.get('auth_error_unexpected'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _maybeLinkPendingApple(User user) async {
    final linked = await AppleSignInService.linkPendingIfAny(user);
    if (!mounted) return;
    if (linked.isSuccess || linked.isCancelled) return;
    final msg = linked.userMessage?.trim() ?? '';
    if (msg.isNotEmpty) _toast(msg);
  }

  Future<void> _loginApple() async {
    if (_loading) return;
    final termsReject = AuthTermsGate.rejectReason(
      termsAccepted: _termsAccepted,
    );
    if (termsReject != null) {
      return _toast(AppTexts.current.get(termsReject));
    }
    if (!await _acceptInviteField()) return;
    setState(() => _loading = true);

    try {
      final outcome = await _appleSignInService.signIn();
      if (!mounted) return;

      if (outcome.isCancelled) {
        return;
      }
      if (!outcome.isSuccess || outcome.userCredential == null) {
        _toast(
          outcome.userMessage ??
              AppTexts.current.get('auth_error_apple_generic'),
        );
        return;
      }

      final cred = outcome.userCredential!;
      final user = cred.user;
      if (user == null) {
        _toast(AppTexts.current.get('auth_error_apple_empty_user'));
        return;
      }

      final isNewUser = cred.additionalUserInfo?.isNewUser == true;
      await _ensureUserDoc(user, isNewUser: isNewUser);

      if (user.email != null && user.email!.trim().isNotEmpty) {
        _emailC.text = user.email!.trim();
      }

      await _saveRemembered();
      await _goToApp();
      return;
    } catch (_) {
      if (mounted) {
        _toast(AppTexts.current.get('auth_error_apple_generic'));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loginFacebook() async {
    final termsReject = AuthTermsGate.rejectReason(
      termsAccepted: _termsAccepted,
    );
    if (termsReject != null) {
      return _toast(AppTexts.current.get(termsReject));
    }
    if (!await _acceptInviteField()) return;
    setState(() => _loading = true);

    try {
      final result = await FacebookAuth.instance.login(
        permissions: ['email', 'public_profile'],
      );

      if (result.status != LoginStatus.success) {
        _toast(AppTexts.current.get('auth_error_facebook_cancelled'));
        return;
      }

      final accessToken = result.accessToken;

      if (accessToken == null) {
        _toast(AppTexts.current.get('auth_error_facebook_no_token'));
        return;
      }

      final credential = FacebookAuthProvider.credential(
        accessToken.tokenString,
      );

      await FirebaseAuth.instance.signInWithCredential(credential);

      final user = FirebaseAuth.instance.currentUser;

      print("UID: ${user?.uid}");
      print("EMAIL: ${user?.email}");
      print("NAME: ${user?.displayName}");
      print("PHOTO: ${user?.photoURL}");

      if (user != null) {
        await _maybeLinkPendingApple(user);
      }

      await _goToApp();

      return;
    } on FirebaseAuthException catch (e) {
      _toast(authErrorText(e, source: AuthErrorSource.facebook));
    } catch (e) {
      _toast(AppTexts.current.get('auth_error_facebook_generic'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTexts.current;
    final title = _isLogin
        ? t.get('login_title')
        : t.get('create_account_title');

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: const Color(0xFFF6F7FB),
      body: GestureDetector(
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        behavior: HitTestBehavior.opaque,
        child: SafeArea(
          child: KeyboardSafeFormBody(
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    blurRadius: 18,
                    spreadRadius: 2,
                    offset: const Offset(0, 10),
                    color: Colors.black.withOpacity(0.06),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Center(
                    child: Image.asset(
                      'assets/remdy_logo.png',
                      height: 120,
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _emailC,
                    textCapitalization: RemdyKeyboardCaps.none,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    scrollPadding: const EdgeInsets.only(bottom: 120),
                    decoration: InputDecoration(
                      labelText: t.get('email'),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _passC,
                    textCapitalization: RemdyKeyboardCaps.none,
                    obscureText: _hidePass,
                    textInputAction: _isLogin
                        ? TextInputAction.done
                        : TextInputAction.next,
                    onSubmitted: (_) {
                      if (_isLogin) dismissAppKeyboard();
                    },
                    scrollPadding: const EdgeInsets.only(bottom: 120),
                    decoration: InputDecoration(
                      labelText: t.get('password'),
                      border: const OutlineInputBorder(),
                      suffixIcon: PasswordVisibilityButton(
                        obscured: _hidePass,
                        showLabel: t.get('password_show'),
                        hideLabel: t.get('password_hide'),
                        onPressed: () => _togglePassword(_passC, _hidePass),
                      ),
                    ),
                  ),
                  if (!_isLogin) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _confirmC,
                      textCapitalization: RemdyKeyboardCaps.none,
                      obscureText: _hideConfirm,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => dismissAppKeyboard(),
                      decoration: InputDecoration(
                        labelText: t.get('confirm_password'),
                        border: const OutlineInputBorder(),
                        suffixIcon: PasswordVisibilityButton(
                          obscured: _hideConfirm,
                          showLabel: t.get('password_show'),
                          hideLabel: t.get('password_hide'),
                          onPressed: () =>
                              _togglePassword(_confirmC, _hideConfirm),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _loading
                          ? null
                          : () async {
                              final now = DateTime.now();
                              final picked = await showDatePicker(
                                context: context,
                                initialDate:
                                    AgeVerification.latestEligibleBirthDate(
                                      now,
                                    ),
                                firstDate:
                                    AgeVerification.earliestAllowedBirthDate(
                                      now,
                                    ),
                                lastDate: now,
                                helpText: t.get('age_birth_date'),
                              );
                              if (picked != null && mounted) {
                                setState(() => _signupBirthDate = picked);
                              }
                            },
                      icon: const Icon(Icons.calendar_month),
                      label: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          _signupBirthDate == null
                              ? t.get('age_birth_date')
                              : MaterialLocalizations.of(
                                  context,
                                ).formatMediumDate(_signupBirthDate!),
                        ),
                      ),
                    ),
                    Text(
                      t.get('age_18_plus_notice'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (!_showInviteField)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        key: const Key('have_invite_link'),
                        onPressed: _loading
                            ? null
                            : () => setState(() => _showInviteField = true),
                        child: Text(
                          t.get('have_invite'),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    )
                  else ...[
                    TextField(
                      controller: _inviteCodeC,
                      textCapitalization: RemdyKeyboardCaps.none,
                      keyboardType: TextInputType.text,
                      textInputAction: TextInputAction.done,
                      autocorrect: false,
                      enableSuggestions: false,
                      onSubmitted: (_) =>
                          _acceptInviteField(announceSaved: true),
                      decoration: InputDecoration(
                        labelText: t.get('have_invite_code'),
                        hintText: t.get('have_invite_code_hint'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        key: const Key('have_invite_join'),
                        onPressed: _loading
                            ? null
                            : () => _acceptInviteField(announceSaved: true),
                        child: Text(t.get('group_join_group')),
                      ),
                    ),
                  ],
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _termsAccepted,
                    onChanged: _loading
                        ? null
                        : (v) => setState(() => _termsAccepted = v == true),
                    title: Text(t.get('age_accept_terms')),
                    subtitle: Wrap(
                      children: [
                        TextButton(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const TermsPage(),
                            ),
                          ),
                          child: Text(t.get('terms_of_use')),
                        ),
                        TextButton(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const PrivacyPage(),
                            ),
                          ),
                          child: Text(t.get('privacy_policy')),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Checkbox(
                        value: _rememberMe,
                        onChanged: (v) =>
                            setState(() => _rememberMe = v ?? true),
                      ),
                      Expanded(
                        child: Text(
                          t.get('remember_me'),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        onPressed: (!_isLogin || _loading)
                            ? null
                            : () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const ForgotPasswordPage(),
                                  ),
                                );
                              },
                        child: Text(t.get('forgot_password')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ElevatedButton(
                    onPressed: _loading ? null : _submitEmailPass,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1E3A8A),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _loading
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            _isLogin
                                ? t.get('login_button')
                                : t.get('create_account_button'),
                          ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _loading ? null : _loginGoogle,
                    icon: const Icon(Icons.g_mobiledata),
                    label: Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(t.get('continue_google')),
                    ),
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: _loading ? null : _loginApple,
                    icon: const Icon(Icons.apple),
                    label: Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(t.get('continue_apple')),
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _loading ? null : _loginFacebook,
                    icon: const Icon(Icons.facebook),
                    label: Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(t.get('continue_facebook')),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: TextButton(
                      onPressed: _loading
                          ? null
                          : () {
                              setState(() {
                                _isLogin = !_isLogin;
                                _passC.clear();
                                _confirmC.clear();
                                _signupBirthDate = null;
                                _termsAccepted = false;
                              });
                            },
                      child: Text(
                        _isLogin
                            ? t.get('no_account')
                            : t.get('already_account'),
                      ),
                    ),
                  ),
                  if (!_isLogin)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        t.get('verify_email_notice'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.black54,
                        ),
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
