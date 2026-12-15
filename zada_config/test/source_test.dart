import 'package:test/test.dart';
import 'package:zada_config/zada_config.dart';

final class _MissingSource extends RawConfigSource {
  _MissingSource() : super('missing');

  @override
  Object? loadRaw() => throw const ConfigMissingException();
}

Future<Object?> _raw(ConfigSource source) async => (await source.config()).getOrThrow.raw();

Matcher _failsWith(List<Matcher> failures) =>
    isA<Failure<Object?>>().having((f) => f.failures, 'failures', failures);

void main() {
  final malformed = ConfigSource.fromJson('{ bad');

  group('orElse', () {
    test('uses this source when it loads', () async {
      expect(await _raw(ConfigSource.fromMap({ 'a': 1 }).orElse(ConfigSource.fromMap({ 'b': 2 }))), { 'a': 1 });
    });

    test('falls back when this source fails', () async {
      expect(await _raw(malformed.orElse(ConfigSource.fromMap({ 'b': 2 }))), { 'b': 2 });
    });

    test('falls back when this source contributes nothing', () async {
      expect(await _raw(_MissingSource().optional.orElse(ConfigSource.fromMap({ 'b': 2 }))), { 'b': 2 });
    });

    test('reports the failures of both when both fail', () async {
      expect(
        await malformed.orElse(_MissingSource()).config(),
        _failsWith([ isA<JsonDecodeFailure>(), isA<MissingFailure>() ]),
      );
    });

    test('a fallback that contributes nothing leaves the config empty', () async {
      expect(await _raw(malformed.orElse(_MissingSource().optional)), <String, Object?>{});
    });
  });

  group('at', () {
    final source = ConfigSource.fromMap({ 'a': { 'b': { 'c': 1 } }, 'scalar': 2 });

    test('reads the subtree at a path', () async {
      expect(await _raw(source.at('a.b')), { 'c': 1 });
      expect(await source.at('a').read(ConfigReader((cursor) => cursor.at('b.c').asInteger())), isA<Success<int>>());
    });

    test('a missing subtree fails as missing, and optional skips it', () async {
      expect(await source.at('none').config(), _failsWith([ isA<MissingFieldFailure>() ]));
      expect(await _raw(source.at('none').optional), <String, Object?>{});
    });

    test('a subtree below a scalar fails, even when optional', () async {
      expect(await source.at('scalar.x').optional.config(), _failsWith([ isA<WrongTypeFailure>() ]));
    });

    test('a subtree of a subtree reads the whole path from the source', () async {
      expect(await _raw(source.at('a').at('b')), { 'c': 1 });
      expect(
        await source.at('a').at('none').config(),
        _failsWith([ isA<MissingFieldFailure>().having((f) => f.toString(), 'message', contains('a.none')) ]),
      );
    });

    test('an index reads a list item, and chains with keys', () async {
      final listed = ConfigSource.fromMap({ 'servers': [ { 'host': 'a' }, { 'host': 'b' } ] });

      expect(await _raw(listed.at('servers').atIndex(1)), { 'host': 'b' });
      expect(await _raw(listed.atPath(const ConfigPath.empty().at('servers').atIndex(0).at('host'))), 'a');
      expect(
        await listed.at('servers').atIndex(2).config(),
        _failsWith([ isA<MissingFieldFailure>().having((f) => f.toString(), 'message', contains('servers[2]')) ]),
      );
    });

    test('subtrees merge like any other source', () async {
      final merged = source.at('a').withOverride(ConfigSource.fromMap({ 'b': { 'd': 2 } }));
      expect(await _raw(merged), { 'b': { 'c': 1, 'd': 2 } });
    });

    test('a failing source fails the subtree', () async {
      expect(await malformed.at('a').config(), _failsWith([ isA<JsonDecodeFailure>() ]));
    });
  });
}
