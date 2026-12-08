import 'package:zada_config/zada_config.dart';

part 'renames.g.dart';

String upper(String name) => name.toUpperCase();

@ConfigReadable(rename: KeyMapper.kebab)
enum Theme { darkMode, @ConfigName('hc') highContrast }

@ConfigReadable(rename: KeyMapper.of(upper))
enum Severity { low, high }

String initial(String name) => name.substring(0, 1);

@ConfigReadable(rename: KeyMapper.of(initial))
enum Phonetic { alpha, apple, bravo, beta, charlie }

@ConfigReadable(rename: KeyMapper.snake, discriminatorKey: 'kind')
sealed class Backend {}

final class LocalDisk(final String rootPath) extends Backend;

final class ObjectStore(final String bucketName) extends Backend;

@ConfigReadable(rename: KeyMapper.kebab)
class Site(final String siteName, final Theme theme, final Backend backend, @ConfigName('LOG') final Severity logLevel);
