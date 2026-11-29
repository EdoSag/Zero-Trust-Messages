import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/contacts/contact.dart';
import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/phone_numbers.dart';

void main() {
  test('two spellings of one number share a key', () {
    expect(
      PhoneNumbers.lookupKey('+44 7700 900123'),
      PhoneNumbers.lookupKey('07700 900123'),
    );
    expect(PhoneNumbers.same('+972-50-123-4567', '0501234567'), isTrue);
    expect(PhoneNumbers.same('0501234567', '0501234568'), isFalse);
    // Short codes match whole.
    expect(PhoneNumbers.lookupKey('1 2 3 4'), '1234');
  });

  test('a sender name is not a number', () {
    expect(PhoneNumbers.isName('MyBank'), isTrue);
    expect(PhoneNumbers.isName('בנק'), isTrue);
    expect(PhoneNumbers.isName('+972501234567'), isFalse);
    // Digits inside a name never match a contact's short number.
    expect(PhoneNumbers.lookupKey('Bank24'), '');
    expect(PhoneNumbers.same('Bank24', '24'), isFalse);
  });

  test('what can be sent to', () {
    expect(PhoneNumbers.looksDialable('050-123 4567'), isTrue);
    expect(PhoneNumbers.looksDialable('+1 (555) 010-9999'), isTrue);
    expect(PhoneNumbers.looksDialable('*100'), isTrue);
    expect(PhoneNumbers.looksDialable('Ada'), isFalse);
    expect(PhoneNumbers.looksDialable('5'), isFalse);
    expect(PhoneNumbers.looksDialable(''), isFalse);
  });

  test('names are found by any spelling of the number', () {
    final ContactDirectory directory = ContactDirectory(const <Contact>[
      Contact(
        id: 'ada',
        name: 'Ada Lovelace',
        phones: <String>['07700 900123'],
      ),
    ]);
    expect(directory.lookup('+447700900123')?.name, 'Ada Lovelace');
    expect(directory.lookup('MyBank'), isNull);
    expect(directory.namesByKey, <String, String>{'700900123': 'Ada Lovelace'});
  });

  test('rows from Android become conversations and texts', () {
    final Conversation c = Conversation.fromMap(<Object?, Object?>{
      'threadId': 7,
      'date': 1764400000000,
      'count': 3,
      'addresses': <Object?>['+447700900123', ' '],
      'snippet': 'See you at 8',
      'unread': 2,
    });
    expect(c.threadId, 7);
    expect(c.addresses, <String>['+447700900123']);
    expect(c.address, '+447700900123');
    expect(c.isGroup, isFalse);
    expect(c.unread, 2);

    final Conversation group = Conversation.fromMap(<Object?, Object?>{
      'threadId': 8,
      'addresses': <Object?>['0501111111', '0502222222'],
    });
    expect(group.isGroup, isTrue);
    // A group has no single number to write to.
    expect(group.address, '');

    SmsBox box(int type) =>
        SmsMessage.fromMap(<Object?, Object?>{'id': 1, 'type': type}).box;
    expect(box(1), SmsBox.received);
    expect(box(2), SmsBox.sent);
    expect(box(4), SmsBox.sending);
    expect(box(6), SmsBox.sending);
    expect(box(5), SmsBox.failed);
    expect(
      SmsMessage.fromMap(<Object?, Object?>{'id': 1, 'type': 1}).mine,
      isFalse,
    );
    expect(
      SmsMessage.fromMap(<Object?, Object?>{'id': 1, 'type': 5}).mine,
      isTrue,
    );
  });
}
