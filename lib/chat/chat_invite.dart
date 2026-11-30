import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

/// An invite to private chat, as a link (to send in a message) or a QR
/// code (to scan in person); both carry the same text.
///
/// `https://zerotrust.bz/join/messages#zc1.<account>.<fingerprint>[.<name>]`
///
/// - `account`: the inviter's account id.
/// - `fingerprint`: their account key's fingerprint
///   ([ZtPublicIdentity.fingerprint]). The key the server hands out for
///   that account must match it, so the first chat is checked from the
///   start: a server that swapped the key is caught.
/// - `name`: what the inviter wants to be called, base64url of UTF-8.
///   Optional, and only a suggestion: the one who opens it can rename.
///
/// Everything after `#` stays on the phones: browsers never send a link's
/// fragment to a server, so none of it reaches zerotrust.bz. Phones
/// without the app land on the website's /join page, which explains what
/// to do. Unlike shared-space invites (`zt1`) there is nothing to redeem
/// on the server: the link can be used any number of times, by anyone it
/// reaches, and only lets them write to the inviter.
@immutable
class ChatInviteLink {
  ChatInviteLink({
    required this.userId,
    required List<int> fingerprint,
    String? name,
  }) : fingerprint = Uint8List.fromList(fingerprint),
       name = cleanName(name);

  static const String base = 'https://zerotrust.bz/join/messages';
  static const String version = 'zc1';

  /// The longest name an invite carries, in characters.
  static const int maxName = 60;

  final String userId;
  final Uint8List fingerprint;
  final String? name;

  static final RegExp _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );

  /// [name] without control characters or outer spaces, at most
  /// [maxName] characters; null when nothing is left.
  static String? cleanName(String? name) {
    if (name == null) return null;
    final String plain = name
        .replaceAll(RegExp(r'[\u0000-\u001f\u007f-\u009f  ]'), ' ')
        .trim();
    if (plain.isEmpty) return null;
    final List<int> runes = plain.runes.toList();
    return runes.length <= maxName
        ? plain
        : String.fromCharCodes(runes.take(maxName)).trim();
  }

  @override
  String toString() {
    final String? n = name;
    return '$base#$version.$userId.${ZtBase64.encode(fingerprint)}'
        '${n == null ? '' : '.${ZtBase64.encode(utf8.encode(n))}'}';
  }

  /// The QR code's content: the link itself, so a phone without the app
  /// still lands on the website.
  String get qrData => toString();

  /// Reads a pasted or scanned link. Accepts the bare part after `#` too.
  /// Throws [FormatException] for anything else. A name that can't be
  /// read is left out rather than failing the invite.
  static ChatInviteLink parse(String input) {
    final String text = input.trim();
    final int hash = text.indexOf('#');
    if (hash >= 0 &&
        !text.substring(0, hash).contains('/join/messages') &&
        text.substring(0, hash).isNotEmpty) {
      throw const FormatException('Not a ZT Messages invite');
    }
    final String fragment = hash >= 0 ? text.substring(hash + 1) : text;
    final List<String> parts = fragment.split('.');
    if ((parts.length != 3 && parts.length != 4) ||
        parts[0] != version ||
        !_uuid.hasMatch(parts[1])) {
      throw const FormatException('Not a ZT Messages invite');
    }
    final Uint8List fp;
    try {
      fp = ZtBase64.decode(parts[2]);
    } on FormatException {
      throw const FormatException('Not a ZT Messages invite');
    }
    if (fp.length != 32) {
      throw const FormatException('Not a ZT Messages invite');
    }
    String? name;
    if (parts.length == 4) {
      try {
        name = utf8.decode(ZtBase64.decode(parts[3]));
      } on FormatException {
        name = null;
      }
    }
    return ChatInviteLink(userId: parts[1], fingerprint: fp, name: name);
  }

  /// Whether [text] reads as an invite.
  static bool isInvite(String text) {
    try {
      parse(text);
      return true;
    } on FormatException {
      return false;
    }
  }
}

/// Byte-for-byte comparison that takes as long whatever differs.
bool sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  int diff = 0;
  for (int i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}
