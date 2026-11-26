import 'package:zada_config/zada_config.dart';

@ConfigSchema()
class Box<T>(final T value);

@ConfigSchema()
List<T> listOf<T>(T value) => [ value ];
