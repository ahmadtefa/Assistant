import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app/secretary_app.dart';
import 'app/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SecretaryProgram());
}

/// سكرتاريا المروه: البرنامج اللي بيشتغل على جهاز السكرتاريا.
class SecretaryProgram extends StatelessWidget {
  const SecretaryProgram({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'سكرتاريا المروه',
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
      home: const SecretaryApp(),
    );
  }
}
