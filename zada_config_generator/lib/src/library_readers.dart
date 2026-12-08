import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/dart/element/type_system.dart';
import 'package:collection/collection.dart';
import 'package:source_gen/source_gen.dart';
import 'package:zada_config/zada_config.dart';

import 'names.dart';
import 'renames.dart';

const _schemaChecker = TypeChecker.typeNamed(ConfigSchema, inPackage: 'zada_config');
const _keyChecker = TypeChecker.typeNamed(ConfigKey, inPackage: 'zada_config');
const _configReaderChecker = TypeChecker.typeNamed(ConfigReader, inPackage: 'zada_config');
const _configResultChecker = TypeChecker.typeNamed(ConfigResult, inPackage: 'zada_config');
const _configCursorChecker = TypeChecker.typeNamed(ConfigCursor, inPackage: 'zada_config');
final _identifier = RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$');

enum ReaderShape { value, call, cursor }

/// A reader of [type], declared at [ref].
final class const Reader(
  final DartType type,
  final bool nullable,
  final String? name,
  final Ref ref,
  final ReaderShape shape,
  final String location,
) {
  /// The class this reader is an instance member of, or `null` when it isn't one.
  InterfaceElement? get receiver => switch (ref) {
    ThisRef(:final receiver) => receiver,
    TopLevelRef() => null,
  };

  String expression(Allocator allocator) {
    final target = allocator.ref(ref);
    return switch (shape) {
      ReaderShape.value => target,
      ReaderShape.call => '$target()',
      ReaderShape.cursor => '${allocator.configReader}($target)',
    };
  }

  /// Whether a schema on [owner] can use this reader; an instance reader can only be used by schemas on its own class.
  bool usableOn(InterfaceElement? owner) => receiver == null || receiver == owner;

  String get typeName => '${type.getDisplayString()}${nullable ? '?' : ''}';
}

/// The name of the reader generated for [element], `$TypeReader` or `$TypeReader$name`; private when [element] is, or
/// always with [forcePrivate].
String generatedReaderName(Element element, String? name, { bool forcePrivate = false }) =>
    '${_prefix(forcePrivate || _isPrivate(element))}\$${element.displayName}Reader${name == null ? '' : '\$$name'}';

/// The extension that holds the generated instance readers of [owner].
String generatedExtensionName(InterfaceElement owner) => '${_prefix(_isPrivate(owner))}\$${owner.displayName}Readers';

bool _isPrivate(Element element) => element.displayName.startsWith('_');

String _prefix(bool private) => private ? '_' : '';

/// The class whose instances [element] belongs to, for an instance member of a class, enum, mixin or extension type.
InterfaceElement? receiverOf(Element element) => switch (element) {
  FieldElement(isStatic: false, enclosingElement: final InterfaceElement owner)
      || MethodElement(isStatic: false, enclosingElement: final InterfaceElement owner)
      || GetterElement(isStatic: false, enclosingElement: final InterfaceElement owner) => owner,
  _ => null,
};

/// A builder to derive a reader of [type] from: a constructor, a top-level function, a static method or an instance
/// method. A [synthetic] schema has no `@ConfigSchema` of its own: it's generated for a union's variant that has no
/// reader, and its reader is private.
final class const Schema(
  final ExecutableElement builder,
  final InterfaceType type,
  final String? name,
  final bool nullable, {
  final Rename? rename,
  final bool synthetic = false,
}) {
  String get readerName => generatedReaderName(type.element, name, forcePrivate: synthetic);

  /// The class an instance method builder is called on; its reader is generated in that class's extension.
  InterfaceElement? get receiver => receiverOf(builder);

  Reader get reader => Reader(
    type,
    nullable,
    name,
    switch (receiver) {
      final owner? => ThisRef(owner, readerName),
      null => TopLevelRef((library: builder.library.uri, name: readerName)),
    },
    ReaderShape.value,
    '$label in ${builder.library.uri}',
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

/// A subtype of a union's sealed class, and the [tag] that picks it in config.
final class const Variant(final InterfaceElement element, final ConfigName tag);

/// A sealed class read as one of its [variants]: tagged by a key naming the variant, or with [discriminatorKey], by a
/// field holding its tag.
final class const Union(
  final ClassElement element,
  final String? name,
  final String? discriminatorKey,
  final List<Variant> variants,
) {
  String get readerName => generatedReaderName(element, name);

  Reader get reader => Reader(
    element.thisType,
    false,
    name,
    TopLevelRef((library: element.library.uri, name: readerName)),
    ReaderShape.value,
    '${element.displayName} in ${element.library.uri}',
  );
}

/// An enum read by the name of one of its [values], each with the name config uses for it. It's [renamed] when its
/// `@ConfigSchema` gives `rename:` or any value has a `@ConfigKey`, even if every name comes out the same.
final class const EnumSchema(
  final EnumElement element,
  final String? name,
  final List<(FieldElement, ConfigName)> values,
  final bool renamed,
) {
  String get readerName => generatedReaderName(element, name);

  Reader get reader => Reader(
    element.thisType,
    false,
    name,
    TopLevelRef((library: element.library.uri, name: readerName)),
    ReaderShape.value,
    '${element.displayName} in ${element.library.uri}',
  );
}

/// The constructor a class-level `@ConfigSchema` uses; only factories can be called on an abstract class.
ConstructorElement? classConstructor(ClassElement element) {
  final callables = [
    for (final constructor in element.constructors)
      if (_isCallable(constructor)) constructor,
  ];
  return callables.where((c) => c.isPrimary).firstOrNull
      ?? callables.where((c) => c == element.unnamedConstructor).firstOrNull
      ?? (callables.length == 1 ? callables.single : null);
}

/// What [element] needs when [classConstructor] finds no constructor.
String constructorNeeded(ClassElement element) =>
    'needs a primary, unnamed, or a single constructor'
    '${_isAbstract(element) ? ' (factories only, since ${element.displayName} is abstract)' : ''};'
    ' or annotate the specific constructor to use';

bool _isAbstract(ClassElement element) => element.isAbstract || element.isSealed;

bool _isCallable(ConstructorElement constructor) {
  final isFactory = constructor.isFactory;
  final isAbstract = switch (constructor.enclosingElement) {
    ClassElement owner => _isAbstract(owner),
    _ => true,
  };

  return isFactory || !isAbstract;
}

/// What a `@ConfigSchema` says.
final class const _SchemaOptions(
  /// The reader's name, from `name:`.
  final String? name,
  /// The field that tags a union, from `discriminatorKey:`.
  final String? discriminatorKey,
  /// A variant's tag, from `discriminator:`.
  final String? discriminator,
  /// How default names are renamed, from `rename:`.
  final Rename? rename,
) {
  factory of(DartObject annotation) => _SchemaOptions(
    annotation.getField('name')?.toStringValue(),
    annotation.getField('discriminatorKey')?.toStringValue(),
    annotation.getField('discriminator')?.toStringValue(),
    switch (annotation.getField('rename')) {
      null || DartObject(isNull: true) => null,
      final mapper => Rename.of(mapper),
    },
  );
}

/// What a parameter's `@ConfigKey` says, or the defaults when it has none.
final class const KeyOptions(
  /// The config key, which is the parameter's name, renamed by its schema, unless `key:` gives one.
  final ConfigName key,
  /// The name of the reader `reader:` picks.
  final String? reader,
  /// When the default is used, from `useDefault:`; `null` when it doesn't say.
  final ConfigFallbackBehavior? useDefault,
  /// Whether `required: true` makes the key required in config.
  final bool required,
  /// Whether `defaultValue:` gives a default.
  final bool hasDefaultValue,
) {
  /// [parameter]'s options, in a schema that renames default names with [rename].
  factory of(FormalParameterElement parameter, Rename? rename) {
    final annotation = _keyChecker.firstAnnotationOf(parameter);
    return KeyOptions(
      switch (annotation?.getField('key')?.toStringValue()) {
        final key? => LiteralName(key),
        null => ConfigName.of(parameter.displayName, rename),
      },
      annotation?.getField('reader')?.toStringValue(),
      switch (annotation?.getField('useDefault')?.getField('index')?.toIntValue()) {
        final index? => ConfigFallbackBehavior.values[index],
        null => null,
      },
      annotation?.getField('required')?.toBoolValue() ?? false,
      annotation?.getField('defaultValue')?.isNull == false,
    );
  }
}

/// Whether [value] is a `@ConfigKey` annotation.
bool isConfigKey(DartObject? value) => switch (value?.type) {
  final type? => _keyChecker.isExactlyType(type),
  null => false,
};

/// What one `@ConfigSchema` declares: a schema, a reader, a union, an enum, or a failure saying why it declares none of them.
sealed class const _Declaration();

final class const _SchemaDeclaration(final Schema schema) extends _Declaration;

final class const _ReaderDeclaration(final Reader reader) extends _Declaration;

final class const _UnionDeclaration(final Union union) extends _Declaration;

final class const _EnumDeclaration(final EnumSchema schema) extends _Declaration;

final class const _DeclarationFailure(final Element element, final String message) extends _Declaration;

/// The readers and schemas a library declares, and any misuse of the annotations in it.
final class LibraryReaders {
  static final _cache = Expando<LibraryReaders>();

  final List<Schema> schemas = [];
  final List<Union> unions = [];
  final List<EnumSchema> enums = [];
  final List<Reader> readers = [];
  final List<(Element, String)> problems = [];

  factory of(LibraryElement library) => _cache[library] ??= LibraryReaders._(library);

  LibraryReaders._(LibraryElement library) {
    // todo do we need to force evaluation here with .toList()?
    final elements = _annotatable(library).toList();
    for (final element in elements) {
      switch (_schemaChecker.annotationsOf(element).toList()) {
        case []:
          break;
        case [ final annotation ]:
          switch (_declare(element, _SchemaOptions.of(annotation), library.typeSystem)) {
            case _SchemaDeclaration(:final schema):
              schemas.add(schema);
            case _ReaderDeclaration(:final reader):
              readers.add(reader);
            case _UnionDeclaration(:final union):
              unions.add(union);
            case _EnumDeclaration(:final schema):
              enums.add(schema);
            case _DeclarationFailure(:final element, :final message):
              problems.add((element, message));
          }
        case _:
          problems.add((element, '@ConfigSchema can only be applied once; use separate declarations for more readers'));
      }
    }

    readers.insertAll(0, [
      for (final schema in schemas) schema.reader,
      for (final union in unions) union.reader,
      for (final schema in enums) schema.reader,
    ]);
    final builders = {
      for (final schema in schemas) schema.builder,
      for (final union in unions)
        for (final Variant(:element) in union.variants)
          if (element is ClassElement) ?classConstructor(element),
    };
    for (final element in elements) {
      switch (_keyChecker.firstAnnotationOf(element)) {
        case null:
          break;
        case _ when element is FormalParameterElement && builders.contains(element.enclosingElement):
          break;
        case final annotation when _isSchemaEnumValue(element):
          if (_enumValueKeyProblem(annotation) case final problem?) {
            problems.add((element, '@ConfigKey on enum value ${element.displayName} can only set its config name; $problem'));
          }
        case _:
          problems.add((
            element,
            '@ConfigKey must annotate a parameter of a @ConfigSchema constructor or function, '
                'or a value of a @ConfigSchema enum',
          ));
      }
      if (_keyChecker.annotationsOf(element).length > 1) {
        problems.add((element, '@ConfigKey can only be applied once; combine key and reader in one annotation'));
      }
    }

    _checkUnique(library);
  }

  /// Whether [element] is a value of an enum with `@ConfigSchema`.
  static bool _isSchemaEnumValue(Element element) => switch (element) {
    FieldElement(isEnumConstant: true, :final enclosingElement) => _schemaChecker.hasAnnotationOf(enclosingElement),
    _ => false,
  };

  /// What to fix in [annotation], a `@ConfigKey` on an enum value, so that it gives a key and nothing else; `null` when
  /// it already does.
  static String? _enumValueKeyProblem(DartObject annotation) {
    final extra = [
      if (annotation.getField('reader')?.isNull == false) 'reader:',
      if (annotation.getField('defaultValue')?.isNull == false) 'defaultValue:',
      if (annotation.getField('useDefault')?.isNull == false) 'useDefault:',
      if (annotation.getField('required')?.toBoolValue() == true) 'required:',
    ];
    return switch ([
      if (annotation.getField('key')?.toStringValue() == null) 'give it a key',
      if (extra.isNotEmpty) 'remove ${extra.join(', ')}',
    ]) {
      [] => null,
      final fixes => fixes.join(' and '),
    };
  }

  void throwProblems() {
    switch (problems) {
      case []:
        break;
      case [ (final element, final message) ]:
        throw InvalidGenerationSource(message, element: element);
      case [ (final element, _), ... ]:
        throw InvalidGenerationSource(
          [
            '${problems.length} @ConfigSchema problems',
            for (final (element, message) in problems)
              switch (_locationOf(element)) {
                final location? => '  $location: $message',
                null => '  $message',
              },
          ].join('\n'),
          element: element,
        );
    }
  }

  /// Where [element] is declared, as `uri:line:column`; `null` for a library, whose problems name what they're about.
  static String? _locationOf(Element element) => switch ((element.firstFragment, element.firstFragment.libraryFragment)) {
    (LibraryFragment(), _) || (_, null) => null,
    (final fragment, final file?) =>
        '${file.source.uri}:${file.lineInfo.getLocation(fragment.nameOffset ?? fragment.offset)}',
  };

  /// What a `@ConfigSchema` saying [options] on [element] declares. Checks that apply to every kind of declaration are
  /// made here; each kind's helper checks the rest.
  static _Declaration _declare(Element element, _SchemaOptions options, TypeSystem typeSystem) => switch (element) {
    _ when options.name != null && !_identifier.hasMatch(options.name!) =>
        _DeclarationFailure(element, "reader name '${options.name}' must be a valid Dart identifier"),
    final ClassElement element => _declareClass(element, options),
    final EnumElement element => _declareEnum(element, options),
    final ConstructorElement constructor => _declareConstructor(constructor, options),
    _ when options.discriminatorKey != null => _discriminatorKeyFailure(element),
    _ when options.discriminator != null => _discriminatorFailure(element),
    SetterElement() || InstanceElement() || FormalParameterElement() => _DeclarationFailure(
      element,
      '@ConfigSchema must annotate a class, an enum, a constructor, a builder function, or a reader',
    ),
    FieldElement(isStatic: false, enclosingElement: ExtensionElement())
        || ExecutableElement(isStatic: false, enclosingElement: ExtensionElement()) =>
        _DeclarationFailure(element, "@ConfigSchema can't be used on instance members of an extension; make it static"),
    Element(enclosingElement: ExtensionElement(name: null)) =>
        _DeclarationFailure(element, "@ConfigSchema can't be used on members of an unnamed extension; name the extension"),
    _ => switch ((_shapeOf(element), element)) {
      (_?, _) when options.rename != null => _DeclarationFailure(
        element,
        '@ConfigSchema(rename:) only applies to what the generator reads: a schema, an enum or a union',
      ),
      ((final shape, final type), _) => _declareReader(element, options.name, shape, type, typeSystem),
      (null, final ExecutableElement function) when function is! PropertyAccessorElement =>
          _declareFunction(function, options, typeSystem),
      (null, _) => _DeclarationFailure(
        element,
        '@ConfigSchema must annotate a class, an enum, a constructor, a ConfigReader<T>, a no-argument function'
            ' returning one, a function from ConfigCursor to ConfigResult<T> (each as a variable, getter or'
            ' function), or a function that builds a value',
      ),
    },
  };

  /// A class-level `@ConfigSchema`: a union for a sealed class, or else built with the constructor [classConstructor]
  /// picks.
  static _Declaration _declareClass(ClassElement element, _SchemaOptions options) => switch (classConstructor(element)) {
    _ when element.typeParameters.isNotEmpty => _genericClassFailure(element, element),
    _ when options.discriminator != null && !_isVariant(element) => _discriminatorFailure(element),
    _ when element.isSealed => _declareUnion(element, options),
    _ when options.discriminatorKey != null => _discriminatorKeyFailure(element),
    final constructor? =>
        _SchemaDeclaration(Schema(constructor, element.thisType, options.name, false, rename: options.rename)),
    null => _DeclarationFailure(element, '@ConfigSchema class ${element.displayName} ${constructorNeeded(element)}'),
  };

  /// An enum's `@ConfigSchema`: a reader of its values by name, given by `@ConfigKey` or else renamed. A generic enum
  /// can't be read without its type arguments.
  static _Declaration _declareEnum(EnumElement element, _SchemaOptions options) {
    final constants = element.fields.where((field) => field.isEnumConstant).toList();
    final values = [
      for (final constant in constants)
        (constant, switch (_keyChecker.firstAnnotationOf(constant)?.getField('key')?.toStringValue()) {
          final key? => LiteralName(key) as ConfigName,
          null => ConfigName.of(constant.displayName, options.rename),
        }),
    ];
    final renamed = options.rename != null || constants.any(_keyChecker.hasAnnotationOf);
    final shared = _sharedNames(values);
    return switch (element) {
      EnumElement(typeParameters: [ _, ... ]) => _genericClassFailure(element, element),
      _ when options.discriminatorKey != null => _discriminatorKeyFailure(element),
      _ when options.discriminator != null && !_isVariant(element) => _discriminatorFailure(element),
      _ when shared.isNotEmpty => _DeclarationFailure(
        element,
        'values of ${element.displayName} share a name: ${shared.join(', ')}; give one a @ConfigKey',
      ),
      _ => _EnumDeclaration(EnumSchema(element, options.name, values, renamed)),
    };
  }

  /// `@ConfigSchema` on [constructor], which must belong to a class that isn't generic and must be callable.
  static _Declaration _declareConstructor(ConstructorElement constructor, _SchemaOptions options) =>
      switch (constructor.enclosingElement) {
        ClassElement(typeParameters: [ _, ... ]) && final owner => _genericClassFailure(constructor, owner),
        _ when options.discriminatorKey != null => _discriminatorKeyFailure(constructor),
        final ClassElement owner when options.discriminator != null && !_isVariant(owner) =>
            _discriminatorFailure(constructor),
        final ClassElement owner when !_isCallable(constructor) => _DeclarationFailure(
          constructor,
          '@ConfigSchema on abstract class ${owner.displayName} needs a factory constructor',
        ),
        final ClassElement owner =>
            _SchemaDeclaration(Schema(constructor, owner.thisType, options.name, false, rename: options.rename)),
        final owner => _DeclarationFailure(
          constructor,
          '@ConfigSchema can only use constructors of classes, not of ${owner.displayName}',
        ),
      };

  static _DeclarationFailure _genericClassFailure(Element element, InterfaceElement owner) => _DeclarationFailure(
    element,
    "@ConfigSchema can't generate a reader for generic ${owner.displayName}; declare a reader for a specific type instead",
  );

  static _DeclarationFailure _discriminatorKeyFailure(Element element) => _DeclarationFailure(
    element,
    '@ConfigSchema(discriminatorKey:) only applies to a sealed class, which is read as a union of its subtypes',
  );

  static _DeclarationFailure _discriminatorFailure(Element element) => _DeclarationFailure(
    element,
    '@ConfigSchema(discriminator:) only applies to a variant of a @ConfigSchema sealed class, or one of its constructors',
  );

  /// A sealed class's `@ConfigSchema`: a union of its direct subtypes, each tagged by its `discriminator:` or else its
  /// name. Every subtype must be a class or an enum that isn't generic, with one tag of its own.
  static _Declaration _declareUnion(ClassElement element, _SchemaOptions options) {
    final subtypes = _subtypesOf(element);
    final tags = { for (final subtype in subtypes) subtype: _discriminatorsOf(subtype) };
    final variants = [
      for (final MapEntry(:key, :value) in tags.entries)
        Variant(key, switch (value.firstOrNull) {
          final tag? => LiteralName(tag),
          null => ConfigName.of(key.displayName, options.rename),
        }),
    ];
    final unreadable = [
      for (final subtype in subtypes)
        if (_unreadable(subtype) case final reason?) '${subtype.displayName} ($reason)',
    ];
    final retagged = [
      for (final MapEntry(:key, :value) in tags.entries)
        if (value.length > 1) '${key.displayName} (${value.map((tag) => "'$tag'").join(', ')})',
    ];
    final shared = _sharedNames([ for (final variant in variants) (variant.element, variant.tag) ]);
    final name = element.displayName;
    return switch (variants) {
      [] => _DeclarationFailure(element, '@ConfigSchema sealed class $name has no subtypes to read'),
      _ when unreadable.isNotEmpty =>
          _DeclarationFailure(element, "variants of $name can't be read: ${unreadable.join(', ')}"),
      _ when retagged.isNotEmpty =>
          _DeclarationFailure(element, 'variants of $name give more than one discriminator: ${retagged.join(', ')}'),
      _ when shared.isNotEmpty =>
          _DeclarationFailure(element, 'variants of $name share a tag: ${shared.join(', ')}; give one a discriminator'),
      _ => _UnionDeclaration(Union(element, options.name, options.discriminatorKey, variants)),
    };
  }

  /// Each name that more than one of [named] is known to have before the generated code runs, with the elements that
  /// share it: `'same' (First, Second)`.
  static List<String> _sharedNames(List<(Element, ConfigName)> named) => [
    for (final MapEntry(:key, :value) in named.groupListsBy((entry) => entry.$2.literal).entries)
      if (key != null && value.length > 1) "'$key' (${value.map((entry) => entry.$1.displayName).join(', ')})",
  ];

  /// The classes, enums, mixins and extension types that directly extend, implement or mix in [element].
  static List<InterfaceElement> _subtypesOf(ClassElement element) {
    final library = element.library;
    return [
      for (final candidate in <InterfaceElement>[
        ...library.classes, ...library.enums, ...library.mixins, ...library.extensionTypes,
      ])
        if (_supertypesOf(candidate).contains(element)) candidate,
    ];
  }

  static Iterable<InterfaceElement> _supertypesOf(InterfaceElement element) => [
    ?element.supertype,
    ...element.interfaces,
    ...element.mixins,
    if (element is MixinElement) ...element.superclassConstraints,
  ].map((type) => type.element);

  /// Whether [element] is a variant of a union: a direct subtype of a sealed class with a class-level `@ConfigSchema`.
  static bool _isVariant(InterfaceElement element) => _supertypesOf(element).any((supertype) =>
      supertype is ClassElement && supertype.isSealed && _schemaChecker.hasAnnotationOf(supertype));

  /// The tags the `@ConfigSchema`s on [element] and its constructors give it.
  static List<String> _discriminatorsOf(InterfaceElement element) => {
    for (final annotated in <Element>[ element, ...element.constructors ])
      for (final annotation in _schemaChecker.annotationsOf(annotated))
        ?_SchemaOptions.of(annotation).discriminator,
  }.toList();

  /// Why [element] can't be a variant, or `null` when it can.
  static String? _unreadable(InterfaceElement element) => switch (element) {
    InterfaceElement(typeParameters: [ _, ... ]) => 'generic',
    ClassElement() || EnumElement() => null,
    MixinElement() => 'a mixin',
    _ => 'an extension type',
  };

  /// `@ConfigSchema` on [function], a builder of the class it returns, which must not be generic or asynchronous.
  static _Declaration _declareFunction(ExecutableElement function, _SchemaOptions options, TypeSystem typeSystem) {
    final _SchemaOptions(:name, :rename) = options;
    final returnType = function.returnType;
    return switch (typeSystem.promoteToNonNull(returnType)) {
      _ when function.typeParameters.isNotEmpty =>
          _DeclarationFailure(function, "@ConfigSchema can't generate a reader from generic ${function.displayName}"),
      InterfaceType(isDartAsyncFuture: true) || InterfaceType(isDartAsyncFutureOr: true) =>
          _DeclarationFailure(function, '@ConfigSchema builder ${function.displayName} must be synchronous'),
      final InterfaceType type =>
          _SchemaDeclaration(Schema(function, type, name, typeSystem.isNullable(returnType), rename: rename)),
      _ => _DeclarationFailure(
        function,
        '@ConfigSchema builder ${function.displayName} must return a class type, not ${returnType.getDisplayString()}',
      ),
    };
  }

  /// The reader [element] declares, of the [shape] its type has, reading [type].
  static _Declaration _declareReader(Element element, String? name, ReaderShape shape, DartType type, TypeSystem typeSystem) {
    final receiver = receiverOf(element);
    return _ReaderDeclaration(Reader(
      typeSystem.promoteToNonNull(type),
      typeSystem.isNullable(type),
      name,
      switch (element.enclosingElement) {
        _ when receiver != null => ThisRef(receiver, element.displayName),
        final InstanceElement owner => TopLevelRef(topLevelOf(owner), element.displayName),
        _ => TopLevelRef(topLevelOf(element)),
      },
      shape,
      '${receiver == null ? '' : '${receiver.displayName}.'}${element.displayName} in ${element.library?.uri}',
    ));
  }

  /// Reports unnamed readers of the same type, built-ins included, and generated reader names that are declared more
  /// than once. A class's instance readers are checked among themselves, since they shadow the others.
  void _checkUnique(LibraryElement library) {
    final reported = <Reader>{};

    final unnamed = [ ...builtInReaders(library), ...readers.where((r) => r.name == null) ];
    for (final (_, clashing) in clashes(unnamed, (reader) => (reader.type, reader.nullable, reader.receiver))) {
      problems.add((library, unnamedClash(clashing)));
      reported.addAll(clashing);
    }

    for (final (name, clashing) in clashes(readers, (reader) => reader.name)) {
      problems.add((library, nameClash(name, clashing)));
      reported.addAll(clashing);
    }

    for (final ((_, name), clashing) in clashes(readers, _declaredName)) {
      if (!reported.containsAll(clashing)) {
        problems.add((
          library,
          '$name is declared by multiple readers: ${clashing.map((r) => r.location).join(', ')}; '
              'rename one of them, or give a schema a different name',
        ));
      }
    }
  }

  /// The name [reader] declares, in its class for an instance reader; `null` for a static member, which is declared in
  /// its owner.
  static (InterfaceElement?, String)? _declaredName(Reader reader) => switch (reader.ref) {
    TopLevelRef(:final symbol, member: null) => (null, symbol.name),
    ThisRef(:final receiver, :final member) => (receiver, member),
    TopLevelRef() => null,
  };


  /// The shape of the reader [element] declares, from the type of a reference to it: a variable's type, a getter's
  /// return type, or a function's tear-off type.
  static (ReaderShape, DartType)? _shapeOf(Element element) => switch (element) {
    PropertyInducingElement(:final type) || GetterElement(returnType: final type) => _shapeOfType(type),
    final ExecutableElement function => _shapeOfType(function.type),
    _ => null,
  };

  static (ReaderShape, DartType)? _shapeOfType(DartType type) => switch (type) {
    _ when type.nullabilitySuffix == NullabilitySuffix.question => null,
    InterfaceType(typeArguments: [ final read ]) when _configReaderChecker.isExactlyType(type) => (ReaderShape.value, read),
    FunctionType(typeParameters: [], formalParameters: [], returnType: final InterfaceType returned)
        when returned.nullabilitySuffix != NullabilitySuffix.question && _configReaderChecker.isExactlyType(returned) =>
        (ReaderShape.call, returned.typeArguments.single),
    FunctionType(typeParameters: [], formalParameters: [ final cursor ], returnType: final InterfaceType returned)
        when cursor.isRequiredPositional && _configCursorChecker.isExactlyType(cursor.type)
            && returned.nullabilitySuffix != NullabilitySuffix.question && _configResultChecker.isExactlyType(returned) =>
        (ReaderShape.cursor, returned.typeArguments.single),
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

/// The groups of [readers] that share a key, for each key more than one of them has; readers whose key is `null` are
/// left out.
List<(K, List<Reader>)> clashes<K extends Object>(Iterable<Reader> readers, K? Function(Reader reader) keyOf) => [
  for (final MapEntry(:key, :value) in readers.groupListsBy(keyOf).entries)
    if (key != null && value.length > 1) (key, value),
];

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
    for (final (type, member) in <(DartType, String)>[
      (types.stringType, 'string'),
      (types.intType, 'integer'),
      (types.doubleType, 'doubleReader'),
      (types.numType, 'number'),
      (types.boolType, 'boolean'),
      (core.classes.firstWhere((c) => c.name == 'Uri').thisType, 'uri'),
      (types.mapType(types.stringType, types.dynamicType), 'rawMap'),
      (types.listType(types.dynamicType), 'rawList'),
    ])
      Reader(
        type,
        false,
        null,
        TopLevelRef(zadaConfig('ConfigReader'), member),
        ReaderShape.value,
        'ConfigReader.$member (built in)',
      ),
  ];
}
