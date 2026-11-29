import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type_system.dart';
import 'package:build/build.dart';
import 'package:source_gen/source_gen.dart';
import 'package:zada_config/zada_config.dart';

import 'derivation.dart';
import 'library_readers.dart';
import 'reader_scope.dart';

final class const ConfigReaderGenerator() extends Generator {
  @override
  Future<String> generate(LibraryReader library, BuildStep buildStep) async {
    final readers = LibraryReaders.of(library.element)..throwProblems();
    return switch (readers.schemas) {
      [] => '',
      final schemas => await _generateAll(
        schemas,
        Deriver(ReaderScope.of(library.element), library.element.typeSystem),
        buildStep,
      ),
    };
  }

  /// Every schema's reader: a top-level variable, or a getter in its class's extension for an instance method.
  ///
  /// Instance members are called through an explicit `this`, since a bare name in an extension finds top-level
  /// declarations before the members of the class it extends.
  static Future<String> _generateAll(List<Schema> schemas, Deriver deriver, BuildStep buildStep) async {
    final byReceiver = <InterfaceElement?, List<Schema>>{};
    for (final schema in schemas) {
      (byReceiver[schema.receiver] ??= []).add(schema);
    }
    return [
      if (byReceiver.keys.any((receiver) => receiver != null)) '// ignore_for_file: unnecessary_this',
      for (final MapEntry(key: receiver, value: schemas) in byReceiver.entries)
        switch (receiver) {
          null => [ for (final schema in schemas) await _generate(deriver.schema(schema), deriver, buildStep) ].join('\n\n'),
          final owner => [
            'extension ${generatedExtensionName(owner)} on ${owner.displayName} {',
            for (final schema in schemas) await _generate(deriver.schema(schema), deriver, buildStep),
            '}',
          ].join('\n'),
        },
    ].join('\n\n');
  }

  static Future<String> _generate(Build build, Deriver deriver, BuildStep buildStep) async {
    final Build(:schema, :fields) = build;
    final typeSystem = schema.builder.library.typeSystem;

    final unresolved = build.unresolved;
    if (unresolved.isNotEmpty) {
      final global = await globalReaders(buildStep);
      throw InvalidGenerationSource(
        [
          '${schema.label}: ${unresolved.length} ${unresolved.length == 1 ? 'parameter has' : 'parameters have'} no reader',
          for (final (parameter, derivation) in unresolved)
            '  ${_describe(parameter, derivation, schema.receiver, deriver.scope, global, typeSystem)}',
        ].join('\n'),
        element: schema.builder,
      );
    }

    final generated = [
      for (final (parameter, derivation) in fields)
        _Field(
          parameter,
          keyOf(parameter),
          derivation.expression!,
          typeSystem.isNullable(parameter.type),
          useDefaultOf(parameter),
          await _configDefault(parameter, buildStep),
          requiredOf(parameter),
        ),
    ];

    final invalid = [ for (final field in generated) ?field.problem(typeSystem) ];
    if (invalid.isNotEmpty) {
      throw InvalidGenerationSource(
        [
          '${schema.label}: ${invalid.length} ${invalid.length == 1 ? 'parameter has' : 'parameters have'} an invalid default',
          for (final problem in invalid) '  $problem',
        ].join('\n'),
        element: schema.builder,
      );
    }

    final type = 'ConfigReader<${schema.reader.typeName}>';
    final buffer = StringBuffer()
      ..writeln(switch (schema.receiver) {
        null => 'final $type ${schema.readerName} = ConfigReader((cursor) {',
        _ => '$type get ${schema.readerName} => ConfigReader((cursor) {',
      });
    for (final field in generated) {
      buffer.writeln('  final ${field.local} = ${field.readExpression};');
    }
    buffer
      ..writeln('  return ${_combine(generated, schema.invocation)};')
      ..writeln("})${schema.nullable ? '.notNullNode' : '.notNull'};");

    return buffer.toString();
  }

  /// The `defaultValue:` argument of [parameter]'s `@ConfigKey`, or `null` when it has none.
  static Future<Expression?> _configDefault(FormalParameterElement parameter, BuildStep buildStep) async {
    final metadata = switch (await buildStep.resolver.astNodeFor(parameter.firstFragment, resolve: true)) {
      final FormalParameter parameter => parameter.metadata,
      _ => const <Annotation>[],
    };
    return [
      for (final annotation in metadata)
        if (isConfigKey(annotation.elementAnnotation?.computeConstantValue()))
          for (final argument in annotation.arguments?.arguments ?? const <Argument>[])
            if (argument case NamedArgument(name: Token(lexeme: 'defaultValue'), :final argumentExpression))
              argumentExpression,
    ].firstOrNull;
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
    Derivation derivation,
    InterfaceElement? receiver,
    ReaderScope scope,
    List<Reader> global,
    TypeSystem typeSystem,
  ) {
    final target = targetOf(parameter, typeSystem);
    return '${parameter.displayName} (${target.display}): '
        '${_reason(target, derivation, receiver, scope, global, typeSystem)}';
  }

  /// Why [derivation] found no reader for [target].
  static String _reason(
    Target target,
    Derivation derivation,
    InterfaceElement? receiver,
    ReaderScope scope,
    List<Reader> global,
    TypeSystem typeSystem,
  ) {
    String locations(Iterable<Reader> readers) => readers.map((r) => r.location).join(', ');

    final type = target.display;
    return switch (derivation) {
      Declared() || Build() => throw StateError('only unresolved derivations are described'),
      Ambiguous(:final candidates) => 'multiple readers in scope: ${candidates.map((c) => c.expression).join(', ')}',
      UnknownName(:final name) => switch (global.where((r) => r.name == name)) {
        final found when found.isNotEmpty => "reader '$name' is not in scope; found ${locations(found)}, import it here",
        _ => "no @ConfigSchema(name: '$name') found",
      },
      WrongType(:final reader) => "reader '${reader.name}' (${reader.location}) reads ${reader.typeName}, not $type",
      OtherReceiver(:final reader) => "reader '${reader.name}' (${reader.location}) ${_onlyOn(reader)}",
      Collection(:final kind, :final item, :final items) =>
          'no reader for its ${kind.role} (${item.display}): ${_reason(item, items, receiver, scope, global, typeSystem)}',
      Missing() => switch ((
        scope.namedFor(target, receiver),
        global.where((r) => r.name == null && accepts(typeSystem, target, r)).toList(),
      )) {
        (final named, _) when named.isNotEmpty =>
            'no default reader; named readers in scope: ${named.map((r) => r.name).join(', ')}'
                ' - pick one with @ConfigKey(reader: ...)',
        (_, final found) when found.any((r) => r.usableOn(receiver)) =>
            'not in scope; found ${locations(found.where((r) => r.usableOn(receiver)))}, import it here',
        (_, [ final reader, ... ]) => '${reader.location} ${_onlyOn(reader)}',
        _ => 'annotate the type or a ConfigReader<${type.replaceAll('?', '')}> with @ConfigSchema',
      },
    };
  }

  static String _onlyOn(Reader reader) =>
      'is an instance reader, so only schemas on ${reader.receiver?.displayName} can use it';
}

final class const _Field(
  final FormalParameterElement parameter,
  final String key,
  final String readerExpression,
  final bool nullable,
  final ConfigFallbackBehavior? useDefault,
  final Expression? configDefault,
  final bool required,
) {
  String get local => '\$${parameter.displayName}';

  String get readExpression => "cursor.at('${_escape(key)}').read($readerExpression$_combinator)";

  /// Why this field's default can't be generated, or `null` when it can.
  String? problem(TypeSystem typeSystem) {
    final subject = '${parameter.displayName} (${parameter.type.getDisplayString()})';
    return switch ((useDefault, configDefault, _defaultCode)) {
      (final ConfigFallbackBehavior mode, _, _) when required && mode != .never =>
          '$subject: required: true can\'t be combined with useDefault: ${mode.name}',
      (_, final Expression _, _) when _required =>
          '$subject: defaultValue is never used when the key is required',
      (_, final Expression expression, _) when !_assignable(typeSystem, expression) =>
          '$subject: defaultValue ${expression.toSource()} is a ${expression.staticType?.getDisplayString()}',
      (final ConfigFallbackBehavior mode, null, null) when mode != .never && !(parameter.isOptional && nullable) =>
          '$subject: useDefault: ${mode.name} has no default to use; add defaultValue',
      (_, null, null) when parameter.isOptional && !nullable =>
          '$subject: an optional non-nullable parameter needs a default value',
      _ => null,
    };
  }

  /// The `@ConfigKey` default, which replaces the parameter's own.
  String? get _defaultCode => configDefault?.toSource() ?? parameter.defaultValueCode;

  /// Whether the key must be present, through `required: true` or `useDefault: never`.
  bool get _required => required || useDefault == .never;

  String get _combinator {
    final optional = (parameter.isOptional || configDefault != null) && !_required;
    final when = switch (useDefault) {
      null || .never || .whenMissing => '',
      final mode => ', fallbackWhen: ConfigFallbackBehavior.${mode.name}',
    };
    return switch ((optional, nullable, _defaultCode)) {
      (false, false, _) => '',
      (false, true, _) => '.nullable',
      (true, false, final d?) => '.withDefault($d$when)',
      (true, true, null || 'null') when when.isEmpty => '.optional',
      (true, true, final d) => '.withNullableDefault(${d ?? 'null'}$when)',
      (true, false, null) => throw StateError('${parameter.displayName} has no default; problem() reports this'),
    };
  }

  /// Whether [expression] can be the default of [parameter].
  bool _assignable(TypeSystem typeSystem, Expression expression) => switch (expression.staticType) {
    final type? => typeSystem.isAssignableTo(type, parameter.type),
    null => false,
  };

  String get argument => switch (parameter.isNamed) {
    true => '${parameter.displayName}: $local',
    false => local,
  };

  static String _escape(String key) => key.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$');
}
