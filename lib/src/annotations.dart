import 'package:meta/meta_meta.dart';

import 'config.dart' show ConfigFallbackBehavior;
import 'key_mapper.dart';

@Target({
  TargetKind.classType,
  TargetKind.enumType,
  TargetKind.constructor,
  TargetKind.field,
  TargetKind.topLevelVariable,
  TargetKind.getter,
  TargetKind.function,
  TargetKind.method,
})
/// Declares a reader, or a builder to generate one from.
///
/// - [name] makes the reader named: it's used only where `@ConfigKey(reader:)` picks it.
/// - On an enum, it generates a reader of the enum's values by name.
/// - On a sealed class, it generates a reader for a union of the class's direct subtypes. Each variant is read by its
///   own unnamed reader, or else by one generated as if the variant had `@ConfigSchema()`.
///   - [discriminatorKey] tags the union by a field: `{ "type": "Circle", "radius": 1 }`. Without it, the union is
///     tagged by key: `{ "Circle": { "radius": 1 } }`.
///   - [discriminator] on a variant, or one of its constructors, replaces its tag, which is otherwise its class name.
/// - [rename] turns the names config uses by default into the ones it's written with: a schema's parameter names, an
///   enum's value names, or a union's variant class names: a built-in [KeyMapper], `KeyMapper.of` any top-level or
///   static function, or `KeyMapper.chain` of several. A name given by `@ConfigKey` or [discriminator] isn't renamed,
///   and neither are the names of the schemas, enums and unions this one reads.
final class const ConfigSchema({
  final String? name,
  final String? discriminatorKey,
  final String? discriminator,
  final KeyMapper? rename,
});

/// How a parameter is read from config, or the name an enum value is read by.
///
/// - [key] is the config key to read; the parameter's name when `null`. On an enum value, it's the name the value is
///   read by, and the other options don't apply.
/// - [reader] is the name of the `@ConfigSchema` reader to read it with.
/// - [defaultValue] is used when the config doesn't give a value. It replaces the parameter's own default, which is
///   for code that calls the constructor, and it makes a required parameter optional in config.
/// - [useDefault] is when the default is used; when the key is missing unless given. With
///   [ConfigFallbackBehavior.never], the key is required even for an optional parameter, with or without a default.
/// - [required] is shorthand for `useDefault: ConfigFallbackBehavior.never`. It can't be combined with another
///   [useDefault] mode, and neither can be combined with [defaultValue], which would never be used.
@Target({ TargetKind.parameter, TargetKind.enumValue, })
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
