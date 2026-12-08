import 'package:zada_config/zada_config.dart';

@ConfigReadable(name: 'elsewhere')
final ConfigReader<int> elsewhereReader = ConfigReader.integer;
