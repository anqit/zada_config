import 'package:zada_config/zada_config.dart';

@ConfigSchema(name: 'elsewhere')
final ConfigReader<int> elsewhereReader = ConfigReader.integer;
