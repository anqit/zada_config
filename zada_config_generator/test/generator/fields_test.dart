import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('fields', () {
    test('built-in types, nullables, defaults and keys', () async {
      final output = await generated('''
@ConfigReadable()
class Server(
  final String host,
  final int? port,
  [ final double timeout = 2.5, ]
);

@ConfigReadable()
class Flags({ @ConfigName('is-on') required final bool on, final Uri? link });
''');

      expect(output, code("cursor.at('host').read(ConfigReader.string)"));
      expect(output, code("cursor.at('port').read(ConfigReader.integer.nullable)"));
      expect(output, code("cursor.at('timeout').read(ConfigReader.doubleReader.withDefault(2.5))"));
      expect(output, code('Server(\$host, \$port, \$timeout,)'));
      expect(output, code("cursor.at('is-on').read(ConfigReader.boolean)"));
      expect(output, code("cursor.at('link').read(ConfigReader.uri.optional)"));
      expect(output, code('Flags(on: \$on, link: \$link)'));
    });

    test('raw maps and lists use the built-in raw readers', () async {
      final output = await generated('''
@ConfigReadable()
class Raw(final Map<String, dynamic> map, final List<dynamic> list, final Map<String, Object?> objects);
''');

      expect(output, code(r"cursor.at('map').read(ConfigReader.rawMap)"));
      expect(output, code(r"cursor.at('list').read(ConfigReader.rawList)"));
      expect(output, code(r"cursor.at('objects').read(ConfigReader.rawMap)"));
    });

    test('builder readers read a map', () async {
      final output = await generated('''
@ConfigReadable()
class Server([ final int port = 80, ]);
''');

      expect(output, code(r'final ConfigReader<Server> $ServerReader = ConfigReader.configMap.mapResultWithCursor((cursor, _) {'));
      expect(output, code('Server(\$port)); });'));
    });

    test('nested builders use their generated reader', () async {
      final output = await generated('''
@ConfigReadable()
class Inner(final int value);

@ConfigReadable()
class Outer(final Inner inner);
''');

      expect(output, code(r"cursor.at('inner').read($InnerReader)"));
    });

    test('nested builders resolve regardless of declaration or build order', () async {
      final output = await generated(
        '''
import 'inner.dart';

@ConfigReadable()
class Outer(final Inner inner, final Later later);

@ConfigReadable()
class Later(final int value);
''',
        {
          'inner.dart': '''
import 'package:zada_config/zada_config.dart';

@ConfigReadable()
class Inner(final int value);
''',
        },
      );

      expect(output, code(r"cursor.at('inner').read($InnerReader)"));
      expect(output, code(r"cursor.at('later').read($LaterReader)"));
    });
  });

  group('config keys', () {
    test('defaultValue, useDefault and required', () async {
      final output = await generated('''
class const Seconds(final int value);

@ConfigReadable()
final ConfigReader<Seconds> seconds = ConfigReader.integer.map(Seconds.new);

@ConfigReadable(name: 'port')
final ConfigReader<int?> portReader = ConfigReader.integer.map((p) => p == 0 ? null : p);

@ConfigReadable()
class Uses(
  @ConfigField(defaultValue: 80) final int port,
  @ConfigField(defaultValue: Seconds(5)) final Seconds timeout,
  @ConfigField(defaultValue: null) final String? name,
  [
    @ConfigField(defaultValue: 2.0) final double ratio = 1.5,
    @ConfigField(useDefault: .whenNull) final int retries = 3,
    @ConfigField(useDefault: .whenInvalid) final int? level,
    @ConfigField(required: true) final int? tag,
    @ConfigField(required: true) final int count = 1,
    @ConfigField(reader: 'port', useDefault: .whenNull) final int metrics = 9090,
    @ConfigField(useDefault: .never) final int? link,
    @ConfigField(required: true, useDefault: .never) final int limit = 5,
  ]
);
''');

      expect(output, code("cursor.at('port').read(ConfigReader.integer.withDefault(80))"));
      expect(output, code("cursor.at('timeout').read(seconds.withDefault(Seconds(5)))"));
      expect(output, code("cursor.at('name').read(ConfigReader.string.optional)"));
      expect(output, code("cursor.at('ratio').read(ConfigReader.doubleReader.withDefault(2.0))"));
      expect(output, code(
        "cursor.at('retries').read(ConfigReader.integer.withDefault(3, fallbackWhen: ConfigFallbackBehavior.whenNull",
      ));
      expect(output, code(
        "cursor.at('level').read(ConfigReader.integer.withNullableDefault(null, fallbackWhen: ConfigFallbackBehavior.whenInvalid",
      ));
      expect(output, code("cursor.at('tag').read(ConfigReader.integer.nullable)"));
      expect(output, code("cursor.at('count').read(ConfigReader.integer)"));
      expect(output, code("cursor.at('link').read(ConfigReader.integer.nullable)"));
      expect(output, code("cursor.at('limit').read(ConfigReader.integer)"));
      expect(output, code(
        "cursor.at('metrics').read(portReader.withDefault(9090, fallbackWhen: ConfigFallbackBehavior.whenNull",
      ));
    });

    test('defaults are checked', () async {
      final error = await errorOf('field_defaults_are_checked');

      expect(error, contains('Uses: 6 parameters have an invalid default'));
      expect(error, contains("port (int): defaultValue 'eighty' is a String"));
      expect(error, contains('ratio (double): defaultValue 2 is a int'));
      expect(error, contains("a (int): required: true can't be combined with useDefault: whenNull"));
      expect(error, contains('b (int?): defaultValue is never used when the key is required'));
      expect(error, contains('c (int): useDefault: whenNull has no default to use; add defaultValue'));
      expect(error, contains('d (int): defaultValue is never used when the key is required'));
    });
  });
}
