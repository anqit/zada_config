import 'package:zada_config/zada_config.dart';

@ConfigReadable()
class Box<T>(final T value);

@ConfigReadable()
List<T> listOf<T>(T value) => [ value ];
