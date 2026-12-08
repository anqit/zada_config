import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('enums', () {
    test('are read by name, through the prefix they are imported with', () async {
      final output = await generated(
        '''
import 'modes.dart' as m;

enum Level { low, high }

@ConfigReadable()
class Uses(final Level level, final m.Mode mode, final List<Level> levels, [ final Level? fallback, ]);
''',
        { 'modes.dart': 'enum Mode { fast, safe }\n' },
      );

      expect(output, code(r"cursor.at('level').read(ConfigReader.byName<Level>(Level.values))"));
      expect(output, code(r"cursor.at('mode').read(ConfigReader.byName<m.Mode>(m.Mode.values))"));
      expect(output, code(r"cursor.at('levels').read(ConfigReader.listOf(ConfigReader.byName<Level>(Level.values)))"));
      expect(output, code(r"cursor.at('fallback').read(ConfigReader.byName<Level>(Level.values).optional)"));
    });

    test('an enum reached through a typedef is read through the typedef', () async {
      final output = await generated(
        '''
import 'shades.dart';

@ConfigReadable()
class Uses(final Shade mode, final List<Shade> modes);
''',
        {
          'modes.dart': 'enum Mode { fast, safe }\n',
          'shades.dart': "import 'modes.dart';\n\ntypedef Shade = Mode;\n",
        },
      );

      expect(output, code(r"cursor.at('mode').read(ConfigReader.byName<Shade>(Shade.values))"));
      expect(output, code(r"cursor.at('modes').read(ConfigReader.listOf(ConfigReader.byName<Shade>(Shade.values)))"));
    });

    test('a declared reader for an enum is used over reading by name', () async {
      final output = await generated('''
enum Level { low, high }

@ConfigReadable()
final ConfigReader<Level> levelReader = ConfigReader.integer.map((i) => Level.values[i]);

@ConfigReadable()
class Uses(final Level level);
''');

      expect(output, code(r"cursor.at('level').read(levelReader)"));
    });

    test('an annotated enum has a reader of its own, used by default', () async {
      final output = await generated('''
@ConfigReadable()
enum Level { low, high }

@ConfigReadable(name: 'strict')
enum Mode { fast, safe }

@ConfigReadable()
class Uses(final Level level, final List<Level> levels, @ConfigField(reader: 'strict') final Mode mode);
''');

      expect(output, code(r"final ConfigReader<Level> $LevelReader = ConfigReader.byName<Level>(Level.values,);"));
      expect(output, code(r"final ConfigReader<Mode> $ModeReader$strict = ConfigReader.byName<Mode>(Mode.values,);"));
      expect(output, code(r"cursor.at('level').read($LevelReader)"));
      expect(output, code(r"cursor.at('levels').read(ConfigReader.listOf($LevelReader))"));
      expect(output, code(r"cursor.at('mode').read($ModeReader$strict)"));
    });

    test('an enum variant can be tagged with @ConfigName, with or without a reader of its own', () async {
      final output = await generated('''
@ConfigReadable()
sealed class Theme {}

@ConfigName('preset')
enum Preset implements Theme { dark, light }

@ConfigReadable()
@ConfigName('mode')
enum Mode implements Theme { fast, safe }
''');

      expect(output, code(r"'preset': ConfigReader.byName<Preset>(Preset.values),"));
      expect(output, code(r"'mode': $ModeReader,"));
    });

    test('an annotated enum takes no discriminatorKey, and a @ConfigName only when it is a variant', () async {
      final error = await errorOf('readable_enums_take_no_union_options');

      expect(error, contains('2 @ConfigReadable problems'));
      expect(error, contains('package:a/input.dart:4:6: @ConfigReadable(discriminatorKey:) only applies to a sealed class'));
      expect(error, contains('package:a/input.dart:8:6: @ConfigName must annotate a parameter'));
    });

    test('an enum needs an import to be read by name', () async {
      final error = await errorOf('enums_need_an_import_to_be_read_by_name');

      expect(error, contains(
        'mode (Mode): Mode (package:a/modes.dart) needs an import here',
      ));
    });
  });

  group('collections', () {
    test('lists and maps with string keys are read with their items\' readers', () async {
      final output = await generated('''
@ConfigReadable()
class Server(final String host);

@ConfigReadable()
class Fleet(
  final List<Server> servers,
  final Map<String, Server> byName,
  final List<int?> ports,
  final List<List<String>> groups,
  final List<String>? tags,
  [ final Map<String, double> weights = const {}, ]
);
''');

      expect(output, code(r"cursor.at('servers').read(ConfigReader.listOf($ServerReader))"));
      expect(output, code(r"cursor.at('byName').read(ConfigReader.mapOf($ServerReader))"));
      expect(output, code(r"cursor.at('ports').read(ConfigReader.listOf(ConfigReader.integer.nullable))"));
      expect(output, code(r"cursor.at('groups').read(ConfigReader.listOf(ConfigReader.listOf(ConfigReader.string)))"));
      expect(output, code(r"cursor.at('tags').read(ConfigReader.listOf(ConfigReader.string).nullable)"));
      expect(output, code(r"cursor.at('weights').read(ConfigReader.mapOf(ConfigReader.doubleReader).withDefault(const {})"));
    });

    test('sets are read with setOf, and iterables as lists', () async {
      final output = await generated('''
@ConfigReadable()
class Uses(final Set<String> tags, final Iterable<int> ports, final Map<String, Set<int?>> groups);
''');

      expect(output, code(r"cursor.at('tags').read(ConfigReader.setOf(ConfigReader.string))"));
      expect(output, code(r"cursor.at('ports').read(ConfigReader.listOf(ConfigReader.integer))"));
      expect(output, code(r"cursor.at('groups').read(ConfigReader.mapOf(ConfigReader.setOf(ConfigReader.integer.nullable)),)"));
    });

    test('a declared reader for a collection is used over a derived one', () async {
      final output = await generated('''
@ConfigReadable()
final ConfigReader<List<int>> csv = ConfigReader.string.map((s) => s.split(',').map(int.parse).toList());

@ConfigReadable()
class Uses(final List<int> ports);
''');

      expect(output, code(r"cursor.at('ports').read(csv)"));
    });

    test('collection items need a reader', () async {
      final error = await errorOf('collection_items_need_a_reader');

      expect(error, contains(
        'list (List<Unknown>): no reader for its items (Unknown): '
        'annotate the type or a ConfigReader<Unknown> with @ConfigReadable',
      ));
      expect(error, contains(
        'nested (Map<String, List<Unknown>>): no reader for its values (List<Unknown>): '
        'no reader for its items (Unknown): annotate the type or a ConfigReader<Unknown> with @ConfigReadable',
      ));
      expect(error, contains(
        'keyed (Map<int, String>): annotate the type or a ConfigReader<Map<int, String>> with @ConfigReadable',
      ));
    });
  });
}
