import 'package:zada_config/zada_config.dart';

@ConfigReadable()
class Server(@ConfigName('p') @ConfigName('q') @ConfigField(reader: 'r') @ConfigField(required: true) final int port);
