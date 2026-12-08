import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('names', () {
    test('zada_config is written through its prefix', () async {
      final output = await generated('''
import 'package:zada_config/zada_config.dart' as z;

enum Mode { fast, safe }

@z.ConfigReadable()
class Server(
  final String host, [
  final List<Mode> modes = const [],
  @z.ConfigName('PORT') @z.ConfigField(useDefault: z.ConfigFallbackBehavior.whenNull) final int port = 80,
]);

@z.ConfigReadable()
class Idle();
''');

      expect(output, code(r'final z.ConfigReader<Server> $ServerReader = z.ConfigReader.configMap.mapResultWithCursor((cursor, _) {'));
      expect(output, code(r"cursor.at('host').read(z.ConfigReader.string)"));
      expect(output, code(r"cursor.at('modes').read(z.ConfigReader.listOf(z.ConfigReader.byName<Mode>(Mode.values)).withDefault(const [])"));
      expect(output, code(
        r"cursor.at('PORT').read(z.ConfigReader.integer.withDefault(80, fallbackWhen: z.ConfigFallbackBehavior.whenNull",
      ));
      expect(output, code(r'return z.Success(Idle());'));
    });

    test("zada_config's helper for computed names is written through its prefix", () async {
      final output = await generated('''
import 'package:zada_config/zada_config.dart' as z;

String upper(String name) => name.toUpperCase();

@z.ConfigReadable(rename: z.KeyMapper.of(upper))
enum Level { low }
''');

      expect(output, code(r"z.ConfigReader.choice(z.ConfigReader.string, z.$distinctKeys(["));
    });

    test('zada_config needs an import for what generated code uses', () async {
      final error = await errorOf('zada_config_needs_an_import');

      expect(error, contains('Server: ConfigReader (package:zada_config/zada_config.dart) needs an import here'));
    });

    test('extensions that generated code uses need to be in scope', () async {
      final error = await errorOf('zada_config_extensions_need_an_import');

      expect(error, contains(
        'port (int): ConfigReaderNullableDefaultExtensions (package:zada_config/zada_config.dart) needs an import here',
      ));
    });

    test('a name hidden by a declaration here is written through another import', () async {
      final output = await generated('''
import 'readers.dart';
import 'readers.dart' as r;

final secondsReader = 0;

@ConfigReadable()
class Uses(final Seconds timeout);
''', {
        'readers.dart': secondsReader,
      });

      expect(output, code(r"cursor.at('timeout').read(r.secondsReader)"));
    });
  });
}
