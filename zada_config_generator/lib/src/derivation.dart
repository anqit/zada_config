import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/dart/element/type_system.dart';

import 'library_readers.dart';
import 'names.dart';
import 'reader_scope.dart';
import 'renames.dart';

/// A [type], promoted to non-null, to find a reader for: whether it's [nullable], whether its reader may produce
/// `null`, and the type as [declared].
final class const Target(final DartType type, final bool nullable, final bool acceptsNull, final DartType declared) {
  String get display => declared.getDisplayString();
}

/// A schema builder's [parameter]: what its `@ConfigKey` says, the [target] to read, and how it's read.
final class const Field(
  final FormalParameterElement parameter,
  final KeyOptions options,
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

/// A reader in scope: declared with `@ConfigSchema`, or built in.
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

/// An enum read by the name of one of its values, where [written] is the type it was declared with. The type argument
/// is explicit, since a context type, like a union's, would otherwise infer it.
final class const ByName(final EnumElement element, final DartType written) extends Derivation {
  @override
  String expression(Allocator allocator) {
    final reference = allocator.staticReference(element, written);
    return '${allocator.configReader}.byName<$reference>($reference.values)';
  }
}

/// A [schema]'s builder, called with every one of its [fields].
final class const Build(final Schema schema, final List<Field> fields) extends Derivation {
  @override
  bool get resolved => fields.every((field) => field.derivation.resolved);

  @override
  String expression(Allocator allocator) => schema.reader.expression(allocator);

  /// The fields whose derivations have an [Unresolved] leaf.
  List<Field> get unresolved => [
    for (final field in fields)
      if (!field.derivation.resolved) field,
  ];
}

/// A [union], reading each of its variants with its derivation.
final class const Tagged(final Union union, final List<(Variant, Derivation)> variants) extends Derivation {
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
/// `@ConfigKey.reader` names a reader that isn't in scope.
final class const UnknownName(final String name) extends Unresolved;
/// `@ConfigKey.reader` names a reader of a different type.
final class const WrongType(final Reader reader) extends Unresolved;
/// `@ConfigKey.reader` names an instance reader of a different class.
final class const OtherReceiver(final Reader reader) extends Unresolved;
/// No unnamed reader matches.
final class const Missing() extends Unresolved;
/// A union's variant has no unnamed reader, and none can be generated for it, for [reason].
final class const Unbuildable(final String reason) extends Unresolved;

/// The target for a union's variant, [element].
Target variantTarget(InterfaceElement element) => Target(element.thisType, false, false, element.thisType);

/// Derives readers from what a library's [scope] can see.
final class const Deriver(final ReaderScope scope, final TypeSystem typeSystem) {
  /// How [schema] reads each of its builder's parameters.
  Build schema(Schema schema) => Build(schema, [
    for (final parameter in schema.builder.formalParameters) field(parameter, schema.receiver, schema.rename),
  ]);

  /// [parameter] of a schema on [receiver] that renames default keys with [rename], and its reader; [receiver] is
  /// `null` unless the schema is an instance method.
  Field field(FormalParameterElement parameter, InterfaceElement? receiver, Rename? rename) {
    final options = KeyOptions.of(parameter, rename);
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
  bool _acceptsNull(FormalParameterElement parameter, KeyOptions options) =>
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
  Tagged union(Union union) => Tagged(union, [
    for (final variant in union.variants) (variant, this.variant(variant.element)),
  ]);

  /// The reader for a union's variant, [element]: its default reader, or else one built with the constructor a
  /// class-level `@ConfigSchema` would use. A sealed variant is a union of its own, so it must say how it's tagged.
  Derivation variant(InterfaceElement element) => switch ((derive(variantTarget(element), null), element)) {
    (Missing(), ClassElement(isSealed: true)) => const Unbuildable(
      'a sealed variant is a union of its own; annotate it with @ConfigSchema to say how its variants are tagged',
    ),
    (Missing(), final ClassElement element) => switch (classConstructor(element)) {
      final constructor? => schema(Schema(constructor, element.thisType, null, false, synthetic: true)),
      null => Unbuildable(constructorNeeded(element)),
    },
    (final derivation, _) => derivation,
  };

  Collection _collection(CollectionKind kind, DartType type, InterfaceElement? receiver) {
    final item = itemTarget(type, typeSystem);
    return Collection(kind, item, derive(item, receiver));
  }
}
