import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:zada_config/zada_config.dart';

import 'names.dart';

/// How a `@ConfigReadable(rename:)` turns the names config uses by default into the ones it's written with: its
/// `KeyMapper`, with chains flattened into the [steps] that rewrite a name in turn.
final class const Rename(final List<RenameStep> steps) {
  /// The rename [mapper], a `KeyMapper` constant, gives.
  factory of(DartObject mapper) => Rename(_stepsOf(mapper));

  /// The steps of [mapper], a `KeyMapper` constant: a chain's steps in turn, a built-in by the name of its constant in
  /// `KeyMapper.builtIns`, or a call to the function `KeyMapper.of` wraps.
  static List<RenameStep> _stepsOf(DartObject mapper) => switch ((
    mapper.getField('steps')?.toListValue(),
    KeyMapper.builtIns[mapper.getField('constant')?.toStringValue()],
    mapper.getField('rule')?.toFunctionValue(),
  )) {
    (final steps?, _, _) => [ for (final step in steps) ..._stepsOf(step) ],
    (_, final builtIn?, _) => [ BuiltInStep(builtIn, mapper.getField('constant')!.toStringValue()!) ],
    (_, _, final function?) => [ _callTo(function) ],
    _ => const [],
  };

  /// A step that calls [function], a top-level function or a static method.
  static CustomStep _callTo(ExecutableElement function) => switch (function) {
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
sealed class const KeyName() {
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

final class const LiteralName(final String value) extends KeyName {
  @override
  String get literal => value;

  @override
  String expression(Allocator allocator) => "'${escapeString(value)}'";
}

final class const RenamedName(final List<RenameStep> steps, final String name) extends KeyName {
  @override
  String? get literal => null;

  /// Each step called on what the one before it gave, starting from [name]: `KeyMapper.snake(upper('serverName'))`.
  @override
  String expression(Allocator allocator) => steps.fold("'${escapeString(name)}'", (renamed, step) => switch (step) {
    BuiltInStep(name: final constant) => '${allocator.name(zadaConfig('KeyMapper'))}.$constant($renamed)',
    CustomStep(:final function) => '${allocator.ref(function)}($renamed)',
  });
}
