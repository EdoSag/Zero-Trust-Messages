import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/chat/chat_history.dart';
import 'package:zerotrust_messages/chat/chat_safety_number.dart';
import 'package:zerotrust_messages/chat/chat_service.dart';

import 'support/chat_phone.dart';
import 'support/fake_chat.dart';
import 'support/fake_sync_backend.dart';

const String _alice = '00000000-0000-0000-0000-00000000a11c';
const String _bob = '00000000-0000-0000-0000-000000000b0b';
const String _carol = '00000000-0000-0000-0000-0000000ca201';

void main() {
  setUp(() => chatTestNow = DateTime.utc(2026, 12, 6, 9));
  _startOver();

  group('the safety number', () {
    final List<int> a = List<int>.generate(32, (int i) => i);
    final List<int> b = List<int>.generate(32, (int i) => 100 + i);

    test('is 60 digits, the same from either side', () {
      final ChatSafetyNumber mine = ChatSafetyNumber.of(
        me: _alice,
        myKey: a,
        them: _bob,
        theirKey: b,
      );
      final ChatSafetyNumber theirs = ChatSafetyNumber.of(
        me: _bob,
        myKey: b,
        them: _alice,
        theirKey: a,
      );
      expect(mine.digits, hasLength(60));
      expect(mine.digits, matches(RegExp(r'^[0-9]{60}$')));
      expect(mine.groups, hasLength(12));
      expect(theirs.digits, mine.digits);
      expect(mine.matches(theirs.code), isTrue);
      expect(ChatSafetyNumber.isCode(mine.code), isTrue);
    });

    test('changes with either key', () {
      final ChatSafetyNumber real = ChatSafetyNumber.of(
        me: _alice,
        myKey: a,
        them: _bob,
        theirKey: b,
      );
      final ChatSafetyNumber middle = ChatSafetyNumber.of(
        me: _alice,
        myKey: a,
        them: _bob,
        theirKey: <int>[...b]..[0] = 99,
      );
      // Alice's half (her id sorts second) stays; Bob's changes.
      expect(middle.digits.substring(30), real.digits.substring(30));
      expect(middle.digits, isNot(real.digits));
      expect(real.matches(middle.code), isFalse);
    });
  });

  test('both phones show the same number, and a scan marks the key as '
      'checked', () async {
    final FakeChatServer server = FakeChatServer();
    final Map<String, FakeSyncBackend> vaults = <String, FakeSyncBackend>{};
    final ChatPhone alice = await chatPhone(
      server,
      vaults,
      _alice,
      name: 'a',
      seed: 1,
    );
    final ChatPhone bob = await chatPhone(
      server,
      vaults,
      _bob,
      name: 'b',
      seed: 2,
      firstDeviceId: 3,
    );
    final ChatPhone carol = await chatPhone(
      server,
      vaults,
      _carol,
      name: 'c',
      seed: 3,
      firstDeviceId: 11,
    );
    await alice.on();
    await bob.on();
    await carol.on();
    await alice.service.send(_bob, 'hi');
    await bob.fetch();

    final ChatKeyCheck mine = (await alice.service.keyCheck(_bob))!;
    final ChatKeyCheck theirs = (await bob.service.keyCheck(_alice))!;
    expect(mine.number.digits, theirs.number.digits);
    expect(mine.checked, isFalse);

    // Carol's code is not Bob's.
    final ChatKeyCheck other = (await carol.service.keyCheck(_alice))!;
    expect(mine.number.matches(other.number.code), isFalse);

    expect(mine.number.matches(theirs.number.code), isTrue);
    await alice.service.keysMatched(_bob, mine.theirs);
    expect((await alice.history.peer(_bob))!.verified, isTrue);
    expect((await alice.service.keyCheck(_bob))!.checked, isTrue);
  });

  test('without private chat running there is nothing to compare', () async {
    final ChatPhone alice = await chatPhone(
      FakeChatServer(),
      <String, FakeSyncBackend>{},
      _alice,
      name: 'a',
      seed: 1,
    );
    expect(await alice.service.keyCheck(_bob), isNull);
  });
}

void _startOver() {
  test('a message that can never be opened starts the two phones over, and '
      'both conversations say so', () async {
    chatTestNow = DateTime.utc(2026, 12, 6, 9);
    final FakeChatServer server = FakeChatServer();
    final Map<String, FakeSyncBackend> vaults = <String, FakeSyncBackend>{};
    final ChatPhone alice = await chatPhone(
      server,
      vaults,
      _alice,
      name: 'a',
      seed: 1,
    );
    final ChatPhone bob = await chatPhone(
      server,
      vaults,
      _bob,
      name: 'b',
      seed: 2,
      firstDeviceId: 3,
    );
    await alice.on();
    await bob.on();
    await alice.service.send(_bob, 'one');
    await bob.fetch();
    chatTestNow = chatTestNow.add(const Duration(minutes: 1));
    await bob.service.send(_alice, 'two');
    await alice.fetch();

    // Bob's phone loses its place with Alice's.
    await bob.platform.dropSession(_alice, 7);
    chatTestNow = chatTestNow.add(const Duration(minutes: 1));
    await alice.service.send(_bob, 'lost');
    await bob.fetch();
    final List<ChatMessage> his = await bob.history.messages(_alice);
    expect(his.map((ChatMessage m) => m.body), isNot(contains('lost')));
    expect(
      his.map((ChatMessage m) => m.kind),
      contains(ChatMessage.brokenNote),
    );
    // The note doesn't count as something new to read ("one" does).
    expect((await bob.history.conversations()).single.unread, 1);

    await alice.fetch();
    expect(
      (await alice.history.messages(_bob)).map((ChatMessage m) => m.kind),
      contains(ChatMessage.resetNote),
    );

    // From now on it opens, both ways.
    chatTestNow = chatTestNow.add(const Duration(minutes: 1));
    await alice.service.send(_bob, 'again');
    await bob.fetch();
    expect(await bob.texts(_alice), contains('again'));
    chatTestNow = chatTestNow.add(const Duration(minutes: 1));
    await bob.service.send(_alice, 'got it');
    await alice.fetch();
    expect(await alice.texts(_bob), contains('got it'));
  });
}
