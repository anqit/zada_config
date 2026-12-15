# zada_config

Typed, layered configuration for Dart.

This repository holds two packages:

- [zada_config](zada_config): the library, for loading config into your own classes.
- [zada_config_generator](zada_config_generator): a code generator that writes the readers for your classes.

Start with the [zada_config README](zada_config/README.md).

## Development

The packages form a [pub workspace](https://dart.dev/tools/pub/workspaces). Run `dart pub get` once at the root, then
run tests from each package's directory:

```
cd zada_config && dart test
cd zada_config_generator && dart test
```
