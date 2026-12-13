import 'package:zada_config/zada_config.dart';

@ConfigReadable(rename: KeyMapper.kebab)
final ConfigReader<int> port = ConfigReader.integer;

@ConfigReadable()
enum Mode { fast, @ConfigName('fast') quick }

@ConfigReadable(rename: KeyMapper.snake)
sealed class Shape {}

final class Circle(final double radius) extends Shape;

final class CIRCLE(final double radius) extends Shape;

@ConfigReadable()
enum Level { @ConfigName('lo') @ConfigField(required: true) low, @ConfigField(reader: 'hi', defaultValue: 'x') high }

enum Unread { @ConfigName('x') value }
