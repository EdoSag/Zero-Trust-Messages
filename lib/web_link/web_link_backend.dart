import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zerotrust_messages/chat/chat_group.dart';
import 'package:zerotrust_messages/chat/chat_history.dart';
import 'package:zerotrust_messages/chat/chat_media.dart';
import 'package:zerotrust_messages/chat/chat_service.dart';
import 'package:zerotrust_messages/contacts/names.dart';
import 'package:zerotrust_messages/private/private_controller.dart';
import 'package:zerotrust_messages/sms/sms.dart';

import 'web_link_protocol.dart';

/// What the phone does for a browser: the texts and private chats behind
/// each thing the browser can ask ([WebLinkOps]). Tests give their own.
abstract class WebLinkBackend {
  /// The switch, kept on this phone only.
  Future<bool> isOn();
  Future<void> setOn(bool on);

  /// How many browser tabs are using the phone now: Android keeps the
  /// app running, with a notification, while there are any.
  Future<void> browsersChanged(int count);

  /// Throws [WebLinkRefused].
  Future<Map<String, Object?>> answer(String op, Map<String, Object?> args);
}

final Provider<WebLinkBackend> webLinkBackendProvider =
    Provider<WebLinkBackend>((Ref ref) => PhoneWebLinkBackend(ref));

class PhoneWebLinkBackend implements WebLinkBackend {
  PhoneWebLinkBackend(this.ref);

  final Ref ref;

  /// The most conversations one list carries.
  static const int maxListed = 300;

  /// The most messages one page of a conversation carries.
  static const int page = 60;

  /// The longest text a browser may send.
  static const int maxText = 4000;

  /// The biggest picture or file handed to a browser.
  static const int maxFile = 6 * 1024 * 1024;

  /// The conversation each picture or file handed to a browser is in,
  /// so one is given only from a conversation a browser may still see.
  final Map<int, int> _parts = <int, int>{};

  SmsPlatform get _sms => ref.read(smsPlatformProvider);

  /// Refuses a conversation a browser never gets: one a rule caught, a
  /// blocked or private one, or one that isn't there. The list leaves
  /// them out, and asking for one by its number gets nothing either.
  Future<List<String>> _shown(int threadId) async {
    final PrivateState private = ref.read(privateProvider);
    for (final Conversation c in await _sms.conversations()) {
      if (c.threadId != threadId) continue;
      if (c.spam || c.blocked || c.addresses.isEmpty) break;
      if (c.addresses.length == 1 && private.isPrivate(c.addresses.first)) {
        break;
      }
      return c.addresses;
    }
    throw const WebLinkRefused(WebLinkErrors.bad);
  }

  ChatService get _chat => ref.read(chatServiceProvider.notifier);

  @override
  Future<bool> isOn() => _sms.webLink();

  @override
  Future<void> setOn(bool on) => _sms.setWebLink(on);

  @override
  Future<void> browsersChanged(int count) => _sms.webLinkBrowsers(count);

  @override
  Future<Map<String, Object?>> answer(
    String op,
    Map<String, Object?> args,
  ) async {
    switch (op) {
      case WebLinkOps.hello:
        return <String, Object?>{
          'name': await _sms.phoneName(),
          'read': await _sms.canReadMessages(),
          'send': await _sms.isDefaultSmsApp(),
          'chat': ref.read(chatServiceProvider).running,
        };
      case WebLinkOps.smsList:
        return _smsList();
      case WebLinkOps.smsThread:
        return _smsThread(args);
      case WebLinkOps.smsSend:
        return _smsSend(args);
      case WebLinkOps.smsRead:
        final int id = _int(args['id']);
        await _shown(id);
        await _sms.markThreadRead(id);
        return const <String, Object?>{};
      case WebLinkOps.smsPicture:
        final int part = _int(args['part']);
        final int? thread = _parts[part];
        if (thread == null) throw const WebLinkRefused(WebLinkErrors.bad);
        await _shown(thread);
        final Uint8List? bytes = await _sms.mmsPicture(part);
        if (bytes == null) throw const WebLinkRefused(WebLinkErrors.failed);
        if (bytes.length > maxFile) {
          throw const WebLinkRefused(WebLinkErrors.tooBig);
        }
        return <String, Object?>{'data': base64.encode(bytes)};
      case WebLinkOps.chatList:
        return _chatList();
      case WebLinkOps.chatThread:
        return _chatThread(args);
      case WebLinkOps.chatSend:
        return _chatSend(args);
      case WebLinkOps.chatRead:
        await _chat.markRead(_string(args['peer']));
        return const <String, Object?>{};
      case WebLinkOps.chatMedia:
        return _chatMedia(args);
    }
    throw const WebLinkRefused(WebLinkErrors.unknown);
  }

  static int _int(Object? v) {
    if (v is int) return v;
    throw const WebLinkRefused(WebLinkErrors.bad);
  }

  static String _string(Object? v, {int max = 200}) {
    if (v is String && v.isNotEmpty && v.length <= max) return v;
    throw const WebLinkRefused(WebLinkErrors.bad);
  }

  Future<Map<String, Object?>> _smsList() async {
    if (!await _sms.canReadMessages()) {
      return const <String, Object?>{'items': <Object?>[]};
    }
    final NameBook names = ref.read(nameBookProvider);
    final PrivateState private = ref.read(privateProvider);
    final List<Map<String, Object?>> items = <Map<String, Object?>>[];
    for (final Conversation c in await _sms.conversations()) {
      // What a rule caught or the user blocked stays on the phone, and
      // so does a conversation made private.
      if (c.spam || c.blocked || c.addresses.isEmpty) continue;
      if (c.addresses.length == 1 && private.isPrivate(c.addresses.first)) {
        continue;
      }
      items.add(<String, Object?>{
        'id': c.threadId,
        'to': c.addresses,
        'names': <String?>[for (final String a in c.addresses) names.nameOf(a)],
        'text': c.snippet,
        'at': c.date.millisecondsSinceEpoch,
        'unread': c.unread,
        if (c.archived) 'archived': true,
        if (c.pinned) 'pinned': true,
      });
      if (items.length >= maxListed) break;
    }
    return <String, Object?>{'items': items};
  }

  Future<Map<String, Object?>> _smsThread(Map<String, Object?> args) async {
    final int id = _int(args['id']);
    final Object? before = args['before'];
    final List<String> to = await _shown(id);
    final NameBook names = ref.read(nameBookProvider);
    final List<SmsMessage> messages = await _sms.messages(
      id,
      limit: page,
      before: before is int
          ? DateTime.fromMillisecondsSinceEpoch(before)
          : null,
      group: to.length > 1,
    );
    messages.sort((SmsMessage a, SmsMessage b) => a.date.compareTo(b.date));
    if (_parts.length > 5000) _parts.clear();
    for (final SmsMessage m in messages) {
      for (final MmsAttachment a in m.attachments) {
        _parts[a.partId] = id;
      }
    }
    return <String, Object?>{
      'to': to,
      'names': <String?>[for (final String a in to) names.nameOf(a)],
      'more': messages.length >= page,
      'items': <Object?>[
        for (final SmsMessage m in messages)
          <String, Object?>{
            'id': m.id,
            'text': m.body,
            'at': m.date.millisecondsSinceEpoch,
            'mine': m.mine,
            'state': m.box.name,
            if (!m.mine && to.length > 1) 'from': m.address,
            if (!m.mine && to.length > 1) 'name': names.nameOf(m.address),
            if (m.subject.isNotEmpty) 'subject': m.subject,
            if (m.notDownloaded) 'waiting': true,
            if (m.attachments.isNotEmpty)
              'files': <Object?>[
                for (final MmsAttachment a in m.attachments)
                  <String, Object?>{
                    'part': a.partId,
                    'type': a.contentType,
                    'name': a.name,
                  },
              ],
          },
      ],
    };
  }

  Future<Map<String, Object?>> _smsSend(Map<String, Object?> args) async {
    final Object? to = args['to'];
    final String text = _string(args['text'], max: maxText).trim();
    if (to is! List || to.isEmpty || to.length > 20 || text.isEmpty) {
      throw const WebLinkRefused(WebLinkErrors.bad);
    }
    final List<String> addresses = <String>[
      for (final Object? a in to) _string(a, max: 40),
    ];
    if (!await _sms.isDefaultSmsApp()) {
      throw const WebLinkRefused(WebLinkErrors.notDefault);
    }
    final bool ok = addresses.length == 1
        ? await _sms.send(addresses.single, text)
        : await _sms.sendToGroup(addresses, text);
    if (!ok) throw const WebLinkRefused(WebLinkErrors.failed);
    return <String, Object?>{'id': await _sms.threadIdFor(addresses)};
  }

  ChatHistory get _history {
    final ChatHistory? history = _chat.history;
    if (history == null || !ref.read(chatServiceProvider).running) {
      throw const WebLinkRefused(WebLinkErrors.noChat);
    }
    return history;
  }

  Map<String, Object?> _chatMessage(
    ChatMessage m, {
    Map<String, String> names = const <String, String>{},
  }) {
    final ChatMedia? media = m.media;
    final String? from = m.from;
    return <String, Object?>{
      'id': m.id,
      'mine': m.mine,
      'kind': m.known ? m.kind : 'unknown',
      'text': m.isMedia || !m.known || m.gone ? '' : m.body,
      'at': m.at.millisecondsSinceEpoch,
      'state': m.status.name,
      if (m.gone) 'gone': true,
      if (m.edited != null) 'edited': true,
      if (m.reactions.isNotEmpty) 'reactions': m.reactions.values.toList(),
      if (!m.mine && from != null) 'from': names[from] ?? '',
      if (media != null && !m.gone)
        'file': <String, Object?>{
          'name': media.fileName,
          'size': media.size,
          'mime': media.mime,
          'millis': media.millis,
          'w': media.width,
          'h': media.height,
        },
    };
  }

  Future<Map<String, Object?>> _chatList() async {
    final ChatHistory history = _history;
    return <String, Object?>{
      'items': <Object?>[
        for (final ChatConversation c in await history.conversations())
          <String, Object?>{
            'peer': c.peer,
            'name': c.name,
            'group': c.group != null,
            'last': _chatMessage(c.newest, names: c.names),
            'unread': c.unread,
          },
      ],
    };
  }

  Future<Map<String, Object?>> _chatThread(Map<String, Object?> args) async {
    final ChatHistory history = _history;
    final String peer = _string(args['peer']);
    final Object? skip = args['skip'];
    final List<ChatMessage> all = await history.messages(peer);
    final String? groupId = ChatGroup.idOf(peer);
    final ChatGroup? group = groupId == null
        ? null
        : await history.group(groupId);
    final Map<String, String> names = group == null
        ? const <String, String>{}
        : await history.names(group);
    // The newest page, or the one before the [skip] newest.
    final int end = (all.length - (skip is int && skip > 0 ? skip : 0)).clamp(
      0,
      all.length,
    );
    final int start = (end - page).clamp(0, end);
    return <String, Object?>{
      'name': group?.name ?? (await history.peer(peer))?.name,
      'group': group != null,
      'more': start > 0,
      'items': <Object?>[
        for (final ChatMessage m in all.sublist(start, end))
          if (!m.isNote) _chatMessage(m, names: names),
      ],
    };
  }

  Future<Map<String, Object?>> _chatSend(Map<String, Object?> args) async {
    _history;
    final String peer = _string(args['peer']);
    final String text = _string(args['text'], max: maxText);
    switch (await _chat.send(peer, text)) {
      case ChatSendOutcome.notRunning:
        throw const WebLinkRefused(WebLinkErrors.noChat);
      case ChatSendOutcome.badText:
        throw const WebLinkRefused(WebLinkErrors.bad);
      case ChatSendOutcome.sent:
      case ChatSendOutcome.failed:
        // Kept in the conversation either way; a failure shows on it.
        return const <String, Object?>{};
    }
  }

  Future<Map<String, Object?>> _chatMedia(Map<String, Object?> args) async {
    final ChatHistory history = _history;
    final String peer = _string(args['peer']);
    final String id = _string(args['id']);
    ChatMessage? found;
    for (final ChatMessage m in await history.messages(peer)) {
      if (m.id == id && m.isMedia && !m.gone) found = m;
    }
    final ChatMedia? media = found?.media;
    if (found == null || media == null) {
      throw const WebLinkRefused(WebLinkErrors.bad);
    }
    if (media.size > maxFile) throw const WebLinkRefused(WebLinkErrors.tooBig);
    final Uint8List bytes;
    try {
      bytes = await _chat.mediaOf(found);
    } on ChatMediaException {
      throw const WebLinkRefused(WebLinkErrors.failed);
    }
    return <String, Object?>{
      'data': base64.encode(bytes),
      'mime': media.mime,
      'name': media.fileName,
    };
  }
}
