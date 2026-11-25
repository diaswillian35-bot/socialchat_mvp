import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../l10n/app_texts.dart';
import '../services/profile_photo.dart';
import '../services/user_search_service.dart';
import '../widgets/keyboard_dismiss.dart';
import '../widgets/profile_photo_picker.dart';
import '../widgets/remdy_keyboard_caps.dart';
import 'delete_account_page.dart';
import 'splash_page.dart';

/// Cadastro curto: nome + foto depois da cidade. Não marca profileComplete
/// e não grava interesses.
class SignupPhotoNamePage extends StatefulWidget {
  const SignupPhotoNamePage({
    super.key,
    this.initialData,
    this.uid,
    this.onSave,
    this.onLogout,
    this.pickPhoto,
    this.providerPhotoUrl,
  });

  /// Nos testes, evita Firestore.
  final Map<String, dynamic>? initialData;
  final String? uid;
  final Future<void> Function(String uid, Map<String, dynamic> payload)? onSave;
  final Future<void> Function()? onLogout;
  final Future<String?> Function(String uid)? pickPhoto;
  final String? providerPhotoUrl;

  /// Payload de `users/{uid}`: só foto, nome e updatedAt.
  static Map<String, dynamic> userPayload({
    required String photoUrl,
    required String name,
    required Object updatedAt,
  }) {
    final url = photoUrl.trim();
    final trimmed = name.trim();
    return {
      'photoUrl': url,
      'profilePhotoUrl': url,
      'name': trimmed,
      'updatedAt': updatedAt,
    };
  }

  /// Espelho em `publicUsers/{uid}`: foto, nome e campos de busca da
  /// cidade já gravada. Sem profileComplete, interesses ou bio.
  static Map<String, dynamic> publicPayload({
    required String uid,
    required String photoUrl,
    required String name,
    Map<String, dynamic> existing = const {},
    required Object updatedAt,
  }) {
    final url = photoUrl.trim();
    final trimmed = name.trim();
    final city = (existing['cityName'] ?? existing['city'] ?? '').toString();
    final state = (existing['stateName'] ?? existing['state'] ?? '').toString();
    final country = (existing['country'] ?? '').toString();
    final countryCode =
        (existing['homeCountryCode'] ?? existing['countryCode'] ?? '')
            .toString();
    return {
      'uid': uid,
      'photoUrl': url,
      'profilePhotoUrl': url,
      'name': trimmed,
      'updatedAt': updatedAt,
      ...PublicUserSearchFields.build(
        name: trimmed,
        city: city,
        region: state,
        country: country,
        countryCode: countryCode,
      ),
    };
  }

  @override
  State<SignupPhotoNamePage> createState() => _SignupPhotoNamePageState();
}

class _SignupPhotoNamePageState extends State<SignupPhotoNamePage> {
  static const Color _bg = Color(0xFFF6F7FB);
  static const Color _text = Color(0xFF111827);
  static const Color _border = Color(0xFFE5E7EB);
  static const Color _navy = Color(0xFF313A5F);

  final _nameC = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  bool _picking = false;
  String? _err;
  String _uid = '';
  String _photoUrl = '';
  Map<String, dynamic> _existing = const {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _nameC.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final injected = widget.initialData;
    final uid = widget.uid ?? FirebaseAuth.instance.currentUser?.uid ?? '';
    Map<String, dynamic> data;
    if (injected != null) {
      data = Map<String, dynamic>.from(injected);
    } else if (uid.isEmpty) {
      data = const {};
    } else {
      final snap =
          await FirebaseFirestore.instance.collection('users').doc(uid).get();
      data = snap.data() ?? {};
    }

    var name = (data['name'] ?? '').toString();
    if (name.trim().isEmpty && widget.initialData == null) {
      name = (FirebaseAuth.instance.currentUser?.displayName ?? '').toString();
    }
    var photo = ProfilePhoto.urlFromData(data);
    if (photo.isEmpty) {
      final provider = (widget.providerPhotoUrl ?? '').trim();
      if (provider.startsWith('http')) {
        photo = provider;
      } else if (widget.initialData == null) {
        photo = ProfilePhoto.providerPhotoUrl(
          FirebaseAuth.instance.currentUser,
        );
      }
    }

    if (!mounted) return;
    setState(() {
      _uid = uid;
      _existing = data;
      _photoUrl = photo;
      _nameC.text = name;
      _loading = false;
    });
  }

  Future<void> _logout() async {
    if (widget.onLogout != null) {
      await widget.onLogout!();
      return;
    }
    await FirebaseAuth.instance.signOut();
  }

  void _openDeleteAccount() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const DeleteAccountPage()));
  }

  Future<void> _pickPhoto() async {
    if (widget.pickPhoto != null) {
      final url = await widget.pickPhoto!(_uid);
      if (!mounted || url == null || url.trim().isEmpty) return;
      setState(() {
        _photoUrl = url.trim();
        if (_err == AppTexts.current.get('profile_photo_required')) {
          _err = null;
        }
      });
      return;
    }
    if (_uid.isEmpty) return;
    final source = await ProfilePhotoPicker.pickSource(context);
    if (source == null || !mounted) return;
    setState(() => _picking = true);
    try {
      final url = await ProfilePhoto.pickAndUpload(_uid, source: source);
      if (!mounted || url == null || url.trim().isEmpty) return;
      setState(() {
        _photoUrl = url.trim();
        if (_err == AppTexts.current.get('profile_photo_required')) {
          _err = null;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _err = AppTexts.current.get('save_error'));
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final t = AppTexts.current;
    final name = _nameC.text.trim();
    final photo = _photoUrl.trim();
    if (name.isEmpty) {
      setState(() => _err = t.get('enter_full_name'));
      return;
    }
    if (!ProfilePhoto.hasPhoto({'photoUrl': photo})) {
      setState(() => _err = t.get('profile_photo_required'));
      return;
    }

    setState(() {
      _saving = true;
      _err = null;
    });

    final now = FieldValue.serverTimestamp();
    final payload = SignupPhotoNamePage.userPayload(
      photoUrl: photo,
      name: name,
      updatedAt: now,
    );

    try {
      if (widget.onSave != null) {
        await widget.onSave!(_uid, payload);
        return;
      }
      if (_uid.isEmpty) {
        setState(() => _err = t.get('login_required_save_profile.'));
        return;
      }
      final fs = FirebaseFirestore.instance;
      final userRef = fs.collection('users').doc(_uid);
      final publicRef = fs.collection('publicUsers').doc(_uid);
      final existing = (await userRef.get()).data() ?? _existing;
      final public = SignupPhotoNamePage.publicPayload(
        uid: _uid,
        photoUrl: photo,
        name: name,
        existing: existing,
        updatedAt: now,
      );
      final batch = fs.batch();
      batch.set(userRef, payload, SetOptions(merge: true));
      batch.set(publicRef, public, SetOptions(merge: true));
      await batch.commit();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const SplashPage()),
        (_) => false,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _err = t.get('save_error'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTexts.current;
    final appBar = AppBar(
      backgroundColor: Colors.white,
      foregroundColor: _text,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      automaticallyImplyLeading: false,
      title: Text(
        t.get('signup_photo_name_title'),
        style: const TextStyle(color: _text, fontWeight: FontWeight.w900),
      ),
      actions: [
        IconButton(
          key: const Key('signup_photo_name_logout'),
          tooltip: t.get('logout'),
          icon: const Icon(Icons.logout),
          onPressed: _saving ? null : _logout,
        ),
        IconButton(
          key: const Key('signup_photo_name_delete'),
          tooltip: t.get('delete_my_account'),
          icon: const Icon(Icons.delete_forever_outlined),
          onPressed: _saving ? null : _openDeleteAccount,
        ),
      ],
    );

    if (_loading) {
      return PopScope(
        canPop: false,
        child: Scaffold(
          backgroundColor: _bg,
          appBar: appBar,
          body: const Center(child: CircularProgressIndicator()),
        ),
      );
    }

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: _bg,
        appBar: appBar,
        body: KeyboardDismissOnTap(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
            children: [
              Text(
                t.get('signup_photo_name_body'),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: _text,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 16),
              if (_err != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.red.shade200),
                  ),
                  child: Text(
                    _err!,
                    style: TextStyle(
                      color: Colors.red.shade900,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Center(
                child: ProfilePhotoPicker(
                  photoUrl: _photoUrl,
                  onPick: _saving || _picking ? null : _pickPhoto,
                  busy: _picking,
                  showError: _err == t.get('profile_photo_required') &&
                      _photoUrl.isEmpty,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                t.get('name'),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  color: _text,
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                key: const Key('signup_photo_name_field'),
                controller: _nameC,
                textCapitalization: RemdyKeyboardCaps.words,
                enabled: !_saving,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) {
                  if (!_saving && !_picking) unawaited(_save());
                },
                decoration: InputDecoration(
                  hintText: t.get('enter_full_name'),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: _border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: _border),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  key: const Key('signup_photo_name_continue'),
                  onPressed: _saving || _picking ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _navy,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  child: _saving
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          t.get('continue'),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
