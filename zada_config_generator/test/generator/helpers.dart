import 'dart:async';
import 'dart:io';

import 'package:build/build.dart';
import 'package:build_test/build_test.dart';
import 'package:test/test.dart';
import 'package:zada_config/zada_config.dart';
import 'package:zada_config_generator/builder.dart';

/// The inputs of one test file's generator tests, in `test/inputs/[file]/`. A test's input is named after the test,
/// unless `inputName:` names another; either name becomes a file name with [slug]. An input is a single library,
/// `<slug>.dart`, or a directory, `<slug>/`, holding `input.dart` and the libraries it uses. Each input is built once,
/// and an input that no test uses fails the file.
final class Inputs {
  Inputs(this.file) {
    tearDownAll(_checkUsed);
  }

  final String file;
  final _used = <String>{};
  final _builds = <String, Future<TestBuilderResult>>{};

  /// A test of the code generated for its input, which must build without errors.
  void output(String name, FutureOr<void> Function(String output) body, { String? inputName }) =>
      build(name, inputName: inputName, (result) {
        expect(result.errors, isEmpty);
        final output = result.readerWriter.testing.readString(
          AssetId('a', '.dart_tool/build/generated/a/lib/input.config_reader.g.part'),
        );
        return body(output.replaceAll(_whitespace, ''));
      });

  /// A test of the errors from building its input, which must fail.
  void error(String name, FutureOr<void> Function(String error) body, { String? inputName }) =>
      build(name, inputName: inputName, (result) {
        expect(result.succeeded, isFalse);
        return body(result.errors.join('\n'));
      });

  /// A test of the result of building its input.
  void build(String name, FutureOr<void> Function(TestBuilderResult result) body, { String? inputName }) {
    final input = slug(inputName ?? name);
    _used.add(input);
    test(name, () async => body(await (_builds[input] ??= _build(input))));
  }

  /// The libraries of [input], by their asset path, and the build of them all.
  Future<TestBuilderResult> _build(String input) async {
    final readerWriter = TestReaderWriter(rootPackage: 'a');
    await readerWriter.testing.loadIsolateSources();
    return testBuilder(configReaderBuilder(BuilderOptions.empty), _sources(input), rootPackage: 'a', readerWriter: readerWriter);
  }

  Map<String, String> _sources(String input) {
    final library = File('test/inputs/$file/$input.dart');
    final directory = Directory('test/inputs/$file/$input');
    return switch ((library.existsSync(), directory.existsSync())) {
      (true, false) => { 'a|lib/input.dart': library.readAsStringSync() },
      (false, true) => {
        for (final source in directory.listSync().whereType<File>())
          if (source.path.endsWith('.dart')) 'a|lib/${source.uri.pathSegments.last}': source.readAsStringSync(),
      },
      (true, true) => fail('input $input is both ${library.path} and ${directory.path}; keep one'),
      (false, false) => fail('no input $input: expected ${library.path}, or ${directory.path}/input.dart'),
    };
  }

  void _checkUsed() {
    final unused = [
      for (final entry in Directory('test/inputs/$file').listSync())
        if (entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty).replaceAll(RegExp(r'\.dart$'), '') case final input
            when !_used.contains(input))
          entry.path,
    ];
    if (unused.isNotEmpty) {
      fail('inputs that no test uses: ${unused.join(', ')}');
    }
  }
}

/// The file name for an input or test [name]: snake case, without apostrophes.
String slug(String name) => KeyMapper.snake(name.replaceAll("'", ''));

final _whitespace = RegExp(r'\s');

/// Matches generated output that contains [code], ignoring whitespace.
Matcher code(String code) => contains(code.replaceAll(_whitespace, ''));
