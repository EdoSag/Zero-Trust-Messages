import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/pages/thread_page.dart';
import 'package:zerotrust_messages/sms/sms.dart';

import 'support/fake_sms_platform.dart';

const List<Sim> _twoSims = <Sim>[
  Sim(id: 3, slot: 1, name: 'Personal', isDefault: true),
  Sim(id: 7, slot: 2, name: 'Work'),
];

Map<int, List<SmsMessage>> _texts() => <int, List<SmsMessage>>{
  1: <SmsMessage>[
    // Newest first. This conversation is on the second SIM.
    text(3, 'See you then', sim: 7),
    text(2, 'On my way', box: SmsBox.sent, sim: 7),
    text(1, 'An old one, before the second SIM'),
  ],
};

Widget _thread(FakeSmsPlatform platform) => inApp(
  const ThreadPage(threadId: 1, addresses: <String>['+447700900123']),
  platform: platform,
);

void main() {
  test('rows from Android carry the SIM and the delivery report', () {
    final Sim sim = Sim.fromMap(<Object?, Object?>{
      'id': 7,
      'slot': 2,
      'name': ' Work ',
      'carrier': 'Partner',
      'isDefault': true,
    });
    expect(sim.id, 7);
    expect(sim.slot, 2);
    expect(sim.name, 'Work');
    expect(sim.isDefault, isTrue);

    SmsMessage row(Object? simId, Object? status) => SmsMessage.fromMap(
      <Object?, Object?>{'id': 1, 'type': 2, 'sim': simId, 'status': status},
    );
    expect(row(7, 0).simId, 7);
    // Android writes -1 when it doesn't know the SIM.
    expect(row(-1, -1).simId, isNull);
    expect(row(null, null).simId, isNull);
    expect(row(null, null).delivery, Delivery.none);
    expect(row(7, -1).delivery, Delivery.none);
    expect(row(7, 0).delivery, Delivery.delivered);
    expect(row(7, 32).delivery, Delivery.waiting);
    expect(row(7, 64).delivery, Delivery.failed);
  });

  testWidgets('with one SIM there is nothing to pick', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      messages: _texts(),
      simCards: const <Sim>[Sim(id: 7, slot: 1, isDefault: true)],
    );
    await tester.pumpWidget(_thread(platform));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('sim-picker')), findsNothing);
    expect(find.textContaining('SIM 1'), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey<String>('message-box')),
      'Hello',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('send')));
    await tester.pumpAndSettle();
    // Android's own choice.
    expect(platform.sentFrom, <int?>[null]);
  });

  testWidgets('with two SIMs a reply goes out from the conversation\'s SIM, '
      'and another can be picked', (WidgetTester tester) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      messages: _texts(),
      simCards: _twoSims,
    );
    await tester.pumpWidget(_thread(platform));
    await tester.pumpAndSettle();

    // Each text says which SIM it used; one from before does not.
    expect(find.textContaining('SIM 2'), findsNWidgets(2));
    expect(find.textContaining('SIM 1'), findsNothing);

    // The picker sits before the box, on screen, and shows the second
    // SIM: the one this conversation is on, not Android's default.
    final Rect picker = tester.getRect(
      find.byKey(const ValueKey<String>('sim-picker')),
    );
    final Rect box = tester.getRect(
      find.byKey(const ValueKey<String>('message-box')),
    );
    final Rect send = tester.getRect(
      find.byKey(const ValueKey<String>('send')),
    );
    expect(picker.left, greaterThanOrEqualTo(0));
    expect(picker.right, lessThanOrEqualTo(box.left));
    expect(picker.width, greaterThan(30));
    expect(box.width, greaterThan(400));
    expect(send.right, lessThanOrEqualTo(800));
    expect(picker.bottom, lessThanOrEqualTo(600));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('sim-picker')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const ValueKey<String>('message-box')),
      'First',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('send')));
    await tester.pumpAndSettle();
    expect(platform.sentFrom, <int?>[7]);

    // Pick the first SIM for the next one.
    await tester.tap(find.byKey(const ValueKey<String>('sim-picker')));
    await tester.pumpAndSettle();
    expect(find.text('Send from'), findsOneWidget);
    expect(find.text('SIM 1 · Personal'), findsOneWidget);
    expect(find.text('SIM 2 · Work'), findsOneWidget);
    await tester.tap(find.text('SIM 1 · Personal'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('sim-picker')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('message-box')),
      'Second',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('send')));
    await tester.pumpAndSettle();
    expect(platform.sentFrom, <int?>[7, 3]);
  });

  testWidgets('a new conversation starts on the SIM Android uses for texts', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(simCards: _twoSims);
    await tester.pumpWidget(
      inApp(
        const ThreadPage(addresses: <String>['0501234567'], initialBody: 'Hi'),
        platform: platform,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('send')));
    await tester.pumpAndSettle();
    expect(platform.sentFrom, <int?>[3]);
  });

  testWidgets('a delivery report shows under the text', (
    WidgetTester tester,
  ) async {
    final FakeSmsPlatform platform = FakeSmsPlatform(
      messages: <int, List<SmsMessage>>{
        1: <SmsMessage>[
          text(4, 'Lost', box: SmsBox.sent, delivery: Delivery.failed),
          text(3, 'Waiting', box: SmsBox.sent, delivery: Delivery.waiting),
          text(2, 'Arrived', box: SmsBox.sent, delivery: Delivery.delivered),
          text(1, 'No report asked', box: SmsBox.sent),
        ],
      },
    );
    await tester.pumpWidget(_thread(platform));
    await tester.pumpAndSettle();
    expect(find.textContaining('· Delivered'), findsOneWidget);
    expect(find.textContaining('· Not delivered'), findsOneWidget);
    // The word sits right under its own text.
    final Rect bubble = tester.getRect(
      find.byKey(const ValueKey<String>('bubble-2')),
    );
    final Rect word = tester.getRect(find.textContaining('· Delivered'));
    expect(word.top, greaterThanOrEqualTo(bubble.bottom));
    expect(word.top - bubble.bottom, lessThan(8));
    expect(word.right, lessThanOrEqualTo(800));
  });
}
