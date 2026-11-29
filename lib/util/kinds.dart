import 'package:zerotrust_messages/sms/sms.dart';
import 'package:zerotrust_messages/util/codes.dart';
import 'package:zerotrust_messages/util/phone_numbers.dart';

/// What a conversation is about, for the tabs above the list.
enum TextKind { personal, transactions, codes, offers }

/// Sorting conversations by kind, on the phone: by who a conversation is
/// with and the words of its newest text, which the list holds anyway.
/// Nothing more is read, and nothing is looked up.
abstract final class Kinds {
  static final RegExp _offers = RegExp(
    r'\b(sale|discount|coupon|promo|promotion|offer|offers|deal|deals|'
    r'unsubscribe|limited time|reply stop)\b'
    r'|\d ?% ?(off|הנחה)|\d ?%'
    '|מבצע|הנחה|הנחות|קופון|הטבה|הטבות|להסרה|הסר(?![א-ת])',
    caseSensitive: false,
  );

  static final RegExp _transactions = RegExp(
    r'\b(bank|payment|paid|charged|debited|credited|credit card|card ending|'
    r'balance|transaction|transfer|invoice|receipt|refund|order|delivery|'
    r'delivered|shipped|package|parcel|purchase|withdrawal)\b'
    '|חיוב|חויב|תשלום|שולם|העברה|יתרה|עסקה|כרטיס|חשבונית|קבלה|זיכוי|'
    'הזמנה|הזמנת|משלוח|חבילה|רכישה|משיכה|בנק'
    r'|[₪$€£] ?\d|\d ?(₪|ש"ח|ש״ח|nis\b)',
    caseSensitive: false,
  );

  /// The kind of [c], or null when it fits none (it then shows under
  /// "All" only). [known] says its sender has a name in the contacts.
  ///
  /// A conversation with someone the user knows, or with several
  /// people, is personal whatever it says. Otherwise the newest text
  /// decides: a one-time code, then the words of an offer, then those
  /// of a payment or a delivery. What is left is personal when it comes
  /// from an ordinary phone number.
  static TextKind? of(Conversation c, {required bool known}) {
    if (known || c.addresses.length > 1) return TextKind.personal;
    final String words = c.snippet;
    if (Codes.find(words) != null) return TextKind.codes;
    if (_offers.hasMatch(words)) return TextKind.offers;
    if (_transactions.hasMatch(words)) return TextKind.transactions;
    final String sender = c.address;
    if (sender.isEmpty || PhoneNumbers.isName(sender)) return null;
    final int digits = RegExp(r'\d').allMatches(sender).length;
    return digits >= 7 ? TextKind.personal : null;
  }
}
