/// Stands in for `file_io.dart` where there's no `dart:io`, such as on the web: reading always fails, which a source
/// reports as a `LoadFailure`.
Future<String> readFile(String path) async => throw const _FilesUnavailable();

final class _FilesUnavailable implements Exception {
  const _FilesUnavailable();

  @override
  String toString() => "files can't be read on this platform";
}
