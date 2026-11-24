import 'dart:async';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../services/nearby_visibility.dart';
import '../services/dm_block.dart';
import '../services/user_interests.dart';
import '../services/profile_about.dart';
import '../services/profile_completion.dart';
import '../services/profile_photo.dart';
import '../services/push_after_age.dart';
import '../widgets/profile_photo_picker.dart';
import '../widgets/interest_chips.dart';
import '../data/countries_data.dart';
import '../data/country_names_l10n.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../l10n/app_texts.dart';
import '../widgets/keyboard_dismiss.dart';
import '../widgets/remdy_keyboard_caps.dart';
import '../utils/user_search_normalize.dart';
import '../services/user_search_service.dart';
import '../services/profile_completed_at_policy.dart';
import '../services/remdy_launch_access.dart';
import '../services/people_country_view.dart' show HometownInfo;
import '../widget/city_search_dialog.dart';

import 'splash_page.dart';
import 'delete_account_page.dart';
import 'login_page.dart';

class EditProfilePage extends StatefulWidget {
  const EditProfilePage({super.key, this.blocking = false});

  /// Completar perfil obrigatório: sem voltar, com Sair e Excluir conta.
  final bool blocking;

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  final _formKey = GlobalKey<FormState>();

  static const Color _bg = Color(0xFFF6F7FB);
  static const Color _text = Color(0xFF111827);
  static const Color _muted = Color(0xFF6B7280);
  static const Color _border = Color(0xFFE5E7EB);

  static const LinearGradient _primaryGradient = LinearGradient(
    colors: [
      Color(0xFF313A5F),
      Color(0xFF264E9A),
    ],
  );

  final _nameC = TextEditingController();
  final _languagesC = TextEditingController();
  final _aboutC = TextEditingController();
  final _countrySearchC = TextEditingController();

  final _citySearchC = TextEditingController();

  String _normalizeText(String value) {
    return UserSearchNormalize.normalize(value);
  }

  String _stateName = '';
  String _cityName = '';
  String _displayLocation = '';
  double? _selectedLat;
  double? _selectedLng;

  bool _hideInCity = false;
  bool _dmBlocked = false;
  List<String> _interests = const [];
  String _photoUrl = '';
  bool _photoBusy = false;
  bool _photoMissing = false;

  // Cidade natal opcional ("Sou de...").
  String _hometownCity = '';
  String _hometownState = '';
  String _hometownCountryCode = '';
  String _hometownDisplay = '';
  double? _hometownLat;
  double? _hometownLng;

  bool _loading = true;
  bool _saving = false;
  String? _err;

  // ✅ país uma vez
  String _homeCountryCode = '';
  bool _countryLocked = false;
  static const String _googlePlacesApiKey =
      'AIzaSyCCu5KXXT2tSqL4kqwjDX6ySv49lqyCLs0';

  String? get _myUid => FirebaseAuth.instance.currentUser?.uid;

  final List<CountryData> _countries = countriesData;

  @override
  void initState() {
    super.initState();
    _load();
    // b60: Completar perfil obrigatório só aparece depois da idade 18+.
    // Garante o token para quem já estava travado aqui (lembrete de cadastro).
    if (widget.blocking) unawaited(PushAfterAge.ensureForCurrentUser());
  }

  DocumentReference<Map<String, dynamic>> _userDoc(String uid) =>
      FirebaseFirestore.instance.collection('users').doc(uid);

  DocumentReference<Map<String, dynamic>> _publicDoc(String uid) =>
      FirebaseFirestore.instance.collection('publicUsers').doc(uid);

  final List<CountryData> countries = countriesData;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _err = null;
    });

    try {
      final uid = _myUid;

      if (uid == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(builder: (_) => const LoginPage()),
            (_) => false,
          );
        });
        return;
      }

      final snap = await _userDoc(uid).get();
      final data = snap.data() ?? {};

      _nameC.text = (data['name'] ?? '').toString();

      // ✅ substitui nativeLanguage/studying por languages
      final languages =
          (data['languages'] ?? data['nativeLanguage'] ?? '').toString();
      _languagesC.text = languages;

      _aboutC.text = (data['about'] ?? '').toString();

      _stateName = (data['stateName'] ?? '').toString().trim();
      _cityName = (data['cityName'] ?? '').toString().trim();
      _displayLocation = (data['displayLocation'] ?? '').toString().trim();
      _citySearchC.text =
          _displayLocation.isNotEmpty ? _displayLocation : _cityName;
      final savedLat = data['cityLat'] ?? data['lat'];
      final savedLng = data['cityLng'] ?? data['lng'];
      _selectedLat = savedLat is num
          ? savedLat.toDouble()
          : double.tryParse((savedLat ?? '').toString());
      _selectedLng = savedLng is num
          ? savedLng.toDouble()
          : double.tryParse((savedLng ?? '').toString());

      _hideInCity = NearbyVisibility.hideInCityFromData(data);
      _dmBlocked = DmBlock.isBlockedData(data);
      _interests = UserInterests.fromUserData(data);
      _photoUrl = ProfilePhoto.urlFromData(data);
      if (_photoUrl.isEmpty) {
        _photoUrl = ProfilePhoto.providerPhotoUrl(
            FirebaseAuth.instance.currentUser);
      }

      final hometown = HometownInfo.fromUserData(data);
      _hometownCity = hometown?.city ?? '';
      _hometownState = hometown?.subdivision ?? '';
      _hometownCountryCode = hometown?.countryCode ?? '';
      _hometownLat = hometown?.latitude;
      _hometownLng = hometown?.longitude;
      _hometownDisplay = (data['hometownDisplay'] ?? '').toString().trim();
      if (_hometownDisplay.isEmpty && _hometownCity.isNotEmpty) {
        _hometownDisplay = _hometownState.isEmpty
            ? _hometownCity
            : '$_hometownCity, $_hometownState';
      }

      _countryLocked = data['countryLocked'] == true;

      final savedHomeCountry =
          (data['homeCountryCode'] ?? '').toString().trim().toLowerCase();
      final savedCountryCode =
          (data['countryCode'] ?? '').toString().trim().toLowerCase();

// só reaproveita país salvo se já estiver travado
      if (_countryLocked) {
        _homeCountryCode =
            savedHomeCountry.isNotEmpty ? savedHomeCountry : savedCountryCode;
      } else {
        _homeCountryCode = '';
      }
    } catch (e) {
      _err = '${AppTexts.current.get('load_profile_error')}: $e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _flagEmoji(String code) {
    final upper = code.toUpperCase();
    if (upper.length != 2) return '🏳️';
    final first = upper.codeUnitAt(0) - 0x41 + 0x1F1E6;
    final second = upper.codeUnitAt(1) - 0x41 + 0x1F1E6;
    return String.fromCharCodes([first, second]);
  }

  String _countryNameFromCode(String code) {
    for (final c in _countries) {
      if (c.code == code.toLowerCase()) return c.name;
    }
    return AppTexts.current.get('select');
  }

  /// Nome do país no idioma do app (só exibição; o perfil grava o nome pt).
  String _displayCountryName(CountryData c) {
    final loc = AppTexts.current.locale;
    final lang = loc.languageCode.toLowerCase();
    final code = lang == 'pt'
        ? ((loc.countryCode ?? '').toUpperCase() == 'PT' ? 'pt-PT' : 'pt-BR')
        : lang;
    return localizedCountryName(c.code, c.name, code);
  }

  String _displayCountryNameFromCode(String code) {
    for (final c in _countries) {
      if (c.code == code.toLowerCase()) return _displayCountryName(c);
    }
    return AppTexts.current.get('select');
  }

  Future<void> _openCountrySheet() async {
    final t = AppTexts.current;
    if (_countryLocked) return;

    final picked = await showModalBottomSheet<CountryData>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final query = _normalizeText(_countrySearchC.text);

            final filteredCountries = _countries.where((c) {
              if (!RemdyLaunchAccess.isSignupCountryOffered(c.code)) {
                return false;
              }
              final name = _normalizeText(c.name);
              final shown = _normalizeText(_displayCountryName(c));
              final code = _normalizeText(c.code);

              return query.isEmpty ||
                  name.contains(query) ||
                  shown.contains(query) ||
                  name.startsWith(query) ||
                  code == query ||
                  code.contains(query);
            }).toList();

            return SafeArea(
              child: Container(
                height: MediaQuery.of(context).size.height * 0.78,
                margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.18),
                      blurRadius: 22,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 5,
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE5E7EB),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFE5E7EB)),
                          ),
                          child: const Icon(Icons.flag_rounded,
                              color: Color(0xFF313A5F)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            AppTexts.current.get('choose_country'),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF111827),
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close_rounded),
                          splashRadius: 18,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _countrySearchC,
                      textCapitalization: RemdyKeyboardCaps.none,
                      onChanged: (_) => setModalState(() {}),
                      decoration: InputDecoration(
                        hintText: t.get('search_country'),
                        prefixIcon: const Icon(Icons.search),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: filteredCountries.isEmpty
                          ? Center(
                              child: Text(
                                AppTexts.current.get('no_country_found'),
                                style: TextStyle(
                                  color: Color(0xFF6B7280),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            )
                          : ListView.builder(
                              itemCount: filteredCountries.length,
                              itemBuilder: (context, i) {
                                final c = filteredCountries[i];
                                final isSelected = c.code == _homeCountryCode;

                                return ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 2,
                                  ),
                                  title: Text(
                                    _displayCountryName(c),
                                    style: TextStyle(
                                      fontWeight: isSelected
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                      color: isSelected
                                          ? const Color(0xFF264E9A)
                                          : const Color(0xFF111827),
                                    ),
                                  ),
                                  trailing: isSelected
                                      ? const Icon(
                                          Icons.check_circle,
                                          color: Color(0xFF264E9A),
                                        )
                                      : null,
                                  onTap: () => Navigator.pop(context, c),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (picked == null) return;

    setState(() {
      _homeCountryCode = picked.code;

      _cityName = '';
      _stateName = '';
      _displayLocation = '';
      _selectedLat = null;
      _selectedLng = null;

      _citySearchC.clear();
    });
  }


  List<Widget> _blockingActions(AppTexts t) {
    return [
      IconButton(
        key: const Key('edit_profile_logout'),
        tooltip: t.get('logout'),
        icon: const Icon(Icons.logout),
        onPressed: () => FirebaseAuth.instance.signOut(),
      ),
      IconButton(
        key: const Key('edit_profile_delete'),
        tooltip: t.get('delete_my_account'),
        icon: const Icon(Icons.delete_forever_outlined),
        onPressed: () {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const DeleteAccountPage()),
          );
        },
      ),
    ];
  }

  PreferredSizeWidget _appBar(AppTexts t) {
    return AppBar(
      backgroundColor: Colors.white,
      foregroundColor: _text,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      automaticallyImplyLeading: !widget.blocking,
      title: Text(
        t.get('complete_profile'),
        style: TextStyle(
          color: _text,
          fontWeight: FontWeight.w900,
        ),
      ),
      actions: widget.blocking ? _blockingActions(t) : null,
    );
  }

  Widget _maybeBlockPop(Widget child) {
    if (!widget.blocking) return child;
    return PopScope(canPop: false, child: child);
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _saving = true;
      _err = null;
    });

    try {
      final uid = _myUid;
      if (uid == null) {
        setState(
            () => _err = AppTexts.current.get('login_required_save_profile.'));
        return;
      }

      final name = _nameC.text.trim();
      final languages = _languagesC.text.trim();
      final about = ProfileAbout.clamp(_aboutC.text);

      final authUser = FirebaseAuth.instance.currentUser;
      final email = authUser?.email ?? '';
      // Foto, bio e pelo menos um interesse são obrigatórios.
      final photoUrl = _photoUrl.trim();
      final missing = ProfileCompletion.validateForSave(
        photoUrl: photoUrl,
        about: about,
        interests: _interests,
      );
      if (missing != null) {
        setState(() {
          _photoMissing = missing == 'profile_photo_required';
          _err = AppTexts.current.get(missing);
        });
        return;
      }

      final now = FieldValue.serverTimestamp();

      final userSnap = await _userDoc(uid).get();
      final userData = userSnap.data() ?? {};
      final hasUserCreatedAt =
          userData.containsKey('createdAt') && userData['createdAt'] != null;

      final pubSnap = await _publicDoc(uid).get();
      final pubData = pubSnap.data() ?? {};
      final hasPubCreatedAt =
          pubData.containsKey('createdAt') && pubData['createdAt'] != null;

      final existingLocked = userData['countryLocked'] == true;
      final existingHome =
          (userData['homeCountryCode'] ?? '').toString().trim().toLowerCase();

      String finalHomeCode = existingHome;
      bool finalLocked = existingLocked;

      if (!existingLocked || existingHome.isEmpty) {
        if (!RemdyLaunchAccess.acceptsHomeCountry(
          code: _homeCountryCode,
          alreadyLocked: false,
          lockedCode: existingHome,
        )) {
          setState(() => _err = AppTexts.current.get('select_country'));
          return;
        }
        finalHomeCode =
            RemdyLaunchAccess.normalizeCountryCode(_homeCountryCode);
        finalLocked = true;
      } else if (!RemdyLaunchAccess.acceptsHomeCountry(
        code: finalHomeCode,
        alreadyLocked: true,
        lockedCode: existingHome,
      )) {
        setState(() => _err = AppTexts.current.get('select_country'));
        return;
      }
      if (_cityName.trim().isEmpty ||
          _stateName.trim().isEmpty ||
          _displayLocation.trim().isEmpty ||
          _selectedLat == null ||
          _selectedLng == null) {
        setState(() => _err = AppTexts.current.get('select_city_from_list'));
        return;
      }

      final countryName = _countryNameFromCode(finalHomeCode);

      final userPayload = <String, dynamic>{
        'uid': uid,
        'name': name,
        'languages': languages,
        'about': about,
        'country': countryName,
        'homeCountryCode': finalHomeCode,
        'countryCode': finalHomeCode,
        'stateName': _stateName,
        'cityName': _cityName,
        'displayLocation': _displayLocation,
        'lat': _selectedLat,
        'lng': _selectedLng,
        // Coordenadas públicas/canônicas do centro da cidade selecionada.
        // Não representam GPS atual nem endereço residencial.
        'cityLat': _selectedLat,
        'cityLng': _selectedLng,
        ...NearbyVisibility.payloadForHide(_hideInCity),
        UserInterests.field: UserInterests.sanitize(_interests),
        ..._hometownPayload(),
        'countryLocked': finalLocked,
        'profileComplete': true,
        'updatedAt': now,
      };
      ProfileCompletedAtPolicy.applyFirstCompletionTimestamp(
        payload: userPayload,
        existingUserData: userData,
        serverTimestamp: now,
      );
      // Sincroniza avatar em `users` (cards da região leem daqui).
      if (photoUrl.trim().isNotEmpty) {
        userPayload['photoUrl'] = photoUrl.trim();
        userPayload['profilePhotoUrl'] = photoUrl.trim();
      }

      // compatibilidade com partes antigas do app
      userPayload['nativeLanguage'] = languages;

      if (!hasUserCreatedAt) {
        userPayload['createdAt'] = now;
      }

      await _userDoc(uid).set(userPayload, SetOptions(merge: true));

      final publicPayload = <String, dynamic>{
        'uid': uid,
        'name': name,
        'country': countryName,
        'countryCode': finalHomeCode,
        'city': _cityName,
        'state': _stateName,
        'lat': _selectedLat,
        'lng': _selectedLng,
        'location': _displayLocation,
        ...NearbyVisibility.payloadForHide(_hideInCity),
        UserInterests.field: UserInterests.sanitize(_interests),
        'about': about,
        'languages': languages,
        'nativeLanguage': languages,
        // Modo "Só explorar": não se anuncia online.
        if (userData['exploreOnly'] != true) 'isOnline': true,
        'lastSeenAt': now,
        'email': email,
        'photoUrl': photoUrl,
        'profileComplete': true,
        // Remove campos públicos legados; a data canônica existe apenas em users.
        'age': FieldValue.delete(),
        'dateOfBirth': FieldValue.delete(),
        'updatedAt': now,
        ...PublicUserSearchFields.build(
          name: name,
          city: _cityName,
          region: _stateName,
          country: countryName,
          countryCode: finalHomeCode,
        ),
      };

      if (!hasPubCreatedAt) {
        publicPayload['createdAt'] = now;
      }

      await _publicDoc(uid).set(publicPayload, SetOptions(merge: true));

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppTexts.current.get('profile_saved'))));

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const SplashPage()),
        (_) => false,
      );
    } catch (e) {
      setState(() => _err = '${AppTexts.current.get('save_error')}: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _nameC.dispose();
    _languagesC.dispose();
    _aboutC.dispose();
    _countrySearchC.dispose();
    _citySearchC.dispose();
    super.dispose();
  }

  InputDecoration _deco(String label, {String? hint, String? helper}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: helper,
      helperStyle: const TextStyle(
        color: _muted,
        fontWeight: FontWeight.w600,
      ),
      labelStyle: const TextStyle(
        color: _muted,
        fontWeight: FontWeight.w700,
      ),
      filled: true,
      fillColor: const Color(0xFFF9FAFB),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFF264E9A), width: 1.4),
      ),
    );
  }

  Widget _countryField() {
    final t = AppTexts.current;
    final countryName = _displayCountryNameFromCode(_homeCountryCode);
    final flag =
        _homeCountryCode.isEmpty ? '🏳️' : _flagEmoji(_homeCountryCode);

    return InkWell(
      onTap: _countryLocked ? null : _openCountrySheet,
      borderRadius: BorderRadius.circular(6),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: t.get('country'),
          helperText: _countryLocked
              ? AppTexts.current.get('country_locked')
              : AppTexts.current.get('country_set_once'),
          border: const OutlineInputBorder(),
        ),
        child: Row(
          children: [
            Text(flag, style: const TextStyle(fontSize: 18)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                countryName,
                style: const TextStyle(
                  fontSize: 16,
                  color: Color(0xFF111827),
                ),
              ),
            ),
            Icon(
              _countryLocked
                  ? Icons.lock_outline
                  : Icons.keyboard_arrow_down_rounded,
              color: const Color(0xFF6B7280),
            ),
          ],
        ),
      ),
    );
  }

  /// Campos da cidade natal; vazio apaga (FieldValue.delete) no merge.
  Map<String, dynamic> _hometownPayload() {
    if (_hometownCity.trim().isEmpty || _hometownCountryCode.isEmpty) {
      return {
        'hometownCity': FieldValue.delete(),
        'hometownState': FieldValue.delete(),
        'hometownCountryCode': FieldValue.delete(),
        'hometownKey': FieldValue.delete(),
        'hometownDisplay': FieldValue.delete(),
        'hometownLat': FieldValue.delete(),
        'hometownLng': FieldValue.delete(),
      };
    }
    return {
      'hometownCity': _hometownCity.trim(),
      'hometownState': _hometownState.trim(),
      'hometownCountryCode': _hometownCountryCode,
      'hometownKey': HometownInfo.keyFor(
          _hometownCity, _hometownState, _hometownCountryCode),
      'hometownDisplay': _hometownDisplay,
      'hometownLat': _hometownLat ?? FieldValue.delete(),
      'hometownLng': _hometownLng ?? FieldValue.delete(),
    };
  }

  Future<void> _pickHometown() async {
    final t = AppTexts.current;
    final offered = _countries
        .where((c) => RemdyLaunchAccess.isSignupCountryOffered(c.code))
        .toList();
    var country = _hometownCountryCode.isNotEmpty
        ? _hometownCountryCode
        : (_homeCountryCode.isNotEmpty ? _homeCountryCode : 'br');
    if (offered.length > 1) {
      final picked = await showModalBottomSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: Text(t.get('hometown_choose_country'),
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
              ...offered.map((c) => ListTile(
                    leading: Text(_flagEmoji(c.code),
                        style: const TextStyle(fontSize: 20)),
                    title: Text(_displayCountryName(c)),
                    trailing: c.code == country
                        ? const Icon(Icons.check_circle,
                            color: Color(0xFF264E9A))
                        : null,
                    onTap: () => Navigator.pop(ctx, c.code),
                  )),
            ],
          ),
        ),
      );
      if (picked == null || !mounted) return;
      country = picked;
    }
    if (!mounted) return;
    final result = await CitySearchDialog.open(
      context: context,
      countryCode: country,
      googleApiKey: _googlePlacesApiKey,
    );
    if (result == null || !mounted) return;
    setState(() {
      _hometownCity = result.cityName;
      _hometownState = result.stateName;
      _hometownCountryCode = country;
      _hometownDisplay = result.displayLocation;
      _hometownLat = result.lat;
      _hometownLng = result.lng;
    });
  }

  Widget _hometownField() {
    final t = AppTexts.current;
    final has = _hometownCity.isNotEmpty;
    return InkWell(
      key: const ValueKey('edit-profile-hometown'),
      onTap: _pickHometown,
      borderRadius: BorderRadius.circular(6),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: t.get('hometown_label'),
          helperText: t.get('hometown_helper'),
          border: const OutlineInputBorder(),
          suffixIcon: has
              ? IconButton(
                  tooltip: t.get('hometown_clear'),
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => setState(() {
                    _hometownCity = '';
                    _hometownState = '';
                    _hometownCountryCode = '';
                    _hometownDisplay = '';
                    _hometownLat = null;
                    _hometownLng = null;
                  }),
                )
              : const Icon(Icons.home_outlined),
        ),
        child: Text(
          has
              ? '${_flagEmoji(_hometownCountryCode)} $_hometownDisplay'
              : t.get('hometown_hint'),
          style: TextStyle(
            fontSize: 16,
            color: has ? const Color(0xFF111827) : const Color(0xFF9CA3AF),
          ),
        ),
      ),
    );
  }

  Future<void> _pickPhoto() async {
    final uid = _myUid;
    if (uid == null || _photoBusy) return;
    setState(() => _photoBusy = true);
    try {
      final url = await ProfilePhoto.pickAndUpload(uid);
      if (url != null && mounted) {
        setState(() {
          _photoUrl = url;
          _photoMissing = false;
          if (_err == AppTexts.current.get('profile_photo_required')) {
            _err = null;
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _err = '${AppTexts.current.get('save_error')}: $e');
      }
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Widget _nearbyField() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFFD1D5DB)),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            // "Não aparecer na minha cidade" = hideInCity (ausente = visível).
            value: _hideInCity,
            onChanged: (value) {
              setState(() {
                _hideInCity = value;
              });
            },
            title: Text(
              AppTexts.current.get('menu_hide_in_city'),
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: Color(0xFF111827),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(bottom: 6),
            child: Text(
              AppTexts.current.get('hide_in_city_info'),
              style: TextStyle(
                fontSize: 12,
                color: Color(0xFF6B7280),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dmBlockedField() {
    if (!_dmBlocked) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFFD1D5DB)),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        children: [
          const Icon(Icons.lock_outline_rounded, color: Color(0xFF313A5F)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              AppTexts.current.get('dm_blocked_meet_hint'),
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: Color(0xFF111827),
              ),
            ),
          ),
          TextButton(
            key: const Key('dm_blocked_unlock'),
            onPressed: _saving ? null : _unlockDms,
            child: Text(
              AppTexts.current.get('dm_blocked_unlock'),
              style: const TextStyle(
                color: Color(0xFF313A5F),
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _unlockDms() async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return;
    final ok = await DmBlock.unlockAndNotify(context);
    if (!mounted) return;
    if (ok) setState(() => _dmBlocked = false);
  }


  Widget _cityField() {
    final t = AppTexts.current;

    return TextFormField(
      controller: _citySearchC,
      readOnly: true,
      textCapitalization: RemdyKeyboardCaps.none,
      decoration: _deco(
        t.get('city'),
        hint: t.get('city_example'),
      ),
      onTap: () async {
        final result = await _openCitySearch();

        if (result != null) {
          setState(() {
            _cityName = result.cityName;
            _stateName = result.stateName;
            _displayLocation = result.display;
            _selectedLat = result.lat;
            _selectedLng = result.lng;

            _citySearchC.text = result.display;
          });
        }
      },
      validator: (v) {
        if ((v ?? '').trim().isEmpty)
          return AppTexts.current.get('select_city');
        return null;
      },
    );
  }

  Future<List<_CitySuggestion>> _searchCities(String input) async {
    final query = input.trim();
    final q = query.trim();

    if (q.length < 2) {
      return [];
    }

    if (_homeCountryCode.isEmpty) return [];

    final url = Uri.parse(
      'https://maps.googleapis.com/maps/api/place/autocomplete/json'
      '?input=${Uri.encodeComponent(q)}'
      '&components=country:${_homeCountryCode.toUpperCase()}'
      '&language=pt-BR'
      '&key=$_googlePlacesApiKey',
    );

    final res = await http.get(url);

    if (res.statusCode != 200) return [];

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final predictions = (data['predictions'] as List<dynamic>? ?? []);

    return predictions.map((p) {
      final description = (p['description'] ?? '').toString();
      final parts = description.split(',').map((e) => e.trim()).toList();

      final cityName = parts.isNotEmpty ? parts[0] : '';
      final stateName = parts.length >= 2 ? parts[1] : '';
      final placeId = (p['place_id'] ?? '').toString();

      return _CitySuggestion(
        cityName: cityName,
        stateName: stateName,
        display: description,
        placeId: placeId,
      );
    }).where((e) {
      return e.cityName.isNotEmpty;
    }).toList();
  }

  Future<_CitySuggestion> _loadCityDetails(_CitySuggestion item) async {
    if (item.placeId.isEmpty) return item;

    final url = Uri.parse(
      'https://maps.googleapis.com/maps/api/place/details/json'
      '?place_id=${Uri.encodeComponent(item.placeId)}'
      '&fields=geometry'
      '&key=$_googlePlacesApiKey',
    );

    final res = await http.get(url);
    print('DEBUG placeId: ${item.placeId}');
    print('DEBUG details status: ${res.statusCode}');
    print('DEBUG details body: ${res.body}');

    if (res.statusCode != 200) return item;

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final location = data['result']?['geometry']?['location'];

    final lat = (location?['lat'] as num?)?.toDouble();
    final lng = (location?['lng'] as num?)?.toDouble();

    return _CitySuggestion(
      cityName: item.cityName,
      stateName: item.stateName,
      display: item.display,
      placeId: item.placeId,
      lat: lat,
      lng: lng,
    );
  }

  Future<_CitySuggestion?> _openCitySearch() async {
    final t = AppTexts.current;
    if (_homeCountryCode.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppTexts.current.get('select_country_first'))),
      );
      return null;
    }

    final searchC = TextEditingController();
    List<_CitySuggestion> results = [];
    bool loading = false;

    return showModalBottomSheet<_CitySuggestion>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            Future<void> runSearch(String value) async {
              if (value.trim().length < 2) {
                setModalState(() {
                  results = [];
                  loading = false;
                });
                return;
              }

              setModalState(() => loading = true);

              final found = await _searchCities(value);

              setModalState(() {
                results = found;
                loading = false;
              });
            }

            return SafeArea(
              child: Container(
                height: MediaQuery.of(context).size.height * 0.78,
                margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.18),
                      blurRadius: 22,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 5,
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE5E7EB),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            AppTexts.current.get('choose_city'),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF111827),
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close_rounded),
                          splashRadius: 18,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: searchC,
                      textCapitalization: RemdyKeyboardCaps.none,
                      autofocus: true,
                      onChanged: (v) async {
                        await runSearch(v);
                      },
                      decoration: InputDecoration(
                        hintText: t.get('search_city'),
                        prefixIcon: const Icon(Icons.search),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: loading
                          ? const Center(child: CircularProgressIndicator())
                          : results.isEmpty
                              ? Center(
                                  child: Text(
                                    AppTexts.current.get('type_2_letters_city'),
                                    style: TextStyle(
                                      color: Color(0xFF6B7280),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                )
                              : ListView.builder(
                                  itemCount: results.length,
                                  itemBuilder: (context, i) {
                                    final item = results[i];

                                    return ListTile(
                                      title: Text(item.display),
                                      onTap: () async {
                                        print(
                                            'DEBUG CLICOU NA CIDADE: ${item.display}');

                                        final withDetails =
                                            await _loadCityDetails(item);

                                        print(
                                            'DEBUG VOLTOU DETAILS LAT: ${withDetails.lat}');
                                        print(
                                            'DEBUG VOLTOU DETAILS LNG: ${withDetails.lng}');

                                        if (!context.mounted) return;
                                        Navigator.pop(context, withDetails);
                                      },
                                    );
                                  },
                                ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTexts.current;
    if (_myUid == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const LoginPage()),
          (_) => false,
        );
      });

      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_loading) {
      return _maybeBlockPop(Scaffold(
        backgroundColor: _bg,
        appBar: _appBar(t),
      ));
    }

    return _maybeBlockPop(Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: _bg,
      appBar: _appBar(t),
      body: KeyboardDismissOnTap(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(16),
          children: [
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
            Form(
              key: _formKey,
              child: Column(
                children: [
                  Center(
                    child: ProfilePhotoPicker(
                      photoUrl: _photoUrl,
                      busy: _photoBusy,
                      showError: _photoMissing,
                      onPick: _pickPhoto,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _countryField(),
                  const SizedBox(height: 12),
                  _cityField(),
                  const SizedBox(height: 12),
                  _hometownField(),
                  const SizedBox(height: 12),
                  _nearbyField(),
                  const SizedBox(height: 12),
                  _dmBlockedField(),
                  if (_dmBlocked) const SizedBox(height: 12),
                  InterestChips(
                    selected: _interests,
                    onChanged: (v) => setState(() => _interests = v),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _nameC,
                    textCapitalization: RemdyKeyboardCaps.words,
                    decoration: _deco(t.get('full_name')),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty)
                        return t.get('enter_full_name');
                      if (v.trim().length < 2) return t.get('name_too_short');
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _languagesC,
                    textCapitalization: RemdyKeyboardCaps.words,
                    decoration: _deco(t.get('languages_you_speak')),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _aboutC,
                    textCapitalization: RemdyKeyboardCaps.sentences,
                    maxLines: 4,
                    maxLength: ProfileAbout.maxLength,
                    decoration: _deco(
                      t.get('about_you'),
                      hint: t.get('about_you_hint'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        gradient: _primaryGradient,
                      ),
                      child: ElevatedButton.icon(
                        onPressed: _saving ? null : _save,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.save, color: Colors.white),
                        label: Text(
                          _saving ? t.get('saving') : t.get('save'),
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ));
  }
}

class _CitySuggestion {
  final String cityName;
  final String stateName;
  final String display;
  final String placeId;
  final double? lat;
  final double? lng;

  _CitySuggestion({
    required this.cityName,
    required this.stateName,
    required this.display,
    required this.placeId,
    this.lat,
    this.lng,
  });
}
