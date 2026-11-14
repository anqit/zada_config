import 'package:meta/meta_meta.dart';

@Target({ TargetKind.classType, TargetKind.constructor, })
final class const ConfigSchema() {}

@Target({ TargetKind.parameter, })
final class const ConfigKey(final String key) {}

@Target({ TargetKind.field, TargetKind.topLevelVariable, TargetKind.getter, TargetKind.function, TargetKind.method, })
final class const CustomReader() {}
