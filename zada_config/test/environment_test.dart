import 'package:test/test.dart';
import 'package:zada_config/zada_config.dart';

const _environment = {
  'HOST': 'example.com',
  'PORT': '8080',
  'DEBUG': 'true',
  'ZIP': '01234',
  'QUOTED': '"8080"',
  'SERVERS': '[{"host": "a"}, {"host": "b"}]',
};

ConfigSource _source(Map<String, String> bindings) => ConfigSource.fromEnvironment(_environment, bindings);

Future<Object?> _raw(ConfigSource source) async => (await source.config()).getOrThrow.raw();

void main() {
  test('each variable is read to its path', () async {
    expect(
      await _raw(_source({ 'server.host': 'HOST', 'server.port': 'PORT', 'debug': 'DEBUG' })),
      { 'server': { 'host': 'example.com', 'port': 8080 }, 'debug': true },
    );
  });

  test('a value is parsed as JSON, and text that is not JSON stays a string', () async {
    expect(
      await _raw(_source({ 'host': 'HOST', 'zip': 'ZIP', 'quoted': 'QUOTED', 'servers': 'SERVERS' })),
      { 'host': 'example.com', 'zip': '01234', 'quoted': '8080', 'servers': [ { 'host': 'a' }, { 'host': 'b' } ] },
    );
  });

  test('a variable that is not set is left out', () async {
    expect(await _raw(_source({ 'host': 'HOST', 'port': 'MISSING' })), { 'host': 'example.com' });
    expect(await _raw(_source({ 'port': 'MISSING' })), <String, Object?>{});
  });

  test('over an earlier layer, set variables win and unset ones keep the earlier value', () async {
    final defaults = ConfigSource.fromMap({ 'server': { 'host': 'localhost', 'port': 80 }, 'debug': false });
    expect(
      await _raw(defaults.withOverride(_source({ 'server.port': 'PORT', 'server.host': 'MISSING' }))),
      { 'server': { 'host': 'localhost', 'port': 8080 }, 'debug': false },
    );
  });

  test('a read failure names the variable that gave the value', () async {
    final result = await _source({ 'server.port': 'HOST' })
        .read(ConfigReader((cursor) => cursor.at('server.port').asInteger()));
    expect(
      result,
      isA<Failure<Object?>>().having((f) => f.failures.single.toString(), 'message',
          allOf(contains('.server.port'), contains('expected int'), contains('environment at .HOST'))),
    );
  });
}
