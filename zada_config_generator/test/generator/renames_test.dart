import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  final inputs = Inputs('renames');

  group('renames', () {
    inputs.output('a built-in rule renames parameter keys while generating, but not keys @ConfigName gives', (output) {
      expect(output, code(r"cursor.at('host-name').read(ConfigReader.string)"));
      expect(output, code(r"cursor.at('PORT').read(ConfigReader.integer)"));
    });

    inputs.output('@ConfigName overrides the rename while @ConfigField still applies', (output) {
      expect(output, code(r"cursor.at('host_name').read(ConfigReader.string)"));
      expect(output, code(r"cursor.at('PORT').read(ConfigReader.integer.withDefault(80))"));
      expect(output, code(r"cursor.at('region_name').read(ConfigReader.string.nullable)"));
    });

    inputs.output('a custom function is called by the generated code', (output) {
      expect(output, code(r"cursor.at(upper('hostName')).read(ConfigReader.string)"));
      expect(output, code(r"cursor.at(Names.lower('baseUrl')).read(ConfigReader.string)"));
    });

    inputs.output('a chain applies its built-in steps while generating, up to the first custom one', (output) {
      expect(output, code(r"cursor.at('HOST_NAME')"));
      expect(output, code(r"cursor.at('HOSTNAME')"));
      expect(output, code(r"cursor.at(trimmed('host_name'))"));
      expect(output, code(r"cursor.at(KeyMapper.upper(KeyMapper.kebab(trimmed('xHostName'))))"));
    });

    inputs.output("a builder's rule doesn't apply to the builders it reads", (output) {
      expect(output, code(r"cursor.at('inner_value').read($InnerReader)"));
      expect(output, code(r"cursor.at('someValue').read(ConfigReader.integer)"));
    });

    inputs.output('an enum reads renamed values, and values @ConfigName names', (output) {
      expect(output, code(r"""
final ConfigReader<Theme> $ThemeReader = ConfigReader.choice(ConfigReader.string, {
  'dark-mode': Theme.darkMode,
  'hc': Theme.highContrast
},);
"""));
    });

    inputs.output('an enum with a rename or a @ConfigName is read by its names, even ones that come out unchanged', (output) {
      expect(output, code(r"ConfigReader.choice(ConfigReader.string, {'low': Level.low, 'high': Level.high},)"));
      expect(output, code(r"ConfigReader.choice(ConfigReader.string, {'fast': Mode.fast, 'safe': Mode.safe},)"));
    });

    inputs.output('an enum renamed by a custom function checks its names when read', (output) {
      expect(output, code(r"""
ConfigReader.choice(ConfigReader.string, $distinctKeys([
  ('low', upper('low'), Level.low),
  ('high', upper('high'), Level.high),
]),);
"""));
    });

    inputs.output("a union renames tags from class names, but not tags @ConfigName gives or its variants' keys", (output) {
      expect(output, code(r"""
ConfigReader.tagged({
  'big_circle': _$BigCircleReader,
  'Square': _$SquareReader,
});
"""));
      expect(output, code(r"cursor.at('outerRadius')"));
    });

    inputs.output('a union renamed by a custom function checks its tags when read', (output) {
      expect(output, code(r"""
ConfigReader.taggedBy('type', $distinctKeys([
  ('Circle', upper('Circle'), _$CircleReader)
]),);
"""));
    });
  });

  group('rename errors', () {
    inputs.error('renames and enum value names are checked where they are declared', (error) {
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

    inputs.error('parameters must read different keys', (error) {
      expect(error, contains("Server: 1 key is read by more than one parameter"));
      expect(error, contains("'host_name' (hostName, alias)"));
    });
  });
}
