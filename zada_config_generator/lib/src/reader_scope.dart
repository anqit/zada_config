import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type_system.dart';
import 'package:build/build.dart';
import 'package:glob/glob.dart';
import 'package:source_gen/source_gen.dart';

import 'derivation.dart';
import 'library_readers.dart';
import 'names.dart';

/// The readers a library can use: the ones its generated code can name.
final class ReaderScope {
  final Names names;
  final TypeSystem _typeSystem;
  final List<Reader> _visible;

  factory of(LibraryElement library) => ReaderScope._(library, Names.of(library));

  ReaderScope._(LibraryElement library, this.names)
      : _typeSystem = library.typeSystem,
        _visible = [
          for (final reader in {
            ...builtInReaders(library),
            for (final declaring in [ library, ...names.libraries ]) ...LibraryReaders.of(declaring).readers,
          })
            if (switch (reader.ref) {
              TopLevelRef(:final symbol) => names.of(symbol) != null,
              ThisRef(:final receiver) => receiver.library == library,
            })
              reader,
        ] {
    if (clashes(_visible, (reader) => reader.name) case [ (final name, final readers), ... ]) {
      throw InvalidGenerationSource(nameClash(name, readers), element: library);
    }
  }

  /// The named readers a builder on [receiver] could use for [target].
  List<Reader> namedFor(Target target, InterfaceElement? receiver) => [
    for (final reader in _visible)
      if (reader.name != null && reader.usableOn(receiver) && accepts(_typeSystem, target, reader)) reader,
  ];

  /// The reader named [name], if one is in scope.
  Reader? named(String name) => _visible.where((r) => r.name == name).firstOrNull;

  /// The unnamed readers a builder on [receiver] could use for [target]. [receiver]'s own instance readers shadow the
  /// others, and then a nullable reader is preferred for a nullable target.
  List<Reader> defaultsFor(Target target, InterfaceElement? receiver) {
    final usable = [
      for (final reader in _visible)
        if (reader.name == null && reader.usableOn(receiver) && accepts(_typeSystem, target, reader)) reader,
    ];
    final matching = switch (usable.where((r) => r.receiver != null).toList()) {
      [] => usable,
      final own => own,
    };
    final preferNullable = target.nullable;
    return [ preferNullable, !preferNullable ]
        .map((nullable) => matching.where((r) => r.nullable == nullable).toList())
        .firstWhere((readers) => readers.isNotEmpty, orElse: () => const []);
  }
}

/// Whether [reader] reads exactly [target]'s type and may produce a value it can hold.
bool accepts(TypeSystem typeSystem, Target target, Reader reader) =>
    typeSystem.isSubtypeOf(reader.type, target.type) && typeSystem.isSubtypeOf(target.type, reader.type)
        && (!reader.nullable || target.acceptsNull);

/// Whether [reader] can be selected by name for [target].
bool fits(TypeSystem typeSystem, Target target, Reader reader) =>
    typeSystem.isSubtypeOf(reader.type, target.type) && (!reader.nullable || target.acceptsNull);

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
