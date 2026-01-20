import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import '../services/ble_service.dart';
import '../services/storage_service.dart';
import '../models/pet_model.dart';
import 'pet_detail_screen.dart';

class PetsListScreen extends StatefulWidget {
  final BleService bleService;
  final StorageService storageService;

  const PetsListScreen({
    super.key,
    required this.bleService,
    required this.storageService,
  });

  @override
  State<PetsListScreen> createState() => _PetsListScreenState();
}

class _PetsListScreenState extends State<PetsListScreen> {
  List<Pet> _pets = [];
  List<ScanResult> _scanResults = [];
  bool _isScanning = false;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadPets();
    widget.bleService.scanResultsStream.listen((results) {
      setState(() {
        _scanResults = results;
      });
    });
  }

  Future<void> _loadPets() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final pets = await widget.storageService.getAllPets();
      setState(() {
        _pets = pets;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _startScan() async {
    BluetoothAdapterState adapterState =
        await FlutterBluePlus.adapterState.first;
    if (adapterState != BluetoothAdapterState.on) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please turn on Bluetooth'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    setState(() {
      _isScanning = true;
      _scanResults = [];
    });

    try {
      await widget.bleService.startScan();
      await Future.delayed(const Duration(seconds: 10));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Scan error: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isScanning = false;
        });
      }
    }
  }

  Future<void> _registerNewPet(BluetoothDevice device) async {
    final tagId = device.remoteId.str;

    final existingPet = await widget.storageService.getPetByTagId(tagId);
    if (existingPet != null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('This tag is already registered'),
            backgroundColor: Colors.orange,
          ),
        );
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => PetDetailScreen(
              pet: existingPet,
              device: device,
              bleService: widget.bleService,
              storageService: widget.storageService,
            ),
          ),
        ).then((_) => _loadPets());
      }
      return;
    }

    final tagName = device.platformName.isNotEmpty
        ? device.platformName
        : 'smart-pet-tag-${tagId.substring(0, 8)}';

    final newPet = Pet(tagId: tagId, petName: 'New Pet', tagName: tagName);

    try {
      final savedPet = await widget.storageService.createPet(newPet);
      if (mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => PetDetailScreen(
              pet: savedPet,
              device: device,
              bleService: widget.bleService,
              storageService: widget.storageService,
            ),
          ),
        ).then((_) => _loadPets());
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error creating pet: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'My Pets',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (_isScanning || _scanResults.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.all(16),
                    color: const Color(0xFF1A1A2E),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isScanning ? 'Scanning for tags...' : 'Found Tags',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 120,
                          child: _scanResults.isEmpty
                              ? const Center(
                                  child: Text(
                                    'Looking for tags...',
                                    style: TextStyle(color: Colors.grey),
                                  ),
                                )
                              : ListView.builder(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: _scanResults.length,
                                  itemBuilder: (context, index) {
                                    final result = _scanResults[index];

                                    // Get device name - try advName first, then platformName, then device ID
                                    final advName =
                                        result.advertisementData.advName;
                                    final platformName =
                                        result.device.platformName;
                                    final deviceId = result.device.remoteId.str;
                                    final serviceUuids =
                                        result.advertisementData.serviceUuids;

                                    final issmart-pet-tag = serviceUuids.any(
                                      (uuid) =>
                                          uuid.toString().toLowerCase() ==
                                          BleService.serviceUuid.toLowerCase(),
                                    );

                                    String deviceName;

                                    final cachedName = widget.bleService
                                        .getDeviceName(deviceId);

                                    if (issmart-pet-tag) {
                                      if (cachedName != null &&
                                          cachedName.isNotEmpty &&
                                          cachedName.startsWith('smart-pet-tag')) {
                                        deviceName = cachedName;
                                      } else if (advName.isNotEmpty &&
                                          advName.startsWith('smart-pet-tag')) {
                                        deviceName = advName;
                                      } else if (platformName.isNotEmpty &&
                                          platformName.startsWith('smart-pet-tag')) {
                                        deviceName = platformName;
                                      } else {
                                        deviceName = 'smart-pet-tag-ESP32';
                                      }
                                    } else {
                                      if (cachedName != null &&
                                          cachedName.isNotEmpty) {
                                        deviceName = cachedName;
                                      } else if (advName.isNotEmpty) {
                                        deviceName = advName;
                                      } else if (platformName.isNotEmpty) {
                                        deviceName = platformName;
                                      } else {
                                        deviceName = 'Unknown Device';
                                      }

                                      if (deviceName == 'Unknown Device') {
                                        deviceName =
                                            'Unknown\n${deviceId.substring(0, 6)}...';
                                      }
                                    }

                                    final isRegistered = _pets.any(
                                      (pet) => pet.tagId == deviceId,
                                    );

                                    return Container(
                                      width: 140,
                                      margin: const EdgeInsets.only(right: 12),
                                      child: Card(
                                        color: issmart-pet-tag
                                            ? const Color(0xFF1E3A5F)
                                            : const Color(0xFF2A2A3E),
                                        elevation: issmart-pet-tag ? 4 : 1,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          side: issmart-pet-tag
                                              ? const BorderSide(
                                                  color: Color(0xFF6366F1),
                                                  width: 2,
                                                )
                                              : BorderSide.none,
                                        ),
                                        child: InkWell(
                                          onTap: () =>
                                              _registerNewPet(result.device),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 10,
                                            ),
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                Stack(
                                                  clipBehavior: Clip.none,
                                                  children: [
                                                    Icon(
                                                      isRegistered
                                                          ? Icons.check_circle
                                                          : (issmart-pet-tag
                                                                ? Icons.pets
                                                                : Icons
                                                                      .add_circle),
                                                      color: isRegistered
                                                          ? Colors.green
                                                          : (issmart-pet-tag
                                                                ? const Color(
                                                                    0xFF6366F1,
                                                                  )
                                                                : const Color(
                                                                    0xFF6366F1,
                                                                  )),
                                                      size: issmart-pet-tag ? 36 : 30,
                                                    ),
                                                    if (issmart-pet-tag)
                                                      Positioned(
                                                        right: -4,
                                                        top: -4,
                                                        child: Container(
                                                          padding:
                                                              const EdgeInsets.all(
                                                                2,
                                                              ),
                                                          decoration:
                                                              const BoxDecoration(
                                                                color: Colors
                                                                    .green,
                                                                shape: BoxShape
                                                                    .circle,
                                                              ),
                                                          child: const Icon(
                                                            Icons.check,
                                                            size: 12,
                                                            color: Colors.white,
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                                const SizedBox(height: 6),
                                                Flexible(
                                                  child: Text(
                                                    deviceName,
                                                    style: TextStyle(
                                                      fontSize: issmart-pet-tag
                                                          ? 12
                                                          : 10,
                                                      color: Colors.white,
                                                      fontWeight: issmart-pet-tag
                                                          ? FontWeight.bold
                                                          : FontWeight.normal,
                                                      height: 1.2,
                                                    ),
                                                    textAlign: TextAlign.center,
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                if (isRegistered)
                                                  const Padding(
                                                    padding: EdgeInsets.only(
                                                      top: 4,
                                                    ),
                                                    child: Text(
                                                      'Registered',
                                                      style: TextStyle(
                                                        fontSize: 9,
                                                        color: Colors.grey,
                                                      ),
                                                    ),
                                                  )
                                                else if (issmart-pet-tag)
                                                  Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                          top: 4,
                                                        ),
                                                    child: Container(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 6,
                                                            vertical: 2,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: Colors.green
                                                            .withOpacity(0.2),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              6,
                                                            ),
                                                        border: Border.all(
                                                          color: Colors.green,
                                                          width: 1,
                                                        ),
                                                      ),
                                                      child: const Text(
                                                        'PET TAG',
                                                        style: TextStyle(
                                                          fontSize: 8,
                                                          color: Colors.green,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                ],

                Expanded(
                  child: _pets.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.pets,
                                size: 64,
                                color: Colors.grey[600],
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'No pets yet',
                                style: TextStyle(
                                  fontSize: 18,
                                  color: Colors.grey[400],
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Tap scan to find a pet tag',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: Colors.grey[600],
                                ),
                              ),
                            ],
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _loadPets,
                          child: ListView.builder(
                            padding: const EdgeInsets.all(16),
                            itemCount: _pets.length,
                            itemBuilder: (context, index) {
                              final pet = _pets[index];
                              return Card(
                                color: const Color(0xFF1A1A2E),
                                margin: const EdgeInsets.only(bottom: 12),
                                child: ListTile(
                                  leading: CircleAvatar(
                                    radius: 28,
                                    backgroundColor: const Color(
                                      0xFF6366F1,
                                    ).withOpacity(0.2),
                                    backgroundImage: pet.imagePath != null
                                        ? AssetImage(pet.imagePath!)
                                        : null,
                                    child: pet.imagePath == null
                                        ? Text(
                                            pet.petName[0].toUpperCase(),
                                            style: const TextStyle(
                                              fontSize: 24,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF6366F1),
                                            ),
                                          )
                                        : null,
                                  ),
                                  title: Text(
                                    pet.petName,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                  subtitle: Text(
                                    pet.tagName,
                                    style: TextStyle(color: Colors.grey[500]),
                                  ),
                                  trailing: const Icon(
                                    Icons.chevron_right,
                                    color: Colors.grey,
                                  ),
                                  onTap: () async {
                                    final result = Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (context) => PetDetailScreen(
                                          pet: pet,
                                          device:
                                              null, // Will connect when needed
                                          bleService: widget.bleService,
                                          storageService: widget.storageService,
                                        ),
                                      ),
                                    );
                                    if (result == true) {
                                      _loadPets();
                                    }
                                  },
                                ),
                              );
                            },
                          ),
                        ),
                ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isScanning ? null : _startScan,
        backgroundColor: const Color(0xFF6366F1),
        icon: Icon(_isScanning ? Icons.hourglass_top : Icons.search),
        label: Text(_isScanning ? 'Scanning...' : 'Scan Tags'),
      ),
    );
  }
}
