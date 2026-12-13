import 'package:zada_config/zada_config.dart';

abstract class Base {
  @ConfigReadable()
  Base(this.value);

  factory Base.parse(String raw) => _Impl(raw.trim());

  final String value;
}

class _Impl extends Base {
  _Impl(super.value);
}
