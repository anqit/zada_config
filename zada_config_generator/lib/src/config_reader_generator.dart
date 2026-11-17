import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type_system.dart';
import 'package:build/build.dart';
import 'package:source_gen/source_gen.dart';

import 'library_readers.dart';
import 'reader_scope.dart';

final class const ConfigReaderGenerator() extends Generator {
  @override
  Future<String> generate(LibraryReader library, BuildStep buildStep) async {
    final readers = LibraryReaders.of(library.element)..throwProblems();
    return switch (readers.schemas) {
      [] => '',
      final schemas => await _generateAll(schemas, ReaderScope.of(library.element), buildStep),
    };
  }

  static Future<String> _generateAll(List<Schema> schemas, ReaderScope scope, BuildStep buildStep) async => [
    for (final schema in schemas) await _generate(schema, scope, buildStep),
  ].join('\n\n');

  static Future<String> _generate(Schema schema, ReaderScope scope, BuildStep buildStep) async {
    final className = schema.element.displayName;
    final lookups = [ for (final parameter in schema.constructor.formalParameters) (parameter, scope.lookup(parameter)) ];

    final unresolved = lookups.where((l) => l.$2 is! Found).toList();
    if (unresolved.isNotEmpty) {
      final global = await globalReaders(buildStep);
      final typeSystem = schema.element.library.typeSystem;
      throw InvalidGenerationSource(
        [
          '$className: ${unresolved.length} ${unresolved.length == 1 ? 'parameter has' : 'parameters have'} no reader',
          for (final (parameter, lookup) in unresolved) '  ${_describe(parameter, lookup, scope, global, typeSystem)}',
        ].join('\n'),
        element: schema.constructor,
      );
    }

    final fields = [
      for (final (parameter, lookup) in lookups) _Field(parameter, keyOf(parameter), (lookup as Found).reader.expression),
    ];
    final call = switch (schema.constructor.name) {
      null || 'new' => className,
      final name => '$className.$name',
    };

    final buffer = StringBuffer()
      ..writeln('final ConfigReader<$className> ${schema.readerName} = ConfigReader((cursor) {');
    for (final field in fields) {
      buffer.writeln('  final ${field.local} = ${field.readExpression};');
    }
    buffer
      ..writeln('  return ${_combine(fields, call)};')
      ..writeln('});');

    return buffer.toString();
  }

  /// The result of calling [call] with every field's value, failing with every field's failures.
  static String _combine(List<_Field> fields, String call) => switch (fields) {
    [] => 'Success(${_call(fields, call)})',
    [ final field ] => '${field.local}.map((${field.local}) => ${_call(fields, call)})',
    _ => '${_zipped(fields)}.map((z) => switch (z) { ${_pattern(fields)} => ${_call(fields, call)}, })',
  };

  static String _call(List<_Field> fields, String call) =>
      '$call(${fields.map((field) => field.argument).join(', ')})';

  /// `$a.zip($b).zip($c)` over [fields] in order.
  static String _zipped(List<_Field> fields) =>
      fields.fold('', (zipped, field) => switch (zipped) {
        '' => field.local,
        _ => '$zipped.zip(${field.local})',
      });

  /// `((final $a, final $b), final $c)`, destructuring the record built by [_zipped].
  static String _pattern(List<_Field> fields) =>
      fields.fold('', (pattern, field) => switch (pattern) {
        '' => 'final ${field.local}',
        _ => '($pattern, final ${field.local})',
      });

  static String _describe(
    FormalParameterElement parameter,
    Lookup lookup,
    ReaderScope scope,
    List<Reader> global,
    TypeSystem typeSystem,
  ) {
    final type = parameter.type.getDisplayString();
    final subject = '${parameter.displayName} ($type)';
    String locations(Iterable<Reader> readers) => readers.map((r) => r.location).join(', ');

    return switch (lookup) {
      Found() => subject,
      Ambiguous(:final candidates) =>
          '$subject: multiple readers in scope: ${candidates.map((c) => c.expression).join(', ')}',
      UnknownName(:final name) => switch (global.where((r) => r.name == name)) {
        final found when found.isNotEmpty => "$subject: reader '$name' is not in scope; found ${locations(found)}, import it here",
        _ => "$subject: no @ConfigSchema(name: '$name') found",
      },
      WrongType(:final reader) => "$subject: reader '${reader.name}' (${reader.location}) reads ${reader.typeName}, not $type",
      Missing() => switch ((
        scope.namedFor(parameter),
        global.where((r) => r.name == null && accepts(typeSystem, parameter, r)),
      )) {
        (final named, _) when named.isNotEmpty =>
            '$subject: no default reader; named readers in scope: ${named.map((r) => r.name).join(', ')}'
                ' - pick one with @ConfigKey(reader: ...)',
        (_, final found) when found.isNotEmpty => '$subject: not in scope; found ${locations(found)}, import it here',
        _ => '$subject: annotate the type or a ConfigReader<${type.replaceAll('?', '')}> with @ConfigSchema',
      },
    };
  }
}

final class const _Field(
  final FormalParameterElement parameter,
  final String key,
  final String readerExpression,
) {
  String get local => '\$${parameter.displayName}';

  String get readExpression {
    final at = "cursor.at('${_escape(key)}')";
    final nullable = parameter.type.nullabilitySuffix == NullabilitySuffix.question;
    return switch ((nullable, parameter.defaultValueCode)) {
      (_, final defaultCode?) => '$at.maybeRead($readerExpression).map((v) => v ?? $defaultCode)',
      (true, null) => '$at.maybeRead($readerExpression)',
      (false, null) => '$at.read($readerExpression)',
    };
  }

  String get argument => switch (parameter.isNamed) {
    true => '${parameter.displayName}: $local',
    false => local,
  };

  static String _escape(String key) => key.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$');
}
