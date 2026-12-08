import 'package:zada_config/zada_config.dart';

class Port(final int value);

@ConfigReadable()
final ConfigReader<Port> $ServerReader = ConfigReader.integer.map(Port.new);

@ConfigReadable()
class Server(final String host);
