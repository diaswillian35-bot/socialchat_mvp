import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../widgets/remdy_keyboard_caps.dart';
import '../l10n/app_texts.dart';

class CitySearchResult {
  final String cityName;
  final String stateName;
  final String displayLocation;
  final String placeId;
  final double? lat;
  final double? lng;

  CitySearchResult({
    required this.cityName,
    required this.stateName,
    required this.displayLocation,
    required this.placeId,
    this.lat,
    this.lng,
  });
}

class CitySearchDialog {
  static const String _defaultGoogleKey =
      'AIzaSyCCu5KXXT2tSqL4kqwjDX6ySv49lqyCLs0';

  /// Mesma busca de cidade do perfil, com a chave já configurada no app.
  static Future<CitySearchResult?> openDefault({
    required BuildContext context,
    required String countryCode,
  }) {
    return open(
      context: context,
      countryCode: countryCode,
      googleApiKey: _defaultGoogleKey,
    );
  }

  static Future<CitySearchResult?> open({
    required BuildContext context,
    required String countryCode,
    required String googleApiKey,
  }) async {
    final searchC = TextEditingController();
    List<CitySearchResult> results = [];
    bool loading = false;

    Future<List<CitySearchResult>> searchCities(String input) async {
      final q = input.trim();
      if (q.length < 2) return [];
      if (countryCode.trim().isEmpty) return [];

      final url = Uri.parse(
        'https://maps.googleapis.com/maps/api/place/autocomplete/json'
        '?input=${Uri.encodeComponent(q)}'
        '&components=country:${countryCode.toUpperCase()}'
        '&types=(cities)'
        '&language=pt-BR'
        '&key=$googleApiKey',
      );

      final res = await http.get(url);
      if (res.statusCode != 200) return [];

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final predictions = (data['predictions'] as List<dynamic>? ?? []);

      return predictions
          .map((p) {
            final description = (p['description'] ?? '').toString();
            final placeId = (p['place_id'] ?? '').toString();

            final parts = description.split(',').map((e) => e.trim()).toList();

            final cityName = parts.isNotEmpty ? parts[0] : '';
            final stateName = parts.length >= 2 ? parts[1] : '';

            return CitySearchResult(
              cityName: cityName,
              stateName: stateName,
              displayLocation: description,
              placeId: placeId,
            );
          })
          .where((e) => e.cityName.isNotEmpty)
          .toList();
    }

    Future<CitySearchResult> loadDetails(CitySearchResult item) async {
      if (item.placeId.isEmpty) return item;

      final url = Uri.parse(
        'https://maps.googleapis.com/maps/api/place/details/json'
        '?place_id=${Uri.encodeComponent(item.placeId)}'
        '&fields=geometry'
        '&key=$googleApiKey',
      );

      final res = await http.get(url);
      if (res.statusCode != 200) return item;

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final location = data['result']?['geometry']?['location'];

      final lat = (location?['lat'] as num?)?.toDouble();
      final lng = (location?['lng'] as num?)?.toDouble();

      return CitySearchResult(
        cityName: item.cityName,
        stateName: item.stateName,
        displayLocation: item.displayLocation,
        placeId: item.placeId,
        lat: lat,
        lng: lng,
      );
    }

    return showModalBottomSheet<CitySearchResult>(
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

              final found = await searchCities(value);

              setModalState(() {
                results = found;
                loading = false;
              });
            }

            final t = AppTexts.current;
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
                      color: Colors.black.withOpacity(0.18),
                      blurRadius: 22,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Container(
                      width: 44,
                      height: 5,
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE5E7EB),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            t.get('choose_city'),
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
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: searchC,
                      textCapitalization: RemdyKeyboardCaps.none,
                      autofocus: true,
                      onChanged: runSearch,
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
                                    t.get('type_2_letters_city'),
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
                                      title: Text(item.displayLocation),
                                      onTap: () async {
                                        final full = await loadDetails(item);

                                        if (!context.mounted) return;
                                        Navigator.pop(context, full);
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

  /// Autocomplete + details: devolve o centro da cidade no Places, nunca GPS.
  static Future<CitySearchResult?> resolveNamedCity({
    required String countryCode,
    required String cityName,
    String? googleApiKey,
  }) async {
    final key = (googleApiKey ?? _defaultGoogleKey).trim();
    final country = countryCode.trim();
    final q = cityName.trim();
    if (key.isEmpty || country.isEmpty || q.length < 2) return null;

    final url = Uri.parse(
      'https://maps.googleapis.com/maps/api/place/autocomplete/json'
      '?input=${Uri.encodeComponent(q)}'
      '&components=country:${country.toUpperCase()}'
      '&types=(cities)'
      '&language=pt-BR'
      '&key=$key',
    );
    final res = await http.get(url);
    if (res.statusCode != 200) return null;
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final predictions = (data['predictions'] as List<dynamic>? ?? []);
    if (predictions.isEmpty) return null;

    var best = predictions.first as Map<String, dynamic>;
    final qLower = q.toLowerCase();
    for (final raw in predictions) {
      final p = raw as Map<String, dynamic>;
      final description = (p['description'] ?? '').toString();
      final city = description.split(',').first.trim();
      if (city.toLowerCase() == qLower) {
        best = p;
        break;
      }
    }
    final description = (best['description'] ?? '').toString();
    final placeId = (best['place_id'] ?? '').toString();
    if (placeId.isEmpty) return null;
    final parts = description.split(',').map((e) => e.trim()).toList();
    final resolvedCity = parts.isNotEmpty ? parts[0] : q;
    final stateName = parts.length >= 2 ? parts[1] : '';

    final detailsUrl = Uri.parse(
      'https://maps.googleapis.com/maps/api/place/details/json'
      '?place_id=${Uri.encodeComponent(placeId)}'
      '&fields=geometry'
      '&key=$key',
    );
    final detailsRes = await http.get(detailsUrl);
    if (detailsRes.statusCode != 200) return null;
    final details = jsonDecode(detailsRes.body) as Map<String, dynamic>;
    final location = details['result']?['geometry']?['location'];
    final lat = (location?['lat'] as num?)?.toDouble();
    final lng = (location?['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return null;
    return CitySearchResult(
      cityName: resolvedCity,
      stateName: stateName,
      displayLocation: description,
      placeId: placeId,
      lat: lat,
      lng: lng,
    );
  }
}
