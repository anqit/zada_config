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

const _readableChecker = TypeChecker.typeNamed(ConfigReadable, inPackage: 'zada_config');
const _nameChecker = TypeChecker.typeNamed(ConfigName, inPackage: 'zada_config');
const _fieldChecker = TypeChecker.typeNamed(ConfigField, inPackage: 'zada_config');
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
  /// The class that owns this reader when it's an instance member, or `null` otherwise.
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

  /// Whether a builder on [owner] can use this reader; an instance reader can only be used by builders on its own class.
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

/// The class that owns [element], when it's an instance member of a class, enum, mixin or extension type.
InterfaceElement? receiverOf(Element element) => switch (element) {
  FieldElement(isStatic: false, enclosingElement: final InterfaceElement owner)
      || MethodElement(isStatic: false, enclosingElement: final InterfaceElement owner)
      || GetterElement(isStatic: false, enclosingElement: final InterfaceElement owner) => owner,
  _ => null,
};

/// A builder from which to derive a reader of [type]: a constructor, a top-level function, a static method or an instance
/// method. A [synthetic] builder has no `@ConfigReadable` of its own: it's generated for a union's variant that has no
/// reader, and its reader is private.
final class const ReadableBuilder(
  final ExecutableElement builder,
  final InterfaceType type,
  final String? name,
  final bool nullable, {
  final Rename? rename,
  final bool synthetic = false,
}) {
  String get readerName => generatedReaderName(type.element, name, forcePrivate: synthetic);

  /// The class on which an instance method builder is called; its reader is generated in that class's extension.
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
final class const Variant(final InterfaceElement element, final KeyName tag);

/// A sealed class read as one of its [variants]: tagged by a key naming the variant, or with [discriminatorKey], by a
/// field holding its tag.
final class const ReadableUnion(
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

/// An enum read by the name of one of its [values], each with its config name. It's [renamed] when its
/// `@ConfigReadable` gives `rename:` or any value has a `@ConfigName`, even if every name comes out the same.
final class const ReadableEnum(
  final EnumElement element,
  final String? name,
  final List<(FieldElement, KeyName)> values,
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

/// The constructor used by a class-level `@ConfigReadable`; only factories can be called on an abstract class.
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
    ' or annotate the constructor that should be used';

bool _isAbstract(ClassElement element) => element.isAbstract || element.isSealed;

bool _isCallable(ConstructorElement constructor) {
  final isFactory = constructor.isFactory;
  final isAbstract = switch (constructor.enclosingElement) {
    ClassElement owner => _isAbstract(owner),
    _ => true,
  };

  return isFactory || !isAbstract;
}

/// The options of a `@ConfigReadable`.
final class const _ReadableOptions(
  /// The reader's name, from `name:`.
  final String? name,
  /// The field that tags a union, from `discriminatorKey:`.
  final String? discriminatorKey,
  /// How default names are renamed, from `rename:`.
  final Rename? rename,
) {
  factory of(DartObject annotation) => _ReadableOptions(
    annotation.getField('name')?.toStringValue(),
    annotation.getField('discriminatorKey')?.toStringValue(),
    switch (annotation.getField('rename')) {
      null || DartObject(isNull: true) => null,
      final mapper => Rename.of(mapper),
    },
  );
}

/// The name given by [element]'s `@ConfigName`; `null` when it has none.
String? configNameOf(Element element) => _nameChecker.firstAnnotationOf(element)?.getField('name')?.toStringValue();

/// [element]'s config name: the one given by its `@ConfigName`, or else [name] renamed by [rename].
KeyName _keyNameOf(Element element, String name, Rename? rename) => switch (configNameOf(element)) {
  final given? => LiteralName(given),
  null => KeyName.of(name, rename),
};

/// The options of a parameter's `@ConfigName` and `@ConfigField`, or the defaults when it has neither.
final class const FieldOptions(
  /// The config key: the name given by `@ConfigName`, or else the parameter's name, renamed by its builder's `rename:`.
  final KeyName key,
  /// The name of the reader picked by `reader:`.
  final String? reader,
  /// When the default is used, from `useDefault:`; `null` when not given.
  final ConfigFallbackBehavior? useDefault,
  /// Whether `required: true` makes the key required in config.
  final bool required,
  /// Whether `defaultValue:` gives a default.
  final bool hasDefaultValue,
) {
  /// [parameter]'s options, in a builder that renames default names with [rename].
  factory of(FormalParameterElement parameter, Rename? rename) {
    final annotation = _fieldChecker.firstAnnotationOf(parameter);
    return FieldOptions(
      _keyNameOf(parameter, parameter.displayName, rename),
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

/// Whether [value] is a `@ConfigField` annotation.
bool isConfigField(DartObject? value) => switch (value?.type) {
  final type? => _fieldChecker.isExactlyType(type),
  null => false,
};

/// What one `@ConfigReadable` declares: a builder, a reader, a union, an enum, or a failure saying why it declares none of them.
sealed class const _Declaration();

final class const _BuilderDeclaration(final ReadableBuilder readable) extends _Declaration;

final class const _ReaderDeclaration(final Reader reader) extends _Declaration;

final class const _UnionDeclaration(final ReadableUnion union) extends _Declaration;

final class const _EnumDeclaration(final ReadableEnum readable) extends _Declaration;

final class const _DeclarationFailure(final Element element, final String message) extends _Declaration;

/// The readers and builders declared by a library, and any misuse of the annotations in it.
final class LibraryReaders {
  static final _cache = Expando<LibraryReaders>();

  final List<ReadableBuilder> builders = [];
  final List<ReadableUnion> unions = [];
  final List<ReadableEnum> enums = [];
  final List<Reader> readers = [];
  final List<(Element, String)> problems = [];

  factory of(LibraryElement library) => _cache[library] ??= LibraryReaders._(library);

  LibraryReaders._(LibraryElement library) {
    // todo do we need to force evaluation here with .toList()?
    final elements = _annotatable(library).toList();
    for (final element in elements) {
      switch (_readableChecker.annotationsOf(element).toList()) {
        case []:
          break;
        case [ final annotation ]:
          switch (_declare(element, _ReadableOptions.of(annotation), library.typeSystem)) {
            case _BuilderDeclaration(:final readable):
              builders.add(readable);
            case _ReaderDeclaration(:final reader):
              readers.add(reader);
            case _UnionDeclaration(:final union):
              unions.add(union);
            case _EnumDeclaration(:final readable):
              enums.add(readable);
            case _DeclarationFailure(:final element, :final message):
              problems.add((element, message));
          }
        case _:
          problems.add((element, '@ConfigReadable can only be applied once; use separate declarations for more readers'));
      }
    }

    readers.insertAll(0, [
      for (final readable in builders) readable.reader,
      for (final union in unions) union.reader,
      for (final readable in enums) readable.reader,
    ]);
    final builderElements = {
      for (final readable in builders) readable.builder,
      for (final union in unions)
        for (final Variant(:element) in union.variants)
          if (element is ClassElement) ?classConstructor(element),
    };
    bool isBuilderParameter(Element element) =>
        element is FormalParameterElement && builderElements.contains(element.enclosingElement);
    for (final element in elements) {
      if (_nameChecker.hasAnnotationOf(element) && !isBuilderParameter(element) && !_isNamedInConfig(element)) {
        problems.add((
          element,
          '@ConfigName must annotate a parameter of a @ConfigReadable constructor or function, a value of a '
              '@ConfigReadable enum, or a variant of a @ConfigReadable union or one of its constructors',
        ));
      }
      if (_fieldChecker.hasAnnotationOf(element) && !isBuilderParameter(element)) {
        problems.add((element, '@ConfigField must annotate a parameter of a @ConfigReadable constructor or function'));
      }
      for (final (checker, annotation) in [ (_nameChecker, '@ConfigName'), (_fieldChecker, '@ConfigField') ]) {
        if (checker.annotationsOf(element).length > 1) {
          problems.add((element, '$annotation can only be applied once'));
        }
      }
    }

    _checkUnique(library);
  }

  /// Whether [element] is named in config without being a parameter: a value of a `@ConfigReadable` enum, or a union's
  /// variant or one of its constructors.
  static bool _isNamedInConfig(Element element) => switch (element) {
    FieldElement(isEnumConstant: true, :final enclosingElement) => _readableChecker.hasAnnotationOf(enclosingElement),
    final InterfaceElement variant => _isVariant(variant),
    ConstructorElement(enclosingElement: final variant) => _isVariant(variant),
    _ => false,
  };

  void throwProblems() {
    switch (problems) {
      case []:
        break;
      case [ (final element, final message) ]:
        throw InvalidGenerationSource(message, element: element);
      case [ (final element, _), ... ]:
        throw InvalidGenerationSource(
          [
            '${problems.length} @ConfigReadable problems',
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

  /// Where [element] is declared, as `uri:line:column`; `null` for a library, whose problems name their subject.
  static String? _locationOf(Element element) => switch ((element.firstFragment, element.firstFragment.libraryFragment)) {
    (LibraryFragment(), _) || (_, null) => null,
    (final fragment, final file?) =>
        '${file.source.uri}:${file.lineInfo.getLocation(fragment.nameOffset ?? fragment.offset)}',
  };

  /// The declaration made by a `@ConfigReadable` with [options] on [element]. Checks that apply to every kind of
  /// declaration are made here; each kind's helper checks the rest.
  static _Declaration _declare(Element element, _ReadableOptions options, TypeSystem typeSystem) => switch (element) {
    _ when options.name != null && !_identifier.hasMatch(options.name!) =>
        _DeclarationFailure(element, "reader name '${options.name}' must be a valid Dart identifier"),
    final ClassElement element => _declareClass(element, options),
    final EnumElement element => _declareEnum(element, options),
    final ConstructorElement constructor => _declareConstructor(constructor, options),
    _ when options.discriminatorKey != null => _discriminatorKeyFailure(element),
    SetterElement() || InstanceElement() || FormalParameterElement() => _DeclarationFailure(
      element,
      '@ConfigReadable must annotate a class, an enum, a constructor, a builder function, or a reader',
    ),
    FieldElement(isStatic: false, enclosingElement: ExtensionElement())
        || ExecutableElement(isStatic: false, enclosingElement: ExtensionElement()) =>
        _DeclarationFailure(element, "@ConfigReadable can't be used on instance members of an extension; make it static"),
    Element(enclosingElement: ExtensionElement(name: null)) =>
        _DeclarationFailure(element, "@ConfigReadable can't be used on members of an unnamed extension; name the extension"),
    _ => switch ((_shapeOf(element), element)) {
      (_?, _) when options.rename != null => _DeclarationFailure(
        element,
        '@ConfigReadable(rename:) only applies to a builder, an enum or a union',
      ),
      ((final shape, final type), _) => _declareReader(element, options.name, shape, type, typeSystem),
      (null, final ExecutableElement function) when function is! PropertyAccessorElement =>
          _declareFunction(function, options, typeSystem),
      (null, _) => _DeclarationFailure(
        element,
        '@ConfigReadable must annotate a class, an enum, a constructor, a ConfigReader<T>, a no-argument function'
            ' returning one, a function from ConfigCursor to ConfigResult<T> (each as a variable, getter or'
            ' function), or a function that builds a value',
      ),
    },
  };

  /// A class-level `@ConfigReadable`: a union for a sealed class, or else built with the constructor picked by
  /// [classConstructor].
  static _Declaration _declareClass(ClassElement element, _ReadableOptions options) => switch (classConstructor(element)) {
    _ when element.typeParameters.isNotEmpty => _genericClassFailure(element, element),
    _ when element.isSealed => _declareUnion(element, options),
    _ when options.discriminatorKey != null => _discriminatorKeyFailure(element),
    final constructor? =>
        _BuilderDeclaration(ReadableBuilder(constructor, element.thisType, options.name, false, rename: options.rename)),
    null => _DeclarationFailure(element, '@ConfigReadable class ${element.displayName} ${constructorNeeded(element)}'),
  };

  /// An enum's `@ConfigReadable`: a reader of its values by name, given by `@ConfigName` or else renamed. A generic enum
  /// can't be read without its type arguments.
  static _Declaration _declareEnum(EnumElement element, _ReadableOptions options) {
    final constants = element.fields.where((field) => field.isEnumConstant).toList();
    final values = [
      for (final constant in constants) (constant, _keyNameOf(constant, constant.displayName, options.rename)),
    ];
    final renamed = options.rename != null || constants.any(_nameChecker.hasAnnotationOf);
    final shared = _sharedNames(values);
    return switch (element) {
      EnumElement(typeParameters: [ _, ... ]) => _genericClassFailure(element, element),
      _ when options.discriminatorKey != null => _discriminatorKeyFailure(element),
      _ when shared.isNotEmpty => _DeclarationFailure(
        element,
        'values of ${element.displayName} share a name: ${shared.join(', ')}; give one a @ConfigName',
      ),
      _ => _EnumDeclaration(ReadableEnum(element, options.name, values, renamed)),
    };
  }

  /// `@ConfigReadable` on [constructor], which must belong to a class that isn't generic and must be callable.
  static _Declaration _declareConstructor(ConstructorElement constructor, _ReadableOptions options) =>
      switch (constructor.enclosingElement) {
        ClassElement(typeParameters: [ _, ... ]) && final owner => _genericClassFailure(constructor, owner),
        _ when options.discriminatorKey != null => _discriminatorKeyFailure(constructor),
        final ClassElement owner when !_isCallable(constructor) => _DeclarationFailure(
          constructor,
          '@ConfigReadable on abstract class ${owner.displayName} needs a factory constructor',
        ),
        final ClassElement owner =>
            _BuilderDeclaration(ReadableBuilder(constructor, owner.thisType, options.name, false, rename: options.rename)),
        final owner => _DeclarationFailure(
          constructor,
          '@ConfigReadable can only use constructors of classes, not of ${owner.displayName}',
        ),
      };

  static _DeclarationFailure _genericClassFailure(Element element, InterfaceElement owner) => _DeclarationFailure(
    element,
    "@ConfigReadable can't generate a reader for generic ${owner.displayName}; declare a reader for a specific type instead",
  );

  static _DeclarationFailure _discriminatorKeyFailure(Element element) => _DeclarationFailure(
    element,
    '@ConfigReadable(discriminatorKey:) only applies to a sealed class, which is read as a union of its subtypes',
  );

  /// A sealed class's `@ConfigReadable`: a union of its direct subtypes, each tagged by its `@ConfigName` or else its
  /// name. Every subtype must be a class or an enum that isn't generic, with one tag of its own.
  static _Declaration _declareUnion(ClassElement element, _ReadableOptions options) {
    final subtypes = _subtypesOf(element);
    final tags = { for (final subtype in subtypes) subtype: _tagsOf(subtype) };
    final variants = [
      for (final MapEntry(:key, :value) in tags.entries)
        Variant(key, switch (value.firstOrNull) {
          final tag? => LiteralName(tag),
          null => KeyName.of(key.displayName, options.rename),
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
      [] => _DeclarationFailure(element, '@ConfigReadable sealed class $name has no subtypes to read'),
      _ when unreadable.isNotEmpty =>
          _DeclarationFailure(element, "variants of $name can't be read: ${unreadable.join(', ')}"),
      _ when retagged.isNotEmpty =>
          _DeclarationFailure(element, 'variants of $name have more than one @ConfigName: ${retagged.join(', ')}'),
      _ when shared.isNotEmpty =>
          _DeclarationFailure(element, 'variants of $name share a tag: ${shared.join(', ')}; give one a @ConfigName'),
      _ => _UnionDeclaration(ReadableUnion(element, options.name, options.discriminatorKey, variants)),
    };
  }

  /// Each name known while generating and shared by more than one of [named], with the elements that share it:
  /// `'same' (First, Second)`.
  static List<String> _sharedNames(List<(Element, KeyName)> named) => $repeatedKeys([
    for (final (element, name) in named)
      if (name.literal case final literal?) (element.displayName, literal),
  ]);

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

  /// Whether [element] is a variant of a union: a direct subtype of a sealed class with a class-level `@ConfigReadable`.
  static bool _isVariant(InterfaceElement element) => _supertypesOf(element).any((supertype) =>
      supertype is ClassElement && supertype.isSealed && _readableChecker.hasAnnotationOf(supertype));

  /// The tags given by the `@ConfigName`s on [element] and its constructors.
  static List<String> _tagsOf(InterfaceElement element) => {
    for (final annotated in <Element>[ element, ...element.constructors ]) ?configNameOf(annotated),
  }.toList();

  /// Why [element] can't be a variant, or `null` when it can.
  static String? _unreadable(InterfaceElement element) => switch (element) {
    InterfaceElement(typeParameters: [ _, ... ]) => 'generic',
    ClassElement() || EnumElement() => null,
    MixinElement() => 'a mixin',
    _ => 'an extension type',
  };

  /// `@ConfigReadable` on [function], a builder of its return type, which must not be generic or asynchronous.
  static _Declaration _declareFunction(ExecutableElement function, _ReadableOptions options, TypeSystem typeSystem) {
    final _ReadableOptions(:name, :rename) = options;
    final returnType = function.returnType;
    return switch (typeSystem.promoteToNonNull(returnType)) {
      _ when function.typeParameters.isNotEmpty =>
          _DeclarationFailure(function, "@ConfigReadable can't generate a reader from generic ${function.displayName}"),
      InterfaceType(isDartAsyncFuture: true) || InterfaceType(isDartAsyncFutureOr: true) =>
          _DeclarationFailure(function, '@ConfigReadable builder ${function.displayName} must be synchronous'),
      final InterfaceType type =>
          _BuilderDeclaration(ReadableBuilder(function, type, name, typeSystem.isNullable(returnType), rename: rename)),
      _ => _DeclarationFailure(
        function,
        '@ConfigReadable builder ${function.displayName} must return a class type, not ${returnType.getDisplayString()}',
      ),
    };
  }

  /// The reader declared by [element], with the [shape] of its type, reading [type].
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
              'rename one of them, or give a builder a different name',
        ));
      }
    }
  }

  /// The name declared by [reader], in its class for an instance reader; `null` for a static member, which is declared in
  /// its owner.
  static (InterfaceElement?, String)? _declaredName(Reader reader) => switch (reader.ref) {
    TopLevelRef(:final symbol, member: null) => (null, symbol.name),
    ThisRef(:final receiver, :final member) => (receiver, member),
    TopLevelRef() => null,
  };


  /// The shape of the reader declared by [element], from the type of a reference to it: a variable's type, a getter's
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

/// The groups of [readers] that share a key, for each key shared by more than one of them; readers with a `null` key are
/// left out.
List<(K, List<Reader>)> clashes<K extends Object>(Iterable<Reader> readers, K? Function(Reader reader) keyOf) => [
  for (final MapEntry(:key, :value) in readers.groupListsBy(keyOf).entries)
    if (key != null && value.length > 1) (key, value),
];

String nameClash(String name, Iterable<Reader> readers) =>
    "reader name '$name' is used by multiple readers: ${readers.map((r) => r.location).join(', ')}";

String unnamedClash(List<Reader> readers) =>
    'multiple unnamed readers for ${readers.first.typeName}: ${readers.map((r) => r.location).join(', ')}; '
    'either remove redundant @ConfigReadable annotations or give them names to uniquely identify them';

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
