import 'package:test/test.dart';
import 'package:zada_config/zada_config.dart';

const _config = {
  'port': 8080,
  'portText': '8080',
  'host': 'example.com',
  'quoted': '"hi"',
  'hosts': '["a", "b"]',
  'retry': '{"attempts": 3, "backoff": {"ms": 100}}',
  'nested': { 'ports': '[1, 2]' },
};

Future<ConfigResult<A>> _readAt<A>(ConfigReader<A> reader, String path) =>
    ConfigSource.fromMap(_config).read(ConfigReader((cursor) => cursor.at(path).read(reader)));

Matcher _ok(Object? value) => isA<Success<Object?>>().having((s) => s.result, 'result', value);

Matcher _fails<F extends ConfigFailure>(Object? message) => isA<Failure<Object?>>().having(
  (f) => f.failures,
  'failures',
  [ isA<F>().having((f) => f.toString(), 'message', message) ],
);

void main() {
  final json = ConfigReader.json;

  test('a string is decoded as JSON', () async {
    expect(await _readAt(json, 'portText'), _ok(8080));
    expect(await _readAt(json, 'quoted'), _ok('hi'));
    expect(await _readAt(json, 'hosts'), _ok([ 'a', 'b' ]));
    expect(await _readAt(json, 'retry'), _ok({ 'attempts': 3, 'backoff': { 'ms': 100 } }));
    expect(await _readAt(json, 'nested.ports'), _ok([ 1, 2 ]));
  });

  test('a string that is not JSON fails at its path, keeping the exception', () async {
    expect(
      await _readAt(json, 'host'),
      isA<Failure<Object?>>().having((f) => f.failures, 'failures', [
        isA<ReadFailure>()
            .having((f) => f.error, 'error', isA<FormatException>())
            .having((f) => f.toString(), 'message', contains('.host: invalid value: Unexpected character')),
      ]),
    );
  });

  test('a value that is not a string fails', () async {
    expect(await _readAt(json, 'port'), _fails<WrongTypeFailure>(contains('expected string')));
    expect(await _readAt(json, 'nested'), _fails<WrongTypeFailure>(contains('expected string')));
  });

  test('json decodes what any string reader reads', () async {
    final trimmed = ConfigReader.string.map((s) => s.trim()).json;
    expect(await _readAt(trimmed, 'retry'), _ok({ 'attempts': 3, 'backoff': { 'ms': 100 } }));
  });

  test('a missing value is left to the fallbacks', () async {
    expect(await _readAt(json.optional, 'missing'), _ok(null));
    expect(await _readAt(json, 'missing'), _fails<MissingFieldFailure>(contains('missing')));
  });
}
