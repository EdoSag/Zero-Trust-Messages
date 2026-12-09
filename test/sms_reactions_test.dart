import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/sms_reactions.dart';

SmsMessage _text(int id, String body, {bool mine = false, int minute = 0}) =>
    SmsMessage(
      id: id,
      threadId: 1,
      address: '+972521112222',
      body: body,
      date: DateTime(2026, 12, 7, 9, minute),
      box: mine ? SmsBox.sent : SmsBox.received,
    );

void main() {
  group('reading', () {
    test('the iPhone words', () {
      final SmsReaction r = SmsReaction.parse('Liked “See you at 8”')!;
      expect(r.emoji, '👍');
      expect(r.quote, 'See you at 8');
      expect(r.removed, isFalse);
      expect(SmsReaction.parse('Loved "dinner?"')!.emoji, '❤️');
      expect(SmsReaction.parse('Laughed at “ha”')!.emoji, '😂');
      expect(SmsReaction.parse('Emphasized “now”')!.emoji, '‼️');
      expect(SmsReaction.parse('Questioned “now”')!.emoji, '❓');
      expect(SmsReaction.parse('Disliked “now”')!.emoji, '👎');
      expect(SmsReaction.parse('Liked an image')!.picture, isTrue);
    });

    test('any emoji, and taking it back', () {
      expect(SmsReaction.parse('Reacted 😮 to “wow”')!.emoji, '😮');
      expect(SmsReaction.parse('Reacted with 🙏 to "thanks"')!.emoji, '🙏');
      expect(SmsReaction.parse('Reacted 👍🏽 to “ok”')!.emoji, '👍🏽');
      final SmsReaction off = SmsReaction.parse('Removed a like from “wow”')!;
      expect(off.removed, isTrue);
      expect(off.emoji, '👍');
      expect(SmsReaction.parse('Removed 😮 from “wow”')!.emoji, '😮');
    });

    test('ordinary texts are left alone', () {
      expect(SmsReaction.parse('Liked it a lot'), isNull);
      expect(SmsReaction.parse('I liked “the movie”'), isNull);
      expect(SmsReaction.parse('Reacted badly to “news”'), isNull);
      expect(SmsReaction.parse('Removed the car from “garage”'), isNull);
      expect(SmsReaction.parse('hello'), isNull);
    });

    test('a quote cut short names the message it starts', () {
      final SmsReaction r = SmsReaction.parse('Liked “A long message th…”')!;
      expect(r.names('A long message that goes on and on'), isTrue);
      expect(r.names('Another one'), isFalse);
      expect(SmsReaction.parse('Liked “Hi”')!.names('Hi there'), isFalse);
    });
  });

  group('writing', () {
    test('uses the iPhone words for the six it has', () {
      expect(SmsReaction.compose('👍', 'See you'), 'Liked “See you”');
      expect(SmsReaction.compose('😂', 'ha'), 'Laughed at “ha”');
      expect(SmsReaction.compose('😮', 'wow'), 'Reacted 😮 to “wow”');
      expect(SmsReaction.compose('❤️', ''), 'Loved an image');
      final String long = SmsReaction.compose('👍', 'x' * 200);
      expect(long.length, lessThan(100));
      expect(SmsReaction.parse(long)!.names('x' * 200), isTrue);
    });

    test('what is written reads back as the same reaction', () {
      for (final String e in <String>[
        '👍',
        '❤️',
        '😂',
        '‼️',
        '❓',
        '👎',
        '🙏',
      ]) {
        final SmsReaction r = SmsReaction.parse(
          SmsReaction.compose(e, 'Dinner at 8?'),
        )!;
        expect(r.emoji, e);
        expect(r.names('Dinner at 8?'), isTrue);
      }
    });
  });

  group('in a conversation', () {
    test('a reaction goes on the message it names and is not shown as a '
        'text; taking it back removes it', () {
      final List<SmsMessage> newestFirst = <SmsMessage>[
        _text(5, 'Removed a heart from “Dinner at 8?”', minute: 5),
        _text(4, 'Reacted 😮 to “Not this one”', minute: 4),
        _text(3, 'Loved “Dinner at 8?”', minute: 3),
        _text(2, 'Liked “Dinner at 8?”', mine: true, minute: 2),
        _text(1, 'Dinner at 8?', mine: true, minute: 1),
      ];
      // Before the removal.
      SmsReactions r = SmsReactions.of(newestFirst.sublist(2));
      expect(r.hidden, <int>{2, 3});
      expect(r.on[1], <String, String>{
        SmsReactions.me: '👍',
        '+972521112222': '❤️',
      });
      r = SmsReactions.of(newestFirst);
      // The one naming nothing here stays a text.
      expect(r.hidden, <int>{2, 3, 5});
      expect(r.on[1], <String, String>{SmsReactions.me: '👍'});
    });
  });
}
