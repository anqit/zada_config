import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('enums', () {
    test('are read by name, through the prefix they are imported with', () async {
      final output = await generated(
        '''
import 'modes.dart' as m;

enum Level { low, high }

@ConfigSchema()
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

@ConfigSchema()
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

@ConfigSchema()
final ConfigReader<Level> levelReader = ConfigReader.integer.map((i) => Level.values[i]);

@ConfigSchema()
class Uses(final Level level);
''');

      expect(output, code(r"cursor.at('level').read(levelReader)"));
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
@ConfigSchema()
class Server(final String host);

@ConfigSchema()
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

    test('a declared reader for a collection is used over a derived one', () async {
      final output = await generated('''
@ConfigSchema()
final ConfigReader<List<int>> csv = ConfigReader.string.map((s) => s.split(',').map(int.parse).toList());

@ConfigSchema()
class Uses(final List<int> ports);
''');

      expect(output, code(r"cursor.at('ports').read(csv)"));
    });

    test('collection items need a reader', () async {
      final error = await errorOf('collection_items_need_a_reader');

      expect(error, contains(
        'list (List<Unknown>): no reader for its items (Unknown): '
        'annotate the type or a ConfigReader<Unknown> with @ConfigSchema',
      ));
      expect(error, contains(
        'nested (Map<String, List<Unknown>>): no reader for its values (List<Unknown>): '
        'no reader for its items (Unknown): annotate the type or a ConfigReader<Unknown> with @ConfigSchema',
      ));
      expect(error, contains(
        'keyed (Map<int, String>): annotate the type or a ConfigReader<Map<int, String>> with @ConfigSchema',
      ));
    });
  });
}
