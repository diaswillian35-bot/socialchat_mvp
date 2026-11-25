import 'package:flutter/material.dart';
import '../services/profile_completion.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'email_verification_page.dart';

import 'main_shell_page.dart'; // contém MainShell (mantido)
import 'login_page.dart';
import 'signup_city_page.dart';
import 'signup_photo_name_page.dart';
import 'auth_gate.dart';
import 'age_verification_page.dart';
import '../services/age_verification.dart';
import '../services/google_sign_in_service.dart';

class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> {
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _go());
  }

  Future<void> _go() async {
    if (_navigated) return;

    try {
      await Future.delayed(const Duration(milliseconds: 1200));

      final user = FirebaseAuth.instance.currentUser;

      // 1) Sem login => LoginPage
      if (user == null) {
        _replace(const LoginPage());
        return;
      }
      await user.reload();
      final freshUser = FirebaseAuth.instance.currentUser;

      if (freshUser == null) {
        _replace(const LoginPage());
        return;
      }

      if (authRequiresEmailVerification(freshUser)) {
        _replace(const EmailVerificationPage());
        return;
      }

      // 2) Com login => checa perfil no Firestore
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();

      final data = doc.data() ?? {};

      final step = ProfileAccessGate.next(
        ageVerified: AgeVerification.isVerified(data),
        data: data,
      );
      if (step == ProfileAccessStep.age) {
        _replace(const AgeVerificationPage());
        return;
      }
      if (step == ProfileAccessStep.citySetup) {
        _replace(const SignupCityPage());
        return;
      }
      if (step == ProfileAccessStep.photoNameSetup) {
        _replace(const SignupPhotoNamePage());
        return;
      }

      // 3) Tudo ok => segue fluxo atual
      _replace(const AuthGate());
    } catch (_) {
      _replace(const LoginPage());
    }
  }

  void _replace(Widget page) {
    if (!mounted || _navigated) return;
    _navigated = true;

    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image(
                image: AssetImage('assets/remdy_logo.png'),
                width: 170,
                height: 170,
                fit: BoxFit.contain,
              ),
              SizedBox(height: 20),
              SizedBox(height: 18),
              SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation(Color(0xFF313A5F)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
