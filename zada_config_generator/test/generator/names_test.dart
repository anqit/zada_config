import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  final inputs = Inputs('names');

  group('names', () {
    inputs.output('zada_config is written through its prefix', (output) {
      expect(output, code(r'final z.ConfigReader<Server> $ServerReader = z.ConfigReader.configMap.mapResultWithCursor((cursor, _) {'));
      expect(output, code(r"cursor.at('host').read(z.ConfigReader.string)"));
      expect(output, code(r"cursor.at('modes').read(z.ConfigReader.listOf(z.ConfigReader.byName<Mode>(Mode.values)).withDefault(const [])"));
      expect(output, code(
        r"cursor.at('PORT').read(z.ConfigReader.integer.withDefault(80, fallbackWhen: z.ConfigFallbackBehavior.whenNull",
      ));
      expect(output, code(r'return z.Success(Idle());'));
    });

    inputs.output("zada_config's helper for computed names is written through its prefix", (output) {
      expect(output, code(r"z.ConfigReader.choice(z.ConfigReader.string, z.$distinctKeys(["));
    });

    inputs.error('zada_config needs an import for the names used by generated code', (error) {
      expect(error, contains('Server: ConfigReader (package:zada_config/zada_config.dart) needs an import here'));
    });

    inputs.error('extensions used by generated code need to be in scope', (error) {
      expect(error, contains(
        'port (int): ConfigReaderNullableDefaultExtensions (package:zada_config/zada_config.dart) needs an import here',
      ));
    });

    inputs.output('a name hidden by a declaration here is written through another import', (output) {
      expect(output, code(r"cursor.at('timeout').read(r.secondsReader)"));
    });
  });
}
