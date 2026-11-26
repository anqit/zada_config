import 'package:zada_config/zada_config.dart';

class Port(final int value);

@ConfigSchema()
final ConfigReader<Port> $ServerReader = ConfigReader.integer.map(Port.new);

@ConfigSchema()
class Server(final String host);
