import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type_system.dart';
import 'package:build/build.dart';
import 'package:glob/glob.dart';
import 'package:source_gen/source_gen.dart';

import 'library_readers.dart';

/// A reader as seen from a library, with the expression that refers to it there.
final class const VisibleReader(final Reader reader, final String expression);

sealed class const Lookup();
final class const Found(final VisibleReader reader) extends Lookup;
final class const Ambiguous(final List<VisibleReader> candidates) extends Lookup;
final class const UnknownName(final String name) extends Lookup;
final class const WrongType(final Reader reader) extends Lookup;
final class const OtherReceiver(final Reader reader) extends Lookup;
final class const Missing() extends Lookup;

final class ReaderScope {
  final TypeSystem _typeSystem;
  final Map<Reader, VisibleReader> _visible = {};

  ReaderScope.of(LibraryElement library) : _typeSystem = library.typeSystem {
    for (final reader in [ ...builtInReaders(library), ...LibraryReaders.of(library).readers ]) {
      _add(reader, '');
    }
    for (final import in library.fragments.expand((f) => f.libraryImports)) {
      if (import.importedLibrary case final imported?) {
        final prefix = switch (import.prefix?.name) {
          final name? => '$name.',
          null => '',
        };
        _search(imported, prefix, [ import.combinators ], {});
      }
    }

    final named = <String, List<Reader>>{};
    for (final reader in _visible.keys) {
      if (reader.name case final name?) {
        (named[name] ??= []).add(reader);
      }
    }
    for (final MapEntry(key: name, value: readers) in named.entries) {
      if (readers.length > 1) {
        throw InvalidGenerationSource(nameClash(name, readers), element: library);
      }
    }
  }

  /// The named readers a schema on [receiver] could use for [parameter].
  List<Reader> namedFor(FormalParameterElement parameter, InterfaceElement? receiver) => [
    for (final reader in _visible.keys)
      if (reader.name != null && reader.usableOn(receiver) && accepts(_typeSystem, parameter, reader)) reader,
  ];

  /// The reader for [parameter] of a schema on [receiver]; [receiver] is `null` unless the schema is an instance method.
  Lookup lookup(FormalParameterElement parameter, InterfaceElement? receiver) => switch (readerNameOf(parameter)) {
    final name? => switch (_visible.values.where((v) => v.reader.name == name).firstOrNull) {
      null => UnknownName(name),
      final visible when !visible.reader.usableOn(receiver) => OtherReceiver(visible.reader),
      final visible when fits(_typeSystem, parameter, visible.reader) => Found(visible),
      final visible => WrongType(visible.reader),
    },
    null => switch (_defaultsFor(parameter, receiver)) {
      [ final reader ] => Found(reader),
      [ _, _, ... ] && final candidates => Ambiguous(candidates),
      _ => const Missing(),
    },
  };

  List<VisibleReader> _defaultsFor(FormalParameterElement parameter, InterfaceElement? receiver) {
    final matching = [
      for (final visible in _visible.values)
        if (visible.reader.name == null && visible.reader.usableOn(receiver) && accepts(_typeSystem, parameter, visible.reader))
          visible,
    ];
    final preferNullable = _typeSystem.isNullable(parameter.type);
    return [ preferNullable, !preferNullable ]
        .map((nullable) => matching.where((v) => v.reader.nullable == nullable).toList())
        .firstWhere((readers) => readers.isNotEmpty, orElse: () => const []);
  }

  void _search(LibraryElement library, String prefix, List<List<NamespaceCombinator>> filters, Set<LibraryElement> path) {
    if (path.add(library)) {
      for (final reader in LibraryReaders.of(library).readers) {
        if (reader.receiver == null && !reader.anchor.startsWith('_') && filters.every((f) => _allows(f, reader.anchor))) {
          _add(reader, prefix);
        }
      }
      for (final export in library.fragments.expand((f) => f.libraryExports)) {
        if (export.exportedLibrary case final exported?) {
          _search(exported, prefix, [ ...filters, export.combinators ], path);
        }
      }
      path.remove(library);
    }
  }

  void _add(Reader reader, String prefix) => _visible.putIfAbsent(reader, () => VisibleReader(reader, reader.expression(prefix)));

  static bool _allows(List<NamespaceCombinator> combinators, String name) => combinators.every((combinator) =>
      switch (combinator) {
        ShowElementCombinator(:final shownNames) => shownNames.contains(name),
        HideElementCombinator(:final hiddenNames) => !hiddenNames.contains(name),
      });
}

/// Whether [reader] reads exactly [parameter]'s type and may produce a value it can hold.
bool accepts(TypeSystem typeSystem, FormalParameterElement parameter, Reader reader) {
  final type = typeSystem.promoteToNonNull(parameter.type);
  return typeSystem.isSubtypeOf(reader.type, type) && typeSystem.isSubtypeOf(type, reader.type)
      && (!reader.nullable || _acceptsNull(parameter, typeSystem));
}

/// Whether [reader] can be selected by name for [parameter].
bool fits(TypeSystem typeSystem, FormalParameterElement parameter, Reader reader) =>
    typeSystem.isSubtypeOf(reader.type, typeSystem.promoteToNonNull(parameter.type))
        && (!reader.nullable || _acceptsNull(parameter, typeSystem));

/// Whether [parameter] can hold `null`, or has a default that replaces a `null` read.
bool _acceptsNull(FormalParameterElement parameter, TypeSystem typeSystem) =>
    typeSystem.isNullable(parameter.type) || ((useDefaultOf(parameter)?.fallbackOnNull ?? false) && hasDefault(parameter));

/// Every valid reader declared in the package being built and the libraries it depends on.
Future<List<Reader>> globalReaders(BuildStep buildStep) async {
  final resolver = buildStep.resolver;
  final libraries = {
    for (final library in await resolver.libraries.where((l) => !l.isInSdk).toList()) library.uri: library,
  };
  await for (final id in buildStep.findAssets(Glob('lib/**.dart'))) {
    if (await resolver.isLibrary(id)) {
      final library = await resolver.libraryFor(id);
      libraries[library.uri] = library;
    }
  }
  return [ for (final library in libraries.values) ...LibraryReaders.of(library).readers ];
}
