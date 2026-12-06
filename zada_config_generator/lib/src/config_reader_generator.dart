import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/dart/element/type_system.dart';
import 'package:build/build.dart';
import 'package:source_gen/source_gen.dart';
import 'package:zada_config/zada_config.dart';

import 'derivation.dart';
import 'library_readers.dart';
import 'names.dart';
import 'reader_scope.dart';

final class const ConfigReaderGenerator() extends Generator {
  @override
  Future<String> generate(LibraryReader library, BuildStep buildStep) async {
    final LibraryReader(:element) = library;
    final readers = LibraryReaders.of(element)..throwProblems();
    return switch (readers.schemas) {
      [] => '',
      final schemas => await _generateAll(
        schemas,
        Deriver(ReaderScope.of(element), element.typeSystem),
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
            '${_extension(owner, deriver.scope.names)} {',
            for (final schema in schemas) await _generate(deriver.schema(schema), deriver, buildStep),
            '}',
          ].join('\n'),
        },
    ].join('\n\n');
  }

  /// The declaration of [owner]'s extension, with [owner]'s type parameters, so its instance readers can mention them:
  /// `extension $BoxReaders<T extends num> on Box<T>`.
  static String _extension(InterfaceElement owner, Names names) {
    final parameters = owner.typeParameters;
    final declared = [
      for (final parameter in parameters)
        switch (parameter.bound) {
          null => parameter.displayName,
          final bound => '${parameter.displayName} extends ${_bound(owner, parameter, bound, names)}',
        },
    ];
    final name = generatedExtensionName(owner);
    return switch (declared) {
      [] => 'extension $name on ${owner.displayName}',
      _ => 'extension $name<${declared.join(', ')}> on ${owner.displayName}<${parameters.map((p) => p.displayName).join(', ')}>',
    };
  }

  static String _bound(InterfaceElement owner, TypeParameterElement parameter, DartType bound, Names names) =>
      names.typeSource(bound) ?? (throw InvalidGenerationSource(
        '${owner.displayName}: generated code can\'t name the bound ${bound.getDisplayString()} of '
            '${parameter.displayName}; import the libraries that declare the types it mentions',
        element: owner,
      ));

  /// Checks [build] and writes its reader. Each check throws when it finds a problem, and needs the ones before it to
  /// have passed.
  static Future<String> _generate(Build build, Deriver deriver, BuildStep buildStep) async {
    final Build(:schema) = build;
    final typeSystem = schema.builder.library.typeSystem;
    final names = deriver.scope.names;

    final head = Allocator(names);
    final configReader = head.configReader;
    final success = switch (build.fields) {
      [] => head.name(zadaConfig('Success')),
      _ => '',
    };
    if (head.unnamed.isNotEmpty) {
      _fail(schema, '${schema.label}: ${needsImport(head.unnamed)}');
    }

    final returned = schema.builder.returnType;
    final typeSource = names.typeSource(returned) ?? _fail(
      schema,
      '${schema.label}: generated code can\'t name its type ${returned.getDisplayString()}; '
          'import the libraries that declare the types it mentions',
    );

    if (build.unresolved case final unresolved when unresolved.isNotEmpty) {
      final diagnosis = _Diagnosis(deriver.scope, await globalReaders(buildStep), typeSystem, schema.receiver);
      _failAll(schema, 'has no reader', 'have no reader', [
        for (final field in unresolved) '${field.subject}: ${diagnosis.reason(field.target, field.derivation)}',
      ]);
    }

    final fields = [ for (final field in build.fields) _Field(field, await _configDefault(field.parameter, buildStep)) ];
    _failAll(schema, 'has an invalid default', 'have an invalid default', [
      for (final field in fields) ?field.problem(typeSystem),
    ]);

    final reads = <String>[];
    final unimported = <String>[];
    for (final field in fields) {
      final allocator = Allocator(names);
      reads.add(field.readExpression(allocator));
      if (allocator.unnamed.isNotEmpty) {
        unimported.add('${field.subject}: ${needsImport(allocator.unnamed)}');
      }
    }
    _failAll(schema, 'needs an import', 'need an import', unimported);

    final type = '$configReader<$typeSource>';
    final body = '$configReader.configMap.mapResultWithCursor((cursor, _) {';
    return [
      switch (schema.receiver) {
        null => 'final $type ${schema.readerName} = $body',
        _ => '$type get ${schema.readerName} => $body',
      },
      for (final (index, field) in fields.indexed) '  final ${field.local} = ${reads[index]};',
      '  return ${_combine(fields, schema.invocation, success)};',
      '});',
      '',
    ].join('\n');
  }

  static Never _fail(Schema schema, String message) => throw InvalidGenerationSource(message, element: schema.builder);

  /// Fails with [problems] under a header that counts the parameters they're about, saying they [one] or [many].
  static void _failAll(Schema schema, String one, String many, List<String> problems) {
    if (problems.isNotEmpty) {
      _fail(schema, [
        '${schema.label}: ${problems.length} ${problems.length == 1 ? 'parameter $one' : 'parameters $many'}',
        for (final problem in problems) '  $problem',
      ].join('\n'));
    }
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

  /// The result of calling [call] with every field's value, failing with every field's failures; [success] is how the
  /// library writes `Success`, which only a schema without fields needs.
  static String _combine(List<_Field> fields, String call, String success) => switch (fields) {
    [] => '$success(${_call(fields, call)})',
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
}

/// Explains why derivations for a schema on [receiver] found no reader, using the readers in [scope] and the [global]
/// ones that aren't.
final class const _Diagnosis(
  final ReaderScope scope,
  final List<Reader> global,
  final TypeSystem typeSystem,
  final InterfaceElement? receiver,
) {
  /// Why [derivation] found no reader for [target].
  String reason(Target target, Derivation derivation) {
    final type = target.display;
    return switch (derivation) {
      Declared() || ByName() || Build() => throw StateError('only unresolved derivations are described'),
      Ambiguous(:final candidates) =>
          'multiple readers in scope: ${candidates.map((c) => c.expression(Allocator(scope.names))).join(', ')}',
      UnknownName(:final name) => switch (global.where((r) => r.name == name)) {
        final found when found.isNotEmpty => "reader '$name' is not in scope; found ${_locations(found)}, import it here",
        _ => "no @ConfigSchema(name: '$name') found",
      },
      WrongType(:final reader) => "reader '${reader.name}' (${reader.location}) reads ${reader.typeName}, not $type",
      OtherReceiver(:final reader) => "reader '${reader.name}' (${reader.location}) ${_onlyOn(reader)}",
      Collection(:final kind, :final item, :final items) =>
          'no reader for its ${kind.role} (${item.display}): ${reason(item, items)}',
      Missing() => switch ((
        scope.namedFor(target, receiver),
        global.where((r) => r.name == null && accepts(typeSystem, target, r)).toList(),
      )) {
        (final named, _) when named.isNotEmpty =>
            'no default reader; named readers in scope: ${named.map((r) => r.name).join(', ')}'
                ' - pick one with @ConfigKey(reader: ...)',
        (_, final found) when found.any((r) => r.usableOn(receiver)) =>
            'not in scope; found ${_locations(found.where((r) => r.usableOn(receiver)))}, import it here',
        (_, [ final reader, ... ]) => '${reader.location} ${_onlyOn(reader)}',
        _ => 'annotate the type or a ConfigReader<${type.replaceAll('?', '')}> with @ConfigSchema',
      },
    };
  }

  static String _locations(Iterable<Reader> readers) => readers.map((r) => r.location).join(', ');

  static String _onlyOn(Reader reader) =>
      'is an instance reader, so only schemas on ${reader.receiver?.displayName} can use it';
}

/// A [field] as generated code reads it, with its `@ConfigKey(defaultValue:)` expression, [configDefault].
final class const _Field(final Field field, final Expression? configDefault) {
  FormalParameterElement get parameter => field.parameter;

  String get subject => field.subject;

  String get local => '\$${parameter.displayName}';

  bool get _nullable => field.target.nullable;

  ConfigFallbackBehavior? get _useDefault => field.options.useDefault;

  String readExpression(Allocator allocator) =>
      "cursor.at('${_escape(field.options.key)}').read(${field.derivation.expression(allocator)}${_combinator(allocator)})";

  /// Why this field's default can't be generated, or `null` when it can.
  String? problem(TypeSystem typeSystem) => switch ((_useDefault, configDefault, _defaultCode)) {
    (final ConfigFallbackBehavior mode, _, _) when field.options.required && mode != .never =>
        '$subject: required: true can\'t be combined with useDefault: ${mode.name}',
    (_, final Expression _, _) when _required =>
        '$subject: defaultValue is never used when the key is required',
    (_, final Expression expression, _) when !_assignable(typeSystem, expression) =>
        '$subject: defaultValue ${expression.toSource()} is a ${expression.staticType?.getDisplayString()}',
    (final ConfigFallbackBehavior mode, null, null) when mode != .never && !(parameter.isOptional && _nullable) =>
        '$subject: useDefault: ${mode.name} has no default to use; add defaultValue',
    (_, null, null) when parameter.isOptional && !_nullable =>
        '$subject: an optional non-nullable parameter needs a default value',
    _ => null,
  };

  /// The `@ConfigKey` default, which replaces the parameter's own.
  String? get _defaultCode => configDefault?.toSource() ?? parameter.defaultValueCode;

  /// Whether the key must be present, through `required: true` or `useDefault: never`.
  bool get _required => field.options.required || _useDefault == .never;

  String _combinator(Allocator allocator) {
    final optional = (parameter.isOptional || configDefault != null) && !_required;
    final when = switch (_useDefault) {
      null || .never || .whenMissing => '',
      final mode => ', fallbackWhen: ${allocator.name(zadaConfig('ConfigFallbackBehavior'))}.${mode.name}',
    };
    return switch ((optional, _nullable, _defaultCode)) {
      (false, false, _) => '',
      (false, true, _) => '.nullable',
      (true, false, final d?) => '.${allocator.extensionMember(nullableDefaults, 'withDefault')}($d$when)',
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
