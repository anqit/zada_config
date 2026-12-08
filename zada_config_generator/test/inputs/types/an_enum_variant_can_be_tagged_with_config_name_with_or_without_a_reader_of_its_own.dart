import 'package:zada_config/zada_config.dart';

@ConfigReadable()
sealed class Theme {}

@ConfigName('preset')
enum Preset implements Theme { dark, light }

@ConfigReadable()
@ConfigName('mode')
enum Mode implements Theme { fast, safe }
