import 'config.dart';

final RegExp _reservedChars = RegExp(r'[.=,|/\s]');

class ConfigDimension {
  final String name;
  final Set<String> values;

  ConfigDimension({ required String name, required Set<String> values }) :
        name = _resolveName(name),
        values = _resolveValues(name, values);

  static String _resolveName(String name) {
    if (name.isEmpty) {
      throw ConfigException('dimension name cannot be empty');
    }
    if (name.contains(_reservedChars)) {
      throw ConfigException('encountered reserved character in dimension name [$name]');
    }
    return name;
  }

  static Set<String> _resolveValues(String name, Set<String> values) {
    if (values.isEmpty) {
      throw ConfigException('dimension [$name] is configured with no values');
    }
    for (final value in values) {
      if (value.isEmpty) {
        throw ConfigException('encountered empty value for dimension [$name]');
      }
      if (value.contains(_reservedChars)) {
        throw ConfigException('encountered reserved character in value [$value] for dimension [$name]');
      }
    }

    return Set.unmodifiable(values);
  }
}
