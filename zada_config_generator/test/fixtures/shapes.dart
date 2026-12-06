import 'package:zada_config/zada_config.dart';

part 'shapes.g.dart';

class Celsius(final int value);
class Kelvin(final int value);

typedef CursorRead<T> = ConfigResult<T> Function(ConfigCursor cursor);

@ConfigSchema()
ConfigReader<Celsius> Function() get celsius => () => ConfigReader.integer.map(Celsius.new);

@ConfigSchema()
// ignore: prefer_function_declarations_over_variables
final CursorRead<Kelvin> kelvin = (cursor) => cursor.asInteger().map(Kelvin.new);

@ConfigSchema()
class Climate(final Celsius indoor, final Kelvin outdoor);
