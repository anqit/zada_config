import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/dart/element/type_system.dart';

import 'library_readers.dart';
import 'reader_scope.dart';

/// A [type], promoted to non-null, to find a reader for: whether it's [nullable], whether its reader may produce
/// `null`, and the type as [declared].
final class const Target(final DartType type, final bool nullable, final bool acceptsNull, final DartType declared) {
  String get display => declared.getDisplayString();
}

Target targetOf(FormalParameterElement parameter, TypeSystem typeSystem) => Target(
  typeSystem.promoteToNonNull(parameter.type),
  typeSystem.isNullable(parameter.type),
  _acceptsNull(parameter, typeSystem),
  parameter.type,
);

/// The target for a collection's items, which are [type]s.
Target itemTarget(DartType type, TypeSystem typeSystem) =>
    Target(typeSystem.promoteToNonNull(type), typeSystem.isNullable(type), typeSystem.isNullable(type), type);

/// How a value is read: a tree of readers and the rules that combine them, with [Unresolved] leaves where no reader
/// was found.
sealed class const Derivation() {
  /// The expression that reads the value, or `null` when part of the tree is [Unresolved].
  String? get expression;
}

/// A reader in scope: declared with `@ConfigSchema`, or built in.
final class const Declared(final VisibleReader visible) extends Derivation {
  @override
  String get expression => visible.expression;
}

enum CollectionKind(final String wrapper, final String role) {
  list('listOf', 'items'),
  map('mapOf', 'values'),
}

/// A list's items or a map's values, read by [items] and wrapped by `ConfigReader.listOf` or `ConfigReader.mapOf`.
final class const Collection(final CollectionKind kind, final Target item, final Derivation items) extends Derivation {
  @override
  String? get expression => switch (items.expression) {
    final expression? => 'ConfigReader.${kind.wrapper}($expression${item.nullable ? '.nullable' : ''})',
    null => null,
  };
}

/// A [schema]'s builder, called with every one of its [fields].
final class const Build(final Schema schema, final List<(FormalParameterElement, Derivation)> fields) extends Derivation {
  @override
  String? get expression => switch (fields.every((field) => field.$2.expression != null)) {
    true => schema.readerName,
    false => null,
  };

  /// The fields whose derivations have an [Unresolved] leaf.
  List<(FormalParameterElement, Derivation)> get unresolved => [
    for (final field in fields)
      if (field.$2.expression == null) field,
  ];
}

/// Where a [Derivation] found no reader.
sealed class const Unresolved() extends Derivation {
  @override
  String? get expression => null;
}
/// Several unnamed readers match.
final class const Ambiguous(final List<VisibleReader> candidates) extends Unresolved;
/// `@ConfigKey.reader` names a reader that isn't in scope.
final class const UnknownName(final String name) extends Unresolved;
/// `@ConfigKey.reader` names a reader of a different type.
final class const WrongType(final Reader reader) extends Unresolved;
/// `@ConfigKey.reader` names an instance reader of a different class.
final class const OtherReceiver(final Reader reader) extends Unresolved;
/// No unnamed reader matches.
final class const Missing() extends Unresolved;

/// Derives readers from what a library's [scope] can see.
final class const Deriver(final ReaderScope scope, final TypeSystem typeSystem) {
  /// How [schema] reads each of its builder's parameters.
  Build schema(Schema schema) => Build(schema, [
    for (final parameter in schema.builder.formalParameters) (parameter, field(parameter, schema.receiver)),
  ]);

  /// The reader for [parameter] of a schema on [receiver]; [receiver] is `null` unless the schema is an instance method.
  Derivation field(FormalParameterElement parameter, InterfaceElement? receiver) {
    final target = targetOf(parameter, typeSystem);
    return switch (readerNameOf(parameter)) {
      final name? => switch (scope.named(name)) {
        null => UnknownName(name),
        final visible when !visible.reader.usableOn(receiver) => OtherReceiver(visible.reader),
        final visible when fits(typeSystem, target, visible.reader) => Declared(visible),
        final visible => WrongType(visible.reader),
      },
      null => derive(target, receiver),
    };
  }

  /// The default reader for [target]: an unnamed reader, or one derived for a list or a map with string keys.
  Derivation derive(Target target, InterfaceElement? receiver) => switch (scope.defaultsFor(target, receiver)) {
    [ final reader ] => Declared(reader),
    [ _, _, ... ] && final candidates => Ambiguous(candidates),
    _ => switch (target.type) {
      InterfaceType(isDartCoreList: true, typeArguments: [ final item ]) =>
          _collection(CollectionKind.list, item, receiver),
      InterfaceType(isDartCoreMap: true, typeArguments: [ final key, final value ])
          when key.isDartCoreString && !typeSystem.isNullable(key) =>
          _collection(CollectionKind.map, value, receiver),
      _ => const Missing(),
    },
  };

  Collection _collection(CollectionKind kind, DartType type, InterfaceElement? receiver) {
    final item = itemTarget(type, typeSystem);
    return Collection(kind, item, derive(item, receiver));
  }
}

/// Whether [parameter] can hold `null`, or has a default that replaces a `null` read.
bool _acceptsNull(FormalParameterElement parameter, TypeSystem typeSystem) =>
    typeSystem.isNullable(parameter.type) || ((useDefaultOf(parameter)?.fallbackOnNull ?? false) && hasDefault(parameter));
