import 'package:test/test.dart';
import 'package:zada_config/zada_config.dart';

const _config = {
  'present': 5,
  'null': null,
  'string': 'abc',
  'scalarParent': 7,
  'nullParent': null,
};

/// The paths each matrix row is read at, in column order.
const _paths = [ 'present', 'null', 'string', 'missing', 'nullParent.child', 'scalarParent.child' ];

Future<ConfigResult<A>> _readAt<A>(ConfigReader<A> reader, String path, [ Map<String, dynamic> config = _config ]) =>
    ConfigSource.fromMap(config).read(ConfigReader((cursor) => cursor.at(path).read(reader)));

Matcher _ok(Object? value) => isA<Success<Object?>>().having((s) => s.result, 'result', value);

Matcher _fails<F extends ConfigFailure>([ Object? message ]) => isA<Failure<Object?>>().having(
  (f) => f.failures,
  'failures',
  [ isA<F>().having((f) => f.toString(), 'message', message ?? anything) ],
);

final _missing = _fails<MissingFieldFailure>();
final _wrongType = _fails<WrongTypeFailure>();

void _matrix(String name, ConfigReader<Object?> reader, List<Matcher> expected) {
  group(name, () {
    for (final (i, path) in _paths.indexed) {
      test(path, () async => expect(await _readAt(reader, path), expected[i]));
    }
  });
}

void main() {
  final integer = ConfigReader.integer;

  group('fallback matrix', () {
    //                                                                   present  null           string       missing   nullParent   scalarParent
    _matrix('nullable', integer.nullable,                             [ _ok(5), _ok(null),     _wrongType,  _missing, _wrongType,  _wrongType ]);
    _matrix('optional', integer.optional,                             [ _ok(5), _ok(null),     _wrongType,  _ok(null), _ok(null),  _wrongType ]);
    _matrix('withNullableDefault', integer.withNullableDefault(9),    [ _ok(5), _ok(null),     _wrongType,  _ok(9),   _ok(9),      _wrongType ]);
    _matrix('withNullableDefault whenNull',
        integer.withNullableDefault(9, fallbackWhen: .whenNull),      [ _ok(5), _ok(9),        _wrongType,  _ok(9),   _ok(9),      _wrongType ]);
    _matrix('withNullableDefault whenInvalid',
        integer.withNullableDefault(9, fallbackWhen: .whenInvalid),   [ _ok(5), _ok(9),        _ok(9),      _ok(9),   _ok(9),      _ok(9) ]);
    _matrix('withDefault', integer.withDefault(9),                    [ _ok(5), _wrongType,    _wrongType,  _ok(9),   _ok(9),      _wrongType ]);
    _matrix('withDefault never',
        integer.withDefault(9, fallbackWhen: .never),                 [ _ok(5), _wrongType,    _wrongType,  _missing, _wrongType,  _wrongType ]);
    _matrix('ifNull', integer.ifNull(9),                              [ _ok(5), _ok(9),        _wrongType,  _ok(9),   _ok(9),      _wrongType ]);
    _matrix('orElse', integer.orElse(9),                              [ _ok(5), _ok(9),        _ok(9),      _ok(9),   _ok(9),      _ok(9) ]);
    _matrix('notNull', integer.notNull,                               [ _ok(5), _wrongType,    _wrongType,  _missing, _wrongType,  _wrongType ]);
    _matrix('notNullNode', integer.notNullNode,                       [ _ok(5), _wrongType,    _wrongType,  _missing, _wrongType,  _wrongType ]);
    _matrix('notNullValue', integer.notNullValue,                     [ _ok(5), _wrongType,    _wrongType,  _missing, _wrongType,  _wrongType ]);
  });

  group('null handling', () {
    final noneForNull = ConfigReader.configNull.map((_) => 0);
    final nullForFive = integer.map<int?>((i) => i == 5 ? null : i);

    test('an explicit null never runs the wrapped reader', () async {
      expect(await _readAt(noneForNull, 'null'), _ok(0));
      expect(await _readAt(noneForNull.optional, 'null'), _ok(null));
      expect(await _readAt(noneForNull.ifNull(9), 'null'), _ok(9));
    });

    test('notNullNode rejects the config null and keeps the reader\'s null', () async {
      expect(await _readAt(noneForNull.notNullNode, 'null'), _fails<WrongTypeFailure>(contains('expected non-null, found null')));
      expect(await _readAt(nullForFive.notNullNode, 'present'), _ok(null));
    });

    test('notNullValue keeps the reader\'s reading of null and rejects a null result', () async {
      expect(await _readAt(noneForNull.notNullValue, 'null'), _ok(0));
      expect(await _readAt(nullForFive.notNullValue, 'present'), _fails<InvalidValueFailure>(contains('read null')));
    });

    test('notNull rejects both', () async {
      expect(await _readAt(noneForNull.notNull, 'null'), _wrongType);
      expect(await _readAt(nullForFive.notNull, 'present'), _fails<InvalidValueFailure>());
    });

    test('a null left by the mode fails a non-null default', () async {
      expect(await _readAt(nullForFive.withDefault(9), 'present'), _fails<InvalidValueFailure>());
      expect(await _readAt(nullForFive.ifNull(9), 'present'), _ok(9));
    });
  });

  group('stacking', () {
    test('the outermost combinator decides cursor states', () async {
      expect(await _readAt(integer.withDefault(1).withDefault(2), 'missing'), _ok(2));
      expect(await _readAt(integer.optional.withDefault(2, fallbackWhen: .whenNull), 'null'), _ok(2));
      expect(await _readAt(integer.optional.withDefault(2), 'scalarParent.child'), _wrongType);
    });

    test('read results pass through inner to outer', () async {
      expect(await _readAt(integer.orElse(1).optional, 'string'), _ok(1));
      expect(await _readAt(integer.orElse(1).withDefault(2), 'missing'), _ok(2));
    });

    test('never hands dead cursors to the wrapped reader', () async {
      expect(await _readAt(integer.optional.nullable, 'missing'), _ok(null));
      expect(await _readAt(integer.optional.nullable, 'nullParent.child'), _ok(null));
      expect(await _readAt(integer.optional.nullable, 'null'), _ok(null));
    });

    test('a null from a dead cursor reports the requested path', () async {
      final strict = integer.optional.withDefault(9, fallbackWhen: .never);

      expect(await _readAt(strict, 'missing'), _fails<MissingFieldFailure>(contains('.missing')));
      expect(await _readAt(strict, 'nullParent.child'), _fails<WrongTypeFailure>(contains('.nullParent.child')));
    });
  });

  group('collections', () {
    final config = {
      'list': [ 1, 2 ],
      'withNull': [ 1, null ],
      'map': { 'a': 1, 'b': 2 },
      'bad': [ 1, 'x', 'y' ],
      'repeated': [ 1, 2, 1, 1 ],
    };

    test('listOf reads every item', () async =>
        expect(await _readAt(ConfigReader.listOf(integer), 'list', config), _ok([ 1, 2 ])));

    test('mapOf reads every value', () async =>
        expect(await _readAt(ConfigReader.mapOf(integer), 'map', config), _ok({ 'a': 1, 'b': 2 })));

    test('a null item fails a non-null item reader', () async =>
        expect(await _readAt(ConfigReader.listOf(integer), 'withNull', config), _wrongType));

    test('a nullable item reader keeps a null item', () async =>
        expect(await _readAt(ConfigReader.listOf(integer.nullable), 'withNull', config), _ok([ 1, null ])));

    test('every failing item is reported', () async {
      final result = await _readAt(ConfigReader.listOf(integer), 'bad', config);

      expect(result, isA<Failure<Object?>>().having((f) => f.failures, 'failures', hasLength(2)));
    });

    test('a non-list fails', () async =>
        expect(await _readAt(ConfigReader.listOf(integer), 'map', config), _wrongType));

    test('setOf reads distinct items', () async =>
        expect(await _readAt(ConfigReader.setOf(integer), 'list', config), _ok({ 1, 2 })));

    test('setOf fails every repeated item', () async {
      final result = await _readAt(ConfigReader.setOf(integer), 'repeated', config);

      expect(result, isA<Failure<Object?>>().having((f) => f.failures, 'failures', [
        isA<InvalidValueFailure>().having((f) => f.toString(), 'message', allOf(contains('[2]'), contains('repeats an earlier item'))),
        isA<InvalidValueFailure>().having((f) => f.toString(), 'message', allOf(contains('[3]'), contains('repeats an earlier item'))),
      ]));
    });

    test('setOf reports item failures before checking for repeats', () async =>
        expect(await _readAt(ConfigReader.setOf(integer), 'withNull', config), _wrongType));
  });

  group('choices', () {
    final config = { 'known': 'b', 'unknown': 'z', 'number': 1 };
    final letters = ConfigReader.byName(_Letter.values);

    test('choice maps a key read by its key reader', () async =>
        expect(await _readAt(ConfigReader.choice(integer, { 1: 'one' }), 'number', config), _ok('one')));

    test('a choice can be null', () async =>
        expect(await _readAt(ConfigReader.choice<int, String?>(integer, { 1: null }), 'number', config), _ok(null)));

    test('byName reads an enum value by its name', () async =>
        expect(await _readAt(letters, 'known', config), _ok(_Letter.b)));

    test('an unknown key lists the known ones', () async =>
        expect(await _readAt(letters, 'unknown', config), _fails<InvalidValueFailure>(contains('expected one of a, b'))));

    test('a key the key reader rejects fails', () async =>
        expect(await _readAt(letters, 'number', config), _wrongType));
  });

  group('unions', () {
    final config = {
      'keyed': { 'number': 1 },
      'keyedUnknown': { 'letter': 1 },
      'keyedEmpty': <String, dynamic>{},
      'keyedSeveral': { 'number': 1, 'text': 'a' },
      'keyedBadValue': { 'number': 'a' },
      'fielded': { 'type': 'number', 'value': 1 },
      'fieldedUnknown': { 'type': 'letter', 'value': 1 },
      'fieldedMissing': { 'value': 1 },
      'scalar': 1,
    };
    final keyed = ConfigReader.tagged<Object>({ 'number': integer, 'text': ConfigReader.string });
    final fielded = ConfigReader.taggedBy<Object>('type', {
      'number': ConfigReader((cursor) => cursor.at('value').asInteger()),
      'text': ConfigReader((cursor) => cursor.at('value').asString()),
    });

    test('tagged reads the only value with the variant its key names', () async =>
        expect(await _readAt(keyed, 'keyed', config), _ok(1)));

    test('tagged fails an unknown key, listing the variants', () async =>
        expect(await _readAt(keyed, 'keyedUnknown', config),
            _fails<InvalidValueFailure>(contains('unknown variant "letter", expected one of number, text'))));

    test('tagged fails a map without a key', () async =>
        expect(await _readAt(keyed, 'keyedEmpty', config), _fails<InvalidValueFailure>(contains('found none'))));

    test('tagged fails a map with several keys', () async =>
        expect(await _readAt(keyed, 'keyedSeveral', config),
            _fails<InvalidValueFailure>(contains('expected exactly one of number, text, found number, text'))));

    test("tagged reports the variant's failure", () async =>
        expect(await _readAt(keyed, 'keyedBadValue', config), _wrongType));

    test('taggedBy reads the whole map with the variant its field names', () async =>
        expect(await _readAt(fielded, 'fielded', config), _ok(1)));

    test('taggedBy fails an unknown tag, listing the variants', () async =>
        expect(await _readAt(fielded, 'fieldedUnknown', config),
            _fails<InvalidValueFailure>(contains('unknown value "letter", expected one of number, text'))));

    test('taggedBy fails a missing tag', () async =>
        expect(await _readAt(fielded, 'fieldedMissing', config), _missing));

    test('both fail a value that is not a map', () async {
      expect(await _readAt(keyed, 'scalar', config), _wrongType);
      expect(await _readAt(fielded, 'scalar', config), _wrongType);
    });
  });
}

enum _Letter { a, b }
