import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smart_pet_tag/core/config/app_config.dart';
import 'package:smart_pet_tag/core/theme/app_theme.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/services/storage_service.dart';
import 'package:smart_pet_tag/screens/pets_list_screen.dart';

/// Application entry point.
///
/// Initializes storage and launches the main application widget.
void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
    ),
  );

  // Initialize storage with error handling
  StorageService? storageService;
  try {
    storageService = StorageService();
    await storageService.initDatabase();
  } catch (e, stackTrace) {
    // Log error but don't crash - show error UI instead
    debugPrint('Database initialization error: $e');
    debugPrint('Stack trace: $stackTrace');
    // Continue with storageService as null - app will show error screen
  }

  runApp(PetTrackerApp(storageService: storageService));
}

/// Root application widget.
///
/// Configures theme, navigation, and dependency injection for
/// the pet activity tracking application.
class PetTrackerApp extends StatelessWidget {
  /// Storage service for database operations.
  final StorageService? storageService;

  /// BLE service for tag communication.
  final BleService bleService = BleService();

  /// Creates the root application widget.
  ///
  /// [storageService] can be null if initialization failed.
  PetTrackerApp({this.storageService, super.key});

  @override
  Widget build(BuildContext context) {
    // Show error screen if storage service failed to initialize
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
      home: PetsListScreen(
        bleService: bleService,
        storageService: service,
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
                  onPressed: () {
                    // Try to restart the app
                    exit(0);
                  },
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
