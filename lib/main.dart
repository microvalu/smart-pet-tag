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

  final storageService = StorageService();
  await storageService.initDatabase();

  runApp(PetTrackerApp(storageService: storageService));
}

/// Root application widget.
///
/// Configures theme, navigation, and dependency injection for
/// the pet activity tracking application.
class PetTrackerApp extends StatelessWidget {
  /// Storage service for database operations.
  final StorageService storageService;

  /// BLE service for tag communication.
  final BleService bleService = BleService();

  /// Creates the root application widget.
  ///
  /// Requires an initialized [storageService].
  PetTrackerApp({required this.storageService, super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppInfo.name,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: PetsListScreen(
        bleService: bleService,
        storageService: storageService,
      ),
    );
  }
}
