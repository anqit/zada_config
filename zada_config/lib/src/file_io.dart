import 'dart:io';

import 'config.dart';

/// The text of the file at [path]; throws a [ConfigMissingException] when there's no such file.
Future<String> readFile(String path) async {
  try {
    return await File(path).readAsString();
  } on PathNotFoundException {
    throw ConfigMissingException(path);
  }
}
