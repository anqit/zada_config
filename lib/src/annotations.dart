import 'package:meta/meta_meta.dart';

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

@Target({ TargetKind.parameter, })
final class const ConfigKey(final String? key, { final String? reader }) {
  const ConfigKey.reader(String reader) : this(null, reader: reader);
}
