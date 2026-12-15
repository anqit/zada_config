## 0.1.0

First release.

- Typed config readers that report every failure at once, with the path and source of each.
- Sources for JSON files, JSON text, maps and environment variables.
- Layered sources with `withOverride`, `optional`, `orElse` and `at`.
- Built-in readers for basic types, collections, enums and tagged unions, with defaults and validation.
- Annotations for generating readers with `zada_config_generator`.
