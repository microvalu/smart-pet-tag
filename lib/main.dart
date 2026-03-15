import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/services/auth_service.dart';
import 'package:smart_pet_tag/services/auto_sync_service.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/services/storage_service.dart';
import 'package:smart_pet_tag/screens/login_screen.dart';
import 'package:smart_pet_tag/screens/pets_list_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
    ),
  );

  await Firebase.initializeApp();

  StorageService? storageService;
  try {
    storageService = StorageService();
    await storageService.initDatabase();
  } catch (e, stackTrace) {
    debugPrint('Database initialization error: $e');
    debugPrint('Stack trace: $stackTrace');
  }

  runApp(PetTrackerApp(storageService: storageService));
}

/// Root application widget.
///
/// Listens to Firebase Auth state and routes between login and the main app.
class PetTrackerApp extends StatelessWidget {
  final StorageService? storageService;
  final BleService bleService = BleService();
  final AuthService authService = AuthService();
  late final AutoSyncService? autoSyncService;

  PetTrackerApp({this.storageService, super.key}) {
    if (storageService != null) {
      autoSyncService = AutoSyncService(
        bleService: bleService,
        storageService: storageService!,
      );
    } else {
      autoSyncService = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = storageService;
    if (service == null) {
      return MaterialApp(
        title: AppInfo.name,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        home: _ErrorScreen(),
      );
    }

    return MaterialApp(
      title: AppInfo.name,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: StreamBuilder<User?>(
        stream: authService.authStateChanges,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const _SplashScreen();
          }

          final user = snapshot.data;
          if (user != null) {
            autoSyncService?.start();
            return PetsListScreen(
              bleService: bleService,
              storageService: service,
              authService: authService,
              autoSyncService: autoSyncService,
            );
          }

          autoSyncService?.stop();
          return LoginScreen(authService: authService);
        },
      ),
    );
  }
}

/// Brief splash while Firebase determines auth state.
class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(24),
              ),
              child: const Icon(
                Icons.pets,
                size: 44,
                color: AppColors.primaryDark,
              ),
            ),
            const SizedBox(height: 24),
            Text(AppInfo.name, style: AppTextStyles.heading2),
            const SizedBox(height: 24),
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Error screen shown when app initialization fails.
class _ErrorScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.error_outline,
                  size: 64,
                  color: AppColors.errorColor,
                ),
                const SizedBox(height: 24),
                const Text(
                  'Initialization Error',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Failed to initialize the app. Please try restarting the app.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 32),
                ElevatedButton(
                  onPressed: () => exit(0),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 32,
                      vertical: 16,
                    ),
                  ),
                  child: const Text('Restart App'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
