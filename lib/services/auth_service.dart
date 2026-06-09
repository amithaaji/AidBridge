import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;

  // Sign up
  Future<User?> signUp(String email, String password) async {
    try {
      UserCredential result = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      User? user = result.user;
      if (user != null) {
        await _saveUserIdLocally(user.uid);
      }
      return user;
    } catch (e) {
      print("Registration Error: $e");
      return null;
    }
  }

  // Sign in and persist userId for offline use
  Future<User?> signIn(String email, String password) async {
    try {
      UserCredential result = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      User? user = result.user;
      if (user != null) {
        await _saveUserIdLocally(user.uid);
      }
      return user;
    } catch (e) {
      print("Login Error: $e");
      return null;
    }
  }

  // Save userId to SharedPreferences for offline recovery
  Future<void> _saveUserIdLocally(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('local_user_id', uid);
  }

  // Get locally stored userId (works offline)
  Future<String?> getStoredUserId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('local_user_id');
  }

  Future<void> signOut() async {
    await _auth.signOut();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('local_user_id');
  }
}
