import 'package:build/build.dart';
import 'package:source_gen/source_gen.dart';

import 'src/config_reader_generator.dart';

Builder configReaderBuilder(BuilderOptions options) =>
    SharedPartBuilder([ const ConfigReaderGenerator() ], 'config_reader');
