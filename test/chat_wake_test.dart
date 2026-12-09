import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_messages/chat/chat_wake.dart';
import 'package:zerotrust_messages/sms/sms.dart';

/// The phone's side, as Kotlin's ChatWake keeps it.
class _Phone extends SmsPlatform {
  String? secret;
  bool userOff = false;
  String? endpoint;
  String? uploaded;
  String? url;
  int seen = 0;
  List<String> distributors = <String>[];
  String? distributor;

  @override
  Future<Map<Object?, Object?>?> wakeState() async => <Object?, Object?>{
    'secret': secret,
    'userOff': userOff,
    'endpoint': endpoint,
    'uploaded': uploaded,
  };

  @override
  Future<void> wakeStart({
    required String url,
    required String key,
    required String secret,
  }) async {
    this.url = url;
    this.secret = secret;
    userOff = false;
  }

  @override
  Future<void> wakeStop({required bool userOff}) async {
    secret = null;
    endpoint = null;
    uploaded = null;
    distributor = null;
    this.userOff = userOff;
  }

  @override
  Future<void> wakeSeen() async => seen++;

  @override
  Future<void> wakeUploaded(String? endpoint) async => uploaded = endpoint;

  @override
  Future<List<String>> pushDistributors() async => distributors;

  @override
  Future<String?> pushDistributor() async => distributor;

  @override
  Future<void> pushRegister(String distributor) async {
    this.distributor = distributor;
    endpoint = 'https://ntfy.example/up/$distributor';
  }

  @override
  Future<void> pushUnregister() async {
    distributor = null;
    endpoint = null;
  }
}

class _Server implements ChatWakeServer {
  final Map<int, (String, String?)> rows = <int, (String, String?)>{};

  @override
  Future<void> set(int device, String checkHash, String? pushUrl) async =>
      rows[device] = (checkHash, pushUrl);

  @override
  Future<void> clear(int device) async => rows.remove(device);
}

void main() {
  late _Phone phone;
  late _Server server;
  late ProviderContainer app;

  setUp(() {
    phone = _Phone();
    server = _Server();
    app = ProviderContainer(
      overrides: <Override>[
        smsPlatformProvider.overrideWithValue(phone),
        chatWakeServerProvider.overrideWithValue(server),
        chatWakeConfigProvider.overrideWithValue((
          url: 'https://db.example',
          key: 'public-key',
        )),
      ],
    );
    addTearDown(app.dispose);
  });

  ChatWake wake() => app.read(chatWakeProvider);

  test('the first start sets the checks up; the server keeps only the '
      'secret\'s hash', () async {
    await wake().sync(5);
    final String secret = phone.secret!;
    expect(secret.length, greaterThanOrEqualTo(43));
    expect(phone.url, 'https://db.example');
    expect(server.rows[5], (ChatWake.hashOf(secret), null));
    expect(server.rows[5]!.$1, isNot(contains(secret)));
    expect(phone.seen, 1);

    // Nothing changed: the server isn't asked again, the secret stays.
    server.rows.clear();
    await wake().sync(5);
    expect(server.rows, isEmpty);
    expect(phone.secret, secret);
    expect(phone.seen, 2);
  });

  test('after the app starts again, the server gets the row once more (it '
      'may have dropped it with a phone unseen for long)', () async {
    await wake().sync(5);
    final String secret = phone.secret!;
    server.rows.clear();

    final ProviderContainer again = ProviderContainer(
      overrides: <Override>[
        smsPlatformProvider.overrideWithValue(phone),
        chatWakeServerProvider.overrideWithValue(server),
        chatWakeConfigProvider.overrideWithValue((
          url: 'https://db.example',
          key: 'public-key',
        )),
      ],
    );
    addTearDown(again.dispose);
    await again.read(chatWakeProvider).sync(5);
    expect(server.rows[5], (ChatWake.hashOf(secret), null));
    expect(phone.secret, secret);

    server.rows.clear();
    await again.read(chatWakeProvider).sync(5);
    expect(server.rows, isEmpty);
  });

  test('a UnifiedPush address goes to the server, and away again', () async {
    phone.distributors = <String>['io.heckel.ntfy'];
    await wake().sync(5);
    await wake().usePush(5, 'io.heckel.ntfy');
    expect(server.rows[5]!.$2, 'https://ntfy.example/up/io.heckel.ntfy');
    final ChatWakeState s = await wake().state();
    expect(s.on, isTrue);
    expect(s.pushing, isTrue);
    expect(s.distributor, 'io.heckel.ntfy');

    await wake().usePush(5, null);
    expect(server.rows[5]!.$2, isNull);
  });

  test('turned off by the user, it stays off until turned on', () async {
    await wake().sync(5);
    await wake().turnOff(5);
    expect(server.rows, isEmpty);
    expect(phone.secret, isNull);
    await wake().sync(5);
    expect(server.rows, isEmpty);

    await wake().turnOn(5);
    expect(server.rows[5], isNotNull);
    expect(phone.secret, isNotNull);
  });

  test(
    'private chat going off stops the checks, but may start again',
    () async {
      await wake().sync(5);
      await wake().stop();
      expect(phone.secret, isNull);
      expect(phone.userOff, isFalse);
      await wake().sync(5);
      expect(phone.secret, isNotNull);
    },
  );
}
