import 'package:zada_config/zada_config.dart';

class Box<T>(final T value) {
  @ConfigReadable()
  Box<T> rebuild(T value) => Box(value);
}
