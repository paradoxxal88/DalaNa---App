
import 'package:flutter/material.dart';

import '../screen/home_screen.dart';
import '../services/firebase_service.dart';
import '../theme/app_colors.dart';
import 'login_screen.dart';

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({
    super.key,
    this.firebaseService,
    this.firebaseServiceFactory,
  });

  final FirebaseService? firebaseService;
  final FirebaseService Function()? firebaseServiceFactory;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  bool _isContinuingAsGuest = false;

  Future<void> _continueAsGuest() async {
    if (_isContinuingAsGuest) return;

    setState(() {
      _isContinuingAsGuest = true;
    });

    try {
      FirebaseService? service = widget.firebaseService;
      if (service == null) {
        try {
          service = (widget.firebaseServiceFactory ?? FirebaseService.new)();
        } catch (_) {
          // Firebase unavailable: preserve existing guest-access behavior.
          _navigateToGuestHome();
          return;
        }
      }

      if (service.currentUser != null) {
        try {
          await service.signOut();
        } catch (_) {
          if (!mounted) return;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text(
                  'Could not continue as guest. Please try again.',
                ),
              ),
            );
          return;
        }
      }

      _navigateToGuestHome();
    } finally {
      if (mounted) {
        setState(() {
          _isContinuingAsGuest = false;
        });
      }
    }
  }

  void _navigateToGuestHome() {
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => const HomeScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.lightSecondarySurface,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: 30,
              vertical: 24,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Image.asset(
                  'images/DalaNa_rounded-logo.png',
                  width: 155,
                  height: 155,
                  fit: BoxFit.contain,
                ),
                const SizedBox(height: 16),

                const Text(
                  'DalaNa',
                  style: TextStyle(
                    fontFamily: 'GochiHand',
                    fontSize: 48,
                    color: Color(0xFF38382D),
                  ),
                ),
                const SizedBox(height: 12),

                const Text(
                  'Remember what matters, every school day.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Rosarivo',
                    fontSize: 17,
                    color: Color(0xFF38382D),
                  ),
                ),
                const SizedBox(height: 45),

                SizedBox(
                  width: double.infinity,
                  height: 55,
                  child: ElevatedButton(
                    onPressed: _isContinuingAsGuest ? null : _continueAsGuest,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.lightPrimaryBlue,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: _isContinuingAsGuest
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            'Continue as Guest',
                            style: TextStyle(
                              fontFamily: 'Roboto',
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 22),

                TextButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const LoginScreen(),
                      ),
                    );
                  },
                  child: const Text(
                    'Already have an account? Sign in',
                    style: TextStyle(
                      fontFamily: 'Roboto',
                      fontSize: 14,
                      color: Color(0xFF38382D),
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
                const SizedBox(height: 35),

                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.wifi_off_rounded,
                      size: 17,
                      color: Color(0xFF706F5F),
                    ),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Works fully offline. No account needed.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Roboto',
                          fontSize: 12,
                          color: Color(0xFF706F5F),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
