import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:build/build.dart';
import 'package:glob/glob.dart';
import 'package:source_gen/source_gen.dart';
import 'package:zada_config/zada_config.dart';

const _configReaderChecker = TypeChecker.typeNamed(ConfigReader, inPackage: 'zada_config');
const _customReaderChecker = TypeChecker.typeNamed(CustomReader, inPackage: 'zada_config');

final class const ReaderDeclaration(final String reference, final PropertyInducingElement variable, final DartType readType) {
  String get location => '${variable.displayName} in ${variable.library.uri}';

  static ReaderDeclaration? of(PropertyInducingElement variable, String reference) {
    if (!_customReaderChecker.hasAnnotationOf(variable)) return null;

    return switch (variable.type) {
      final InterfaceType type when _configReaderChecker.isExactlyType(type) =>
          ReaderDeclaration(reference, variable, type.typeArguments.single),
      final type => throw InvalidGenerationSource(
        '@CustomReader must annotate a ConfigReader, found ${type.getDisplayString()}',
        element: variable,
      ),
    };
  }
}

String typeKey(DartType type) {
  final display = type.getDisplayString();
  final nonNull = display.endsWith('?') ? display.substring(0, display.length - 1) : display;
  return '${type.element?.library?.uri}#$nonNull';
}

final class ReaderScope {
  final Map<Element, String> _references = {};
  final Map<String, Map<Element, ReaderDeclaration>> _readers = {};

  ReaderScope.of(LibraryElement library) {
    for (final element in [
      ...library.classes, ...library.enums, ...library.mixins, ...library.extensionTypes, ...library.topLevelVariables,
    ]) {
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
    switch (element) {
      case final InterfaceElement interface:
        _references.putIfAbsent(interface, () => reference);
        for (final field in interface.fields.where((f) => f.isStatic)) {
          _register(ReaderDeclaration.of(field, '$reference.${field.displayName}'));
        }
      case final GetterElement getter:
        _visit(reference, getter.variable);
      case final TopLevelVariableElement variable:
        _register(ReaderDeclaration.of(variable, reference));
      case _:
    }
  }

  void _register(ReaderDeclaration? declaration) {
    if (declaration case final d?) {
      (_readers[typeKey(d.readType)] ??= {})[d.variable] ??= d;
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
    final variables = [
      ...library.topLevelVariables,
      for (final interface in [ ...library.classes, ...library.enums, ...library.mixins, ...library.extensionTypes ])
        ...interface.fields.where((f) => f.isStatic),
    ];
    for (final declaration in variables.map((v) => ReaderDeclaration.of(v, v.displayName)).nonNulls) {
      (found[typeKey(declaration.readType)] ??= []).add(declaration);
    }
  }
  return found;
}
