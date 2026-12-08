import 'package:zada_config/zada_config.dart';

@ConfigReadable()
final ConfigReader<List<int>> csv = ConfigReader.string.map((s) => s.split(',').map(int.parse).toList());

@ConfigReadable()
class Uses(final List<int> ports);
