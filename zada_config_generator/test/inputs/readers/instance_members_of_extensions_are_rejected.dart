import 'package:zada_config/zada_config.dart';

extension Readers on String {
  @ConfigReadable()
  ConfigReader<int> get reader => ConfigReader.integer;
}
