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
/// Declares a reader, or a builder for generating one.
///
/// - [name] makes the reader named: it's used only where picked by `@ConfigField(reader:)`.
/// - On an enum, it generates a reader of the enum's values by name.
/// - On a sealed class, it generates a reader for a union of the class's direct subtypes. Each variant is read by its
///   own unnamed reader, or else by one generated as if the variant had `@ConfigReadable()`. A variant's tag is its
///   class name, unless the variant or one of its constructors has a [ConfigName].
///   - [discriminatorKey] tags the union by a field: `{ "type": "Circle", "radius": 1 }`. Without it, the union is
///     tagged by key: `{ "Circle": { "radius": 1 } }`.
/// - [rename] maps the default names to the names used in config: a builder's parameter names, an enum's value names,
///   or a union's variant class names. It's a built-in [KeyMapper], `KeyMapper.of` any top-level or static function,
///   or `KeyMapper.chain` of several. Names given by [ConfigName] aren't renamed, and neither are the names used by any
///   builder, enum or union read by this one.
final class const ConfigReadable({
  final String? name,
  final String? discriminatorKey,
  final KeyMapper? rename,
});

/// The name used in config: a parameter's key, an enum value's name, or a union variant's tag, on the variant or one
/// of its constructors. It overrides the name mapper given by `@ConfigReadable(rename:)`.
@Target({ TargetKind.parameter, TargetKind.enumValue, TargetKind.classType, TargetKind.constructor, })
final class const ConfigName(final String name);

/// How a parameter is read from config.
///
/// - [reader] names the `@ConfigReadable` reader used to read it.
/// - [defaultValue] is used when the config doesn't give a value. It replaces the parameter's own default, which is
///   for code that calls the constructor, and it makes a required parameter optional in config.
/// - [useDefault] is when the default is used; when the key is missing unless given. With
///   [ConfigFallbackBehavior.never], the key is required even for an optional parameter, with or without a default.
/// - [required] is shorthand for `useDefault: ConfigFallbackBehavior.never`. It can't be combined with another
///   [useDefault] mode, and neither can be combined with [defaultValue], which would never be used.
@Target({ TargetKind.parameter, })
final class const ConfigField({
  final String? reader,
  final Object? defaultValue,
  final ConfigFallbackBehavior? useDefault,
  final bool required = false,
});
