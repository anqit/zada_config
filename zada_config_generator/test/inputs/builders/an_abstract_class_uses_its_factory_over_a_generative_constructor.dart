import 'package:zada_config/zada_config.dart';

@ConfigReadable()
abstract class Base {
  Base(this.value);

  factory Base.parse(String raw) => _Impl(raw.trim());

  final String value;
}

class _Impl extends Base {
  _Impl(super.value);
}
