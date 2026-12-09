
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
// ignore_for_file: prefer_initializing_formals

import '../screen/home_screen.dart';
import '../services/cloud_backup_coordinator_service.dart';
import '../services/cloud_backup_export_service.dart';
import '../services/cloud_backup_uploader_service.dart';
import '../services/firebase_service.dart';
import 'post_auth_backup_flow.dart';
import '../theme/app_colors.dart';
import 'login_screen.dart';

class SignupScreen extends StatefulWidget {
  const SignupScreen({
    super.key,
    FirebaseService? firebaseService,
    CloudBackupCoordinatorService? backupCoordinator,
    CloudBackupUploaderService? backupUploader,
    CloudBackupExportService? backupExportService,
    PostAuthBackupRunner? postAuthBackupRunner,
  })  : _firebaseService = firebaseService,
        _backupCoordinator = backupCoordinator,
        _backupUploader = backupUploader,
        _backupExportService = backupExportService,
        _postAuthBackupRunner = postAuthBackupRunner;

  final FirebaseService? _firebaseService;
  final CloudBackupCoordinatorService? _backupCoordinator;
  final CloudBackupUploaderService? _backupUploader;
  final CloudBackupExportService? _backupExportService;
  final PostAuthBackupRunner? _postAuthBackupRunner;

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _formKey = GlobalKey<FormState>();

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  FirebaseService? _firebaseService;

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _firebaseService = widget._firebaseService;
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _createAccount() async {
    if (_isLoading || !_formKey.currentState!.validate()) {
      return;
    }

    final firebaseService = _firebaseService;
    FirebaseService? service = firebaseService;
    if (service == null) {
      try {
        service = FirebaseService();
        // Force resolution so unavailable Firebase is detected here (preserves existing behavior).
        service.currentUser;
        _firebaseService = service;
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text(
                'Authentication is currently unavailable. Please try again later.',
              ),
            ),
          );
        return;
      }
    }

    setState(() {
      _isLoading = true;
    });

    try {
      await service.createAccountWithEmail(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Account created successfully.')),
        );

      try {
        await (widget._postAuthBackupRunner ?? PostAuthBackupFlow.run)(
          context,
          firebaseService: service,
          coordinator: widget._backupCoordinator,
          uploader: widget._backupUploader,
          exportService: widget._backupExportService,
        );
      } catch (_) {
        // Fail safe: post-auth backup prompt must never block navigation.
      }

      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (context) => const HomeScreen()),
        (route) => false,
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(_signupErrorMessage(e))),
        );
    } catch (_) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Something went wrong. Please try again.'),
          ),
        );
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  String _signupErrorMessage(FirebaseAuthException e) {
    switch (e.code) {
      case 'email-already-in-use':
        return 'This email is already in use. Try signing in instead.';
      case 'invalid-email':
        return 'The email address is not valid.';
      case 'weak-password':
        return 'The password is too weak. Please use a stronger password.';
      case 'operation-not-allowed':
        return 'Email/password accounts are not enabled right now.';
      case 'network-request-failed':
        return 'Network error. Please check your connection and try again.';
      default:
        return 'Could not create account. Please try again.';
    }
  }

  @override
  Widget build(BuildContext context) {
    const backgroundColor = AppColors.lightSecondarySurface;
    const textColor = Color(0xFF38382D);
    const secondaryTextColor = Color(0xFF706F5F);
    const buttonColor = AppColors.lightPrimaryBlue;

    return Scaffold(
      backgroundColor: backgroundColor,

      appBar: AppBar(
        backgroundColor: backgroundColor,
        foregroundColor: textColor,
        elevation: 0,
      ),

      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: 30,
              vertical: 20,
            ),

            child: Form(
              key: _formKey,

              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // DalaNa Logo
                  Center(
                    child: Image.asset(
                      'images/DalaNa_rounded-logo.png',
                      width: 110,
                      height: 110,
                      fit: BoxFit.contain,
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Heading
                  const Text(
                    'Create an Account',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'GochiHand',
                      fontSize: 36,
                      color: textColor,
                    ),
                  ),

                  const SizedBox(height: 10),

                  // Subtitle
                  const Text(
                    'Create your DalaNa account for backup '
                    'and synchronization.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Roboto',
                      fontSize: 14,
                      color: secondaryTextColor,
                    ),
                  ),

                  const SizedBox(height: 30),

                  // Email Label
                  const Text(
                    'Email Address',
                    style: TextStyle(
                      fontFamily: 'Roboto',
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                  ),

                  const SizedBox(height: 8),

                  // Email Field
                  TextFormField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,

                    decoration: const InputDecoration(
                      hintText: 'Enter your email',
                      prefixIcon: Icon(Icons.email_outlined),
                    ),

                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Please enter your email address.';
                      }

                      if (!RegExp(
                        r'^[^@]+@[^@]+\.[^@]+$',
                      ).hasMatch(value.trim())) {
                        return 'Please enter a valid email address.';
                      }

                      return null;
                    },
                  ),

                  const SizedBox(height: 18),

                  // Password Label
                  const Text(
                    'Password',
                    style: TextStyle(
                      fontFamily: 'Roboto',
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                  ),

                  const SizedBox(height: 8),

                  // Password Field
                  TextFormField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,

                    decoration: InputDecoration(
                      hintText: 'Create a password',
                      prefixIcon: const Icon(Icons.lock_outline),

                      suffixIcon: IconButton(
                        onPressed: () {
                          setState(() {
                            _obscurePassword = !_obscurePassword;
                          });
                        },

                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                      ),
                    ),

                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Please create a password.';
                      }

                      if (value.length < 6) {
                        return 'Password must be at least 6 characters.';
                      }

                      return null;
                    },
                  ),

                  const SizedBox(height: 18),

                  // Confirm Password Label
                  const Text(
                    'Confirm Password',
                    style: TextStyle(
                      fontFamily: 'Roboto',
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                  ),

                  const SizedBox(height: 8),

                  // Confirm Password Field
                  TextFormField(
                    controller: _confirmPasswordController,
                    obscureText: _obscureConfirmPassword,

                    decoration: InputDecoration(
                      hintText: 'Re-enter your password',
                      prefixIcon: const Icon(Icons.lock_outline),

                      suffixIcon: IconButton(
                        onPressed: () {
                          setState(() {
                            _obscureConfirmPassword =
                                !_obscureConfirmPassword;
                          });
                        },

                        icon: Icon(
                          _obscureConfirmPassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                      ),
                    ),

                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Please confirm your password.';
                      }

                      if (value != _passwordController.text) {
                        return 'Passwords do not match.';
                      }

                      return null;
                    },
                  ),

                  const SizedBox(height: 28),

                  // Create Account Button
                  SizedBox(
                    height: 55,

                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _createAccount,

                      style: ElevatedButton.styleFrom(
                        backgroundColor: buttonColor,
                        foregroundColor: Colors.white,

                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),

                      child: _isLoading
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'Create Account',
                              style: TextStyle(
                                fontFamily: 'Roboto',
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Sign In Link
                  Center(
                    child: TextButton(
                      onPressed: () {
                        Navigator.pushReplacement(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const LoginScreen(),
                          ),
                        );
                      },

                      child: const Text.rich(
                        TextSpan(
                          text: 'Already have an account? ',
                          style: TextStyle(
                            color: textColor,
                            fontFamily: 'Roboto',
                          ),

                          children: [
                            TextSpan(
                              text: 'Sign In',
                              style: TextStyle(
                                color: buttonColor,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Continue as Guest
                  Center(
                    child: TextButton(
                      onPressed: () {
                        Navigator.pushReplacement(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const HomeScreen(),
                          ),
                        );
                      },

                      child: const Text(
                        'Continue as Guest',
                        style: TextStyle(
                          fontFamily: 'Roboto',
                          color: secondaryTextColor,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
