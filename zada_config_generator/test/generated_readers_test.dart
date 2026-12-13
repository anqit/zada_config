import 'package:test/test.dart';
import 'package:zada_config/zada_config.dart';

import 'fixtures/choices.dart';
import 'fixtures/collections.dart';
import 'fixtures/endpoint.dart';
import 'fixtures/foreign.dart';
import 'fixtures/instances.dart';
import 'fixtures/prefixed.dart';
import 'fixtures/presence.dart';
import 'fixtures/renames.dart';
import 'fixtures/server.dart';
import 'fixtures/shapes.dart';
import 'fixtures/service.dart';
import 'fixtures/unions.dart';

Future<A> _read<A>(ConfigReader<A> reader, Map<String, dynamic> config) => ConfigSource.fromMap(config).readOrThrow(reader);

Future<List<ConfigFailure>> _failures<A>(ConfigReader<A> reader, Map<String, dynamic> config) async =>
    switch (await ConfigSource.fromMap(config).read(reader)) {
      Failure(:final failures) => failures,
      final Success<A> success => fail('expected failures, got $success'),
    };

Future<ConfigResult<Object?>> _field<A>(ConfigReader<A> reader, Object? Function(A) field, Map<String, dynamic> config) async =>
    (await ConfigSource.fromMap(config).read(reader)).map(field);

Matcher _value(Object? value) => isA<Success<Object?>>().having((s) => s.result, 'result', value);

Matcher _fails<F extends ConfigFailure>() => isA<Failure<Object?>>().having((f) => f.failures, 'failures', [ isA<F>() ]);

/// What a field reads to when its key is missing, `null`, or the wrong type.
typedef _Rule = (Matcher missing, Matcher isNull, Matcher wrongType);

final _Rule _required = (_fails<MissingFieldFailure>(), _fails<WrongTypeFailure>(), _fails<WrongTypeFailure>());
final _Rule _requiredNullable = (_fails<MissingFieldFailure>(), _value(null), _fails<WrongTypeFailure>());
final _Rule _optional = (_value(null), _value(null), _fails<WrongTypeFailure>());
_Rule _nullableDefault(Object? fallback) => (_value(fallback), _value(null), _fails<WrongTypeFailure>());
_Rule _default(Object? fallback) => (_value(fallback), _fails<WrongTypeFailure>(), _fails<WrongTypeFailure>());

/// Checks each field of [reader] against its rule, with every other key present in [config].
void _presence<A>(
  String name,
  ConfigReader<A> reader,
  Map<String, dynamic> config,
  Map<String, (Object? Function(A), _Rule)> fields, {
  Object? wrongType = 'abc',
}) {
  group(name, () {
    for (final MapEntry(key: key, value: (field, (missing, isNull, wrong))) in fields.entries) {
      test('$key missing', () async => expect(await _field(reader, field, { ...config }..remove(key)), missing));
      test('$key null', () async => expect(await _field(reader, field, { ...config, key: null }), isNull));
      test('$key wrong type', () async => expect(await _field(reader, field, { ...config, key: wrongType }), wrong));
    }
  });
}

void main() {
  group('fields', () {
    test('built-in types, nullables and defaults', () async {
      final server = await _read($ServerReader, { 'host': 'example.com' });

      expect(server.host, 'example.com');
      expect(server.port, isNull);
      expect(server.timeout, 2.5);

      final tuned = await _read($ServerReader, { 'host': 'example.com', 'port': 8080, 'timeout': 5 });

      expect(tuned.port, 8080);
      expect(tuned.timeout, 5.0);
    });

    test('named parameters and config keys', () async {
      final flags = await _read($FlagsReader, { 'is-on': true, 'link': 'https://example.com/docs' });

      expect(flags.on, isTrue);
      expect(flags.link, Uri.parse('https://example.com/docs'));
    });

    test('failures from every field are collected', () async {
      final failures = await _failures($ServerReader, { 'port': 'not a number', 'timeout': false });

      expect(failures, hasLength(3));
      expect(failures.whereType<MissingFieldFailure>(), hasLength(1));
      expect(failures.whereType<WrongTypeFailure>(), hasLength(2));
    });
  });

  group('named builders', () {
    test('a class has its default and named readers', () async {
      final endpoint = await _read($EndpointReader, { 'host': 'api.example.com', 'port': 443 });
      final parsed = await _read($EndpointReader$url, { 'url': 'https://auth.example.com:8443' });

      expect((endpoint.host, endpoint.port), ('api.example.com', 443));
      expect((parsed.host, parsed.port), ('auth.example.com', 8443));
    });
  });

  group('composition', () {
    final config = {
      'server': { 'host': 'example.com' },
      'flags': { 'is-on': false },
      'api': { 'host': 'api.example.com', 'port': 443 },
      'auth': { 'url': 'https://auth.example.com:8443' },
      'timeout': 30,
      'retry-delay': 2,
      'jitter': 250,
      'metricsPort': 0,
    };

    test('nested builders, named readers and every reader shape', () async {
      final service = await _read($ServiceReader, config);

      expect(service.server.host, 'example.com');
      expect(service.flags.on, isFalse);
      expect(service.api.host, 'api.example.com');
      expect(service.auth?.port, 8443);
      expect(service.timeout.value, 30);
      expect(service.retryDelay.value, 120);
      expect(service.jitter?.value, 250);
      expect(service.metricsPort, isNull);
    });

    test('optional fields may be absent', () async {
      final service = await _read($ServiceReader, { ...config, 'jitter': null }..remove('auth')..remove('metricsPort'));

      expect(service.auth, isNull);
      expect(service.jitter, isNull);
      expect(service.metricsPort, isNull);
    });

    test('required nullable fields may be null but not absent', () async {
      final failures = await _failures($ServiceReader, { ...config }..remove('jitter'));

      expect(failures, [ isA<MissingFieldFailure>().having((f) => f.toString(), 'message', contains('.jitter')) ]);
    });

    test('failures in nested readers surface at their paths', () async {
      final failures = await _failures($ServiceReader, { ...config, 'api': { 'host': 'api.example.com' }, 'timeout': 'soon' });

      expect(failures, hasLength(2));
      expect(failures.map((f) => f.toString()).join('\n'), allOf(contains('api.port'), contains('timeout')));
    });
  });

  group('dart parameter rules', () {
    const ints = { 'a': 10, 'b': 20, 'c': 30, 'd': 40, 'e': 50 };

    _presence<Presence>('positional', $PresenceReader, ints, {
      'a': ((p) => p.a, _required),
      'b': ((p) => p.b, _requiredNullable),
      'c': ((p) => p.c, _optional),
      'd': ((p) => p.d, _nullableDefault(1)),
      'e': ((p) => p.e, _default(2)),
    });

    _presence<NamedPresence>('named', $NamedPresenceReader, ints, {
      'a': ((p) => p.a, _required),
      'b': ((p) => p.b, _requiredNullable),
      'c': ((p) => p.c, _optional),
      'd': ((p) => p.d, _nullableDefault(1)),
      'e': ((p) => p.e, _default(2)),
    });

    final mixed = <String, (Object? Function(Mixed), _Rule)>{
      'a': ((m) => m.a, _required),
      'b': ((m) => m.b, _requiredNullable),
      'c': ((m) => m.c, _required),
      'd': ((m) => m.d, _optional),
      'e': ((m) => m.e, _default(2)),
    };
    _presence('mixed', $MixedReader, ints, mixed);
    _presence('mixed through a function', $MixedReader$built, ints, mixed);

    test('mixed arguments arrive in place', () async {
      final mixed = await _read($MixedReader, { 'a': 1, 'b': 2, 'c': 3, 'd': 4, 'e': 5 });

      expect((mixed.a, mixed.b, mixed.c, mixed.d, mixed.e), (1, 2, 3, 4, 5));
    });

    test('missing required fields are all reported, positional and named', () async {
      final failures = await _failures($MixedReader, {});

      expect(failures.map((f) => f.toString()), [ contains('.a'), contains('.b'), contains('.c') ]);
    });
  });

  group('config keys', () {
    _presence<Defaults>('follow their defaults', $DefaultsReader, const {
      'port': 1, 'ratio': 0.5, 'retries': 1, 'level': 1, 'tag': 1, 'count': 1,
    }, {
      'port': ((d) => d.port, _default(80)),
      'ratio': ((d) => d.ratio, _default(2.0)),
      'retries': ((d) => d.retries, (_value(3), _value(3), _fails<WrongTypeFailure>())),
      'level': ((d) => d.level, (_value(null), _value(null), _value(null))),
      'tag': ((d) => d.tag, _requiredNullable),
      'count': ((d) => d.count, _required),
    });
  });

  group('nested builders', () {
    const inners = { 'a': { 'x': 10 }, 'b': { 'x': 20 }, 'c': { 'x': 30 }, 'd': { 'x': 40 }, 'e': { 'x': 50 } };

    _presence<Nested>('follow the same rules', $NestedReader, inners, wrongType: 5, {
      'a': ((n) => n.a.x, _required),
      'b': ((n) => n.b?.x, _requiredNullable),
      'c': ((n) => n.c?.x, _optional),
      'd': ((n) => n.d?.x, _nullableDefault(2)),
      'e': ((n) => n.e.x, _default(3)),
    });

    test('an empty map is present, so the nested defaults apply', () async {
      final nested = await _read($NestedReader, { for (final key in inners.keys) key: <String, dynamic>{} });

      expect([ nested.a.x, nested.b?.x, nested.c?.x, nested.d?.x, nested.e.x ], [ 1, 1, 1, 1, 1 ]);
    });

    test('nested failures keep their full path and are collected', () async {
      final failures = await _failures($NestedReader, { ...inners, 'a': { 'x': 'abc' }, 'b': 5 });

      expect(failures.map((f) => f.toString()), [ contains('.a.x'), contains('.b') ]);
    });
  });

  group('collections', () {
    test('read every item with its reader', () async {
      final inventory = await _read($InventoryReader, {
        'items': [ { 'name': 'a' }, { 'name': 'b' } ],
        'counts': { 'a': 1, 'b': 2 },
        'slots': [ 1, null ],
        'tags': [ 'x', 'y' ],
        'sizes': [ 3, 3 ],
      });

      expect(inventory.items.map((i) => i.name), [ 'a', 'b' ]);
      expect(inventory.counts, { 'a': 1, 'b': 2 });
      expect(inventory.slots, [ 1, null ]);
      expect(inventory.tags, { 'x', 'y' });
      expect(inventory.sizes, [ 3, 3 ]);
    });

    test('report a repeated item in a set', () async {
      final failures = await _failures($InventoryReader, {
        'items': [],
        'counts': <String, dynamic>{},
        'slots': [],
        'tags': [ 'x', 'x' ],
      });

      expect(failures, [ isA<InvalidValueFailure>().having((f) => f.toString(), 'message', contains('repeats an earlier item')) ]);
    });

    test('report every failing item', () async {
      final failures = await _failures($InventoryReader, {
        'items': [ { 'name': 1 }, {} ],
        'counts': { 'a': null },
        'slots': [ 'x' ],
      });

      expect(failures, hasLength(4));
    });
  });

  group('builders returning types from other libraries', () {
    test('read through a prefixed import', () async =>
        expect((await _read($SecondsReader$hours, { 'hours': 2 })).value, 7200));

    test('read through a typedef', () async =>
        expect((await _read($ListReader, { 'base': 1, 'steps': 3 })).map((s) => s.value), [ 1, 2, 4 ]));
  });

  group('enums', () {
    test('are read by name', () async {
      final alert = await _read($AlertReader, { 'level': 'high', 'escalation': [ 'low', 'high' ] });

      expect(alert.level, Level.high);
      expect(alert.escalation, [ Level.low, Level.high ]);
    });

    test('report an unknown name', () async {
      final failures = await _failures($AlertReader, { 'level': 'medium' });

      expect(failures, [ isA<InvalidValueFailure>().having((f) => f.toString(), 'message', contains('expected one of low, high')) ]);
    });

    test('an annotated enum is read with its own reader', () async {
      expect(await _read(ConfigReader((cursor) => cursor.at('channel').read($ChannelReader)), { 'channel': 'sms' }), Channel.sms);
      expect((await _read($AlertReader, { 'level': 'low', 'channel': 'email' })).channel, Channel.email);
    });
  });

  group('unions', () {
    test('a union tagged by key reads each kind of variant', () async {
      final canvas = await _read($CanvasReader, {
        'shapes': [
          { 'Circle': { 'radius': 2.0 } },
          { 'square': { 'side': 3.0 } },
          { 'regular': { 'sides': 5 } },
          { 'Point': 'unit' },
          { 'Stroke': { 'type': 'Dashed', 'width': 1.0, 'gap': 0.5 } },
        ],
      });

      expect(canvas.shapes, [
        isA<Circle>().having((c) => c.radius, 'radius', 2.0),
        isA<Square>().having((s) => s.side, 'side', 3.0),
        isA<Polygon>().having((p) => p.sides, 'sides', 5),
        Point.unit,
        isA<Dashed>().having((d) => d.gap, 'gap', 0.5),
      ]);
      expect(canvas.border, isNull);
    });

    test('a union tagged by a field reads the variant from the same map', () async {
      final canvas = await _read($CanvasReader, { 'shapes': <Object>[], 'border': { 'type': 'Solid' } });

      expect(canvas.border, isA<Solid>().having((s) => s.width, 'width', 1.0));
    });

    test('an unknown tag fails', () async {
      expect(await _failures($ShapeReader, { 'Triangle': <String, Object>{} }), [ isA<InvalidValueFailure>() ]);
      expect(await _failures($StrokeReader, { 'type': 'Dotted' }), [ isA<InvalidValueFailure>() ]);
    });
  });

  group('renames', () {
    test('read renamed keys, values and tags', () async {
      final site = await _read($SiteReader, {
        'site-name': 'docs',
        'theme': 'dark-mode',
        'backend': { 'kind': 'object_store', 'bucketName': 'assets' },
        'LOG': 'HIGH',
      });

      expect(site.siteName, 'docs');
      expect(site.theme, Theme.darkMode);
      expect(site.backend, isA<ObjectStore>().having((store) => store.bucketName, 'bucketName', 'assets'));
      expect(site.logLevel, Severity.high);
    });

    test('read the name given by @ConfigName, and not the value\'s own name', () async {
      expect((await _read($SiteReader, {
        'site-name': 'docs',
        'theme': 'hc',
        'backend': { 'kind': 'local_disk', 'rootPath': '/srv' },
        'LOG': 'LOW',
      })).theme, Theme.highContrast);
      expect(await _failures($SiteReader, {
        'site-name': 'docs',
        'theme': 'highContrast',
        'backend': { 'kind': 'local_disk', 'rootPath': '/srv' },
        'LOG': 'low',
      }), [
        isA<InvalidValueFailure>().having((f) => f.toString(), 'message', contains('expected one of dark-mode, hc')),
        isA<InvalidValueFailure>().having((f) => f.toString(), 'message', contains('expected one of LOW, HIGH')),
      ]);
    });

    test('a custom rename giving values one name fails when the reader is first used, naming them all', () {
      expect(() => $PhoneticReader, throwsA(isA<ArgumentError>().having(
        (e) => e.message,
        'message',
        "keys must be distinct: 'a' (alpha, apple), 'b' (bravo, beta)",
      )));
    });
  });

  group('readers declared as function-typed getters and variables', () {
    test('are called or wrapped by their type', () async {
      final climate = await _read($ClimateReader, { 'indoor': 21, 'outdoor': 280 });

      expect(climate.indoor.value, 21);
      expect(climate.outdoor.value, 280);
    });
  });

  group('zada_config imported with a prefix', () {
    test('reads through the prefix', () async {
      final engine = await _read($EngineReader, { 'speed': 'fast', 'gears': [ 'slow', 'fast' ], 'cylinders': null });

      expect(engine.speed, Speed.fast);
      expect(engine.gears, [ Speed.slow, Speed.fast ]);
      expect(engine.cylinders, 4);
    });

    test('builds a builder without fields', () async {
      expect(await _read($IdleReader, {}), isA<Idle>());
    });

    test('a builder without fields still needs a map', () async {
      final idle = ConfigReader((cursor) => cursor.at('idle').read($IdleReader));

      expect(await _field(idle, (i) => i, { 'idle': null }), _fails<WrongTypeFailure>());
      expect(await _field(idle, (i) => i, { 'idle': 5 }), _fails<WrongTypeFailure>());
    });

    test('a nullable field of a builder without fields reads null as null', () async {
      expect((await _read($PauseReader, { 'idle': null })).idle, isNull);
      expect((await _read($PauseReader, { 'idle': <String, dynamic>{} })).idle, isA<Idle>());
    });
  });

  group('instance readers', () {
    test('call the builder on the instance used to read them', () async {
      final mount = await _read(Paths('/srv').$MountReader, { 'at': { 'path': 'data' }, 'port': 8080 });

      expect(mount.at.path, '/srv/data');
      expect(mount.port, 8080);
    });

    test('use instance readers for nested fields', () async {
      final failures = await _failures(Paths('/srv').$MountReader, { 'at': { 'path': 'data' }, 'port': 'abc' });

      expect(failures, [ isA<WrongTypeFailure>() ]);
    });

    test('read a generic class\'s type parameter with its instance reader', () async {
      final shelf = Shelf(ConfigReader.integer, const <int>[]);

      expect((await _read(shelf.$ShelfReader, { 'first': 1, 'spare': null, 'rest': [ 2, 3 ] })).stock, [ 1, 2, 3 ]);
      expect((await _read(shelf.$ShelfReader, { 'first': 1, 'spare': 4, 'rest': <int>[] })).stock, [ 1, 4 ]);
      expect(await _failures(shelf.$ShelfReader, { 'first': 'one', 'spare': null, 'rest': <int>[] }), [ isA<WrongTypeFailure>() ]);
    });
  });

  group('nullable builders', () {
    test('may return null for present config', () async {
      expect((await _read($HolderReader, { 'inner': <String, dynamic>{} })).inner, isNull);
      expect((await _read($HolderReader, { 'inner': { 'x': 4 } })).inner?.x, 4);
    });

    test('reject an explicit null when read directly', () async {
      final direct = ConfigReader((cursor) => cursor.at('inner').read($InnerReader$maybe));

      expect(await _field(direct, (i) => i, { 'inner': null }), _fails<WrongTypeFailure>());
      expect((await _read($HolderReader, { 'inner': null })).inner, isNull);
    });
  });
}
