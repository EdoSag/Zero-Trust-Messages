import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

/// What two people compare to know nobody sits between them: 60 digits
/// made from both account keys, the same on both phones, and a QR code
/// that carries both keys for one phone to check against the other.
///
/// Each half is 30 digits from one person's account (its id and key
/// fingerprint), hashed 5,200 times with SHA-512, the way Signal makes
/// its safety numbers: the halves go in a fixed order, so both people
/// see the same number.
class ChatSafetyNumber {
  ChatSafetyNumber._(this.digits, this.code);

  /// 60 digits.
  final String digits;

  /// What the QR code holds.
  final String code;

  static const int _rounds = 5200;
  static const String _prefix = 'zk1';

  /// The digits in twelve groups of five, to read out.
  List<String> get groups => <String>[
    for (int i = 0; i < digits.length; i += 5) digits.substring(i, i + 5),
  ];

  static ChatSafetyNumber of({
    required String me,
    required List<int> myKey,
    required String them,
    required List<int> theirKey,
  }) {
    final List<(String, List<int>)> both =
        <(String, List<int>)>[(me, myKey), (them, theirKey)]..sort(
          ((String, List<int>) a, (String, List<int>) b) =>
              a.$1.compareTo(b.$1),
        );
    final String digits = both.map((e) => _half(e.$1, e.$2)).join();
    final String code = <String>[
      _prefix,
      for (final (String, List<int>) e in both) ...<String>[
        e.$1,
        ZtBase64.encode(Uint8List.fromList(e.$2)),
      ],
    ].join('.');
    return ChatSafetyNumber._(digits, code);
  }

  static String _half(String user, List<int> key) {
    List<int> hash = <int>[0, 0, ...key, ...utf8.encode(user)];
    for (int i = 0; i < _rounds; i++) {
      hash = sha512.convert(<int>[...hash, ...key]).bytes;
    }
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < 30; i += 5) {
      int chunk = 0;
      for (int j = 0; j < 5; j++) {
        chunk = chunk * 256 + hash[i + j];
      }
      out.write((chunk % 100000).toString().padLeft(5, '0'));
    }
    return out.toString();
  }

  /// Whether [scanned] looks like a key code at all.
  static bool isCode(String scanned) => scanned.startsWith('$_prefix.');

  /// Whether [scanned], from the other phone, holds the same two keys.
  bool matches(String scanned) => scanned.trim() == code;
}
