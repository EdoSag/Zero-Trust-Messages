import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import 'chat_content.dart';

/// A picture, a voice note, a video or another file in private chat. The file is encrypted on the
/// sending phone with its own random key (Core's [AttachmentCipher]) and
/// put in the bucket `zt-chat-media` at `<sender>/<32 hex>`; this, with
/// the key, travels inside the sealed message as its body. The server
/// keeps bytes it can't read, for those the sender named, for 30 days
/// (supabase/migrations/20261207090000_chat_media.sql).
@immutable
class ChatMedia {
  const ChatMedia({
    required this.name,
    required this.key,
    required this.size,
    required this.mime,
    this.width,
    this.height,
    this.millis,
    this.fileName,
  });

  /// The name a video or another file had on the sender's phone. Only
  /// shown, and used for the ending when another app opens the file.
  final String? fileName;

  static const String pictureKind = 'picture';
  static const String voiceKind = 'voice';

  /// The most a picture or voice note may be, before encrypting.
  static const int maxBytes = 8 * 1024 * 1024;

  /// The longest voice note.
  static const Duration maxVoice = Duration(minutes: 15);

  /// Where the encrypted file is: `<sender's account>/<32 hex>`.
  final String name;

  /// Its own AES-256 key.
  final Uint8List key;

  /// Its size before encrypting.
  final int size;
  final String mime;

  /// A picture's size in pixels.
  final int? width;
  final int? height;

  /// A voice note's length.
  final int? millis;

  /// The file's own id (the last part of [name]).
  String get id => name.substring(name.lastIndexOf('/') + 1);

  /// The account that put it there.
  String get owner => name.substring(0, name.indexOf('/'));

  static final RegExp _name = RegExp(r'^[0-9a-f-]{36}/[0-9a-f]{32}$');

  String encode() => jsonEncode(<String, Object?>{
    'n': name,
    'k': base64.encode(key),
    's': size,
    'm': mime,
    'w': ?width,
    'h': ?height,
    'd': ?millis,
    'f': ?fileName,
  });

  /// Null when [body] isn't one.
  static ChatMedia? decode(String body) {
    final Object? json;
    try {
      json = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (json is! Map) return null;
    final Object? name = json['n'];
    final Object? key = json['k'];
    final Object? size = json['s'];
    final Object? mime = json['m'];
    if (name is! String || !_name.hasMatch(name)) return null;
    if (key is! String || size is! int || mime is! String) return null;
    if (size < 0 || size > maxBytes || mime.length > 100) return null;
    final Uint8List bytes;
    try {
      bytes = base64.decode(key);
    } on FormatException {
      return null;
    }
    if (bytes.length != 32) return null;
    int? small(Object? v, int max) => v is int && v > 0 && v <= max ? v : null;
    return ChatMedia(
      name: name,
      key: bytes,
      size: size,
      mime: mime,
      width: small(json['w'], 100000),
      height: small(json['h'], 100000),
      millis: small(json['d'], maxVoice.inMilliseconds * 2),
      fileName: cleanFileName(json['f']),
    );
  }

  /// A file name as shown: nothing that could be read as a folder or
  /// that doesn't print, at most 100 characters. Null when nothing is
  /// left (or [raw] isn't text).
  static String? cleanFileName(Object? raw) {
    if (raw is! String) return null;
    final String clean = String.fromCharCodes(
      raw.runes.where((int c) => c >= 0x20 && c != 0x2f && c != 0x5c),
    ).trim();
    if (clean.isEmpty) return null;
    final List<int> runes = clean.runes.toList();
    return runes.length <= 100
        ? clean
        : String.fromCharCodes(runes.sublist(runes.length - 100));
  }

  /// [plain] sealed with a new key, to be put at `<owner>/<new id>`.
  static Future<(ChatMedia, Uint8List)> seal(
    Uint8List plain, {
    required String owner,
    required String mime,
    int? width,
    int? height,
    int? millis,
    String? fileName,
  }) async {
    final String id = ChatContent.newId();
    final Uint8List key = Kdf.randomBytes(32);
    final Uint8List sealed = await AttachmentCipher.encrypt(
      plain,
      key: key,
      attachmentId: id,
    );
    return (
      ChatMedia(
        name: '$owner/$id',
        key: key,
        size: plain.length,
        mime: mime,
        width: width,
        height: height,
        millis: millis,
        fileName: cleanFileName(fileName),
      ),
      sealed,
    );
  }

  /// The file, opened. Throws [AttachmentCorrupt] when it isn't this one.
  Future<Uint8List> open(Uint8List sealed) async {
    final Uint8List plain = await AttachmentCipher.decrypt(
      sealed,
      key: key,
      attachmentId: id,
    );
    if (plain.length != size) throw const AttachmentCorrupt('wrong size');
    return plain;
  }
}

enum ChatMediaProblem {
  /// The bucket isn't on the server yet.
  notSetUp,

  /// Over the 300 MB a sender may keep there.
  full,

  /// Gone (older than 30 days, or deleted), or not for this account.
  gone,
  failed,
}

class ChatMediaException implements Exception {
  const ChatMediaException(this.problem, [this.cause]);

  final ChatMediaProblem problem;
  final Object? cause;

  @override
  String toString() =>
      'ChatMediaException(${problem.name}${cause == null ? '' : ', $cause'})';
}

/// Where encrypted pictures and voice notes wait. Throws
/// [ChatMediaException].
abstract class ChatMediaStore {
  Future<void> upload(String name, Uint8List sealed);

  /// [users] may download [name] (the sender's own file).
  Future<void> grant(String name, List<String> users);

  Future<Uint8List> download(String name);

  Future<void> delete(List<String> names);
}

/// The bucket and grant call, named in one place (see ChatTables).
abstract final class ChatMediaTables {
  static const String bucket = 'zt-chat-media';
  static const String grant = 'zt_chat_media_grant';
}

class SupabaseChatMediaStore implements ChatMediaStore {
  SupabaseChatMediaStore(this._client);

  final SupabaseClient _client;

  StorageFileApi get _bucket => _client.storage.from(ChatMediaTables.bucket);

  Future<T> _guard<T>(Future<T> Function() work) async {
    try {
      return await work();
    } on ChatMediaException {
      rethrow;
    } on StorageException catch (e) {
      final String status = e.statusCode ?? '';
      final String message = e.message.toLowerCase();
      if (message.contains('bucket not found')) {
        throw ChatMediaException(ChatMediaProblem.notSetUp, e);
      }
      if (status == '404' || message.contains('not found')) {
        throw ChatMediaException(ChatMediaProblem.gone, e);
      }
      if (status == '403' || message.contains('row-level security')) {
        throw ChatMediaException(ChatMediaProblem.full, e);
      }
      throw ChatMediaException(ChatMediaProblem.failed, e);
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202' || e.code == '42883') {
        throw ChatMediaException(ChatMediaProblem.notSetUp, e);
      }
      throw ChatMediaException(ChatMediaProblem.failed, e);
    } on Object catch (e) {
      throw ChatMediaException(ChatMediaProblem.failed, e);
    }
  }

  @override
  Future<void> upload(String name, Uint8List sealed) => _guard(() async {
    try {
      await _bucket.uploadBinary(
        name,
        sealed,
        fileOptions: const FileOptions(contentType: 'application/octet-stream'),
      );
    } on StorageException catch (e) {
      // Sent again after the file went up: names are random, so the one
      // there is this one.
      if (e.statusCode == '409' ||
          e.message.toLowerCase().contains('already exists') ||
          e.message.toLowerCase().contains('duplicate')) {
        return;
      }
      rethrow;
    }
  });

  @override
  Future<void> grant(String name, List<String> users) => _guard(
    () => _client.rpc<void>(
      ChatMediaTables.grant,
      params: <String, Object?>{'p_name': name, 'p_users': users},
    ),
  );

  @override
  Future<Uint8List> download(String name) =>
      _guard(() => _bucket.download(name));

  @override
  Future<void> delete(List<String> names) =>
      _guard(() => _bucket.remove(names));
}

final Provider<ChatMediaStore> chatMediaStoreProvider =
    Provider<ChatMediaStore>(
      (Ref ref) => SupabaseChatMediaStore(Supabase.instance.client),
    );

/// This phone's encrypted copies of pictures and voice notes (Core's
/// attachment cache for the app and account: ciphertext only).
final FutureProvider<AttachmentCache> chatMediaCacheProvider =
    FutureProvider<AttachmentCache>(
      (Ref ref) => ref.watch(ztAttachmentCacheProvider.future),
    );

/// The name of [media]'s copy in [chatMediaCacheProvider].
String chatMediaCacheId(ChatMedia media) => 'chat-${media.id}';

/// The files this account put on the server and when, so a phone can
/// delete them after [keep]: one item for the account.
@immutable
class ChatMediaUploads {
  const ChatMediaUploads([this.at = const <String, int>{}]);

  /// How long a file stays on the server.
  static const Duration keep = Duration(days: 30);

  /// The most files remembered (older ones are let go: the server's own
  /// clean-up of grants after 35 days still applies).
  static const int maxNoted = 5000;

  /// File name to when it was put there (ms since 1970).
  final Map<String, int> at;

  ChatMediaUploads with_(String name, int when) {
    final Map<String, int> next = <String, int>{...at, name: when};
    if (next.length > maxNoted) {
      final List<MapEntry<String, int>> byAge = next.entries.toList()
        ..sort(
          (MapEntry<String, int> a, MapEntry<String, int> b) =>
              a.value.compareTo(b.value),
        );
      for (final MapEntry<String, int> e in byAge.take(
        next.length - maxNoted,
      )) {
        next.remove(e.key);
      }
    }
    return ChatMediaUploads(next);
  }

  ChatMediaUploads without(Iterable<String> names) {
    final Map<String, int> next = <String, int>{...at};
    names.forEach(next.remove);
    return ChatMediaUploads(next);
  }

  Map<String, Object?> toJson(String kind) => <String, Object?>{
    'kind': kind,
    'at': at,
  };

  static ChatMediaUploads fromJson(Map<String, Object?>? json) {
    final Object? at = json?['at'];
    return ChatMediaUploads(<String, int>{
      if (at is Map)
        for (final MapEntry<Object?, Object?> e in at.entries)
          if (e.key is String && e.value is num)
            e.key! as String: (e.value! as num).toInt(),
    });
  }
}
