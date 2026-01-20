import 'package:flutter/material.dart';
import 'services/ble_service.dart';
import 'services/storage_service.dart';
import 'screens/pets_list_screen.dart';

/// Main entry point for the Pet Tag Tracker application.
///
/// Initializes storage service and launches the app with [MainApp].
void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final storageService = StorageService();
  await storageService.initDatabase();

  runApp(MainApp(storageService: storageService));
}

/// Root application widget.
///
/// Configures theme and navigation for the pet activity tracking app.
class MainApp extends StatelessWidget {
  /// Storage service instance for database operations.
  final StorageService storageService;

  /// BLE service instance for Bluetooth communication.
  final BleService bleService = BleService();

  /// Creates a [MainApp] instance.
  ///
  /// [storageService] must be initialized before use.
  MainApp({super.key, required this.storageService});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pet Tag Tracker',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6366F1),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF0F0F23),
      ),
      home: PetsListScreen(
        bleService: bleService,
        storageService: storageService,
      ),
    );
  }
}
