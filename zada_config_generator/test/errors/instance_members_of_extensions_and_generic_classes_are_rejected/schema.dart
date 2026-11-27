import 'package:zada_config/zada_config.dart';

extension Readers on String {
  @ConfigSchema()
  ConfigReader<int> get reader => ConfigReader.integer;
}

class Box<T> {
  @ConfigSchema()
  final ConfigReader<int> reader = ConfigReader.integer;
}
