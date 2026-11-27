import 'package:meta/meta_meta.dart';

import 'config.dart' show ConfigFallbackBehavior;

@Target({
  TargetKind.classType,
  TargetKind.constructor,
  TargetKind.field,
  TargetKind.topLevelVariable,
  TargetKind.getter,
  TargetKind.function,
  TargetKind.method,
})
final class const ConfigSchema({ final String? name }) {}

/// How a parameter is read from config.
///
/// - [key] is the config key to read; the parameter's name when `null`.
/// - [reader] is the name of the `@ConfigSchema` reader to read it with.
/// - [defaultValue] is used when the config doesn't give a value. It replaces the parameter's own default, which is
///   for code that calls the constructor, and it makes a required parameter optional in config.
/// - [useDefault] is when the default is used; when the key is missing unless given. With
///   [ConfigFallbackBehavior.never], the key is required even for an optional parameter, with or without a default.
/// - [required] is shorthand for `useDefault: ConfigFallbackBehavior.never`. It can't be combined with another
///   [useDefault] mode, and neither can be combined with [defaultValue], which would never be used.
@Target({ TargetKind.parameter, })
final class const ConfigKey(
  final String? key, {
  final String? reader,
  final Object? defaultValue,
  final ConfigFallbackBehavior? useDefault,
  final bool required = false,
}) {
  const ConfigKey.reader(String reader, { Object? defaultValue, ConfigFallbackBehavior? useDefault, bool required = false })
      : this(null, reader: reader, defaultValue: defaultValue, useDefault: useDefault, required: required);
}
