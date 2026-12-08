import 'package:zada_config/zada_config.dart';

@ConfigReadable()
sealed class Theme {}

final class Custom(final String color) implements Theme;

@ConfigReadable()
final ConfigReader<Custom> customReader = ConfigReader.string.map(Custom.new);

enum Preset implements Theme { dark, light }

@ConfigReadable(discriminatorKey: 'type')
sealed class Gradient implements Theme {}

final class Linear(final String from, final String to) extends Gradient;
