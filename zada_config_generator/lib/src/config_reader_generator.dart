import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/dart/element/type_system.dart';
import 'package:build/build.dart';
import 'package:collection/collection.dart';
import 'package:source_gen/source_gen.dart';
import 'package:zada_config/zada_config.dart';

import 'derivation.dart';
import 'library_readers.dart';
import 'names.dart';
import 'reader_scope.dart';
import 'renames.dart';

final class const ConfigReaderGenerator() extends Generator {
  @override
  Future<String> generate(LibraryReader library, BuildStep buildStep) async {
    final LibraryReader(:element) = library;
    final readers = LibraryReaders.of(element)..throwProblems();
    return switch (readers) {
      LibraryReaders(builders: [], unions: [], enums: []) => '',
      _ => await _generateAll(readers, Deriver(ReaderScope.of(element), element.typeSystem), buildStep),
    };
  }

  /// Every builder's reader: a top-level variable, or a getter in its class's extension for an instance method. Then
  /// the private readers of synthetic builders for unions' variants, the unions' readers, and the enums' readers.
  ///
  /// Instance members are called through an explicit `this`, since a bare name in an extension finds top-level
  /// declarations before the members of the class it extends.
  static Future<String> _generateAll(LibraryReaders readers, Deriver deriver, BuildStep buildStep) async {
    final unions = [ for (final union in readers.unions) deriver.union(union) ];
    final synthetic = {
      for (final Tagged(:variants) in unions)
        for (final (_, derivation) in variants)
          if (derivation case final Build build) build.readable.type.element: build,
    };
    final byReceiver = <InterfaceElement?, List<Build>>{};
    for (final build in [ for (final readable in readers.builders) deriver.builder(readable), ...synthetic.values ]) {
      (byReceiver[build.readable.receiver] ??= []).add(build);
    }
    return [
      if (byReceiver.keys.any((receiver) => receiver != null)) '// ignore_for_file: unnecessary_this',
      for (final MapEntry(key: receiver, value: builds) in byReceiver.entries)
        switch (receiver) {
          null => [ for (final build in builds) await _generate(build, deriver, buildStep) ].join('\n\n'),
          final owner => [
            '${_extension(owner, deriver.scope.names)} {',
            for (final build in builds) await _generate(build, deriver, buildStep),
            '}',
          ].join('\n'),
        },
      for (final union in unions) await _generateUnion(union, readers, deriver, buildStep),
      for (final readable in readers.enums) _generateEnum(readable, deriver),
    ].join('\n\n');
  }

  /// Writes [readable]'s reader: a choice between the names config uses when it's renamed, and otherwise
  /// `ConfigReader.byName`.
  static String _generateEnum(ReadableEnum readable, Deriver deriver) {
    final element = readable.element;
    final allocator = Allocator(deriver.scope.names);
    final read = switch (readable.renamed) {
      true => _enumChoice(readable, allocator),
      false => _enumByName(element).expression(allocator),
    };
    if (allocator.unnamed.isNotEmpty) {
      _fail(element, '${element.displayName}: ${needsImport(allocator.unnamed)}');
    }
    return 'final ${allocator.configReader}<${element.displayName}> ${readable.readerName} = $read;\n';
  }

  static ByName _enumByName(EnumElement element) => ByName(element, element.thisType);

  /// `ConfigReader.choice` between the names [readable]'s values are read by.
  static String _enumChoice(ReadableEnum readable, Allocator allocator) {
    final reference = allocator.staticReference(readable.element, readable.element.thisType);
    final configReader = allocator.configReader;
    final choices = _keyed([
      for (final (value, name) in readable.values) (value.displayName, name, '$reference.${value.displayName}'),
    ], allocator);
    return '$configReader.choice($configReader.string, $choices)';
  }

  /// Checks [tagged] and writes its union's reader, which reads each variant with its derivation; a derived variant's
  /// own reader is checked when it's written.
  static Future<String> _generateUnion(Tagged tagged, LibraryReaders readers, Deriver deriver, BuildStep buildStep) async {
    final Tagged(:union, :variants) = tagged;
    final element = union.element;
    final label = element.displayName;

    final unresolved = [
      for (final (variant, derivation) in variants)
        if (!derivation.resolved && derivation is! Build) (variant, derivation),
    ];
    if (unresolved.isNotEmpty) {
      final diagnosis = _Diagnosis(deriver.scope, await globalReaders(buildStep), element.library.typeSystem, null);
      _failAll(element, label, 'variant', 'has no reader', 'have no reader', [
        for (final (variant, derivation) in unresolved)
          '${variant.element.displayName}: ${diagnosis.reason(variantTarget(variant.element), derivation)}',
      ]);
    }

    if (union.discriminatorKey case final key?) {
      _failAll(element, label, 'variant', "can't be read beside the tag '$key'", "can't be read beside the tag '$key'", [
        for (final (variant, derivation) in variants)
          if (_besideTag(_local(derivation, element.library.uri, readers, deriver), key) case final reason?)
            '${variant.element.displayName}: $reason',
      ]);
    }

    final allocator = Allocator(deriver.scope.names);
    final configReader = allocator.configReader;
    final cases = _keyed([
      for (final (variant, derivation) in variants)
        (variant.element.displayName, variant.tag, derivation.expression(allocator)),
    ], allocator);
    if (allocator.unnamed.isNotEmpty) {
      _fail(element, '$label: ${needsImport(allocator.unnamed)}');
    }

    final call = switch (union.discriminatorKey) {
      null => 'tagged(',
      final key => "taggedBy('${escapeString(key)}', ",
    };
    return 'final $configReader<$label> ${union.readerName} = $configReader.$call$cases);\n';
  }

  /// A map of [entries], each a label for messages, a name and a value: written as a literal when every name is, and
  /// otherwise built by `$distinctKeys`, which checks the names computed when the code runs.
  static String _keyed(List<(String, KeyName, String)> entries, Allocator allocator) => switch (entries) {
    _ when entries.every((entry) => entry.$2.literal != null) => [
      '{',
      for (final (_, name, value) in entries) '  ${name.expression(allocator)}: $value,',
      '}',
    ].join('\n'),
    _ => [
      '${allocator.name(zadaConfig(r'$distinctKeys'))}([',
      for (final (label, name, value) in entries) "  ('${escapeString(label)}', ${name.expression(allocator)}, $value),",
      '])',
    ].join('\n'),
  };

  /// [derivation], or for a reader generated in [library], the derivation of the builder, union or enum it's generated
  /// for.
  static Derivation _local(Derivation derivation, Uri library, LibraryReaders readers, Deriver deriver) {
    final symbol = switch (derivation) {
      Declared(reader: Reader(ref: TopLevelRef(:final symbol, member: null))) => symbol,
      _ => null,
    };
    bool generates(String readerName) => symbol == (library: library, name: readerName);
    return readers.builders.where((s) => s.receiver == null && generates(s.readerName)).map(deriver.builder).firstOrNull
        ?? readers.unions.where((u) => generates(u.readerName)).map(deriver.union).firstOrNull
        ?? readers.enums.where((e) => generates(e.readerName)).map((e) => _enumByName(e.element)).firstOrNull
        ?? derivation;
  }

  /// Why a variant read by [derivation] can't read the map that holds its union's tag, [key]; `null` when it can.
  static String? _besideTag(Derivation derivation, String key) => switch (derivation) {
    ByName() => 'an enum is read from a name, not from a map',
    Build(:final fields) => switch (fields.where((field) => field.options.key.literal == key)) {
      Iterable(isEmpty: true) => null,
      final clashing => "parameter ${clashing.first.parameter.displayName} reads '$key' too; give it another key",
    },
    Tagged(union: ReadableUnion(discriminatorKey: null)) => 'it is tagged by key, so its map can hold only its tag',
    Tagged(union: ReadableUnion(discriminatorKey: final inner)) when inner == key => "its own variants are tagged by '$key' too",
    _ => null,
  };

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
    final Build(:readable) = build;
    final typeSystem = readable.builder.library.typeSystem;
    final names = deriver.scope.names;

    final head = Allocator(names);
    final configReader = head.configReader;
    final success = switch (build.fields) {
      [] => head.name(zadaConfig('Success')),
      _ => '',
    };
    if (head.unnamed.isNotEmpty) {
      _fail(readable.builder, '${readable.label}: ${needsImport(head.unnamed)}');
    }

    final returned = readable.builder.returnType;
    final typeSource = names.typeSource(returned) ?? _fail(
      readable.builder,
      '${readable.label}: generated code can\'t name its type ${returned.getDisplayString()}; '
          'import the libraries that declare the types it mentions',
    );

    if (build.unresolved case final unresolved when unresolved.isNotEmpty) {
      final diagnosis = _Diagnosis(deriver.scope, await globalReaders(buildStep), typeSystem, readable.receiver);
      _failAll(readable.builder, readable.label, 'parameter', 'has no reader', 'have no reader', [
        for (final field in unresolved) '${field.subject}: ${diagnosis.reason(field.target, field.derivation)}',
      ]);
    }

    _failAll(readable.builder, readable.label, 'key', 'is read by more than one parameter', 'are read by more than one parameter', $repeatedKeys([
      for (final field in build.fields)
        if (field.options.key.literal case final key?) (field.parameter.displayName, key),
    ]));

    final fields = [ for (final field in build.fields) _Field(field, await _configDefault(field.parameter, buildStep)) ];
    _failAll(readable.builder, readable.label, 'parameter', 'has an invalid default', 'have an invalid default', [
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
    _failAll(readable.builder, readable.label, 'parameter', 'needs an import', 'need an import', unimported);

    final type = '$configReader<$typeSource>';
    final body = '$configReader.configMap.mapResultWithCursor((cursor, _) {';
    return [
      switch (readable.receiver) {
        null => 'final $type ${readable.readerName} = $body',
        _ => '$type get ${readable.readerName} => $body',
      },
      for (final (index, field) in fields.indexed) '  final ${field.local} = ${reads[index]};',
      '  return ${_combine(fields, readable.invocation, success)};',
      '});',
      '',
    ].join('\n');
  }

  static Never _fail(Element element, String message) => throw InvalidGenerationSource(message, element: element);

  /// Fails with [problems] under a header for [label] that counts the [noun]s they're about, saying they [one] or
  /// [many].
  static void _failAll(Element element, String label, String noun, String one, String many, List<String> problems) {
    if (problems.isNotEmpty) {
      _fail(element, [
        '$label: ${problems.length} ${problems.length == 1 ? '$noun $one' : '${noun}s $many'}',
        for (final problem in problems) '  $problem',
      ].join('\n'));
    }
  }

  /// The `defaultValue:` argument of [parameter]'s `@ConfigField`, or `null` when it has none.
  static Future<Expression?> _configDefault(FormalParameterElement parameter, BuildStep buildStep) async {
    final metadata = switch (await buildStep.resolver.astNodeFor(parameter.firstFragment, resolve: true)) {
      final FormalParameter parameter => parameter.metadata,
      _ => const <Annotation>[],
    };
    return [
      for (final annotation in metadata)
        if (isConfigField(annotation.elementAnnotation?.computeConstantValue()))
          for (final argument in annotation.arguments?.arguments ?? const <Argument>[])
            if (argument case NamedArgument(name: Token(lexeme: 'defaultValue'), :final argumentExpression))
              argumentExpression,
    ].firstOrNull;
  }

  /// The result of calling [call] with every field's value, failing with every field's failures; [success] is how the
  /// library writes `Success`, which only a builder without parameters needs.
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

/// Explains why derivations for a builder on [receiver] found no reader, using the readers in [scope] and the [global]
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
      Declared() || ByName() || Build() || Tagged() => throw StateError('only unresolved derivations are described'),
      Unbuildable(:final reason) => reason,
      Ambiguous(:final candidates) =>
          'multiple readers in scope: ${candidates.map((c) => c.expression(Allocator(scope.names))).join(', ')}',
      UnknownName(:final name) => switch (global.where((r) => r.name == name)) {
        final found when found.isNotEmpty => "reader '$name' is not in scope; found ${_locations(found)}, import it here",
        _ => "no @ConfigReadable(name: '$name') found",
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
                ' - pick one with @ConfigField(reader: ...)',
        (_, final found) when found.any((r) => r.usableOn(receiver)) =>
            'not in scope; found ${_locations(found.where((r) => r.usableOn(receiver)))}, import it here',
        (_, [ final reader, ... ]) => '${reader.location} ${_onlyOn(reader)}',
        _ => 'annotate the type or a ConfigReader<${type.replaceAll('?', '')}> with @ConfigReadable',
      },
    };
  }

  static String _locations(Iterable<Reader> readers) => readers.map((r) => r.location).join(', ');

  static String _onlyOn(Reader reader) =>
      'is an instance reader, so only builders on ${reader.receiver?.displayName} can use it';
}

/// A [field] as generated code reads it, with its `@ConfigField(defaultValue:)` expression, [configDefault].
final class const _Field(final Field field, final Expression? configDefault) {
  FormalParameterElement get parameter => field.parameter;

  String get subject => field.subject;

  String get local => '\$${parameter.displayName}';

  bool get _nullable => field.target.nullable;

  ConfigFallbackBehavior? get _useDefault => field.options.useDefault;

  String readExpression(Allocator allocator) =>
      'cursor.at(${field.options.key.expression(allocator)}).read(${field.derivation.expression(allocator)}${_combinator(allocator)})';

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

  /// The `@ConfigField` default, which replaces the parameter's own.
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
}
