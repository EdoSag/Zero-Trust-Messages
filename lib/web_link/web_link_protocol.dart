import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

/// The web companion's link between a browser and the phone.
///
/// The browser at messages.zerotrust.bz shows and sends texts and private
/// chats through the phone: it asks, the phone answers. Both are signed
/// in to the same account with the vault unlocked, so both hold the
/// Messages app key; the link's own key and the name of its meeting
/// place are worked out from that key and nothing else. Nothing has to
/// be scanned or typed, and nobody without the account's password can
/// read or write a single frame.
///
/// What travels is a frame: a small JSON object, sealed (AES-256-GCM,
/// Core's [SealedBox]) and sent as text over a Supabase Realtime
/// broadcast, which keeps nothing. The server sees a random-looking
/// place name and sealed bytes of some length, at some time.
///
/// A request, from the browser:
///   `{"v":1,"f":"w","s":<session>,"i":<id>,"t":<ms>,"o":<what>,"a":{…}}`
/// An answer, from the phone, in one or more parts:
///   `{"v":1,"f":"p","s":<session>,"i":<id>,"t":<ms>,"p":<part>,"n":<parts>,"c":<piece>}`
///   whose pieces, joined, are `{"ok":true,"r":{…}}` or `{"ok":false,"e":<why>}`.
/// News, from the phone to every browser (`s` is `*`):
///   `{"v":1,"f":"p","s":"*","i":<id>,"t":<ms>,"o":"changed","a":{…}}`
///
/// - `f` says who wrote it, so a frame can't be played back at its writer.
/// - `s` is the browser tab's own random name; `i` the request's.
/// - `t` is the writer's clock. The phone takes a request once, and only
///   within [maxAge] of its own clock, so a recorded "send this text"
///   can't be played again later.
abstract final class WebLinkProtocol {
  static const int version = 1;

  /// How far a request's time may be from the phone's.
  static const Duration maxAge = Duration(minutes: 2);

  /// The most characters of an answer in one frame.
  static const int pieceLength = 48000;

  /// The most parts an answer may come in (about 9 MB).
  static const int maxParts = 200;

  static const String fromWeb = 'w';
  static const String fromPhone = 'p';
  static const String everyone = '*';

  static final List<int> _aad = utf8.encode('zt/messages/web-link/frame/v1');

  static String newId([Random? random]) {
    final Random r = random ?? Random.secure();
    const String hex = '0123456789abcdef';
    return String.fromCharCodes(<int>[
      for (int i = 0; i < 24; i++) hex.codeUnitAt(r.nextInt(16)),
    ]);
  }

  static Future<String> seal(Map<String, Object?> frame, Uint8List key) async =>
      base64.encode(
        await SealedBox.seal(utf8.encode(jsonEncode(frame)), key, aad: _aad),
      );

  /// Null when [sealed] isn't a frame of this link (another key, changed
  /// on the way, or not a frame at all).
  static Future<Map<String, Object?>?> open(
    String sealed,
    Uint8List key,
  ) async {
    try {
      final Uint8List plain = await SealedBox.open(
        base64.decode(sealed),
        key,
        aad: _aad,
      );
      final Object? json = jsonDecode(utf8.decode(plain));
      if (json is! Map<String, Object?>) return null;
      if (json['v'] != version) return null;
      if (json['s'] is! String || json['i'] is! String) return null;
      if (json['t'] is! int) return null;
      return json;
    } on Object {
      return null;
    }
  }

  /// [text] in pieces of at most [pieceLength], never cut in the middle
  /// of a character.
  static List<String> pieces(String text, {int length = pieceLength}) {
    if (text.length <= length) return <String>[text];
    final List<String> out = <String>[];
    int at = 0;
    while (at < text.length) {
      int end = min(at + length, text.length);
      if (end < text.length) {
        final int last = text.codeUnitAt(end - 1);
        // The first half of a two-part character stays with its second.
        if (last >= 0xD800 && last <= 0xDBFF) end--;
      }
      out.add(text.substring(at, end));
      at = end;
    }
    return out;
  }
}

/// The link's key and meeting place, both from the Messages app key.
@immutable
class WebLinkKeys {
  const WebLinkKeys({required this.key, required this.topic});

  final Uint8List key;

  /// The Realtime channel both sides join.
  final String topic;

  static Future<WebLinkKeys> derive(Uint8List appKey) async {
    final Uint8List key = await Kdf.hkdf(appKey, 'zt/messages/web-link/key/v1');
    final Uint8List place = await Kdf.hkdf(
      appKey,
      'zt/messages/web-link/place/v1',
      length: 16,
    );
    final StringBuffer hex = StringBuffer('zt-web-');
    for (final int b in place) {
      hex.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return WebLinkKeys(key: key, topic: hex.toString());
  }
}

/// What the browser can ask for.
abstract final class WebLinkOps {
  /// Is the phone there, and what can it do.
  static const String hello = 'hello';

  static const String smsList = 'sms.list';
  static const String smsThread = 'sms.thread';
  static const String smsSend = 'sms.send';
  static const String smsRead = 'sms.read';
  static const String smsPicture = 'sms.picture';

  static const String chatList = 'chat.list';
  static const String chatThread = 'chat.thread';
  static const String chatSend = 'chat.send';
  static const String chatRead = 'chat.read';
  static const String chatMedia = 'chat.media';

  /// The browser tab is closing.
  static const String bye = 'bye';

  /// News from the phone: something changed, ask again.
  static const String changed = 'changed';
}

/// Why the phone didn't do what was asked.
abstract final class WebLinkErrors {
  static const String unknown = 'unknown';
  static const String bad = 'bad';
  static const String failed = 'failed';

  /// Texts need ZT Messages to be the default Messages app.
  static const String notDefault = 'notDefault';

  /// Private chat isn't on (or not running) on the phone.
  static const String noChat = 'noChat';
  static const String tooBig = 'tooBig';

  /// The request didn't name this phone: say hello first.
  static const String noHost = 'noHost';
}

/// The phone said no.
class WebLinkRefused implements Exception {
  const WebLinkRefused(this.why);

  final String why;

  @override
  String toString() => 'WebLinkRefused($why)';
}

/// The phone didn't answer in time.
class WebLinkNoAnswer implements Exception {
  const WebLinkNoAnswer();
}

/// Where frames travel. [frames] carries what others sent, never one's
/// own.
abstract class WebLinkChannel {
  Stream<String> get frames;

  /// Joins. Completes once joined, or throws.
  Future<void> open();

  Future<void> send(String frame);

  Future<void> close();
}
