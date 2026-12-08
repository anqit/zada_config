import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('renames', () {
    test('a built-in rule renames parameter keys while generating, but not keys @ConfigName gives', () async {
      final output = await generated('''
@ConfigReadable(rename: KeyMapper.kebab)
class Server(final String hostName, @ConfigName('PORT') final int portNumber);
''');

      expect(output, code(r"cursor.at('host-name').read(ConfigReader.string)"));
      expect(output, code(r"cursor.at('PORT').read(ConfigReader.integer)"));
    });

    test('@ConfigName overrides the rename while @ConfigField still applies', () async {
      final output = await generated('''
@ConfigReadable(rename: KeyMapper.snake)
class Server(
  final String hostName,
  @ConfigName('PORT') @ConfigField(defaultValue: 80) final int portNumber,
  @ConfigField(required: true) final String? regionName,
);
''');

      expect(output, code(r"cursor.at('host_name').read(ConfigReader.string)"));
      expect(output, code(r"cursor.at('PORT').read(ConfigReader.integer.withDefault(80))"));
      expect(output, code(r"cursor.at('region_name').read(ConfigReader.string.nullable)"));
    });

    test('a custom function is called by the generated code', () async {
      final output = await generated('''
String upper(String name) => name.toUpperCase();

abstract final class Names {
  static String lower(String name) => name.toLowerCase();
}

@ConfigReadable(rename: KeyMapper.of(upper))
class Server(final String hostName);

@ConfigReadable(rename: KeyMapper.of(Names.lower))
Client client(String baseUrl) => Client(baseUrl);

class Client(final String baseUrl);
''');

      expect(output, code(r"cursor.at(upper('hostName')).read(ConfigReader.string)"));
      expect(output, code(r"cursor.at(Names.lower('baseUrl')).read(ConfigReader.string)"));
    });

    test('a chain applies its built-in steps while generating, up to the first custom one', () async {
      final output = await generated('''
String trimmed(String name) => name.substring(1);

@ConfigReadable(rename: KeyMapper.screamingSnake)
class Loud(final String hostName);

@ConfigReadable(rename: KeyMapper.chain([ KeyMapper.pascal, KeyMapper.upper ]))
class Joined(final String hostName);

@ConfigReadable(rename: KeyMapper.chain([ KeyMapper.snake, KeyMapper.of(trimmed) ]))
class Trimmed(final String hostName);

@ConfigReadable(rename: KeyMapper.chain([ KeyMapper.of(trimmed), KeyMapper.chain([ KeyMapper.kebab, KeyMapper.upper ]) ]))
class Mixed(final String xHostName);
''');

      expect(output, code(r"cursor.at('HOST_NAME')"));
      expect(output, code(r"cursor.at('HOSTNAME')"));
      expect(output, code(r"cursor.at(trimmed('host_name'))"));
      expect(output, code(r"cursor.at(KeyMapper.upper(KeyMapper.kebab(trimmed('xHostName'))))"));
    });

    test("a builder's rule doesn't apply to the builders it reads", () async {
      final output = await generated('''
@ConfigReadable()
class Inner(final int someValue);

@ConfigReadable(rename: KeyMapper.snake)
class Outer(final Inner innerValue);
''');

      expect(output, code(r"cursor.at('inner_value').read($InnerReader)"));
      expect(output, code(r"cursor.at('someValue').read(ConfigReader.integer)"));
    });

    test('an enum reads renamed values, and values @ConfigName names', () async {
      final output = await generated('''
@ConfigReadable(rename: KeyMapper.kebab)
enum Theme { darkMode, @ConfigName('hc') highContrast }
''');

      expect(output, code(r"""
final ConfigReader<Theme> $ThemeReader = ConfigReader.choice(ConfigReader.string, {
  'dark-mode': Theme.darkMode,
  'hc': Theme.highContrast
},);
"""));
    });

    test('an enum with a rename or a @ConfigName is read by its names, even ones that come out unchanged', () async {
      final output = await generated('''
@ConfigReadable(rename: KeyMapper.lower)
enum Level { low, high }

@ConfigReadable()
enum Mode { fast, @ConfigName('safe') safe }
''');

      expect(output, code(r"ConfigReader.choice(ConfigReader.string, {'low': Level.low, 'high': Level.high},)"));
      expect(output, code(r"ConfigReader.choice(ConfigReader.string, {'fast': Mode.fast, 'safe': Mode.safe},)"));
    });

    test('an enum renamed by a custom function checks its names when read', () async {
      final output = await generated('''
String upper(String name) => name.toUpperCase();

@ConfigReadable(rename: KeyMapper.of(upper))
enum Level { low, high }
''');

      expect(output, code(r"""
ConfigReader.choice(ConfigReader.string, $distinctKeys([
  ('low', upper('low'), Level.low),
  ('high', upper('high'), Level.high),
]),);
"""));
    });

    test("a union renames tags from class names, but not tags @ConfigName gives or its variants' keys", () async {
      final output = await generated('''
@ConfigReadable(rename: KeyMapper.snake)
sealed class Shape {}

final class BigCircle(final double outerRadius) extends Shape;

@ConfigName('Square')
final class Square(final double side) extends Shape;
''');

      expect(output, code(r"""
ConfigReader.tagged({
  'big_circle': _$BigCircleReader,
  'Square': _$SquareReader,
});
"""));
      expect(output, code(r"cursor.at('outerRadius')"));
    });

    test('a union renamed by a custom function checks its tags when read', () async {
      final output = await generated('''
String upper(String name) => name.toUpperCase();

@ConfigReadable(rename: KeyMapper.of(upper), discriminatorKey: 'type')
sealed class Shape {}

final class Circle(final double radius) extends Shape;
''');

      expect(output, code(r"""
ConfigReader.taggedBy('type', $distinctKeys([
  ('Circle', upper('Circle'), _$CircleReader)
]),);
"""));
    });
  });

  group('rename errors', () {
    test('renames and enum value names are checked where they are declared', () async {
      final error = await errorOf('renames_and_enum_value_names_are_checked');

      expect(error, contains('6 @ConfigReadable problems'));
      expect(error, contains(
        '@ConfigReadable(rename:) only applies to what the generator reads: a builder, an enum or a union',
      ));
      expect(error, contains("values of Mode share a name: 'fast' (fast, quick); give one a @ConfigName"));
      expect(error, contains("variants of Shape share a tag: 'circle' (Circle, CIRCLE); give one a @ConfigName"));
      expect(error, contains('input.dart:17:61: @ConfigField must annotate a parameter of a @ConfigReadable constructor'));
      expect(error, contains('input.dart:17:112: @ConfigField must annotate a parameter of a @ConfigReadable constructor'));
      expect(error, contains(
        'input.dart:19:32: @ConfigName must annotate a parameter of a @ConfigReadable constructor or function, a value of a '
            '@ConfigReadable enum, or a variant of a @ConfigReadable union or one of its constructors',
      ));
    });

    test('parameters must read different keys', () async {
      final error = await errorOf('parameters_must_read_different_keys');

      expect(error, contains("Server: 1 key is read by more than one parameter"));
      expect(error, contains("'host_name' (hostName, alias)"));
    });
  });
}
