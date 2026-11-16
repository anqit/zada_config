import 'package:zada_config/zada_config.dart';

class Holder {
  @ConfigSchema()
  final ConfigReader<int> reader = ConfigReader.integer;
}
