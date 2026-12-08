import 'package:zada_config/zada_config.dart';

class Plain(@ConfigName('v') @ConfigField(required: true) final int value);
