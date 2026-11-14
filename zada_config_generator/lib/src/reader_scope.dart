import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:build/build.dart';
import 'package:glob/glob.dart';
import 'package:source_gen/source_gen.dart';
import 'package:zada_config/zada_config.dart';

const _configReaderChecker = TypeChecker.typeNamed(ConfigReader, inPackage: 'zada_config');
const _configResultChecker = TypeChecker.typeNamed(ConfigResult, inPackage: 'zada_config');
const _configCursorChecker = TypeChecker.typeNamed(ConfigCursor, inPackage: 'zada_config');
const _schemaChecker = TypeChecker.typeNamed(ConfigSchema, inPackage: 'zada_config');

final class const ReaderDeclaration(
  final String reference,
  final String expression,
  final Element declaration,
  final DartType readType,
  final String? name,
) {
  String get location => '${declaration.displayName} in ${declaration.library?.uri}';

  static ReaderDeclaration? of(Element element, String reference) => switch ((element, _schemaChecker.firstAnnotationOf(element))) {
    (_, null) || (ClassElement() || ConstructorElement(), _) => null,
    (_, final annotation?) => _shaped(element, reference, _nameOf(annotation)),
  };

  static ReaderDeclaration _shaped(Element element, String reference, String? name) => switch (element) {
    FieldElement(isStatic: false) || ExecutableElement(isStatic: false) => throw InvalidGenerationSource(
      '@ConfigSchema readers must be top-level or static',
      element: element,
    ),
    PropertyInducingElement(:final type) || GetterElement(returnType: final type) => switch (type) {
      final InterfaceType type when _configReaderChecker.isExactlyType(type) =>
          ReaderDeclaration(reference, reference, element, type.typeArguments.single, name),
      _ => throw _unsupported(element),
    },
    final ExecutableElement function => switch ((function.typeParameters, function.formalParameters, function.returnType)) {
      ([], [], final InterfaceType type) when _configReaderChecker.isExactlyType(type) =>
          ReaderDeclaration(reference, '$reference()', element, type.typeArguments.single, name),
      ([], [ final cursor ], final InterfaceType type)
          when cursor.isRequiredPositional && _configCursorChecker.isExactlyType(cursor.type)
              && _configResultChecker.isExactlyType(type) =>
          ReaderDeclaration(reference, 'ConfigReader($reference)', element, type.typeArguments.single, name),
      _ => throw _unsupported(element),
    },
    _ => throw _unsupported(element),
  };

  static InvalidGenerationSource _unsupported(Element element) => InvalidGenerationSource(
    '@ConfigSchema must annotate a class, a constructor, a ConfigReader<T>, a getter or no-argument function'
        ' returning one, or a function from ConfigCursor to ConfigResult<T>',
    element: element,
  );
}

Iterable<ReaderDeclaration> _declarations(Element element, String reference) => switch (element) {
  final InterfaceElement interface => [
    for (final member in <Element>[
      ...interface.fields.where((f) => f.isStatic && f.isOriginDeclaration),
      ...interface.getters.where((g) => g.isStatic && g.isOriginDeclaration),
      ...interface.methods.where((m) => m.isStatic),
    ]) ?ReaderDeclaration.of(member, '$reference.${member.displayName}'),
  ],
  GetterElement(isOriginVariable: true, :final variable) => [ ?ReaderDeclaration.of(variable, reference) ],
  TopLevelVariableElement() || GetterElement() || TopLevelFunctionElement() => [ ?ReaderDeclaration.of(element, reference) ],
  _ => const [],
};

List<Element> _topLevelElements(LibraryElement library) => [
  ...library.classes, ...library.enums, ...library.mixins, ...library.extensionTypes,
  ...library.topLevelVariables, ...library.getters.where((g) => g.isOriginDeclaration), ...library.topLevelFunctions,
];

String typeKey(DartType type) => switch (type.nullabilitySuffix) {
  NullabilitySuffix.question => '${_baseKey(type)}?',
  _ => _baseKey(type),
};

String _baseKey(DartType type) {
  final display = type.getDisplayString();
  final nonNull = display.endsWith('?') ? display.substring(0, display.length - 1) : display;
  return '${type.element?.library?.uri}#$nonNull';
}

bool acceptsNull(FormalParameterElement parameter) =>
    parameter.type.nullabilitySuffix == NullabilitySuffix.question || parameter.hasDefaultValue;

List<String> candidateKeys(FormalParameterElement parameter) => switch ((
  parameter.type.nullabilitySuffix == NullabilitySuffix.question,
  acceptsNull(parameter),
)) {
  (true, _) => [ typeKey(parameter.type), _baseKey(parameter.type) ],
  (false, true) => [ _baseKey(parameter.type), '${_baseKey(parameter.type)}?' ],
  (false, false) => [ _baseKey(parameter.type) ],
};

String? schemaNameOf(Element element) => switch (_schemaChecker.firstAnnotationOf(element)) {
  final annotation? => _nameOf(annotation),
  null => null,
};

String? _nameOf(DartObject annotation) => annotation.getField('name')?.toStringValue();

typedef SchemaConstructor = ({ ConstructorElement constructor, String? name });

List<SchemaConstructor> schemaConstructors(ClassElement element) {
  final annotated = [
    for (final constructor in element.constructors)
      if (_schemaChecker.firstAnnotationOf(constructor) case final annotation?)
        (constructor: constructor, name: _nameOf(annotation)),
  ];
  final schemas = [
    ...annotated,
    if (_schemaChecker.firstAnnotationOf(element) case final annotation?)
      (constructor: _classConstructor(element, annotated), name: _nameOf(annotation)),
  ];

  return switch (schemas.where((s) => s.name == null).toList()) {
    [ _, final second, ... ] => throw InvalidGenerationSource(
      'only one unnamed @ConfigSchema is allowed for ${element.displayName}; name the others',
      element: second.constructor,
    ),
    _ => schemas,
  };
}

bool hasDefaultSchema(InterfaceElement element) =>
    element is ClassElement && schemaConstructors(element).any((s) => s.name == null);

ConstructorElement _classConstructor(ClassElement element, List<SchemaConstructor> annotated) {
  final generative = element.constructors.where((c) => !c.isFactory).toList();
  final chosen = generative.where((c) => c.isPrimary).firstOrNull
      ?? element.unnamedConstructor
      ?? (generative.length == 1 ? generative.single : null)
      ?? (throw InvalidGenerationSource(
        '@ConfigSchema class ${element.displayName} needs a primary, unnamed, or single generative constructor;'
            ' or annotate the constructor to use',
        element: element,
      ));

  return switch (annotated.any((s) => s.constructor == chosen)) {
    true => throw InvalidGenerationSource(
      'annotate either ${element.displayName} or its constructor ${chosen.displayName} with @ConfigSchema, not both',
      element: chosen,
    ),
    false => chosen,
  };
}

Iterable<ReaderDeclaration> namedSchemas(ClassElement element, String? Function(String name) expression) => [
  for (final (:constructor, :name) in schemaConstructors(element))
    if (name case final name?)
      if (expression(name) case final expression?)
        ReaderDeclaration(element.displayName, expression, constructor, element.thisType, name),
];

String generatedReaderName(InterfaceElement schema, [ String? name ]) =>
    '${schema.displayName.startsWith('_') ? '_' : ''}\$${schema.displayName}Reader${name == null ? '' : '\$$name'}';

InvalidGenerationSource nameClash(String name, Iterable<ReaderDeclaration> readers) => InvalidGenerationSource(
  'reader name \'$name\' is used by multiple readers: ${readers.map((r) => r.location).join(', ')}',
  element: readers.last.declaration,
);

final class ReaderScope {
  final LibraryElement _library;
  final Map<Element, String> _references = {};
  final Map<String, Map<Element, ReaderDeclaration>> _defaults = {};
  final Map<String, Map<Element, ReaderDeclaration>> _named = {};

  ReaderScope.of(this._library) {
    for (final element in _topLevelElements(_library)) {
      _visit(element.displayName, element);
    }
    for (final import in _imports) {
      for (final MapEntry(:key, :value) in import.namespace.definedNames2.entries) {
        _visit('${_prefixOf(import)}$key', value);
      }
    }
  }

  Iterable<LibraryImport> get _imports => _library.fragments.expand((f) => f.libraryImports);

  String? referenceTo(Element element) => _references[element];

  List<ReaderDeclaration> readersFor(FormalParameterElement parameter) => candidateKeys(parameter)
      .map((key) => [ ...?_defaults[key]?.values ])
      .firstWhere((readers) => readers.isNotEmpty, orElse: () => const []);

  ReaderDeclaration? named(String name) => _named[name]?.values.single;

  List<ReaderDeclaration> namedFor(FormalParameterElement parameter) => [
    for (final reader in _named.values.expand((r) => r.values))
      if (candidateKeys(parameter).contains(typeKey(reader.readType))) reader,
  ];

  String? generatedReaderOf(InterfaceElement schema, [ String? schemaName ]) {
    final name = generatedReaderName(schema, schemaName);
    return switch (schema.library) {
      final library when library == _library => name,
      _ when name.startsWith('_') => null,
      final origin => _imports
          .where((import) => _exposes(import, name, origin))
          .map((import) => '${_prefixOf(import)}$name')
          .firstOrNull,
    };
  }

  void _visit(String reference, Element element) {
    if (element is InterfaceElement) {
      _references.putIfAbsent(element, () => reference);
    }
    final declarations = [
      ..._declarations(element, reference),
      if (element is ClassElement) ...namedSchemas(element, (name) => generatedReaderOf(element, name)),
    ];
    for (final declaration in declarations) {
      switch (declaration.name) {
        case final name?:
          final readers = _named[name] ??= {};
          readers[declaration.declaration] ??= declaration;
          if (readers.length > 1) {
            throw nameClash(name, readers.values);
          }
        case null:
          (_defaults[typeKey(declaration.readType)] ??= {})[declaration.declaration] ??= declaration;
      }
    }
  }

  static String _prefixOf(LibraryImport import) => switch (import.prefix?.name) {
    final name? => '$name.',
    null => '',
  };

  static bool _exposes(LibraryImport import, String name, LibraryElement origin) =>
      _allows(import.combinators, name) && switch (import.importedLibrary) {
        final library? => _exports(library, name, origin, {}),
        null => false,
      };

  static bool _exports(LibraryElement library, String name, LibraryElement origin, Set<LibraryElement> visited) =>
      library == origin || (visited.add(library) && library.fragments.expand((f) => f.libraryExports).any((export) =>
          _allows(export.combinators, name) && switch (export.exportedLibrary) {
            final exported? => _exports(exported, name, origin, visited),
            null => false,
          }));

  static bool _allows(List<NamespaceCombinator> combinators, String name) => combinators.every((combinator) =>
      switch (combinator) {
        ShowElementCombinator(:final shownNames) => shownNames.contains(name),
        HideElementCombinator(:final hiddenNames) => !hiddenNames.contains(name),
      });
}

Future<List<ReaderDeclaration>> globalReaders(BuildStep buildStep) async {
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

  return [
    for (final library in libraries.values)
      for (final element in _topLevelElements(library)) ...[
        ..._declarations(element, element.displayName),
        if (element is ClassElement) ...namedSchemas(element, (name) => generatedReaderName(element, name)),
      ],
  ];
}
