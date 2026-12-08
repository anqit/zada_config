import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:zada_config/zada_config.dart';

import 'names.dart';

/// How a `@ConfigSchema(rename:)` turns the names config uses by default into the ones it's written with: its
/// `KeyMapper`, with chains flattened into the [steps] that rewrite a name in turn.
final class const Rename(final List<RenameStep> steps) {
  /// The rename [mapper], a `KeyMapper` constant, gives.
  factory of(DartObject mapper) => Rename(_stepsOf(mapper));

  static final _keyMapperLibrary = Uri.parse('package:zada_config/src/key_mapper.dart');

  /// The functions behind `KeyMapper`'s built-in constants, by name, with the constant each is.
  static final _builtIns = <String, BuiltInStep>{
    '_camel': const BuiltInStep(KeyMapper.camel, 'camel'),
    '_pascal': const BuiltInStep(KeyMapper.pascal, 'pascal'),
    '_snake': const BuiltInStep(KeyMapper.snake, 'snake'),
    '_kebab': const BuiltInStep(KeyMapper.kebab, 'kebab'),
    '_upper': const BuiltInStep(KeyMapper.upper, 'upper'),
    '_lower': const BuiltInStep(KeyMapper.lower, 'lower'),
  };

  /// The steps of [mapper], a `KeyMapper` constant: a chain's steps in turn, or the function a mapper wraps.
  static List<RenameStep> _stepsOf(DartObject mapper) =>
      switch ((mapper.getField('steps')?.toListValue(), mapper.getField('rule')?.toFunctionValue())) {
        (final steps?, _) => [ for (final step in steps) ..._stepsOf(step) ],
        (_, final function?) => [ _stepOf(function) ],
        _ => const [],
      };

  /// The step [function] is: a built-in one, or else a call to it.
  static RenameStep _stepOf(ExecutableElement function) => switch (function) {
    ExecutableElement(:final name?) when function.library.uri == _keyMapperLibrary && _builtIns.containsKey(name) =>
        _builtIns[name]!,
    ExecutableElement(enclosingElement: final InstanceElement owner) =>
        CustomStep(TopLevelRef(topLevelOf(owner), function.displayName)),
    _ => CustomStep(TopLevelRef(topLevelOf(function))),
  };
}

/// One step of a [Rename].
sealed class const RenameStep();

/// One of `KeyMapper`'s built-in [mapper]s, the constant [name]; applied while generating unless a [CustomStep] comes
/// before it.
final class const BuiltInStep(final KeyMapper mapper, final String name) extends RenameStep;

/// Any other [function], which generated code calls.
final class const CustomStep(final Ref function) extends RenameStep;

/// A name config uses: written out, or a [name] that generated code passes through the steps of a [Rename] it can't
/// apply while generating.
sealed class const ConfigName() {
  /// [name], with the built-in steps of [rename] applied up to its first [CustomStep]; the rest are left to the
  /// generated code.
  factory of(String name, Rename? rename) {
    final steps = rename?.steps ?? const <RenameStep>[];
    final builtIns = steps.takeWhile((step) => step is BuiltInStep).cast<BuiltInStep>().toList();
    final renamed = builtIns.fold(name, (renamed, step) => step.mapper(renamed));
    return switch (steps.skip(builtIns.length).toList()) {
      [] => LiteralName(renamed),
      final rest => RenamedName(rest, renamed),
    };
  }

  /// The name, when it's known before the generated code runs.
  String? get literal;

  /// How generated code writes the name.
  String expression(Allocator allocator);
}

final class const LiteralName(final String value) extends ConfigName {
  @override
  String get literal => value;

  @override
  String expression(Allocator allocator) => "'${escapeString(value)}'";
}

final class const RenamedName(final List<RenameStep> steps, final String name) extends ConfigName {
  @override
  String? get literal => null;

  /// Each step called on what the one before it gave, starting from [name]: `KeyMapper.snake(upper('serverName'))`.
  @override
  String expression(Allocator allocator) => steps.fold("'${escapeString(name)}'", (renamed, step) => switch (step) {
    BuiltInStep(name: final constant) => '${allocator.name(zadaConfig('KeyMapper'))}.$constant($renamed)',
    CustomStep(:final function) => '${allocator.ref(function)}($renamed)',
  });
}
