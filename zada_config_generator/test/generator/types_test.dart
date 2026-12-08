import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  final inputs = Inputs('types');

  group('enums', () {
    inputs.output('are read by name, through the prefix they are imported with', (output) {
      expect(output, code(r"cursor.at('level').read(ConfigReader.byName<Level>(Level.values))"));
      expect(output, code(r"cursor.at('mode').read(ConfigReader.byName<m.Mode>(m.Mode.values))"));
      expect(output, code(r"cursor.at('levels').read(ConfigReader.listOf(ConfigReader.byName<Level>(Level.values)))"));
      expect(output, code(r"cursor.at('fallback').read(ConfigReader.byName<Level>(Level.values).optional)"));
    });

    inputs.output('an enum reached through a typedef is read through the typedef', (output) {
      expect(output, code(r"cursor.at('mode').read(ConfigReader.byName<Shade>(Shade.values))"));
      expect(output, code(r"cursor.at('modes').read(ConfigReader.listOf(ConfigReader.byName<Shade>(Shade.values)))"));
    });

    inputs.output('a declared reader for an enum is used over reading by name', (output) {
      expect(output, code(r"cursor.at('level').read(levelReader)"));
    });

    inputs.output('an annotated enum has a reader of its own, used by default', (output) {
      expect(output, code(r"final ConfigReader<Level> $LevelReader = ConfigReader.byName<Level>(Level.values,);"));
      expect(output, code(r"final ConfigReader<Mode> $ModeReader$strict = ConfigReader.byName<Mode>(Mode.values,);"));
      expect(output, code(r"cursor.at('level').read($LevelReader)"));
      expect(output, code(r"cursor.at('levels').read(ConfigReader.listOf($LevelReader))"));
      expect(output, code(r"cursor.at('mode').read($ModeReader$strict)"));
    });

    inputs.output('an enum variant can be tagged with @ConfigName, with or without a reader of its own', (output) {
      expect(output, code(r"'preset': ConfigReader.byName<Preset>(Preset.values),"));
      expect(output, code(r"'mode': $ModeReader,"));
    });

    inputs.error('an annotated enum takes no discriminatorKey, and a @ConfigName only when it is a variant', (error) {
      expect(error, contains('2 @ConfigReadable problems'));
      expect(error, contains('package:a/input.dart:4:6: @ConfigReadable(discriminatorKey:) only applies to a sealed class'));
      expect(error, contains('package:a/input.dart:8:6: @ConfigName must annotate a parameter'));
    });

    inputs.error('an enum needs an import to be read by name', (error) {
      expect(error, contains(
        'mode (Mode): Mode (package:a/modes.dart) needs an import here',
      ));
    });
  });

  group('collections', () {
    inputs.output('lists and maps with string keys are read with their items\' readers', (output) {
      expect(output, code(r"cursor.at('servers').read(ConfigReader.listOf($ServerReader))"));
      expect(output, code(r"cursor.at('byName').read(ConfigReader.mapOf($ServerReader))"));
      expect(output, code(r"cursor.at('ports').read(ConfigReader.listOf(ConfigReader.integer.nullable))"));
      expect(output, code(r"cursor.at('groups').read(ConfigReader.listOf(ConfigReader.listOf(ConfigReader.string)))"));
      expect(output, code(r"cursor.at('tags').read(ConfigReader.listOf(ConfigReader.string).nullable)"));
      expect(output, code(r"cursor.at('weights').read(ConfigReader.mapOf(ConfigReader.doubleReader).withDefault(const {})"));
    });

    inputs.output('sets are read with setOf, and iterables as lists', (output) {
      expect(output, code(r"cursor.at('tags').read(ConfigReader.setOf(ConfigReader.string))"));
      expect(output, code(r"cursor.at('ports').read(ConfigReader.listOf(ConfigReader.integer))"));
      expect(output, code(r"cursor.at('groups').read(ConfigReader.mapOf(ConfigReader.setOf(ConfigReader.integer.nullable)),)"));
    });

    inputs.output('a declared reader for a collection is used over a derived one', (output) {
      expect(output, code(r"cursor.at('ports').read(csv)"));
    });

    inputs.error('collection items need a reader', (error) {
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
