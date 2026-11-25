import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../l10n/app_texts.dart';
import '../services/dm_block.dart';
import '../services/block_service.dart';
import '../services/block_visibility.dart';
import '../widgets/blocked_uids_builder.dart';
import '../services/presence_session_state.dart';
import '../services/presence_watch.dart';
import '../services/report_category.dart';
import '../features/locais/ui/place_photo_viewer.dart';

class PublicProfilePage extends StatelessWidget {
  final String userUid;

  const PublicProfilePage({
    super.key,
    required this.userUid,
  });

  String? get _myUid => FirebaseAuth.instance.currentUser?.uid;

  DocumentReference<Map<String, dynamic>> _userDoc(String uid) =>
      FirebaseFirestore.instance.collection('users').doc(uid);

  // ====== converte código/nome para rótulo bonito e consistente ======
  String _langName(String code) {
    switch (code) {
      case 'en':
        return AppTexts.current.get('language_name_en');
      case 'fr':
        return AppTexts.current.get('language_name_fr');
      case 'es':
        return AppTexts.current.get('language_name_es');
      case 'pt':
        return AppTexts.current.get('language_name_pt');
      case 'it':
        return AppTexts.current.get('language_name_it');
      case 'de':
        return AppTexts.current.get('language_name_de');
      default:
        return '';
    }
  }

  String _normalizeLang(dynamic raw) {
    final v = (raw ?? '').toString().trim();
    if (v.isEmpty) return '';

    final lower = v.toLowerCase();

    final fromCode = _langName(lower);
    if (fromCode.isNotEmpty) return fromCode;

    if (lower == 'portugues' || lower == 'português' || lower == 'portuguese') {
      return _langName('pt');
    }
    if (lower == 'ingles' || lower == 'inglês' || lower == 'english') {
      return _langName('en');
    }
    if (lower == 'frances' || lower == 'francês' || lower == 'french') {
      return _langName('fr');
    }
    if (lower == 'espanhol' || lower == 'spanish') {
      return _langName('es');
    }
    if (lower == 'alemao' || lower == 'alemão' || lower == 'german') {
      return _langName('de');
    }
    if (lower == 'italiano' || lower == 'italian') {
      return _langName('it');
    }

    return v;
  }

  List<String> _galleryFrom(Map<String, dynamic> data) {
    final raw = data['gallery'];
    if (raw is List) {
      return raw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return <String>[];
  }

  void _openPhoto(BuildContext context, List<String> urls, int initialIndex) {
    if (urls.isEmpty) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _PhotoCarouselPage(
          urls: urls,
          initialIndex: initialIndex.clamp(0, urls.length - 1),
        ),
      ),
    );
  }

  Future<void> _toggleBlock(BuildContext context, bool isBlocked) async {
    try {
      if (isBlocked) {
        await BlockService.unblockUser(userUid);
        return;
      }
      final outcome = await BlockService.blockUser(userUid);
      if (!context.mounted) return;
      if (outcome.shouldWarnReportFailure) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppTexts.current.get('block_report_notify_failed')),
          ),
        );
      }
      Navigator.of(context).pop();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppTexts.current.get('profile_block_error'))),
      );
    }
  }
  // ====== REPORT (perfil público) ======

  Future<void> _sendReport(
    BuildContext context,
    ReportCategory category,
  ) async {
    try {
      final myUid = FirebaseAuth.instance.currentUser?.uid;
      if (myUid == null) return;
      final t = AppTexts.current;

      await FirebaseFirestore.instance.collection('reports').add({
        'fromUid': myUid,
        'reportedUid': userUid,
        'reason': t.get(category.labelKey),
        ...reportClassification(category),
        'status': 'open',
        'contextType': 'profile',
        'source': 'public_profile',
        'createdAt': FieldValue.serverTimestamp(),
      });

      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            category.isChildSafety
                ? t.get('report_child_safety_authorities_notice')
                : t.get('report_sent'),
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppTexts.current.get('profile_report_error'))),
      );
    }
  }

  // ====== cores/estilo (somente visual) ======
  static const Color _primary = Color(0xFF313A5F); // azul Remdy
  static const Color _bg = Color(0xFFF6F7FB);
  static const Color _text = Color(0xFF111827);
  static const Color _muted = Color(0xFF6B7280);
  static const Color _border = Color(0xFFE5E7EB);
  static const Color _card = Colors.white;

  // Online status: PresenceWatch (Realtime Database).

  @override
  Widget build(BuildContext context) {
    final t = AppTexts.current;
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) {
      return Scaffold(
        body: Center(child: Text(t.get('you_need_to_be_logged_in'))),
      );
    }

    final isMe = userUid == _myUid;
    final userDoc = _userDoc(userUid);

    return BlockedUidsBuilder(
      builder: (context, blocked) {
        if (!isMe && BlockVisibility.hidesUid(userUid, blocked: blocked)) {
          return Scaffold(
            backgroundColor: _bg,
            appBar: AppBar(
              backgroundColor: _bg,
              elevation: 0,
            ),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: ElevatedButton.icon(
                  onPressed: () => _toggleBlock(context, true),
                  icon: const Icon(Icons.lock_open_rounded),
                  label: const Text(
                    'Desbloquear',
                    style: TextStyle(fontWeight: FontWeight.w900),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _primary,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
            ),
          );
        }

        return StreamBuilder<PresenceReadStatus>(
      stream: PresenceWatch.watchStatus(userUid),
      builder: (context, presenceSnap) {
        final status =
            presenceSnap.data ?? PresenceReadStatus.unavailable;
        final bool isOnline = status == PresenceReadStatus.online;
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: userDoc.snapshots(),
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Scaffold(
                  body: Center(child: CircularProgressIndicator()));
            }

            if (snap.hasError) {
              return Scaffold(
                appBar: AppBar(title: Text(t.get('profile'))),
                body: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    '${t.get('load_profile_error')}:\n${snap.error}',
                  ),
                ),
              );
            }

            final data = snap.data?.data();
            if (data == null) {
              return Scaffold(
                appBar: AppBar(title: Text(t.get('profile'))),
                body: Center(child: Text(t.get('profile_not_found'))),
              );
            }

            final name = (data['name'] ?? '').toString().trim();
            final country = (data['country'] ?? '').toString().trim();
            final about = (data['about'] ?? '').toString().trim();
            final photoUrl =
                (data['photoUrl'] ?? data['photoURL'] ?? '').toString().trim();

            final nativeLang = _normalizeLang(
              data['nativeLanguage'] ??
                  data['native_language'] ??
                  data['nativeLanguageCode'] ??
                  data['nativeLang'] ??
                  '',
            );

            final learningLang = _normalizeLang(
              data['learningLanguage'] ??
                  data['learning_language'] ??
                  data['learningLang'] ??
                  data['studyingLanguageName'] ??
                  data['studyingLanguageCode'] ??
                  data['learningLanguageCode'] ??
                  '',
            );

            final gallery = _galleryFrom(data);
            const bool hasLastSeen = true;

            return Scaffold(
              backgroundColor: _bg,
              appBar: AppBar(
                backgroundColor: _bg,
                elevation: 0,
                title: null,
                centerTitle: false,
              ),
              body: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                children: [
                  // ===== Card principal (estilo referência) =====
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _card,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: _border),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.04),
                          blurRadius: 18,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            InkWell(
                              key: const Key('public_profile_photo'),
                              onTap: photoUrl.isEmpty
                                  ? null
                                  : () {
                                      final safe = placeSafeImageUrl(photoUrl);
                                      if (safe == null) return;
                                      showPlacePhotoViewer(
                                        context,
                                        photos: [
                                          PlaceViewerPhoto(
                                            url: safe,
                                            label: name,
                                          ),
                                        ],
                                        initialIndex: 0,
                                        closeLabel: t.get('close'),
                                      );
                                    },
                              customBorder: const CircleBorder(),
                              child: Semantics(
                                button: photoUrl.isNotEmpty,
                                label: photoUrl.isEmpty
                                    ? null
                                    : t.get('tap_to_open'),
                                child: CircleAvatar(
                                  radius: 26, // 52 / 2
                                  backgroundColor: const Color(0xFFF1F5F9),
                                  backgroundImage: photoUrl.isNotEmpty
                                      ? NetworkImage(photoUrl)
                                      : null,
                                  child: photoUrl.isEmpty
                                      ? const Icon(Icons.person,
                                          color: Color(0xFF6B7280))
                                      : null,
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          name.isEmpty ? t.get('user') : name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 22,
                                            fontWeight: FontWeight.w900,
                                            color: _text,
                                          ),
                                        ),
                                      ),
                                      if (ProfileMarks.isVerifiedData(data)) ...[
                                        const SizedBox(width: 6),
                                        const Icon(Icons.verified,
                                            size: 22, color: _primary),
                                      ],
                                      if (DmBlock.isBlockedData(data)) ...[
                                        const SizedBox(width: 6),
                                        const Icon(Icons.lock_rounded,
                                            size: 20, color: _muted),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 6),

                                  // Status + País (bem parecido com a referência)
                                  Row(
                                    children: [
                                      if (hasLastSeen) ...[
                                        Container(
                                          width: 10,
                                          height: 10,
                                          decoration: BoxDecoration(
                                            color: isOnline
                                                ? Colors.green
                                                : const Color(0xFF9CA3AF),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          isOnline
                                              ? AppTexts.current
                                                  .get('status_online')
                                              : AppTexts.current
                                                  .get('status_offline'),
                                          style: const TextStyle(
                                            color: _muted,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                      ],
                                      if (country.isNotEmpty) ...[
                                        const Icon(Icons.place_rounded,
                                            size: 16, color: _muted),
                                        const SizedBox(width: 4),
                                        Expanded(
                                          child: Text(
                                            country,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: _muted,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 14),

                        // Botões grandes (estilo referência)
                        // Botões grandes (estilo referência)
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () =>
                                    _openReportSheet(context, name),
                                icon: const Icon(Icons.flag),
                                label: const Text(
                                  'Reportar',
                                  style: TextStyle(fontWeight: FontWeight.w900),
                                ),
                                style: OutlinedButton.styleFrom(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 14),
                                  side: BorderSide(color: Colors.grey.shade300),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  backgroundColor: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: (!isMe)
                                  ? StreamBuilder<bool>(
                                      stream:
                                          BlockService.isBlockedStream(userUid),
                                      initialData: false,
                                      builder: (context, blockSnap) {
                                        final isBlockedNow =
                                            blockSnap.data ?? false;

                                        return ElevatedButton.icon(
                                          onPressed: () => _toggleBlock(
                                              context, isBlockedNow),
                                          icon: Icon(
                                            isBlockedNow
                                                ? Icons.lock_open_rounded
                                                : Icons.block_rounded,
                                          ),
                                          label: Text(
                                            isBlockedNow
                                                ? 'Desbloquear'
                                                : 'Bloquear',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w900),
                                          ),
                                          style: ElevatedButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                                vertical: 14),
                                            backgroundColor: _primary,
                                            foregroundColor: Colors.white,
                                            elevation: 0,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(16),
                                            ),
                                          ),
                                        );
                                      },
                                    )
                                  : ElevatedButton.icon(
                                      onPressed: null,
                                      icon: const Icon(
                                          Icons.check_circle_outline),
                                      label: Text(
                                        t.get('chat_you'),
                                        style: TextStyle(
                                            fontWeight: FontWeight.w900),
                                      ),
                                      style: ElevatedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 14),
                                        backgroundColor:
                                            _primary.withOpacity(0.25),
                                        foregroundColor: _primary,
                                        elevation: 0,
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(16),
                                        ),
                                      ),
                                    ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  if (DmBlock.isBlockedData(data)) ...[
                    Row(
                      children: [
                        const Icon(Icons.lock_rounded, size: 16, color: _muted),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            t.get('profile_dm_blocked'),
                            style: const TextStyle(
                              color: _muted,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ],

                  // ===== Idiomas (card clean) =====
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _card,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: _border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Idiomas',
                            style: TextStyle(
                                fontWeight: FontWeight.w900, color: _text)),
                        const SizedBox(height: 10),
                        _InfoRow(
                          icon: Icons.record_voice_over_rounded,
                          title: 'Nativo',
                          value: nativeLang.isEmpty ? '-' : nativeLang,
                        ),
                        const SizedBox(height: 8),
                        _InfoRow(
                          icon: Icons.school_rounded,
                          title: 'Aprendendo',
                          value: learningLang.isEmpty ? '-' : learningLang,
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  // ===== Sobre (card clean) =====
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _card,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: _border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Sobre',
                            style: TextStyle(
                                fontWeight: FontWeight.w900, color: _text)),
                        const SizedBox(height: 10),
                        Text(
                          about.isEmpty ? '-' : about,
                          style: const TextStyle(
                            color: _text,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  // ===== Fotos (galeria) =====
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _card,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: _border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Fotos',
                            style: TextStyle(
                                fontWeight: FontWeight.w900, color: _text)),
                        const SizedBox(height: 10),
                        if (gallery.isEmpty)
                          Text('-',
                              style: TextStyle(color: Colors.grey.shade700))
                        else
                          GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: gallery.length > 9 ? 9 : gallery.length,
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              crossAxisSpacing: 10,
                              mainAxisSpacing: 10,
                            ),
                            itemBuilder: (context, i) {
                              final url = gallery[i];
                              return GestureDetector(
                                onTap: () => _openPhoto(context, gallery, i),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(14),
                                  child: Container(
                                    color: Colors.grey.shade200,
                                    child: Image.network(
                                      url,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => const Icon(
                                          Icons.broken_image,
                                          color: Colors.black38),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        const SizedBox(height: 8),
                        Text(
                          t.get('tap_to_open'),
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade700),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
      },
    );
  }

  void _openReportSheet(BuildContext context, String name) {
    final t = AppTexts.current;
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.report),
              title: Text(t.get('profile_report_user').replaceAll('{name}', name)),
            ),
            ListTile(
              title: Text(t.get(ReportCategory.childSafety.labelKey)),
              leading:
                  const Icon(Icons.priority_high, color: Color(0xFFB91C1C)),
              onTap: () {
                Navigator.pop(context);
                _sendReport(context, ReportCategory.childSafety);
              },
            ),
            ListTile(
              title: Text(t.get(ReportCategory.inappropriate.labelKey)),
              onTap: () {
                Navigator.pop(context);
                _sendReport(context, ReportCategory.inappropriate);
              },
            ),
            ListTile(
              title: Text(t.get(ReportCategory.spam.labelKey)),
              onTap: () {
                Navigator.pop(context);
                _sendReport(context, ReportCategory.spam);
              },
            ),
            ListTile(
              title: Text(t.get(ReportCategory.harassment.labelKey)),
              onTap: () {
                Navigator.pop(context);
                _sendReport(context, ReportCategory.harassment);
              },
            ),
            ListTile(
              title: Text(t.get(ReportCategory.fakeProfile.labelKey)),
              onTap: () {
                Navigator.pop(context);
                _sendReport(context, ReportCategory.fakeProfile);
              },
            ),
            ListTile(
              title: Text(t.get(ReportCategory.other.labelKey)),
              onTap: () {
                Navigator.pop(context);
                _sendReport(context, ReportCategory.other);
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ===== helpers visuais (não mexem na lógica) =====
class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;

  const _InfoRow({
    required this.icon,
    required this.title,
    required this.value,
  });

  static const Color _text = Color(0xFF111827);
  static const Color _muted = Color(0xFF6B7280);

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: _muted),
        const SizedBox(width: 10),
        Text(
          '$title:',
          style: const TextStyle(
            fontWeight: FontWeight.w900,
            color: _text,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: _muted,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _PhotoCarouselPage extends StatefulWidget {
  final List<String> urls;
  final int initialIndex;

  const _PhotoCarouselPage({
    required this.urls,
    required this.initialIndex,
  });

  @override
  State<_PhotoCarouselPage> createState() => _PhotoCarouselPageState();
}

class _PhotoCarouselPageState extends State<_PhotoCarouselPage> {
  late final PageController _controller;

  @override
  void initState() {
    super.initState();
    _controller = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('Fotos'),
      ),
      body: PageView.builder(
        controller: _controller,
        itemCount: widget.urls.length,
        itemBuilder: (_, index) {
          final url = widget.urls[index];
          return InteractiveViewer(
            child: Center(
              child: Image.network(
                url,
                fit: BoxFit.contain,
                loadingBuilder: (context, child, progress) {
                  if (progress == null) return child;
                  return const Center(child: CircularProgressIndicator());
                },
                errorBuilder: (_, __, ___) => const Icon(Icons.broken_image,
                    color: Colors.white, size: 48),
              ),
            ),
          );
        },
      ),
    );
  }
}
