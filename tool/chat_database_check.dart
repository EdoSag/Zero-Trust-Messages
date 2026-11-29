// Builds the chat tables on top of the pinned core's database and runs
// their tests (supabase/tests/). Run by CI after `flutter pub get`, on the
// throwaway Postgres the standard PG* variables point at:
//
//   dart run tool/chat_database_check.dart
//
// The shared release checks (zt_release_checks --database) build the
// database from the core's migrations alone. The chat tables aren't in the
// core yet (they are this repository's supabase/migrations/), so this does
// for them what the release checks do for the core's: every migration
// applies, in order, and the rules hold.
import 'dart:convert';
import 'dart:io';

Future<void> main() async {
  final Directory? core = _pinnedCore();
  if (core == null) {
    stderr.writeln(
      'No zero_trust_core in .dart_tool/package_config.json; run '
      'flutter pub get first.',
    );
    exit(2);
  }
  final File stub = File('${core.path}/supabase/tests/00_supabase_stub.sql');
  final List<File> coreMigrations = _sqlIn('${core.path}/supabase/migrations');
  final List<File> own = _sqlIn('supabase/migrations');
  final List<File> tests = _sqlIn('supabase/tests');
  if (!stub.existsSync() || coreMigrations.isEmpty) {
    stderr.writeln('No database in ${core.path}.');
    exit(2);
  }
  if (own.isEmpty || tests.isEmpty) {
    stderr.writeln('Nothing in supabase/migrations or supabase/tests.');
    exit(2);
  }

  const String db = 'zt_messages_chat_test';
  await _psql(<String>[
    '-c', 'drop database if exists $db', //
    '-c', 'create database $db',
  ], what: 'Creating a scratch database');
  await _psql(
    <String>[
      for (final File f in <File>[stub, ...coreMigrations]) ...<String>[
        '-f',
        f.path,
      ],
    ],
    database: db,
    what: 'Applying the core migrations',
  );
  // Twice: every migration says it is safe to run again.
  for (int round = 1; round <= 2; round++) {
    await _psql(
      <String>[
        for (final File f in own) ...<String>['-f', f.path],
      ],
      database: db,
      what: 'Applying supabase/migrations (round $round)',
    );
  }
  for (final File f in tests) {
    await _psql(<String>['-f', f.path], database: db, what: 'Test ${f.path}');
  }
  await _psql(<String>['-c', 'drop database if exists $db'], what: 'Cleaning');
  stdout.writeln(
    'Chat database: ${own.length} migration(s) applied twice on the pinned '
    'core, ${tests.length} test file(s) passed.',
  );
}

/// Where pub keeps the checkout of the pinned Zero-Trust-Core.
Directory? _pinnedCore() {
  final File config = File('.dart_tool/package_config.json');
  if (!config.existsSync()) return null;
  final Map<String, dynamic> json =
      jsonDecode(config.readAsStringSync()) as Map<String, dynamic>;
  for (final dynamic pkg in json['packages'] as List<dynamic>) {
    if ((pkg as Map<String, dynamic>)['name'] != 'zero_trust_core') continue;
    Uri root = Uri.parse('${pkg['rootUri']}');
    if (!root.isAbsolute) root = config.absolute.parent.uri.resolveUri(root);
    // .../packages/zero_trust_core -> the repository
    return Directory.fromUri(root).parent.parent;
  }
  return null;
}

List<File> _sqlIn(String path) {
  final Directory dir = Directory(path);
  if (!dir.existsSync()) return <File>[];
  return dir
      .listSync()
      .whereType<File>()
      .where((File f) => f.path.endsWith('.sql'))
      .toList()
    ..sort((File a, File b) => a.path.compareTo(b.path));
}

Future<void> _psql(
  List<String> args, {
  String? database,
  required String what,
}) async {
  final ProcessResult r = await Process.run(
    'psql',
    <String>[
      '-q',
      '-X',
      '-v',
      'ON_ERROR_STOP=1',
      if (database != null) ...<String>['-d', database],
      ...args,
    ],
    environment: <String, String>{
      'PGOPTIONS': '-c client_min_messages=warning',
    },
  );
  if (r.exitCode != 0) {
    stderr.writeln('$what failed:\n${r.stderr}');
    exit(1);
  }
}
