import 'package:zada_config/zada_config.dart';

@ConfigSchema(rename: KeyMapper.kebab)
final ConfigReader<int> port = ConfigReader.integer;

@ConfigSchema()
enum Mode { fast, @ConfigKey('fast') quick }

@ConfigSchema(rename: KeyMapper.snake)
sealed class Shape {}

final class Circle(final double radius) extends Shape;

final class CIRCLE(final double radius) extends Shape;

@ConfigSchema()
enum Level { @ConfigKey('lo', required: true) low, @ConfigKey.reader('hi', defaultValue: 'x') high }

enum Unread { @ConfigKey('x') value }
