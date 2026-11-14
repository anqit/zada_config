import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/dart/element/type_system.dart';
import 'package:source_gen/source_gen.dart';
import 'package:zada_config/zada_config.dart';

const _schemaChecker = TypeChecker.typeNamed(ConfigSchema, inPackage: 'zada_config');
const _keyChecker = TypeChecker.typeNamed(ConfigKey, inPackage: 'zada_config');
const _configReaderChecker = TypeChecker.typeNamed(ConfigReader, inPackage: 'zada_config');
const _configResultChecker = TypeChecker.typeNamed(ConfigResult, inPackage: 'zada_config');
const _configCursorChecker = TypeChecker.typeNamed(ConfigCursor, inPackage: 'zada_config');
final _identifier = RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$');

enum ReaderShape { value, call, cursor }

/// A reader of [type], referenced through the top-level name [anchor] followed by [suffix].
final class const Reader(
  final DartType type,
  final bool nullable,
  final String? name,
  final String anchor,
  final String suffix,
  final ReaderShape shape,
  final String location,
) {
  String expression(String prefix) => switch (shape) {
    ReaderShape.value => '$prefix$anchor$suffix',
    ReaderShape.call => '$prefix$anchor$suffix()',
    ReaderShape.cursor => 'ConfigReader($prefix$anchor$suffix)',
  };

  String get typeName => '${type.getDisplayString()}${nullable ? '?' : ''}';
}

/// A constructor to derive a reader from.
final class const Schema(final ClassElement element, final ConstructorElement constructor, final String? name) {
  String get readerName => generatedReaderName(element, name);

  Reader get reader => Reader(
    element.thisType,
    false,
    name,
    readerName,
    '',
    ReaderShape.value,
    '$readerName (generated for ${constructor.displayName}) in ${element.library.uri}',
  );
}

String generatedReaderName(InterfaceElement element, String? name) =>
    '${element.displayName.startsWith('_') ? '_' : ''}\$${element.displayName}Reader${name == null ? '' : '\$$name'}';

String? readerNameOf(FormalParameterElement parameter) =>
    _keyChecker.firstAnnotationOf(parameter)?.getField('reader')?.toStringValue();

String keyOf(FormalParameterElement parameter) =>
    _keyChecker.firstAnnotationOf(parameter)?.getField('key')?.toStringValue() ?? parameter.displayName;

/// The readers and schemas a library declares, and any misuse of the annotations in it.
final class LibraryReaders {
  static final _cache = Expando<LibraryReaders>();

  final List<Schema> schemas = [];
  final List<Reader> readers = [];
  final List<(Element, String)> problems = [];

  factory of(LibraryElement library) => _cache[library] ??= LibraryReaders._(library);

  LibraryReaders._(LibraryElement library) {
    final elements = _annotatable(library).toList();
    for (final element in elements) {
      if (_schemaChecker.firstAnnotationOf(element) case final annotation?) {
        _declare(element, _nameOf(annotation), library.typeSystem);
      }
    }
    for (final element in { for (final schema in schemas) schema.element }) {
      _checkSchemas(element);
    }

    readers.insertAll(0, [ for (final schema in schemas) schema.reader ]);
    final constructors = { for (final schema in schemas) schema.constructor };
    for (final element in elements) {
      if (_keyChecker.hasAnnotationOf(element)
          && !(element is FormalParameterElement && constructors.contains(element.enclosingElement))) {
        problems.add((element, '@ConfigKey must annotate a parameter of a @ConfigSchema constructor'));
      }
    }

    final named = <String, List<Reader>>{};
    for (final reader in readers) {
      if (reader.name case final name?) {
        (named[name] ??= []).add(reader);
      }
    }
    for (final MapEntry(key: name, value: clashing) in named.entries) {
      if (clashing.length > 1) {
        problems.add((library, nameClash(name, clashing)));
      }
    }
  }

  void throwProblems() {
    switch (problems) {
      case []:
        break;
      case [ (final element, final message) ]:
        throw InvalidGenerationSource(message, element: element);
      case [ (final element, _), ... ]:
        throw InvalidGenerationSource(
          [ '${problems.length} @ConfigSchema problems', for (final (_, message) in problems) '  $message' ].join('\n'),
          element: element,
        );
    }
  }

  void _declare(Element element, String? name, TypeSystem typeSystem) {
    switch (element) {
      case _ when name != null && !_identifier.hasMatch(name):
        problems.add((element, "reader name '$name' must be a valid Dart identifier"));
      case final ClassElement element:
        _declareSchema(element, _classConstructor(element), name);
      case final ConstructorElement constructor when constructor.enclosingElement is ClassElement:
        _declareSchema(constructor.enclosingElement as ClassElement, constructor, name);
      case ConstructorElement() || SetterElement() || InstanceElement() || FormalParameterElement():
        problems.add((element, '@ConfigSchema must annotate a class, a constructor, or a reader'));
      case FieldElement(isStatic: false) || ExecutableElement(isStatic: false):
        problems.add((element, '@ConfigSchema readers must be top-level or static'));
      case _:
        switch (_shapeOf(element)) {
          case (final shape, final type):
            final (anchor, suffix) = switch (element.enclosingElement) {
              final InstanceElement owner => (owner.displayName, '.${element.displayName}'),
              _ => (element.displayName, ''),
            };
            readers.add(Reader(
              typeSystem.promoteToNonNull(type),
              typeSystem.isNullable(type),
              name,
              anchor,
              suffix,
              shape,
              '${element.displayName} in ${element.library?.uri}',
            ));
          case null:
            problems.add((
              element,
              '@ConfigSchema must annotate a class, a constructor, a ConfigReader<T>, a getter or no-argument function'
                  ' returning one, or a function from ConfigCursor to ConfigResult<T>',
            ));
        }
    }
  }

  void _declareSchema(ClassElement element, ConstructorElement? constructor, String? name) {
    switch (constructor) {
      case null:
        problems.add((
          element,
          '@ConfigSchema class ${element.displayName} needs a primary, unnamed, or single generative constructor;'
              ' or annotate the constructor to use',
        ));
      case final constructor:
        schemas.add(Schema(element, constructor, name));
        if (element.isAbstract && !constructor.isFactory) {
          problems.add((constructor, '@ConfigSchema on abstract class ${element.displayName} needs a factory constructor'));
        }
    }
  }

  void _checkSchemas(ClassElement element) {
    final unnamed = schemas.where((s) => s.element == element && s.name == null).toList();
    if (unnamed case [ _, final second, ... ]) {
      problems.add((second.constructor, 'only one unnamed @ConfigSchema is allowed for ${element.displayName}; name the others'));
    }
  }

  static String? _nameOf(DartObject annotation) => annotation.getField('name')?.toStringValue();

  static ConstructorElement? _classConstructor(ClassElement element) {
    final generative = element.constructors.where((c) => !c.isFactory).toList();
    return generative.where((c) => c.isPrimary).firstOrNull
        ?? element.unnamedConstructor
        ?? (generative.length == 1 ? generative.single : null);
  }

  static (ReaderShape, DartType)? _shapeOf(Element element) => switch (element) {
    PropertyInducingElement(:final type) || GetterElement(returnType: final type) => switch (type) {
      final InterfaceType type when _configReaderChecker.isExactlyType(type) => (ReaderShape.value, type.typeArguments.single),
      _ => null,
    },
    final ExecutableElement function => switch ((function.typeParameters, function.formalParameters, function.returnType)) {
      ([], [], final InterfaceType type) when _configReaderChecker.isExactlyType(type) =>
          (ReaderShape.call, type.typeArguments.single),
      ([], [ final cursor ], final InterfaceType type)
          when cursor.isRequiredPositional && _configCursorChecker.isExactlyType(cursor.type)
              && _configResultChecker.isExactlyType(type) =>
          (ReaderShape.cursor, type.typeArguments.single),
      _ => null,
    },
    _ => null,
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
}

String nameClash(String name, Iterable<Reader> readers) =>
    "reader name '$name' is used by multiple readers: ${readers.map((r) => r.location).join(', ')}";
