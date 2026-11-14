import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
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

  List<Reader> namedFor(FormalParameterElement parameter) => [
    for (final reader in _visible.keys)
      if (reader.name != null && accepts(_typeSystem, parameter, reader)) reader,
  ];

  Lookup lookup(FormalParameterElement parameter) => switch (readerNameOf(parameter)) {
    final name? => switch (_visible.values.where((v) => v.reader.name == name).firstOrNull) {
      null => UnknownName(name),
      final visible when fits(_typeSystem, parameter, visible.reader) => Found(visible),
      final visible => WrongType(visible.reader),
    },
    null => switch (_defaultsFor(parameter)) {
      [ final reader ] => Found(reader),
      [ _, _, ... ] && final candidates => Ambiguous(candidates),
      _ => const Missing(),
    },
  };

  List<VisibleReader> _defaultsFor(FormalParameterElement parameter) {
    final matching = [
      for (final visible in _visible.values)
        if (visible.reader.name == null && accepts(_typeSystem, parameter, visible.reader)) visible,
    ];
    final preferNullable = parameter.type.nullabilitySuffix == NullabilitySuffix.question;
    return [ preferNullable, !preferNullable ]
        .map((nullable) => matching.where((v) => v.reader.nullable == nullable).toList())
        .firstWhere((readers) => readers.isNotEmpty, orElse: () => const []);
  }

  void _search(LibraryElement library, String prefix, List<List<NamespaceCombinator>> filters, Set<LibraryElement> path) {
    if (path.add(library)) {
      for (final reader in LibraryReaders.of(library).readers) {
        if (!reader.anchor.startsWith('_') && filters.every((f) => _allows(f, reader.anchor))) {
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
      && (!reader.nullable || _acceptsNull(parameter));
}

/// Whether [reader] can be selected by name for [parameter].
bool fits(TypeSystem typeSystem, FormalParameterElement parameter, Reader reader) =>
    typeSystem.isSubtypeOf(reader.type, typeSystem.promoteToNonNull(parameter.type))
        && (!reader.nullable || _acceptsNull(parameter));

bool _acceptsNull(FormalParameterElement parameter) =>
    parameter.type.nullabilitySuffix == NullabilitySuffix.question || parameter.hasDefaultValue;

final _builtIns = Expando<List<Reader>>();

List<Reader> builtInReaders(LibraryElement library) {
  final types = library.typeProvider;
  final core = types.objectType.element.library;
  return _builtIns[core] ??= [
    for (final (type, expression) in <(DartType, String)>[
      (types.stringType, 'ConfigReader.string'),
      (types.intType, 'ConfigReader.integer'),
      (types.doubleType, 'ConfigReader.number.map((n) => n.toDouble())'),
      (types.numType, 'ConfigReader.number'),
      (types.boolType, 'ConfigReader.boolean'),
      (core.classes.firstWhere((c) => c.name == 'Uri').thisType, 'ConfigReader.uri'),
    ])
      Reader(type, false, null, expression, '', ReaderShape.value, '$expression (built in)'),
  ];
}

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
