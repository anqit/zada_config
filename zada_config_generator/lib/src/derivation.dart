import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/dart/element/type_system.dart';

import 'library_readers.dart';
import 'names.dart';
import 'reader_scope.dart';
import 'renames.dart';

/// A [type], promoted to non-null, that needs a reader: whether it's [nullable], whether its reader may produce
/// `null`, and the type as [declared].
final class const Target(final DartType type, final bool nullable, final bool acceptsNull, final DartType declared) {
  String get display => declared.getDisplayString();
}

/// A builder's [parameter]: the options of its `@ConfigName` and `@ConfigField`, the [target] to read, and how to
/// read it.
final class const Field(
  final FormalParameterElement parameter,
  final FieldOptions options,
  final Target target,
  final Derivation derivation,
) {
  /// How messages refer to this field.
  String get subject => '${parameter.displayName} (${target.display})';
}

/// The target for a collection's items, which are [type]s.
Target itemTarget(DartType type, TypeSystem typeSystem) =>
    Target(typeSystem.promoteToNonNull(type), typeSystem.isNullable(type), typeSystem.isNullable(type), type);

/// How a value is read: a tree of readers and the rules that combine them, with [Unresolved] leaves where no reader
/// was found.
sealed class const Derivation() {
  /// Whether every part of the tree found a reader.
  bool get resolved => true;

  /// The expression that reads the value, with names written by [allocator]; only for a [resolved] derivation.
  String expression(Allocator allocator);
}

/// A reader in scope: declared with `@ConfigReadable`, or built in.
final class const Declared(final Reader reader) extends Derivation {
  @override
  String expression(Allocator allocator) => reader.expression(allocator);
}

enum CollectionKind(final String wrapper, final String role) {
  list('listOf', 'items'),
  set('setOf', 'items'),
  map('mapOf', 'values'),
}

/// A list's, set's or iterable's items, or a map's values, read by [items] and wrapped by `ConfigReader.listOf`,
/// `ConfigReader.setOf` or `ConfigReader.mapOf`.
final class const Collection(final CollectionKind kind, final Target item, final Derivation items) extends Derivation {
  @override
  bool get resolved => items.resolved;

  @override
  String expression(Allocator allocator) =>
      '${allocator.configReader}.${kind.wrapper}(${items.expression(allocator)}${item.nullable ? '.nullable' : ''})';
}

/// An enum read by the name of one of its values, where [written] is its declared type. The type argument
/// is explicit, since a context type, like a union's, would otherwise infer it.
final class const ByName(final EnumElement element, final DartType written) extends Derivation {
  @override
  String expression(Allocator allocator) {
    final reference = allocator.staticReference(element, written);
    return '${allocator.configReader}.byName<$reference>($reference.values)';
  }
}

/// A [readable]'s builder, called with every one of its [fields].
final class const Build(final ReadableBuilder readable, final List<Field> fields) extends Derivation {
  @override
  bool get resolved => fields.every((field) => field.derivation.resolved);

  @override
  String expression(Allocator allocator) => readable.reader.expression(allocator);

  /// The fields whose derivations have an [Unresolved] leaf.
  List<Field> get unresolved => [
    for (final field in fields)
      if (!field.derivation.resolved) field,
  ];
}

/// A [union], reading each of its variants with its derivation.
final class const Tagged(final ReadableUnion union, final List<(Variant, Derivation)> variants) extends Derivation {
  @override
  bool get resolved => variants.every((variant) => variant.$2.resolved);

  @override
  String expression(Allocator allocator) => union.reader.expression(allocator);
}

/// Where a [Derivation] found no reader.
sealed class const Unresolved() extends Derivation {
  @override
  bool get resolved => false;

  @override
  String expression(Allocator allocator) => throw StateError('$runtimeType has no expression');
}
/// Several unnamed readers match.
final class const Ambiguous(final List<Reader> candidates) extends Unresolved;
/// `@ConfigField(reader:)` names a reader that isn't in scope.
final class const UnknownName(final String name) extends Unresolved;
/// `@ConfigField(reader:)` names a reader of a different type.
final class const WrongType(final Reader reader) extends Unresolved;
/// `@ConfigField(reader:)` names an instance reader of a different class.
final class const OtherReceiver(final Reader reader) extends Unresolved;
/// No unnamed reader matches.
final class const Missing() extends Unresolved;
/// A union's variant has no unnamed reader, and none can be generated for it, for [reason].
final class const Unbuildable(final String reason) extends Unresolved;

/// The target for a union's variant, [element].
Target variantTarget(InterfaceElement element) => Target(element.thisType, false, false, element.thisType);

/// Derives readers from the readers visible in a library's [scope].
final class const Deriver(final ReaderScope scope, final TypeSystem typeSystem) {
  /// How [readable] reads each of its builder's parameters.
  Build builder(ReadableBuilder readable) => Build(readable, [
    for (final parameter in readable.builder.formalParameters) field(parameter, readable.receiver, readable.rename),
  ]);

  /// [parameter] of a builder on [receiver] that renames default keys with [rename], and its reader; [receiver] is
  /// `null` unless the builder is an instance method.
  Field field(FormalParameterElement parameter, InterfaceElement? receiver, Rename? rename) {
    final options = FieldOptions.of(parameter, rename);
    final target = Target(
      typeSystem.promoteToNonNull(parameter.type),
      typeSystem.isNullable(parameter.type),
      _acceptsNull(parameter, options),
      parameter.type,
    );
    return Field(parameter, options, target, switch (options.reader) {
      final name? => switch (scope.named(name)) {
        null => UnknownName(name),
        final reader when !reader.usableOn(receiver) => OtherReceiver(reader),
        final reader when fits(typeSystem, target, reader) => Declared(reader),
        final reader => WrongType(reader),
      },
      null => derive(target, receiver),
    });
  }

  /// Whether [parameter] can hold `null`, or has a default that replaces a `null` read.
  bool _acceptsNull(FormalParameterElement parameter, FieldOptions options) =>
      typeSystem.isNullable(parameter.type)
          || ((options.useDefault?.fallbackOnNull ?? false) && (parameter.hasDefaultValue || options.hasDefaultValue));

  /// The default reader for [target]: an unnamed reader, or one derived for a list, a set, an iterable (read as a
  /// list), a map with string keys, or an enum.
  Derivation derive(Target target, InterfaceElement? receiver) => switch (scope.defaultsFor(target, receiver)) {
    [ final reader ] => Declared(reader),
    [ _, _, ... ] && final candidates => Ambiguous(candidates),
    _ => switch (target.type) {
      InterfaceType(isDartCoreList: true, typeArguments: [ final item ])
          || InterfaceType(isDartCoreIterable: true, typeArguments: [ final item ]) =>
          _collection(CollectionKind.list, item, receiver),
      InterfaceType(isDartCoreSet: true, typeArguments: [ final item ]) =>
          _collection(CollectionKind.set, item, receiver),
      InterfaceType(isDartCoreMap: true, typeArguments: [ final key, final value ])
          when key.isDartCoreString && !typeSystem.isNullable(key) =>
          _collection(CollectionKind.map, value, receiver),
      InterfaceType(element: EnumElement(typeParameters: []) && final element) => ByName(element, target.declared),
      _ => const Missing(),
    },
  };

  /// How [union] reads each of its variants.
  Tagged union(ReadableUnion union) => Tagged(union, [
    for (final variant in union.variants) (variant, this.variant(variant.element)),
  ]);

  /// The reader for a union's variant, [element]: its default reader, or else one built with the constructor that a
  /// class-level `@ConfigReadable` would pick. A sealed variant is a union of its own, so it must declare its tagging.
  Derivation variant(InterfaceElement element) => switch ((derive(variantTarget(element), null), element)) {
    (Missing(), ClassElement(isSealed: true)) => const Unbuildable(
      'a sealed variant is a union of its own; annotate it with @ConfigReadable to say how its variants are tagged',
    ),
    (Missing(), final ClassElement element) => switch (classConstructor(element)) {
      final constructor? => builder(ReadableBuilder(constructor, element.thisType, null, false, synthetic: true)),
      null => Unbuildable(constructorNeeded(element)),
    },
    (final derivation, _) => derivation,
  };

  Collection _collection(CollectionKind kind, DartType type, InterfaceElement? receiver) {
    final item = itemTarget(type, typeSystem);
    return Collection(kind, item, derive(item, receiver));
  }
}
