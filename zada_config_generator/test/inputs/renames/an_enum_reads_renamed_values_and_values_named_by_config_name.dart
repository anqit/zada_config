import 'package:zada_config/zada_config.dart';

@ConfigReadable(rename: KeyMapper.kebab)
enum Theme { darkMode, @ConfigName('hc') highContrast }
