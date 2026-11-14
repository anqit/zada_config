import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/dart/element/type_system.dart';
import 'package:build/build.dart';
import 'package:source_gen/source_gen.dart';
import 'package:zada_config/zada_config.dart';

import 'reader_scope.dart';

const _schemaChecker = TypeChecker.typeNamed(ConfigSchema, inPackage: 'zada_config');
const _keyChecker = TypeChecker.typeNamed(ConfigKey, inPackage: 'zada_config');
const _uriChecker = TypeChecker.typeNamed(Uri, inSdk: true);
const _configReaderChecker = TypeChecker.typeNamed(ConfigReader, inPackage: 'zada_config');
final _identifier = RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$');

final class const ConfigReaderGenerator() extends Generator {
  @override
  Future<String> generate(LibraryReader library, BuildStep buildStep) async {
    final schemas = [
      for (final element in library.classes)
        for (final schema in schemaConstructors(element)) (element, schema),
    ];
    _checkUsage(library.element, schemas);

    return [
      for (final (element, schema) in schemas) await _generate(element, schema, buildStep),
    ].join('\n\n');
  }

  static void _checkUsage(LibraryElement library, List<(ClassElement, SchemaConstructor)> schemas) {
    final schemaConstructors = { for (final (_, schema) in schemas) schema.constructor };
    final named = <String, List<ReaderDeclaration>>{
      for (final element in { for (final (element, _) in schemas) element })
        for (final schema in namedSchemas(element, (name) => generatedReaderName(element, name)))
          schema.name!: [ schema ],
    };
    for (final element in _annotatable(library)) {
      final name = schemaNameOf(element);
      final misuse = switch (element) {
        _ when _schemaChecker.hasAnnotationOf(element) && !_schemaTarget(element) =>
            '@ConfigSchema must annotate a class, a constructor, or a reader',
        _ when name != null && !_identifier.hasMatch(name) =>
            "reader name '$name' must be a valid Dart identifier",
        ConstructorElement(enclosingElement: ClassElement(isAbstract: true), isFactory: false)
            when schemaConstructors.contains(element) =>
            '@ConfigSchema on abstract class ${element.enclosingElement.displayName} needs a factory constructor',
        _ when _keyChecker.hasAnnotationOf(element)
            && !(element is FormalParameterElement && schemaConstructors.contains(element.enclosingElement)) =>
            '@ConfigKey must annotate a parameter of a @ConfigSchema constructor',
        _ => null,
      };
      if (misuse != null) {
        throw InvalidGenerationSource(misuse, element: element);
      }
      if (ReaderDeclaration.of(element, element.displayName) case final ReaderDeclaration reader?) {
        if (reader.name case final name?) {
          (named[name] ??= []).add(reader);
        }
      }
    }
    for (final MapEntry(key: name, value: readers) in named.entries) {
      if (readers.length > 1) {
        throw nameClash(name, readers);
      }
    }
  }

  static bool _schemaTarget(Element element) => switch (element) {
    ClassElement() || ConstructorElement(enclosingElement: ClassElement()) => true,
    ConstructorElement() || SetterElement() || InterfaceElement() || ExtensionElement() || FormalParameterElement() => false,
    PropertyInducingElement() || ExecutableElement() => true,
    _ => false,
  };

  static Iterable<Element> _annotatable(LibraryElement library) sync* {
    for (final instance in <InstanceElement>[
      ...library.classes, ...library.enums, ...library.mixins, ...library.extensionTypes, ...library.extensions,
    ]) {
      yield instance;
      yield* instance.fields.where((f) => f.isOriginDeclaration);
      yield* _withParameters([
        ...instance.getters.where((g) => g.isOriginDeclaration),
        ...instance.setters.where((s) => s.isOriginDeclaration),
        ...instance.methods,
        if (instance is InterfaceElement) ...instance.constructors,
      ]);
    }
    yield* library.topLevelVariables.where((v) => v.isOriginDeclaration);
    yield* _withParameters([
      ...library.getters.where((g) => g.isOriginDeclaration),
      ...library.setters.where((s) => s.isOriginDeclaration),
      ...library.topLevelFunctions,
    ]);
  }

  static Iterable<Element> _withParameters(Iterable<ExecutableElement> executables) sync* {
    for (final executable in executables) {
      yield executable;
      yield* executable.formalParameters;
    }
  }

  static Future<String> _generate(ClassElement element, SchemaConstructor schema, BuildStep buildStep) async {
    final constructor = schema.constructor;
    final scope = ReaderScope.of(element.library);
    final typeSystem = element.library.typeSystem;
    final resolutions = [
      for (final parameter in constructor.formalParameters)
        (parameter, _keyOf(parameter), _resolve(parameter, scope, typeSystem)),
    ];

    final unresolved = resolutions.where((r) => r.$3 is! _Resolved).toList();
    if (unresolved.isNotEmpty) {
      final global = await globalReaders(buildStep);
      throw InvalidGenerationSource(
        [
          '${element.displayName}: ${unresolved.length} ${unresolved.length == 1 ? 'parameter has' : 'parameters have'} no reader',
          for (final (parameter, _, resolution) in unresolved) '  ${_describe(parameter, resolution, scope, global)}',
        ].join('\n'),
        element: element,
      );
    }

    final fields = [
      for (final (parameter, key, resolution) in resolutions) _Field(parameter, key, (resolution as _Resolved).reader),
    ];
    final className = element.displayName;
    final call = switch (constructor.name) {
      null || 'new' => className,
      final name => '$className.$name',
    };

    final buffer = StringBuffer()
      ..writeln('final ConfigReader<$className> ${generatedReaderName(element, schema.name)} = ConfigReader((cursor) {');
    for (final field in fields) {
      buffer.writeln('  final ${field.local} = ${field.readExpression};');
    }
    buffer
      ..writeln('  return ConfigResult.sequence<Object?>([ ${fields.map((f) => f.local).join(', ')} ])')
      ..writeln('      .map((_) => $call(${fields.map((f) => f.argument).join(', ')}));')
      ..writeln('});');

    return buffer.toString();
  }

  static String _keyOf(FormalParameterElement parameter) =>
      _keyChecker.firstAnnotationOf(parameter)?.getField('key')?.toStringValue() ?? parameter.displayName;

  static String? _readerNameOf(FormalParameterElement parameter) =>
      _keyChecker.firstAnnotationOf(parameter)?.getField('reader')?.toStringValue();

  static _Resolution _resolve(FormalParameterElement parameter, ReaderScope scope, TypeSystem typeSystem) =>
      switch (_readerNameOf(parameter)) {
        final name? => switch (scope.named(name)) {
          null => _UnknownName(name),
          final reader when _fits(reader.readType, parameter, typeSystem) => _Resolved(reader.expression),
          final reader => _WrongType(reader),
        },
        null => _resolveDefault(parameter, scope),
      };

  static bool _fits(DartType readType, FormalParameterElement parameter, TypeSystem typeSystem) =>
      typeSystem.isSubtypeOf(typeSystem.promoteToNonNull(readType), typeSystem.promoteToNonNull(parameter.type))
          && (typeSystem.isNonNullable(readType) || acceptsNull(parameter));

  static _Resolution _resolveDefault(FormalParameterElement parameter, ReaderScope scope) {
    final type = parameter.type;
    final element = switch (type) {
      InterfaceType(:final element) => element,
      _ => null,
    };

    return switch (scope.readersFor(parameter)) {
      [ final custom ] => _Resolved(custom.expression),
      [ _, _, ... ] && final candidates => _Ambiguous(candidates),
      _ => switch (_builtIn(type)) {
        final reader? => _Resolved(reader),
        null => switch (element) {
          final schema? when hasDefaultSchema(schema) =>
              switch ((_hasReaderHook(schema), scope.referenceTo(schema), scope.generatedReaderOf(schema))) {
                (true, final reference?, _) => _Resolved('$reference.reader'),
                (_, _, final generated?) => _Resolved(generated),
                _ => _HiddenSchema(schema),
              },
          _ => const _Missing(),
        },
      },
    };
  }

  static bool _hasReaderHook(InterfaceElement element) => switch (element.getGetter('reader')) {
    GetterElement(isStatic: true, returnType: InvalidType()) => true,
    GetterElement(isStatic: true, returnType: final InterfaceType type) =>
        _configReaderChecker.isExactlyType(type) && type.typeArguments.single.element == element,
    _ => false,
  };

  static String? _builtIn(DartType type) => switch (type) {
    _ when type.isDartCoreString => 'ConfigReader.string',
    _ when type.isDartCoreInt => 'ConfigReader.integer',
    _ when type.isDartCoreDouble => 'ConfigReader.number.map((n) => n.toDouble())',
    _ when type.isDartCoreNum => 'ConfigReader.number',
    _ when type.isDartCoreBool => 'ConfigReader.boolean',
    _ when _uriChecker.isExactlyType(type) => 'ConfigReader.uri',
    _ => null,
  };

  static String _describe(
    FormalParameterElement parameter,
    _Resolution resolution,
    ReaderScope scope,
    List<ReaderDeclaration> global,
  ) {
    final type = parameter.type.getDisplayString();
    final subject = '${parameter.displayName} ($type)';
    String locations(Iterable<ReaderDeclaration> readers) => readers.map((r) => r.location).join(', ');

    return switch (resolution) {
      _Resolved() => subject,
      _Ambiguous(:final candidates) =>
          '$subject: multiple readers in scope: ${candidates.map((c) => c.reference).join(', ')}',
      _UnknownName(:final name) => switch (global.where((r) => r.name == name)) {
        final found when found.isNotEmpty => "$subject: reader '$name' is not in scope; found ${locations(found)}, import it here",
        _ => "$subject: no @ConfigSchema(name: '$name') found",
      },
      _WrongType(:final reader) =>
          "$subject: reader '${reader.name}' (${reader.location}) reads ${reader.readType.getDisplayString()}, not $type",
      _HiddenSchema(:final schema) =>
          '$subject: ${schema.displayName} is a @ConfigSchema but its generated reader ${generatedReaderName(schema)}'
              ' is not visible here; import it, or give ${schema.displayName} a static'
              ' `ConfigReader<${schema.displayName}> reader`',
      _Missing() => switch ((
        scope.namedFor(parameter),
        global.where((r) => r.name == null && candidateKeys(parameter).contains(typeKey(r.readType))),
      )) {
        (final named, _) when named.isNotEmpty =>
            '$subject: no default reader; named readers in scope: ${named.map((r) => r.name).join(', ')}'
                ' - pick one with @ConfigKey(reader: ...)',
        (_, final found) when found.isNotEmpty =>
            '$subject: not in scope; found @ConfigSchema ${locations(found)}, import it here',
        _ => '$subject: annotate the type or a ConfigReader<${type.replaceAll('?', '')}> with @ConfigSchema',
      },
    };
  }
}

sealed class const _Resolution();
final class const _Resolved(final String reader) extends _Resolution;
final class const _Ambiguous(final List<ReaderDeclaration> candidates) extends _Resolution;
final class const _UnknownName(final String name) extends _Resolution;
final class const _WrongType(final ReaderDeclaration reader) extends _Resolution;
final class const _HiddenSchema(final InterfaceElement schema) extends _Resolution;
final class const _Missing() extends _Resolution;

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
    true => '${parameter.displayName}: $local.getOrThrow',
    false => '$local.getOrThrow',
  };

  static String _escape(String key) => key.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$');
}
