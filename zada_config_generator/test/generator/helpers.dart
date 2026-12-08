import 'dart:io';

import 'package:build/build.dart';
import 'package:build_test/build_test.dart';
import 'package:test/test.dart';
import 'package:zada_config_generator/builder.dart';

/// Runs the builder on `input.dart` with [input] as its body, alongside [others] in the same package.
Future<TestBuilderResult> buildInput(String input, [ Map<String, String> others = const {} ]) async {
  final readerWriter = TestReaderWriter(rootPackage: 'a');
  await readerWriter.testing.loadIsolateSources();
  final (imports, body) = _splitImports(input);

  return testBuilder(
    configReaderBuilder(BuilderOptions.empty),
    {
      'a|lib/input.dart': [
        if (!imports.any((i) => i.contains('package:zada_config/'))) "import 'package:zada_config/zada_config.dart';",
        ...imports,
        "part 'input.g.dart';",
        body,
      ].join('\n'),
      for (final MapEntry(:key, :value) in others.entries) 'a|lib/$key': value,
    },
    generateFor: { 'a|lib/input.dart' },
    rootPackage: 'a',
    readerWriter: readerWriter,
  );
}

(List<String>, String) _splitImports(String source) {
  final lines = source.split('\n');
  final imports = lines.takeWhile((l) => l.startsWith('import ')).toList();
  return (imports, lines.skip(imports.length).join('\n'));
}

/// The code generated for [input], without whitespace; see [code].
Future<String> generated(String input, [ Map<String, String> others = const {} ]) async {
  final result = await buildInput(input, others);
  expect(result.errors, isEmpty);
  final output = result.readerWriter.testing.readString(AssetId('a', '.dart_tool/build/generated/a/lib/input.config_reader.g.part'));
  return output.replaceAll(_whitespace, '');
}

final _whitespace = RegExp(r'\s');

/// Matches [generated] output that contains [code], ignoring whitespace.
Matcher code(String code) => contains(code.replaceAll(_whitespace, ''));

/// `readers.dart`, which declares a reader for `Seconds`.
const secondsReader = '''
import 'package:zada_config/zada_config.dart';

class Seconds(final int value);

@ConfigReadable()
final ConfigReader<Seconds> secondsReader = ConfigReader.integer.map(Seconds.new);
''';

/// Runs the builder on the files in `test/errors/[fixture]`.
Future<TestBuilderResult> buildFixture(String fixture) async {
  final readerWriter = TestReaderWriter(rootPackage: 'a');
  await readerWriter.testing.loadIsolateSources();

  return testBuilder(
    configReaderBuilder(BuilderOptions.empty),
    {
      for (final file in Directory('test/errors/$fixture').listSync().whereType<File>())
        if (file.path.endsWith('.dart')) 'a|lib/${file.uri.pathSegments.last}': file.readAsStringSync(),
    },
    rootPackage: 'a',
    readerWriter: readerWriter,
  );
}

/// The errors from building [fixture], which must fail.
Future<String> errorOf(String fixture) async {
  final result = await buildFixture(fixture);
  expect(result.succeeded, isFalse);
  return result.errors.join('\n');
}
