import 'package:zerotrust_messages/chat/chat_finder.dart';

import 'fake_chat.dart';

/// chat-find without the server: numbers kept in the clear on the
/// [FakeChatServer], the code is always [code].
class FakeChatFinder implements ChatFinder {
  FakeChatFinder(this.server, this.user);

  static const String code = '123456';

  final FakeChatServer server;
  final String user;

  /// What every call fails with, when set.
  ChatFindProblem? failing;

  /// Numbers a code went to, in order.
  final List<String> sent = <String>[];

  /// Every lookup's numbers.
  final List<List<String>> lookups = <List<String>>[];

  void _check() {
    final ChatFindProblem? p = failing;
    if (p != null) throw ChatFindException(p);
  }

  @override
  Future<bool> listed() async {
    _check();
    return server.numbers.containsValue(user);
  }

  @override
  Future<void> remove() async {
    _check();
    server.numbers.removeWhere((_, String u) => u == user);
  }

  @override
  Future<void> sendCode(String e164) async {
    _check();
    if (!e164.startsWith('+972')) {
      throw const ChatFindException(ChatFindProblem.notAllowed);
    }
    sent.add(e164);
  }

  @override
  Future<void> checkCode(String e164, String given) async {
    _check();
    if (given != code || !sent.contains(e164)) {
      throw const ChatFindException(ChatFindProblem.wrongCode);
    }
    if (!server.accounts.containsKey(user)) {
      throw const ChatFindException(ChatFindProblem.noPrivateChat);
    }
    server.numbers.removeWhere((_, String u) => u == user);
    server.numbers[e164] = user;
  }

  @override
  Future<Map<String, String>> lookup(Iterable<String> numbers) async {
    _check();
    lookups.add(numbers.toList());
    return <String, String>{
      for (final String n in numbers)
        if (server.numbers[n] != null && server.numbers[n] != user)
          n: server.numbers[n]!,
    };
  }
}
