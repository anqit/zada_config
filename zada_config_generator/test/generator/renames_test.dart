import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('renames', () {
    test('a built-in rule renames parameter keys while generating, but not keys @ConfigKey gives', () async {
      final output = await generated('''
@ConfigSchema(rename: KeyMapper.kebab)
class Server(final String hostName, @ConfigKey('PORT') final int portNumber);
''');

      expect(output, code(r"cursor.at('host-name').read(ConfigReader.string)"));
      expect(output, code(r"cursor.at('PORT').read(ConfigReader.integer)"));
    });

    test('a custom function is called by the generated code', () async {
      final output = await generated('''
String upper(String name) => name.toUpperCase();

abstract final class Names {
  static String lower(String name) => name.toLowerCase();
}

@ConfigSchema(rename: KeyMapper.of(upper))
class Server(final String hostName);

@ConfigSchema(rename: KeyMapper.of(Names.lower))
Client client(String baseUrl) => Client(baseUrl);

class Client(final String baseUrl);
''');

      expect(output, code(r"cursor.at(upper('hostName')).read(ConfigReader.string)"));
      expect(output, code(r"cursor.at(Names.lower('baseUrl')).read(ConfigReader.string)"));
    });

    test('a chain applies its built-in steps while generating, up to the first custom one', () async {
      final output = await generated('''
String trimmed(String name) => name.substring(1);

@ConfigSchema(rename: KeyMapper.screamingSnake)
class Loud(final String hostName);

@ConfigSchema(rename: KeyMapper.chain([ KeyMapper.pascal, KeyMapper.upper ]))
class Joined(final String hostName);

@ConfigSchema(rename: KeyMapper.chain([ KeyMapper.snake, KeyMapper.of(trimmed) ]))
class Trimmed(final String hostName);

@ConfigSchema(rename: KeyMapper.chain([ KeyMapper.of(trimmed), KeyMapper.chain([ KeyMapper.kebab, KeyMapper.upper ]) ]))
class Mixed(final String xHostName);
''');

      expect(output, code(r"cursor.at('HOST_NAME')"));
      expect(output, code(r"cursor.at('HOSTNAME')"));
      expect(output, code(r"cursor.at(trimmed('host_name'))"));
      expect(output, code(r"cursor.at(KeyMapper.upper(KeyMapper.kebab(trimmed('xHostName'))))"));
    });

    test("a schema's rule doesn't apply to the schemas it reads", () async {
      final output = await generated('''
@ConfigSchema()
class Inner(final int someValue);

@ConfigSchema(rename: KeyMapper.snake)
class Outer(final Inner innerValue);
''');

      expect(output, code(r"cursor.at('inner_value').read($InnerReader)"));
      expect(output, code(r"cursor.at('someValue').read(ConfigReader.integer)"));
    });

    test('an enum reads renamed values, and values @ConfigKey names', () async {
      final output = await generated('''
@ConfigSchema(rename: KeyMapper.kebab)
enum Theme { darkMode, @ConfigKey('hc') highContrast }
''');

      expect(output, code(r"""
final ConfigReader<Theme> $ThemeReader = ConfigReader.choice(ConfigReader.string, {
  'dark-mode': Theme.darkMode,
  'hc': Theme.highContrast
},);
"""));
    });

    test('an enum with a rename or a @ConfigKey is read by its names, even ones that come out unchanged', () async {
      final output = await generated('''
@ConfigSchema(rename: KeyMapper.lower)
enum Level { low, high }

@ConfigSchema()
enum Mode { fast, @ConfigKey('safe') safe }
''');

      expect(output, code(r"ConfigReader.choice(ConfigReader.string, {'low': Level.low, 'high': Level.high},)"));
      expect(output, code(r"ConfigReader.choice(ConfigReader.string, {'fast': Mode.fast, 'safe': Mode.safe},)"));
    });

    test('an enum renamed by a custom function checks its names when read', () async {
      final output = await generated('''
String upper(String name) => name.toUpperCase();

@ConfigSchema(rename: KeyMapper.of(upper))
enum Level { low, high }
''');

      expect(output, code(r"""
ConfigReader.choice(ConfigReader.string, $distinctKeys([
  ('low', upper('low'), Level.low),
  ('high', upper('high'), Level.high),
]),);
"""));
    });

    test("a union renames tags from class names, but not discriminators or its variants' keys", () async {
      final output = await generated('''
@ConfigSchema(rename: KeyMapper.snake)
sealed class Shape {}

final class BigCircle(final double outerRadius) extends Shape;

@ConfigSchema(discriminator: 'Square')
final class Square(final double side) extends Shape;
''');

      expect(output, code(r"""
ConfigReader.tagged({
  'big_circle': _$BigCircleReader,
  'Square': $SquareReader,
});
"""));
      expect(output, code(r"cursor.at('outerRadius')"));
    });

    test('a union renamed by a custom function checks its tags when read', () async {
      final output = await generated('''
String upper(String name) => name.toUpperCase();

@ConfigSchema(rename: KeyMapper.of(upper), discriminatorKey: 'type')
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
    test('rename and enum value keys are checked where they are declared', () async {
      final error = await errorOf('renames_and_enum_value_keys_are_checked');

      expect(error, contains('6 @ConfigSchema problems'));
      expect(error, contains(
        '@ConfigSchema(rename:) only applies to what the generator reads: a schema, an enum or a union',
      ));
      expect(error, contains("values of Mode share a name: 'fast' (fast, quick); give one a @ConfigKey"));
      expect(error, contains("variants of Shape share a tag: 'circle' (Circle, CIRCLE); give one a discriminator"));
      expect(error, contains('@ConfigKey on enum value low can only set its config name; remove required:'));
      expect(error, contains(
        '@ConfigKey on enum value high can only set its config name; give it a key and remove reader:, defaultValue:',
      ));
      expect(error, contains(
        '@ConfigKey must annotate a parameter of a @ConfigSchema constructor or function, or a value of a @ConfigSchema enum',
      ));
    });

    test('parameters must read different keys', () async {
      final error = await errorOf('parameters_must_read_different_keys');

      expect(error, contains("Server: 1 key is read by more than one parameter"));
      expect(error, contains("'host_name': hostName, alias"));
    });
  });
}
