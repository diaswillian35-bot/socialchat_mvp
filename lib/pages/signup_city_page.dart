import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../data/countries_data.dart';
import '../data/country_names_l10n.dart';
import '../l10n/app_texts.dart';
import '../services/device_location_service.dart';
import '../services/push_after_age.dart';
import '../services/remdy_launch_access.dart';
import '../services/user_search_service.dart';
import '../utils/user_search_normalize.dart';
import '../widget/city_search_dialog.dart';
import '../widgets/keyboard_dismiss.dart';
import '../widgets/remdy_keyboard_caps.dart';
import 'delete_account_page.dart';
import 'splash_page.dart';

/// Cadastro curto: país (BR/CA) + cidade. Não marca profileComplete.
class SignupCityPage extends StatefulWidget {
  const SignupCityPage({
    super.key,
    this.initialData,
    this.uid,
    this.onSave,
    this.onLogout,
    this.useLocation,
    this.openCitySearch,
  });

  /// Nos testes, evita Firestore.
  final Map<String, dynamic>? initialData;
  final String? uid;
  final Future<void> Function(String uid, Map<String, dynamic> payload)? onSave;
  final Future<void> Function()? onLogout;
  final Future<DeviceLocationFix?> Function()? useLocation;
  final Future<CitySearchResult?> Function(String countryCode)? openCitySearch;

  @override
  State<SignupCityPage> createState() => _SignupCityPageState();
}

class _SignupCityPageState extends State<SignupCityPage> {
  static const Color _bg = Color(0xFFF6F7FB);
  static const Color _text = Color(0xFF111827);
  static const Color _muted = Color(0xFF6B7280);
  static const Color _border = Color(0xFFE5E7EB);
  static const Color _navy = Color(0xFF313A5F);
  static const Color _accent = Color(0xFF264E9A);

  final _countrySearchC = TextEditingController();
  final List<CountryData> _countries = countriesData;

  bool _loading = true;
  bool _saving = false;
  bool _locating = false;
  String? _err;
  String _uid = '';

  String _homeCountryCode = '';
  bool _countryLocked = false;
  String _cityName = '';
  String _stateName = '';
  String _displayLocation = '';
  double? _selectedLat;
  double? _selectedLng;

  @override
  void initState() {
    super.initState();
    // Testes injetam initialData/onSave e não têm Firebase.
    if (widget.onSave == null && widget.initialData == null) {
      unawaited(PushAfterAge.ensureForCurrentUser());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _countrySearchC.dispose();
    super.dispose();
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
    return '';
  }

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

  String _normalizeText(String value) => UserSearchNormalize.normalize(value);

  Future<void> _load() async {
    final injected = widget.initialData;
    final uid = widget.uid ?? FirebaseAuth.instance.currentUser?.uid ?? '';
    Map<String, dynamic> data;
    if (injected != null) {
      data = Map<String, dynamic>.from(injected);
    } else if (uid.isEmpty) {
      data = const {};
    } else {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .get();
      data = snap.data() ?? {};
    }

    final existingHome = (data['homeCountryCode'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final locked = data['countryLocked'] == true && existingHome.isNotEmpty;

    if (!mounted) return;
    setState(() {
      _uid = uid;
      _homeCountryCode = existingHome;
      _countryLocked = locked;
      _cityName = (data['cityName'] ?? '').toString().trim();
      _stateName = (data['stateName'] ?? '').toString().trim();
      _displayLocation = (data['displayLocation'] ?? '').toString().trim();
      if (_displayLocation.isEmpty) _displayLocation = _cityName;
      final savedLat = data['cityLat'] ?? data['lat'];
      final savedLng = data['cityLng'] ?? data['lng'];
      _selectedLat = savedLat is num ? savedLat.toDouble() : null;
      _selectedLng = savedLng is num ? savedLng.toDouble() : null;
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
                        Expanded(
                          child: Text(
                            AppTexts.current.get('choose_country'),
                            style: const TextStyle(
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
                                style: const TextStyle(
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
                                  title: Text(
                                    _displayCountryName(c),
                                    style: TextStyle(
                                      fontWeight: isSelected
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                      color: isSelected
                                          ? _accent
                                          : const Color(0xFF111827),
                                    ),
                                  ),
                                  trailing: isSelected
                                      ? const Icon(
                                          Icons.check_circle,
                                          color: _accent,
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

    _countrySearchC.clear();
    if (picked == null) return;
    setState(() {
      _homeCountryCode = picked.code;
      _cityName = '';
      _stateName = '';
      _displayLocation = '';
      _selectedLat = null;
      _selectedLng = null;
      _err = null;
    });
  }

  Future<void> _pickCity() async {
    final t = AppTexts.current;
    if (_homeCountryCode.isEmpty) {
      setState(() => _err = t.get('select_country_first'));
      return;
    }
    final result = widget.openCitySearch != null
        ? await widget.openCitySearch!(_homeCountryCode)
        : await CitySearchDialog.openDefault(
            context: context,
            countryCode: _homeCountryCode,
          );
    if (result == null || !mounted) return;
    if (result.lat == null || result.lng == null) {
      setState(() => _err = t.get('select_city_from_list'));
      return;
    }
    setState(() {
      _cityName = result.cityName;
      _stateName = result.stateName;
      _displayLocation = result.displayLocation;
      _selectedLat = result.lat;
      _selectedLng = result.lng;
      _err = null;
    });
  }

  Future<void> _useMyLocation() async {
    final t = AppTexts.current;
    if (_locating || _saving) return;
    setState(() {
      _locating = true;
      _err = null;
    });
    try {
      DeviceLocationFix? fix;
      if (widget.useLocation != null) {
        fix = await widget.useLocation!();
      } else {
        final access = await DeviceLocationService.instance.requestAccess();
        if (access != DeviceLocationAccess.granted) return;
        fix = await DeviceLocationService.instance.currentFix();
      }
      if (!mounted) return;
      if (fix == null) return;

      final gpsCountry = RemdyLaunchAccess.normalizeCountryCode(
        fix.countryCode,
      );
      if (!RemdyLaunchAccess.isSignupCountryOffered(gpsCountry)) {
        setState(() => _err = t.get('signup_country_not_open'));
        return;
      }
      if (_countryLocked &&
          _homeCountryCode.isNotEmpty &&
          _homeCountryCode != gpsCountry) {
        setState(() => _err = t.get('signup_country_not_open'));
        return;
      }
      if (!_countryLocked) {
        _homeCountryCode = gpsCountry;
      }

      CitySearchResult? resolved;
      if (fix.cityName.trim().length >= 2) {
        if (widget.openCitySearch != null) {
          resolved = await widget.openCitySearch!(_homeCountryCode);
        } else {
          resolved = await CitySearchDialog.resolveNamedCity(
            countryCode: _homeCountryCode,
            cityName: fix.cityName,
          );
        }
      }
      if (!mounted) return;
      if (resolved != null && resolved.lat != null && resolved.lng != null) {
        setState(() {
          _cityName = resolved!.cityName;
          _stateName = resolved.stateName;
          _displayLocation = resolved.displayLocation;
          _selectedLat = resolved.lat;
          _selectedLng = resolved.lng;
          _err = null;
        });
        return;
      }
      await _pickCity();
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Map<String, dynamic> _userPayload({
    required String finalHomeCode,
    required String countryName,
    required FieldValue now,
  }) {
    return {
      'homeCountryCode': finalHomeCode,
      'countryCode': finalHomeCode,
      'country': countryName,
      'countryLocked': true,
      'stateName': _stateName,
      'cityName': _cityName,
      'displayLocation': _displayLocation,
      'lat': _selectedLat,
      'lng': _selectedLng,
      // Centro da cidade escolhida na lista do Places, nunca o GPS.
      'cityLat': _selectedLat,
      'cityLng': _selectedLng,
      'updatedAt': now,
    };
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final t = AppTexts.current;
    if (!RemdyLaunchAccess.acceptsHomeCountry(
      code: _homeCountryCode,
      alreadyLocked: _countryLocked,
      lockedCode: _homeCountryCode,
    )) {
      setState(() => _err = t.get('select_country'));
      return;
    }
    if (_cityName.trim().isEmpty ||
        _displayLocation.trim().isEmpty ||
        _selectedLat == null ||
        _selectedLng == null) {
      setState(() => _err = t.get('select_city_from_list'));
      return;
    }

    setState(() {
      _saving = true;
      _err = null;
    });

    final finalHomeCode = RemdyLaunchAccess.normalizeCountryCode(
      _homeCountryCode,
    );
    final countryName = _countryNameFromCode(finalHomeCode);
    final now = FieldValue.serverTimestamp();
    final payload = _userPayload(
      finalHomeCode: finalHomeCode,
      countryName: countryName,
      now: now,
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
      final existing = (await userRef.get()).data() ?? {};
      final name = (existing['name'] ?? '').toString();
      final publicPayload = <String, dynamic>{
        'uid': _uid,
        'country': countryName,
        'countryCode': finalHomeCode,
        'city': _cityName,
        'state': _stateName,
        'lat': _selectedLat,
        'lng': _selectedLng,
        'location': _displayLocation,
        'updatedAt': now,
        if (name.trim().isNotEmpty) 'name': name.trim(),
        ...PublicUserSearchFields.build(
          name: name,
          city: _cityName,
          region: _stateName,
          country: countryName,
          countryCode: finalHomeCode,
        ),
      };
      final batch = fs.batch();
      batch.set(userRef, payload, SetOptions(merge: true));
      batch.set(publicRef, publicPayload, SetOptions(merge: true));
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

  Widget _countryField() {
    final t = AppTexts.current;
    final countryName = _homeCountryCode.isEmpty
        ? t.get('select_country')
        : _displayCountryNameFromCode(_homeCountryCode);
    final flag = _homeCountryCode.isEmpty
        ? '🏳️'
        : _flagEmoji(_homeCountryCode);
    return InkWell(
      key: const Key('signup_city_country'),
      onTap: _countryLocked || _saving ? null : _openCountrySheet,
      borderRadius: BorderRadius.circular(14),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: t.get('country'),
          helperText: _countryLocked
              ? t.get('country_locked')
              : t.get('country_set_once'),
          filled: true,
          fillColor: const Color(0xFFF9FAFB),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: _border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: _border),
          ),
        ),
        child: Row(
          children: [
            Text(flag, style: const TextStyle(fontSize: 18)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                countryName,
                style: const TextStyle(fontSize: 16, color: _text),
              ),
            ),
            Icon(
              _countryLocked
                  ? Icons.lock_outline
                  : Icons.keyboard_arrow_down_rounded,
              color: _muted,
            ),
          ],
        ),
      ),
    );
  }

  Widget _cityField() {
    final t = AppTexts.current;
    return InkWell(
      key: const Key('signup_city_city'),
      onTap: _saving ? null : _pickCity,
      borderRadius: BorderRadius.circular(14),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: t.get('city'),
          filled: true,
          fillColor: const Color(0xFFF9FAFB),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: _accent, width: 1.4),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: _accent, width: 1.4),
          ),
        ),
        child: Text(
          _displayLocation.isEmpty ? t.get('city_example') : _displayLocation,
          style: TextStyle(
            fontSize: 16,
            color: _displayLocation.isEmpty ? const Color(0xFF9CA3AF) : _text,
          ),
        ),
      ),
    );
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
        t.get('signup_city_title'),
        style: const TextStyle(color: _text, fontWeight: FontWeight.w900),
      ),
      actions: [
        IconButton(
          key: const Key('signup_city_logout'),
          tooltip: t.get('logout'),
          icon: const Icon(Icons.logout),
          onPressed: _saving ? null : _logout,
        ),
        IconButton(
          key: const Key('signup_city_delete'),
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
                t.get('signup_city_body'),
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
              _countryField(),
              const SizedBox(height: 14),
              _cityField(),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton.icon(
                  key: const Key('signup_city_gps'),
                  onPressed: _saving || _locating ? null : _useMyLocation,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _navy,
                    side: const BorderSide(color: _navy),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: _locating
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.location_on),
                  label: Text(
                    t.get('groups_location_prompt_allow'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  key: const Key('signup_city_continue'),
                  onPressed: _saving || _locating ? null : _save,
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
