import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'services/app_state.dart';
import 'ui/login_screen.dart';
import 'ui/chat_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // NOTE: This will fail if google-services.json is missing.
  // For the prototype, we wrap it to allow the app to start offline if needed.
  try {
    await Firebase.initializeApp();
  } catch (e) {
    print("Firebase init failed: $e. Proceeding for offline use.");
  }

  runApp(
    ChangeNotifierProvider(
      create: (context) => AppState(),
      child: MyApp(),
    ),
  );
}

class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mesh Secure Messenger',
      theme: ThemeData(
        brightness: Brightness.dark,
        primarySwatch: Colors.blue,
        useMaterial3: true,
      ),
      home: Consumer<AppState>(
        builder: (context, state, child) {
          // Show loading while checking for stored session
          if (state.isInitializing) {
            return const Scaffold(
              body: Center(
                child: CircularProgressIndicator(),
              ),
            );
          }
          
          // If user already logged in before, go directly to chat
          if (state.userId != null) {
            return ChatScreen();
          }
          
          // First time user - show login
          return LoginScreen();
        },
      ),
    );
  }
}
