import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/app_state.dart';

class LoginScreen extends StatefulWidget {
  @override
  _LoginScreenState createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _loading = false;

  @override
  Widget build(BuildContext context) {
    final state = Provider.of<AppState>(context);

    return Scaffold(
      appBar: AppBar(title: Text("AidBridge Login")),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            TextField(controller: _emailController, decoration: InputDecoration(labelText: "Email")),
            TextField(controller: _passwordController, decoration: InputDecoration(labelText: "Password"), obscureText: true),
            SizedBox(height: 20),
              _loading 
                ? CircularProgressIndicator() 
                : Column(
                    children: [
                      ElevatedButton(
                        onPressed: () async {
                          setState(() => _loading = true);
                          final user = await state.auth.signIn(_emailController.text, _passwordController.text);
                          if (user != null) {
                            await state.initializeUser(user.uid);
                          } else {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Login Failed")));
                          }
                          setState(() => _loading = false);
                        }, 
                        child: Text("Login Once (Online)")
                      ),
                      OutlinedButton(
                        onPressed: () async {
                          setState(() => _loading = true);
                          final user = await state.auth.signUp(_emailController.text, _passwordController.text);
                          if (user != null) {
                            await state.initializeUser(user.uid);
                          } else {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Registration Failed")));
                          }
                          setState(() => _loading = false);
                        }, 
                        child: Text("Register New Account")
                      ),
                    ],
                  ),
            TextButton(
              onPressed: () async {
                final savedUid = await state.auth.getStoredUserId();
                if (savedUid != null) {
                  await state.initializeUser(savedUid);
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("No saved session found")));
                }
              }, 
              child: Text("Continue Offline")
            )
          ],
        ),
      ),
    );
  }
}
