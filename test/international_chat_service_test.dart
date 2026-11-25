import 'package:flutter_test/flutter_test.dart';

import 'package:socialchat_mvp/services/dm_reply_quota.dart';
import 'package:socialchat_mvp/services/international_chat_service.dart';
import 'package:socialchat_mvp/services/international_country_codes.dart';

void main() {
  group('InternationalCountryCodes', () {
    test('resolve ISO and legacy names', () {
      expect(
        InternationalCountryCodes.resolve({'homeCountryCode': 'BR'}),
        'br',
      );
      expect(InternationalCountryCodes.resolve({'country': 'Brazil'}), 'br');
      expect(InternationalCountryCodes.resolve({'country': 'Canadá'}), 'ca');
      expect(InternationalCountryCodes.resolve({'homeCountryCode': 'xx'}), '');
    });
  });

  group('InternationalChatService', () {
    test('readHomeCountryCode prefers homeCountryCode', () {
      expect(
        InternationalChatService.readHomeCountryCode({
          'homeCountryCode': 'BR',
          'countryCode': 'ca',
        }),
        'br',
      );
      expect(
        InternationalChatService.readHomeCountryCode({'countryCode': 'CA'}),
        'ca',
      );
    });

    test('dmCountryRelation safe mode', () {
      expect(
        InternationalChatService.dmCountryRelation(
          {'homeCountryCode': 'br'},
          {'homeCountryCode': 'ca'},
        ),
        DmCountryRelation.international,
      );
      expect(
        InternationalChatService.dmCountryRelation({
          'homeCountryCode': 'br',
        }, {}),
        DmCountryRelation.unknown,
      );
      expect(
        InternationalChatService.dmCountryRelation(
          {'homeCountryCode': 'br'},
          {'homeCountryCode': 'br'},
        ),
        DmCountryRelation.same,
      );
    });

    test('canSendMessage same country free', () {
      expect(
        InternationalChatService.canSendMessage(
          senderData: {'countryCode': 'br'},
          recipientData: {'countryCode': 'br'},
        ),
        true,
      );
    });

    test('canSendMessage unknown country blocked for free', () {
      expect(
        InternationalChatService.canSendMessage(
          senderData: {'countryCode': 'br'},
          recipientData: {},
        ),
        false,
      );
    });

    test('canSendMessage international free blocked', () {
      expect(
        InternationalChatService.canSendMessage(
          senderData: {'countryCode': 'br', 'isPremium': false},
          recipientData: {'countryCode': 'ca'},
        ),
        true,
      );
    });

    test(
      'canSendMessage international blocked even with premium in free launch',
      () {
        expect(
          InternationalChatService.canSendMessage(
            senderData: {'countryCode': 'br', 'isPremium': true},
            recipientData: {'countryCode': 'ca'},
          ),
          true,
        );
        expect(
          InternationalChatService.canSendMessage(
            senderData: {
              'homeCountryCode': 'br',
              'isMaster': true,
              'premiumUntil': DateTime.now().add(const Duration(days: 30)),
            },
            recipientData: {'homeCountryCode': 'ca'},
          ),
          true,
        );
      },
    );
  });

  group('DmReplyQuota.countCodePoints', () {
    test('ascii spaces and accents', () {
      expect(DmReplyQuota.countCodePoints(''), 0);
      expect(DmReplyQuota.countCodePoints('abc'), 3);
      expect(DmReplyQuota.countCodePoints('a b'), 3);
      expect(DmReplyQuota.countCodePoints('ação'), 4);
      expect(DmReplyQuota.countCodePoints('a\nb'), 3);
    });

    test('emoji code points', () {
      expect(DmReplyQuota.countCodePoints('😀'), 1);
      expect(DmReplyQuota.countCodePoints('a😀b'), 3);
    });
  });

  group('DmSendPath', () {
    test('callable for free international and unknown country', () {
      expect(
        DmSendPath.requiresCallable(
          senderIsPremium: false,
          senderData: {'homeCountryCode': 'br'},
          recipientData: {'homeCountryCode': 'ca'},
        ),
        isTrue,
      );
      expect(
        DmSendPath.requiresCallable(
          senderIsPremium: false,
          senderData: {'homeCountryCode': 'br'},
          recipientData: {},
        ),
        isTrue,
      );
      expect(
        DmSendPath.requiresCallable(
          senderIsPremium: true,
          senderData: {'homeCountryCode': 'br'},
          recipientData: {'homeCountryCode': 'ca'},
        ),
        isFalse,
      );
      expect(
        DmSendPath.requiresCallable(
          senderIsPremium: false,
          senderData: {'homeCountryCode': 'br'},
          recipientData: {'homeCountryCode': 'br'},
        ),
        isFalse,
      );
    });
  });

  group('selectPreferredConversationId', () {
    final det = 'aaa_bbb';
    final older = DateTime.utc(2026, 2, 15, 23, 56);
    final newer = DateTime.utc(2026, 11, 15, 2, 44);

    test('empty matches returns null', () {
      expect(
        InternationalChatService.selectPreferredConversationId(
          deterministicId: det,
          matches: const [],
        ),
        isNull,
      );
    });

    test('single match is returned even if not deterministic', () {
      expect(
        InternationalChatService.selectPreferredConversationId(
          deterministicId: det,
          matches: const [ConversationMatch(id: 'legacyRandomId')],
        ),
        'legacyRandomId',
      );
    });

    test('later lastMessageAt wins over deterministic id', () {
      expect(
        InternationalChatService.selectPreferredConversationId(
          deterministicId: det,
          matches: [
            ConversationMatch(id: det, lastMessageAt: older, updatedAt: older),
            ConversationMatch(
              id: 'legacyRandomId',
              lastMessageAt: newer,
              updatedAt: newer,
            ),
          ],
        ),
        'legacyRandomId',
      );
    });

    test('falls back to updatedAt when lastMessageAt is missing', () {
      expect(
        InternationalChatService.selectPreferredConversationId(
          deterministicId: det,
          matches: [
            ConversationMatch(id: det, updatedAt: older),
            ConversationMatch(id: 'legacyRandomId', updatedAt: newer),
          ],
        ),
        'legacyRandomId',
      );
    });

    test('lastMessageAt is preferred over updatedAt of the other doc', () {
      expect(
        InternationalChatService.selectPreferredConversationId(
          deterministicId: det,
          matches: [
            ConversationMatch(id: det, lastMessageAt: newer, updatedAt: older),
            ConversationMatch(id: 'legacyRandomId', updatedAt: newer),
          ],
        ),
        det,
      );
    });

    test('tied or missing times fall back to deterministic id', () {
      expect(
        InternationalChatService.selectPreferredConversationId(
          deterministicId: det,
          matches: [
            const ConversationMatch(id: 'legacyRandomId'),
            ConversationMatch(id: det),
          ],
        ),
        det,
      );
      expect(
        InternationalChatService.selectPreferredConversationId(
          deterministicId: det,
          matches: [
            ConversationMatch(id: 'legacyRandomId', lastMessageAt: newer),
            ConversationMatch(id: det, lastMessageAt: newer, updatedAt: newer),
          ],
        ),
        det,
      );
    });

    test('duplicate ids are ignored once', () {
      expect(
        InternationalChatService.selectPreferredConversationId(
          deterministicId: det,
          matches: [
            ConversationMatch(id: det, lastMessageAt: newer),
            ConversationMatch(id: det, lastMessageAt: older),
          ],
        ),
        det,
      );
    });
  });

  group('pairKey sorting', () {
    test('pairKey and sortedPairKey are canonical uid_uid', () {
      expect(InternationalChatService.pairKey('b', 'a'), 'a_b');
      expect(InternationalChatService.sortedPairKey('  b ', 'a'), 'a_b');
      expect(InternationalChatService.pairKey('gowg8', 'DaBK'), 'DaBK_gowg8');
    });
  });
}
