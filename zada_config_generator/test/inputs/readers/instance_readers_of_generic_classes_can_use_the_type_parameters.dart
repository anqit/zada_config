import 'package:zada_config/zada_config.dart';

class Port(final int number);

class Box<T extends Object, U>(final ConfigReader<T> items, final U tag) {
  @ConfigReadable()
  ConfigReader<T> get item => items;

  @ConfigReadable()
  Box<T, U> rebuild(T first, T? second, List<T> rest) => this;

  @ConfigReadable()
  Port port(int number) => Port(number);
}
