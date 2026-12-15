@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:zada_config/zada_config.dart';

void main() {
  late Directory directory;

  setUp(() => directory = Directory.systemTemp.createTempSync('zada_config_io_test'));
  tearDown(() => directory.deleteSync(recursive: true));

  String write(String name, String contents) => (File('${directory.path}/$name')..writeAsStringSync(contents)).path;

  Matcher fails<F extends ConfigFailure>(Object? message) => isA<Failure<Object?>>().having(
    (f) => f.failures,
    'failures',
    [ isA<F>().having((f) => f.toString(), 'message', message) ],
  );

  final port = ConfigReader((cursor) => cursor.at('port').asInteger());

  test('reads a JSON file', () async {
    expect(await ConfigSource.fromJsonFile(write('config.json', '{ "port": 8080 }')).read(port), isA<Success<int>>()
        .having((s) => s.result, 'result', 8080));
  });

  test('a missing file has no content, so a required one fails and an optional one is skipped', () async {
    final missing = '${directory.path}/missing.json';
    expect(await ConfigSource.fromJsonFile(missing).config(), fails<MissingFailure>(contains(missing)));

    final layered = ConfigSource.fromJsonFile(write('defaults.json', '{ "port": 80 }')).withOverride(ConfigSource.fromJsonFile(missing).optional);
    expect((await layered.read(port)).getOrThrow, 80);
  });

  test('a file that is not JSON fails to decode', () async {
    expect(await ConfigSource.fromJsonFile(write('broken.json', '{ port: ')).config(), fails<JsonDecodeFailure>(contains('broken.json')));
  });

  test('a file that cannot be read fails to load', () async {
    expect(await ConfigSource.fromJsonFile(directory.path).config(), fails<LoadFailure>(contains(directory.path)));
  });

  test('errors name the file, or the label when given', () async {
    final path = write('config.json', '{ "port": "x" }');
    expect(await ConfigSource.fromJsonFile(path).read(port), fails<WrongTypeFailure>(contains('json file ($path) at .port')));
    expect(await ConfigSource.fromJsonFile(path, 'local').read(port), fails<WrongTypeFailure>(contains('json file (local) at .port')));
  });
}
