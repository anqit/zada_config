import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:build/build.dart';
import 'package:glob/glob.dart';
import 'package:source_gen/source_gen.dart';
import 'package:zada_config/zada_config.dart';

const _configReaderChecker = TypeChecker.typeNamed(ConfigReader, inPackage: 'zada_config');
const _configResultChecker = TypeChecker.typeNamed(ConfigResult, inPackage: 'zada_config');
const _configCursorChecker = TypeChecker.typeNamed(ConfigCursor, inPackage: 'zada_config');
const _customReaderChecker = TypeChecker.typeNamed(CustomReader, inPackage: 'zada_config');

final class const ReaderDeclaration(
  final String reference,
  final String expression,
  final Element declaration,
  final DartType readType,
) {
  String get location => '${declaration.displayName} in ${declaration.library?.uri}';

  static ReaderDeclaration? of(Element element, String reference) => switch (element) {
    _ when !_customReaderChecker.hasAnnotationOf(element) => null,
    ConstructorElement() => throw _unsupported(element),
    FieldElement(isStatic: false) || ExecutableElement(isStatic: false) => throw InvalidGenerationSource(
      '@CustomReader must annotate a top-level or static declaration',
      element: element,
    ),
    PropertyInducingElement(:final type) || GetterElement(returnType: final type) => switch (type) {
      final InterfaceType type when _configReaderChecker.isExactlyType(type) =>
          ReaderDeclaration(reference, reference, element, type.typeArguments.single),
      _ => throw _unsupported(element),
    },
    final ExecutableElement function => switch ((function.typeParameters, function.formalParameters, function.returnType)) {
      ([], [], final InterfaceType type) when _configReaderChecker.isExactlyType(type) =>
          ReaderDeclaration(reference, '$reference()', element, type.typeArguments.single),
      ([], [ final cursor ], final InterfaceType type)
          when cursor.isRequiredPositional && _configCursorChecker.isExactlyType(cursor.type)
              && _configResultChecker.isExactlyType(type) =>
          ReaderDeclaration(reference, 'ConfigReader($reference)', element, type.typeArguments.single),
      _ => throw _unsupported(element),
    },
    _ => throw _unsupported(element),
  };

  static InvalidGenerationSource _unsupported(Element element) => InvalidGenerationSource(
    '@CustomReader must annotate a ConfigReader<T>, a getter or no-argument function returning one,'
        ' or a function from ConfigCursor to ConfigResult<T>',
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

String typeKey(DartType type) {
  final display = type.getDisplayString();
  final nonNull = display.endsWith('?') ? display.substring(0, display.length - 1) : display;
  return '${type.element?.library?.uri}#$nonNull';
}

final class ReaderScope {
  final Map<Element, String> _references = {};
  final Map<String, Map<Element, ReaderDeclaration>> _readers = {};

  ReaderScope.of(LibraryElement library) {
    for (final element in _topLevelElements(library)) {
      _visit(element.displayName, element);
    }
    for (final import in library.fragments.expand((f) => f.libraryImports)) {
      final prefix = switch (import.prefix?.name) {
        final name? => '$name.',
        null => '',
      };
      for (final MapEntry(:key, :value) in import.namespace.definedNames2.entries) {
        _visit('$prefix$key', value);
      }
    }
  }

  String? referenceTo(Element element) => _references[element];

  List<ReaderDeclaration> readersFor(DartType type) => [ ...?_readers[typeKey(type)]?.values ];

  void _visit(String reference, Element element) {
    if (element is InterfaceElement) {
      _references.putIfAbsent(element, () => reference);
    }
    for (final declaration in _declarations(element, reference)) {
      (_readers[typeKey(declaration.readType)] ??= {})[declaration.declaration] ??= declaration;
    }
  }
}

Future<Map<String, List<ReaderDeclaration>>> globalReaders(BuildStep buildStep) async {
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

  final found = <String, List<ReaderDeclaration>>{};
  for (final library in libraries.values) {
    for (final declaration in _topLevelElements(library).expand((e) => _declarations(e, e.displayName))) {
      (found[typeKey(declaration.readType)] ??= []).add(declaration);
    }
  }
  return found;
}
