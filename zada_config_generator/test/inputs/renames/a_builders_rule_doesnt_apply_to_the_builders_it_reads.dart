import 'package:zada_config/zada_config.dart';

@ConfigReadable()
class Inner(final int someValue);

@ConfigReadable(rename: KeyMapper.snake)
class Outer(final Inner innerValue);
