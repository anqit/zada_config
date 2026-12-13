import 'package:zada_config/zada_config.dart';

part 'shapes.g.dart';

class Celsius(final int value);
class Kelvin(final int value);

typedef CursorRead<T> = ConfigResult<T> Function(ConfigCursor cursor);

@ConfigReadable()
ConfigReader<Celsius> Function() get celsius => () => ConfigReader.integer.map(Celsius.new);

@ConfigReadable()
// ignore: prefer_function_declarations_over_variables
final CursorRead<Kelvin> kelvin = (cursor) => cursor.asInteger().map(Kelvin.new);

@ConfigReadable()
class Climate(final Celsius indoor, final Kelvin outdoor);
