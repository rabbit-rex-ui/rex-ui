import 'package:flutter_modular/flutter_modular.dart';

import 'package:rabbit_pdv/app/abertura.dart';
import 'package:rabbit_pdv/app/app_module.dart';
import 'package:rabbit_pdv/app/app_widget.dart';
import 'package:rabbit_pdv/bootstrap.dart';

Future<void> main() => bootstrap(
  () => Abertura(
    construirApp: (prefs) =>
        ModularApp(module: AppModule(prefs), child: const AppWidget()),
  ),
);
