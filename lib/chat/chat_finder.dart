import 'dart:convert';

import 'package:crypto/crypto.dart' as hash;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zerotrust_messages/util/phone_numbers.dart';

/// Why finding by number said no.
enum ChatFindProblem {
  /// The server side isn't set up yet (the edge function or its secrets).
  notSetUp,

  /// Not a phone number.
  badNumber,

  /// Codes don't go to that country yet.
  notAllowed,

  /// Today's codes or lookups are used up.
  tooMany,

  /// The code was wrong, or ran out.
  wrongCode,

  /// Private chat isn't on for this account.
  noPrivateChat,

  /// No connection, or anything else.
  failed,
}

class ChatFindException implements Exception {
  const ChatFindException(this.problem);

  final ChatFindProblem problem;

  @override
  String toString() => 'ChatFindException(${problem.name})';
}

/// [input] as an international number (E.164), or null. A number that
/// starts with 0 is taken as one of [countryCode] (Israel: codes go there
/// only, for now); `00` is the same as `+`.
String? chatE164(String input, {String countryCode = '972'}) {
  if (PhoneNumbers.isName(input)) return null;
  final String n = PhoneNumbers.normalize(input);
  final String out;
  if (n.startsWith('+')) {
    out = n;
  } else if (n.startsWith('00')) {
    out = '+${n.substring(2)}';
  } else if (n.startsWith('0')) {
    out = '+$countryCode${n.substring(1)}';
  } else {
    return null;
  }
  return RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(out) ? out : null;
}

/// What a phone sends to look [e164] up: SHA-256 of it, in base64. The
/// server adds its secret before comparing (see chat-find).
String chatNumberHash(String e164) =>
    base64.encode(hash.sha256.convert(utf8.encode(e164)).bytes);

/// "Let people find me by my phone number" and looking people up by
/// number: the edge function chat-find and two database calls
/// (supabase/migrations/20261130090000_chat_numbers.sql). Throws
/// [ChatFindException].
abstract class ChatFinder {
  /// Whether this account can be found by its number.
  Future<bool> listed();

  /// Stops this account being found by its number.
  Future<void> remove();

  /// Texts a one-time code to [e164].
  Future<void> sendCode(String e164);

  /// On the right [code], this account can be found by [e164].
  Future<void> checkCode(String e164, String code);

  /// Which of [numbers] (E.164) belong to someone with private chat who
  /// can be found by number: number to account id.
  Future<Map<String, String>> lookup(Iterable<String> numbers);
}

/// The most numbers one lookup carries (the server's daily allowance).
const int chatLookupBatch = 200;

ChatFindProblem chatFindProblem(Object? error) {
  for (final ChatFindProblem p in ChatFindProblem.values) {
    if (p.name == error) return p;
  }
  return ChatFindProblem.failed;
}

class SupabaseChatFinder implements ChatFinder {
  SupabaseChatFinder(this._client);

  final SupabaseClient _client;

  Future<Map<String, Object?>> _call(Map<String, Object?> body) async {
    try {
      final FunctionResponse r = await _client.functions.invoke(
        'chat-find',
        body: body,
      );
      final Object? data = r.data;
      return data is Map ? data.cast<String, Object?>() : <String, Object?>{};
    } on FunctionException catch (e) {
      final Object? details = e.details;
      // A function that isn't deployed answers 404 without our reasons.
      if (e.status == 404 && details is! Map) {
        throw const ChatFindException(ChatFindProblem.notSetUp);
      }
      throw ChatFindException(
        chatFindProblem(details is Map ? details['error'] : null),
      );
    } on Object {
      throw const ChatFindException(ChatFindProblem.failed);
    }
  }

  Future<Object?> _rpc(String name) async {
    try {
      return await _client.rpc<Object?>(name);
    } on PostgrestException catch (e) {
      // PGRST202: the function isn't in the database yet.
      throw ChatFindException(
        e.code == 'PGRST202' || e.code == '42883'
            ? ChatFindProblem.notSetUp
            : ChatFindProblem.failed,
      );
    } on Object {
      throw const ChatFindException(ChatFindProblem.failed);
    }
  }

  @override
  Future<bool> listed() async => await _rpc('zt_chat_number_listed') == true;

  @override
  Future<void> remove() => _rpc('zt_chat_number_remove');

  @override
  Future<void> sendCode(String e164) =>
      _call(<String, Object?>{'action': 'start', 'number': e164});

  @override
  Future<void> checkCode(String e164, String code) =>
      _call(<String, Object?>{'action': 'check', 'number': e164, 'code': code});

  @override
  Future<Map<String, String>> lookup(Iterable<String> numbers) async {
    final Map<String, String> byHash = <String, String>{
      for (final String n in numbers) chatNumberHash(n): n,
    };
    final Map<String, String> found = <String, String>{};
    final List<String> all = byHash.keys.toList();
    for (int i = 0; i < all.length; i += chatLookupBatch) {
      final Map<String, Object?> r = await _call(<String, Object?>{
        'action': 'lookup',
        'hashes': all.sublist(
          i,
          i + chatLookupBatch > all.length ? all.length : i + chatLookupBatch,
        ),
      });
      final Object? matches = r['matches'];
      if (matches is! List) continue;
      for (final Object? m in matches) {
        if (m is! Map) continue;
        final String? number = byHash[m['hash']];
        final Object? user = m['user'];
        if (number != null && user is String) found[number] = user;
      }
    }
    return found;
  }
}

final Provider<ChatFinder> chatFinderProvider = Provider<ChatFinder>(
  (Ref ref) => SupabaseChatFinder(Supabase.instance.client),
);
