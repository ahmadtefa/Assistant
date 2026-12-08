import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app/manager_app.dart';
import 'app/theme.dart';
import 'core/startup_log.dart';

void main() {
  StartupLog.start('manager');
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ManagerProgram());
}

/// مدير المروه: البرنامج اللي بيشتغل على جهاز المدير.
class ManagerProgram extends StatelessWidget {
  const ManagerProgram({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'مدير المروه',
      debugShowCheckedModeBanner: false,
      theme: buildAssistantTheme(),
      locale: const Locale('ar'),
      supportedLocales: const <Locale>[Locale('ar')],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (BuildContext context, Widget? child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const ManagerApp(),
    );
  }
}
