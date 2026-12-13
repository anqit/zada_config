import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  final inputs = Inputs('fields');

  group('fields', () {
    inputs.output('built-in types, nullables, defaults and keys', (output) {
      expect(output, code("cursor.at('host').read(ConfigReader.string)"));
      expect(output, code("cursor.at('port').read(ConfigReader.integer.nullable)"));
      expect(output, code("cursor.at('timeout').read(ConfigReader.doubleReader.withDefault(2.5))"));
      expect(output, code('Server(\$host, \$port, \$timeout,)'));
      expect(output, code("cursor.at('is-on').read(ConfigReader.boolean)"));
      expect(output, code("cursor.at('link').read(ConfigReader.uri.optional)"));
      expect(output, code('Flags(on: \$on, link: \$link)'));
    });

    inputs.output('raw maps and lists use the built-in raw readers', (output) {
      expect(output, code(r"cursor.at('map').read(ConfigReader.rawMap)"));
      expect(output, code(r"cursor.at('list').read(ConfigReader.rawList)"));
      expect(output, code(r"cursor.at('objects').read(ConfigReader.rawMap)"));
    });

    inputs.output('builder readers read a map', (output) {
      expect(output, code(r'final ConfigReader<Server> $ServerReader = ConfigReader.configMap.mapResultWithCursor((cursor, _) {'));
      expect(output, code('Server(\$port)); });'));
    });

    inputs.output('nested builders use their generated reader', (output) {
      expect(output, code(r"cursor.at('inner').read($InnerReader)"));
    });

    inputs.output('nested builders resolve regardless of declaration or build order', (output) {
      expect(output, code(r"cursor.at('inner').read($InnerReader)"));
      expect(output, code(r"cursor.at('later').read($LaterReader)"));
    });
  });

  group('config keys', () {
    inputs.output('defaultValue, useDefault and required', (output) {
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

    inputs.error('defaults are checked', (error) {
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
