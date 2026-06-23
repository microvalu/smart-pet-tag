import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/services/auth_service.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/services/firmware_version_cache_service.dart';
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

  final bleService = BleService();
  final cacheService = FirmwareVersionCacheService();
  // Long-lived: process-scoped subscription that keeps the per-tag firmware
  // version cache fresh whenever the app reads Software Revision over BLE.
  // No cancel — runApp never returns; the OS reclaims on app exit.
  bleService.softwareRevisionStream.listen(
    (evt) => cacheService.recordVersion(evt.tagId, evt.version),
  );

  runApp(
    PetTrackerApp(
      storageService: storageService,
      bleService: bleService,
      cacheService: cacheService,
    ),
  );
}

/// Root application widget.
///
/// Listens to Firebase Auth state and routes between login and the main app.
class PetTrackerApp extends StatelessWidget {
  final StorageService? storageService;
  final BleService bleService;
  final FirmwareVersionCacheService cacheService;
  final AuthService authService = AuthService();

  PetTrackerApp({
    required this.bleService,
    required this.cacheService,
    this.storageService,
    super.key,
  });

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
            return PetsListScreen(
              bleService: bleService,
              storageService: service,
              authService: authService,
              cacheService: cacheService,
            );
          }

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
                borderRadius: BorderRadius.circular(UiConfig.radiusXXLarge),
              ),
              child: const Icon(
                Icons.pets,
                size: 44,
                color: AppColors.primaryDark,
              ),
            ),
            const SizedBox(height: UiConfig.paddingLarge),
            const Text(AppInfo.name, style: AppTextStyles.heading2),
            const SizedBox(height: UiConfig.paddingLarge),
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
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: UiInsets.card,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.error_outline,
                  size: 64,
                  color: AppColors.error,
                ),
                const SizedBox(height: UiConfig.paddingLarge),
                const Text(
                  'Initialization Error',
                  style: AppTextStyles.heading2,
                ),
                const SizedBox(height: UiConfig.paddingCompact),
                Text(
                  'Failed to initialize the app. Please try restarting the app.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodyLarge.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: UiConfig.paddingXLarge),
                ElevatedButton(
                  onPressed: () => exit(0),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: UiConfig.paddingXLarge,
                      vertical: UiConfig.paddingMedium,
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
