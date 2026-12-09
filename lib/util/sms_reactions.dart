import 'package:flutter/foundation.dart';

import '../sms/sms.dart';

/// The reactions offered first on a text (sent as words, see
/// [SmsReaction.compose]).
const List<String> smsQuickReactions = <String>[
  '👍',
  '❤️',
  '😂',
  '‼️',
  '❓',
  '👎',
];

/// A reaction that came as a text: what iPhones and Google Messages send
/// when the other phone has no RCS or iMessage, like `Liked “See you at 8”`
/// or `Reacted 😮 to “See you at 8”`. The conversation shows it as a
/// reaction on the message it names, not as a text of its own. Only the
/// English wording is understood (the sending phone's language decides
/// it).
@immutable
class SmsReaction {
  const SmsReaction({
    required this.emoji,
    this.quote,
    this.picture = false,
    this.removed = false,
  });

  /// The reaction, as an emoji. Empty for a removal that doesn't say which.
  final String emoji;

  /// The words of the message it is about (the start of them, when they
  /// end in "…").
  final String? quote;

  /// About a picture ("Liked an image"), not words.
  final bool picture;

  /// Takes the sender's reaction back.
  final bool removed;

  /// The reactions iPhones name with a word.
  static const Map<String, String> _verbs = <String, String>{
    'Liked': '👍',
    'Loved': '❤️',
    'Laughed at': '😂',
    'Emphasized': '‼️',
    'Questioned': '❓',
    'Disliked': '👎',
  };

  static const Map<String, String> _removals = <String, String>{
    'a like': '👍',
    'a heart': '❤️',
    'a laugh': '😂',
    'an exclamation': '‼️',
    'an exclamation point': '‼️',
    'a question mark': '❓',
    'a dislike': '👎',
  };

  static const String _open = '["“„«]';
  static const String _close = '["”“»]';

  static final RegExp _verb = RegExp(
    '^(${_verbs.keys.join('|')}) (?:$_open(.+)$_close|(an image|a photo|a picture))\$',
    dotAll: true,
  );

  static final RegExp _removal = RegExp(
    '^Removed (?:(${_removals.keys.join('|')})|(?:a |an )?(\\S+)) from '
    '(?:$_open(.+)$_close|(an image|a photo|a picture))\$',
    dotAll: true,
  );

  static final RegExp _reacted = RegExp(
    '^Reacted (?:with )?(\\S+) to (?:$_open(.+)$_close|(an image|a photo|a picture))\$',
    dotAll: true,
  );

  /// Whether [r] is part of an emoji: a picture character, a skin tone, a
  /// flag letter, or a joiner or variation mark between them. (Checked by
  /// code point: the analyzer can't read Unicode property classes.)
  static bool _emojiPart(int r) =>
      r == 0x200D ||
      r == 0xFE0F ||
      r == 0x20E3 ||
      r == 0x00A9 ||
      r == 0x00AE ||
      r == 0x203C ||
      r == 0x2049 ||
      r == 0x2122 ||
      r == 0x3030 ||
      r == 0x303D ||
      r == 0x3297 ||
      r == 0x3299 ||
      (r >= 0x2190 && r <= 0x21FF) ||
      (r >= 0x2300 && r <= 0x23FF) ||
      (r >= 0x25A0 && r <= 0x27BF) ||
      (r >= 0x2900 && r <= 0x297F) ||
      (r >= 0x2B00 && r <= 0x2BFF) ||
      (r >= 0x1F000 && r <= 0x1FAFF) ||
      (r >= 0xE0020 && r <= 0xE007F);

  static bool _mark(int r) =>
      r == 0x200D ||
      r == 0xFE0F ||
      r == 0x20E3 ||
      (r >= 0xE0020 && r <= 0xE007F);

  static bool isEmoji(String s) =>
      s.isNotEmpty &&
      s.runes.every(_emojiPart) &&
      s.runes.any((int r) => !_mark(r));

  /// The reaction [body] is, or null when it is an ordinary text.
  static SmsReaction? parse(String body) {
    final String text = body.trim();
    if (text.length > 400) return null;
    RegExpMatch? m = _verb.firstMatch(text);
    if (m != null) {
      return SmsReaction(
        emoji: _verbs[m.group(1)]!,
        quote: m.group(2),
        picture: m.group(3) != null,
      );
    }
    m = _reacted.firstMatch(text);
    if (m != null) {
      final String emoji = m.group(1)!;
      if (!isEmoji(emoji)) return null;
      return SmsReaction(
        emoji: emoji,
        quote: m.group(2),
        picture: m.group(3) != null,
      );
    }
    m = _removal.firstMatch(text);
    if (m != null) {
      final String? named = m.group(1);
      final String? other = m.group(2);
      if (named == null && (other == null || !isEmoji(other))) return null;
      return SmsReaction(
        emoji: named != null ? _removals[named]! : other!,
        quote: m.group(3),
        picture: m.group(4) != null,
        removed: true,
      );
    }
    return null;
  }

  /// The longest part of a message a reaction quotes.
  static const int maxQuote = 80;

  /// The text that says [emoji] about a message with [words] (or about a
  /// picture, when [words] is empty): the iPhone wording, which iPhones
  /// show as a reaction.
  static String compose(String emoji, String words) {
    final String flat = words.trim().replaceAll(RegExp(r'\s+'), ' ');
    final String quote = flat.isEmpty
        ? ''
        : flat.length > maxQuote
        ? '“${flat.substring(0, maxQuote).trimRight()}…”'
        : '“$flat”';
    final String about = quote.isEmpty ? 'an image' : quote;
    final String? verb = _verbs.entries
        .where((MapEntry<String, String> e) => e.value == emoji)
        .map((MapEntry<String, String> e) => e.key)
        .firstOrNull;
    return verb != null ? '$verb $about' : 'Reacted $emoji to $about';
  }

  /// Whether a message with [words] is the one [quote] names.
  bool names(String words) {
    final String? q = quote;
    if (q == null) return false;
    final String flat = words.trim().replaceAll(RegExp(r'\s+'), ' ');
    final String wanted = q.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (flat == wanted) return true;
    for (final String cut in <String>['…', '...']) {
      if (wanted.endsWith(cut)) {
        final String start = wanted
            .substring(0, wanted.length - cut.length)
            .trimRight();
        if (start.length >= 3 && flat.startsWith(start)) return true;
      }
    }
    return false;
  }
}

/// The reactions found among a conversation's texts.
@immutable
class SmsReactions {
  const SmsReactions({required this.hidden, required this.on});

  /// The texts that are reactions on a message shown here: not shown
  /// themselves.
  final Set<int> hidden;

  /// By message id: who reacted ([me] for this phone's own) with what.
  final Map<int, Map<String, String>> on;

  static const String me = '';

  static const SmsReactions none = SmsReactions(
    hidden: <int>{},
    on: <int, Map<String, String>>{},
  );

  /// Finds the reactions in [newestFirst] (a conversation's texts, newest
  /// first, as the conversation lists them). A reaction is put on the
  /// newest earlier message it names; one that names nothing here stays an
  /// ordinary text.
  static SmsReactions of(List<SmsMessage> newestFirst) {
    final Set<int> hidden = <int>{};
    final Map<int, Map<String, String>> on = <int, Map<String, String>>{};
    for (int i = newestFirst.length - 1; i >= 0; i--) {
      final SmsMessage r = newestFirst[i];
      if (r.mms && r.attachments.isNotEmpty) continue;
      final SmsReaction? reaction = SmsReaction.parse(r.body);
      if (reaction == null) continue;
      SmsMessage? target;
      for (int j = i + 1; j < newestFirst.length; j++) {
        final SmsMessage m = newestFirst[j];
        if (hidden.contains(m.id)) continue;
        final bool hit = reaction.picture
            ? m.attachments.any((MmsAttachment a) => a.isPicture)
            : reaction.names(m.body);
        if (hit) {
          target = m;
          break;
        }
      }
      if (target == null) continue;
      hidden.add(r.id);
      final String who = r.mine ? me : r.address;
      final Map<String, String> theirs = on[target.id] ??= <String, String>{};
      if (reaction.removed) {
        if (reaction.emoji.isEmpty || theirs[who] == reaction.emoji) {
          theirs.remove(who);
        }
        if (theirs.isEmpty) on.remove(target.id);
      } else {
        theirs[who] = reaction.emoji;
      }
    }
    return SmsReactions(hidden: hidden, on: on);
  }
}
