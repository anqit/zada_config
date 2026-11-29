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

/// A reader of [type], referenced through the top-level name [anchor] followed by [suffix], or through `this` when
/// it's an instance member of [receiver].
final class const Reader(
  final DartType type,
  final bool nullable,
  final String? name,
  final String anchor,
  final String suffix,
  final ReaderShape shape,
  final String location, [
  final InterfaceElement? receiver,
]) {
  String expression(String prefix) {
    final target = switch (receiver) {
      null => '$prefix$anchor$suffix',
      _ => 'this.$anchor$suffix',
    };
    return switch (shape) {
      ReaderShape.value => target,
      ReaderShape.call => '$target()',
      ReaderShape.cursor => 'ConfigReader($target)',
    };
  }

  /// Whether a schema on [owner] can use this reader; an instance reader can only be used by schemas on its own class.
  bool usableOn(InterfaceElement? owner) => receiver == null || receiver == owner;

  String get typeName => '${type.getDisplayString()}${nullable ? '?' : ''}';
}

String generatedReaderName(Element element, String? name) =>
    '${_privacy(element)}\$${element.displayName}Reader${name == null ? '' : '\$$name'}';

/// The extension that holds the generated instance readers of [owner].
String generatedExtensionName(InterfaceElement owner) => '${_privacy(owner)}\$${owner.displayName}Readers';

String _privacy(Element element) => element.displayName.startsWith('_') ? '_' : '';

/// The class whose instances [element] belongs to, for an instance member of a class, enum, mixin or extension type.
InterfaceElement? receiverOf(Element element) => switch (element) {
  FieldElement(isStatic: false, enclosingElement: final InterfaceElement owner)
      || MethodElement(isStatic: false, enclosingElement: final InterfaceElement owner)
      || GetterElement(isStatic: false, enclosingElement: final InterfaceElement owner) => owner,
  _ => null,
};

/// A builder to derive a reader of [type] from: a constructor, a top-level function, a static method or an instance
/// method.
final class const Schema(final ExecutableElement builder, final InterfaceType type, final String? name, final bool nullable) {
  String get readerName => generatedReaderName(type.element, name);

  /// The class an instance method builder is called on; its reader is generated in that class's extension.
  InterfaceElement? get receiver => receiverOf(builder);

  Reader get reader => Reader(
    type,
    nullable,
    name,
    readerName,
    '',
    ReaderShape.value,
    '$label in ${builder.library.uri}',
    receiver,
  );

  /// How messages refer to [builder].
  String get label => switch (receiver) {
    final owner? => '${owner.displayName}.${builder.displayName}',
    null => invocation,
  };

  /// How generated code calls [builder].
  String get invocation => switch (builder) {
    _ when receiver != null => 'this.${builder.displayName}',
    ConstructorElement(name: null || 'new') => type.element.displayName,
    ConstructorElement(:final name) => '${type.element.displayName}.$name',
    ExecutableElement(enclosingElement: final InstanceElement owner) => '${owner.displayName}.${builder.displayName}',
    _ => builder.displayName,
  };
}

String? readerNameOf(FormalParameterElement parameter) =>
    _keyChecker.firstAnnotationOf(parameter)?.getField('reader')?.toStringValue();

String keyOf(FormalParameterElement parameter) =>
    _keyChecker.firstAnnotationOf(parameter)?.getField('key')?.toStringValue() ?? parameter.displayName;

/// When [parameter]'s default is used, from `@ConfigKey(useDefault:)`; `null` when it doesn't say.
ConfigFallbackBehavior? useDefaultOf(FormalParameterElement parameter) =>
    switch (_keyChecker.firstAnnotationOf(parameter)?.getField('useDefault')?.getField('index')?.toIntValue()) {
      final index? => ConfigFallbackBehavior.values[index],
      null => null,
    };

/// Whether `@ConfigKey(required: true)` makes [parameter] required in config.
bool requiredOf(FormalParameterElement parameter) =>
    _keyChecker.firstAnnotationOf(parameter)?.getField('required')?.toBoolValue() ?? false;

/// Whether a non-null [parameter] has a default: its own, or from `@ConfigKey(defaultValue:)`.
bool hasDefault(FormalParameterElement parameter) =>
    parameter.hasDefaultValue || _keyChecker.firstAnnotationOf(parameter)?.getField('defaultValue')?.isNull == false;

/// Whether [value] is a `@ConfigKey` annotation.
bool isConfigKey(DartObject? value) => switch (value?.type) {
  final type? => _keyChecker.isExactlyType(type),
  null => false,
};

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
      switch (_schemaChecker.annotationsOf(element).toList()) {
        case []:
          break;
        case [ final annotation ]:
          _declare(element, _nameOf(annotation), library.typeSystem);
        case _:
          problems.add((element, '@ConfigSchema can only be applied once; use separate declarations for more readers'));
      }
    }

    readers.insertAll(0, [ for (final schema in schemas) schema.reader ]);
    final builders = { for (final schema in schemas) schema.builder };
    for (final element in elements) {
      if (_keyChecker.hasAnnotationOf(element)
          && !(element is FormalParameterElement && builders.contains(element.enclosingElement))) {
        problems.add((element, '@ConfigKey must annotate a parameter of a @ConfigSchema constructor or function'));
      }
      if (_keyChecker.annotationsOf(element).length > 1) {
        problems.add((element, '@ConfigKey can only be applied once; combine key and reader in one annotation'));
      }
    }

    _checkUnique(library);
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
      case ClassElement(typeParameters: [ _, ... ]) && final ClassElement owner
          || ConstructorElement(enclosingElement: ClassElement(typeParameters: [ _, ... ]) && final ClassElement owner):
        problems.add((
          element,
          "@ConfigSchema can't generate a reader for generic ${owner.displayName}; declare a reader for a specific type instead",
        ));
      case final ClassElement element:
        switch (_classConstructor(element)) {
          case final constructor?:
            _declareConstructor(element, constructor, name);
          case null:
            problems.add((
              element,
              '@ConfigSchema class ${element.displayName} needs a primary, unnamed, or only constructor'
                  '${_isAbstract(element) ? ' (factories only, since ${element.displayName} is abstract)' : ''};'
                  ' or annotate the constructor to use',
            ));
        }
      case ConstructorElement(enclosingElement: final ClassElement owner) && final constructor:
        _declareConstructor(owner, constructor, name);
      case ConstructorElement() || SetterElement() || InstanceElement() || FormalParameterElement():
        problems.add((element, '@ConfigSchema must annotate a class, a constructor, a builder function, or a reader'));
      case FieldElement(isStatic: false, enclosingElement: ExtensionElement())
          || ExecutableElement(isStatic: false, enclosingElement: ExtensionElement()):
        problems.add((element, "@ConfigSchema can't be used on instance members of an extension; make it static"));
      case FieldElement(
            isStatic: false,
            enclosingElement: InterfaceElement(typeParameters: [ _, ... ]) && final InterfaceElement owner,
          )
          || ExecutableElement(
            isStatic: false,
            enclosingElement: InterfaceElement(typeParameters: [ _, ... ]) && final InterfaceElement owner,
          ):
        problems.add((
          element,
          "@ConfigSchema can't generate instance readers for generic ${owner.displayName}; make it static",
        ));
      case Element(enclosingElement: ExtensionElement(name: null)):
        problems.add((element, "@ConfigSchema can't be used on members of an unnamed extension; name the extension"));
      case _:
        switch ((_shapeOf(element), element)) {
          case ((final shape, final type), _):
            final receiver = receiverOf(element);
            final (anchor, suffix) = switch (element.enclosingElement) {
              _ when receiver != null => (element.displayName, ''),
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
              '${receiver == null ? '' : '${receiver.displayName}.'}${element.displayName} in ${element.library?.uri}',
              receiver,
            ));
          case (null, final ExecutableElement function) when function is! PropertyAccessorElement:
            _declareFunction(function, name, typeSystem);
          case (null, _):
            problems.add((
              element,
              '@ConfigSchema must annotate a class, a constructor, a ConfigReader<T>, a getter or no-argument function'
                  ' returning one, a function from ConfigCursor to ConfigResult<T>, or a function that builds a value',
            ));
        }
    }
  }

  void _declareConstructor(ClassElement owner, ConstructorElement constructor, String? name) {
    switch (constructor) {
      case _ when !_isCallable(constructor):
        problems.add((constructor, '@ConfigSchema on abstract class ${owner.displayName} needs a factory constructor'));
      case _:
        schemas.add(Schema(constructor, owner.thisType, name, false));
    }
  }

  void _declareFunction(ExecutableElement function, String? name, TypeSystem typeSystem) {
    final returnType = function.returnType;
    switch (typeSystem.promoteToNonNull(returnType)) {
      case _ when function.typeParameters.isNotEmpty:
        problems.add((function, "@ConfigSchema can't generate a reader from generic ${function.displayName}"));
      case InterfaceType(isDartAsyncFuture: true) || InterfaceType(isDartAsyncFutureOr: true):
        problems.add((function, '@ConfigSchema builder ${function.displayName} must be synchronous'));
      case final InterfaceType type:
        schemas.add(Schema(function, type, name, typeSystem.isNullable(returnType)));
      case _:
        problems.add((
          function,
          '@ConfigSchema builder ${function.displayName} must return a class type, not ${returnType.getDisplayString()}',
        ));
    }
  }

  /// Reports unnamed readers of the same type, built-ins included, and generated reader names that are declared more
  /// than once. A class's instance readers are checked together with the readers that aren't instance members.
  void _checkUnique(LibraryElement library) {
    final reported = <Reader>{};

    final unnamed = <(DartType, bool), List<Reader>>{
      for (final reader in builtInReaders(library)) (reader.type, reader.nullable): [ reader ],
    };
    for (final reader in readers.where((r) => r.name == null)) {
      (unnamed[(reader.type, reader.nullable)] ??= []).add(reader);
    }
    for (final group in unnamed.values) {
      final shared = [ for (final reader in group) if (reader.receiver == null) reader ];
      final owned = <InterfaceElement, List<Reader>>{};
      for (final reader in group) {
        if (reader.receiver case final owner?) {
          (owned[owner] ??= [ ...shared ]).add(reader);
        }
      }
      for (final clashing in [ shared, ...owned.values ]) {
        if (clashing.length > 1 && !reported.containsAll(clashing)) {
          problems.add((library, unnamedClash(clashing)));
          reported.addAll(clashing);
        }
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
        reported.addAll(clashing);
      }
    }

    final declared = <(InterfaceElement?, String), List<Reader>>{};
    for (final reader in readers.where((r) => r.suffix.isEmpty)) {
      (declared[(reader.receiver, reader.anchor)] ??= []).add(reader);
    }
    for (final MapEntry(key: (_, name), value: clashing) in declared.entries) {
      if (clashing.length > 1 && !reported.containsAll(clashing)) {
        problems.add((
          library,
          '$name is declared by multiple readers: ${clashing.map((r) => r.location).join(', ')}; '
              'rename one of them, or give a schema a different name',
        ));
      }
    }
  }

  static String? _nameOf(DartObject annotation) => annotation.getField('name')?.toStringValue();

  /// The constructor a class-level `@ConfigSchema` uses; only factories can be called on an abstract class.
  static ConstructorElement? _classConstructor(ClassElement element) {
    final callables = [
      for (final constructor in element.constructors)
        if (_isCallable(constructor)) constructor,
    ];
    return callables.where((c) => c.isPrimary).firstOrNull
        ?? callables.where((c) => c == element.unnamedConstructor).firstOrNull
        ?? (callables.length == 1 ? callables.single : null);
  }

  static bool _isAbstract(ClassElement element) => element.isAbstract || element.isSealed;

  static bool _isCallable(ConstructorElement constructor) {
    final isFactory = constructor.isFactory;
    final isAbstract = switch (constructor.enclosingElement) {
      ClassElement owner => _isAbstract(owner),
      _ => true,
    };

    return isFactory || !isAbstract;
  }

  static (ReaderShape, DartType)? _shapeOf(Element element) => switch (element) {
    PropertyInducingElement(:final type) || GetterElement(returnType: final type) => switch (type) {
      final InterfaceType type when _configReaderChecker.isExactlyType(type) =>
          (ReaderShape.value, type.typeArguments.single),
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

String unnamedClash(List<Reader> readers) =>
    'multiple unnamed readers for ${readers.first.typeName}: ${readers.map((r) => r.location).join(', ')}; '
    'either remove redundant @ConfigSchema annotations or give them names to uniquely identify them';

final _builtIns = Expando<List<Reader>>();

List<Reader> builtInReaders(LibraryElement library) {
  final types = library.typeProvider;
  final core = types.objectType.element.library;
  return _builtIns[core] ??= [
    for (final (type, expression) in <(DartType, String)>[
      (types.stringType, 'ConfigReader.string'),
      (types.intType, 'ConfigReader.integer'),
      (types.doubleType, 'ConfigReader.doubleReader'),
      (types.numType, 'ConfigReader.number'),
      (types.boolType, 'ConfigReader.boolean'),
      (core.classes.firstWhere((c) => c.name == 'Uri').thisType, 'ConfigReader.uri'),
      (types.mapType(types.stringType, types.dynamicType), 'ConfigReader.rawMap'),
      (types.listType(types.dynamicType), 'ConfigReader.rawList'),
    ])
      Reader(type, false, null, expression, '', ReaderShape.value, '$expression (built in)'),
  ];
}
