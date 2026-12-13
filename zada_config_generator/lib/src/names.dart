import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';

import 'library_readers.dart';

/// A top-level name in [library]: declared there, exported by it, or still to be generated there.
typedef TopLevel = ({ Uri library, String name });

TopLevel topLevelOf(Element element) => (library: element.library!.uri, name: element.displayName);

final _zadaConfig = Uri.parse('package:zada_config/zada_config.dart');

/// [name] from zada_config's public library.
TopLevel zadaConfig(String name) => (library: _zadaConfig, name: name);

/// The extension that gives `ConfigReader` its `withDefault` member.
final nullableDefaults = zadaConfig('ConfigReaderNullableDefaultExtensions');

/// How generated code refers to a declaration.
sealed class const Ref();

/// A top-level [symbol], followed by its static [member] when it has one.
final class const TopLevelRef(final TopLevel symbol, [ final String? member ]) extends Ref;

/// An instance [member] of [receiver], called through `this`.
final class const ThisRef(final InterfaceElement receiver, final String member) extends Ref;

/// An import that reaches a library, and the `show`/`hide` filters of the import and each export along the way.
typedef _Route = ({ LibraryImport import, List<List<NamespaceCombinator>> filters });

/// How generated code in a library writes top-level names, using only the library's existing imports.
final class Names {
  final LibraryElement _library;
  final Set<String> _declared;
  final Map<Uri, LibraryElement> _reached = {};

  /// The routes to each library reached by the imports.
  final Map<Uri, List<_Route>> _routes = {};
  final Map<TopLevel, String?> _names = {};

  Names.of(LibraryElement library)
      : _library = library,
        _declared = _declaredNames(library) {
    for (final import in library.fragments.expand((f) => f.libraryImports)) {
      if (import.importedLibrary case final imported?) {
        _walk(import, imported, [ import.combinators ], {});
      }
    }
  }

  /// Every library reached by the imports, directly or through exports.
  Iterable<LibraryElement> get libraries => _reached.values;

  /// How the library writes [symbol]: its own name, or `prefix.name` through a prefixed import. `null` when no import
  /// makes it usable: it's private, hidden, not imported, or shadowed by a declaration here.
  String? of(TopLevel symbol) => _names.putIfAbsent(symbol, () => switch (symbol.library == _library.uri) {
    true => symbol.name,
    false => [
      for (final import in _through(symbol))
        switch (import.prefix?.name) {
          final prefix? => '$prefix.${symbol.name}',
          null when !_declared.contains(symbol.name) => symbol.name,
          null => null,
        },
    ].nonNulls.firstOrNull,
  });

  /// Whether [symbol] is in scope at all, as an extension must be for its members to apply.
  bool visible(TopLevel symbol) => symbol.library == _library.uri || _through(symbol).isNotEmpty;

  /// How the library reaches [element]'s static members: by its own name, or else by the typedef in [written], the
  /// type as written, when that typedef has no type parameters.
  String? staticReference(InterfaceElement element, DartType written) => of(topLevelOf(element)) ?? switch (written.alias) {
    InstantiatedTypeAliasElement(element: final alias) when alias.typeParameters.isEmpty => of(topLevelOf(alias)),
    _ => null,
  };

  /// How the library writes [type]: each class mentioned by its own name, or else by the typedef used to write it, and
  /// each type parameter by its name, which is in scope wherever it can appear. `null` when some part of [type] can't be
  /// named here.
  String? typeSource(DartType type) {
    final source = switch (type) {
      DynamicType() => 'dynamic',
      VoidType() => 'void',
      NeverType() => 'Never',
      InterfaceType(:final element, :final typeArguments) =>
          _generic(of(topLevelOf(element)), typeArguments) ?? _generic(_aliasName(type), type.alias?.typeArguments ?? const []),
      RecordType() => _record(type),
      TypeParameterType(:final element) => element.displayName,
      _ => null,
    };
    return switch ((source, type.nullabilitySuffix)) {
      (null, _) => null,
      (final source?, NullabilitySuffix.question) => '$source?',
      (final source?, _) => source,
    };
  }

  String? _aliasName(DartType type) => switch (type.alias) {
    InstantiatedTypeAliasElement(:final element) => of(topLevelOf(element)),
    null => null,
  };

  /// [name] followed by [arguments], or `null` when any of them can't be named here.
  String? _generic(String? name, List<DartType> arguments) {
    final sources = arguments.map(typeSource).toList();
    return switch ((name, sources)) {
      (null, _) => null,
      (_, _) when sources.contains(null) => null,
      (final name?, []) => name,
      (final name?, _) => '$name<${sources.join(', ')}>',
    };
  }

  String? _record(RecordType type) {
    final positional = [ for (final field in type.positionalFields) typeSource(field.type) ];
    final named = [
      for (final field in type.namedFields)
        if (typeSource(field.type) case final source?) '$source ${field.name}' else null,
    ];
    return switch ((positional, named)) {
      _ when positional.contains(null) || named.contains(null) => null,
      ([ final only ], []) => '($only,)',
      (_, []) => '(${positional.join(', ')})',
      _ => '(${[ ...positional, '{${named.join(', ')}}' ].join(', ')})',
    };
  }

  /// The imports that make [symbol] visible, in import order.
  Set<LibraryImport> _through(TopLevel symbol) => switch (symbol.name.startsWith('_')) {
    true => const {},
    false => {
      for (final (:import, :filters) in _routes[symbol.library] ?? const <_Route>[])
        if (filters.every((f) => _allows(f, symbol.name))) import,
    },
  };

  void _walk(LibraryImport import, LibraryElement library, List<List<NamespaceCombinator>> filters, Set<LibraryElement> path) {
    if (path.add(library)) {
      _reached[library.uri] = library;
      (_routes[library.uri] ??= []).add((import: import, filters: filters));
      for (final export in library.fragments.expand((f) => f.libraryExports)) {
        if (export.exportedLibrary case final exported?) {
          _walk(import, exported, [ ...filters, export.combinators ], path);
        }
      }
      path.remove(library);
    }
  }

  /// The top-level names declared in [library], including the readers that will be generated in it.
  static Set<String> _declaredNames(LibraryElement library) => {
    for (final element in <Element>[
      ...library.classes, ...library.enums, ...library.mixins, ...library.extensionTypes, ...library.extensions,
      ...library.typeAliases, ...library.topLevelVariables, ...library.topLevelFunctions, ...library.getters,
      ...library.setters,
    ])
      ?element.name,
    for (final reader in LibraryReaders.of(library).readers)
      if (reader.ref case TopLevelRef(:final symbol, member: null)) symbol.name,
  };

  static bool _allows(List<NamespaceCombinator> combinators, String name) => combinators.every((combinator) =>
      switch (combinator) {
        ShowElementCombinator(:final shownNames) => shownNames.contains(name),
        HideElementCombinator(:final hiddenNames) => !hiddenNames.contains(name),
      });
}

/// Writes names for one piece of generated code, remembering the symbols that the library can't name.
final class Allocator(final Names names) {
  final Set<TopLevel> unnamed = {};

  /// How the code writes [symbol]; when the library can't name it, its bare name, adding it to [unnamed].
  String name(TopLevel symbol) => names.of(symbol) ?? _unnamed(symbol, symbol.name);

  String ref(Ref ref) => switch (ref) {
    TopLevelRef(:final symbol, member: null) => name(symbol),
    TopLevelRef(:final symbol, :final member?) => '${name(symbol)}.$member',
    ThisRef(:final member) => 'this.$member',
  };

  String get configReader => name(zadaConfig('ConfigReader'));

  /// [member] of [extension], adding [extension] to [unnamed] when it isn't in scope.
  String extensionMember(TopLevel extension, String member) => switch (names.visible(extension)) {
    true => member,
    false => _unnamed(extension, member),
  };

  /// How the code reaches [element]'s static members; see [Names.staticReference].
  String staticReference(InterfaceElement element, DartType written) =>
      names.staticReference(element, written) ?? _unnamed(topLevelOf(element), element.displayName);

  String _unnamed(TopLevel symbol, String written) {
    unnamed.add(symbol);
    return written;
  }
}

/// [value] escaped for a single-quoted string literal.
String escapeString(String value) => value.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$');

/// A message saying that [symbols] need importing.
String needsImport(Set<TopLevel> symbols) =>
    '${symbols.map((s) => '${s.name} (${s.library})').join(', ')} '
    '${symbols.length == 1 ? 'needs an import' : 'need imports'} here';
