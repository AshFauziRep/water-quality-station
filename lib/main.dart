import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_core/firebase_core.dart';
import 'water_3d_modal.dart';
import 'firebase_options.dart';
import 'package:http/http.dart' as http;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  runApp(const WaterStationApp());
}

enum WaterStatus { safe, caution, unsafe }

// ===================== PALETTE (Light Blue, Dark Blue, White, Yellow) =====================
const Color kPageBg = Color(0xFFF4F6F9);
const Color kCardWhite = Color(0xFFFFFFFF);
const Color kLightBlue = Color(0xFFE0F2FE);
const Color kSkyBlue = Color(0xFF38BDF8);
const Color kDarkBlue = Color(0xFF0F2942);
const Color kYellow = Color(0xFFFACC15);
const Color kYellowDark = Color(0xFFB45309);
const Color kSafeGreen = Color(0xFF10B981);
const Color kAlertRed = Color(0xFFDC2626);
const Color kMutedText = Color(0xFF64748B);

class WaterStationApp extends StatelessWidget {
  const WaterStationApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SDG 11 Water Quality Brief',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: kPageBg,
        colorScheme: ColorScheme.fromSeed(
          seedColor: kDarkBlue,
          primary: kDarkBlue,
          secondary: kYellow,
        ),
      ),
      home: const InformativeStationShell(),
    );
  }
}

class InformativeStationShell extends StatefulWidget {
  const InformativeStationShell({super.key});

  @override
  State<InformativeStationShell> createState() =>
      _InformativeStationShellState();
}

class _InformativeStationShellState extends State<InformativeStationShell> {
  Timer? _overrideTimer;

  Future<void> _showManualOverrideDialog(BuildContext context) async {
    int selectedMinutes = 10; // Default: 10 minutes
    final dbRef = FirebaseDatabase.instance.ref();

    final confirmed = await showDialog<int>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Manual Valve Override'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('How long should the valve stay open?'),
                  const SizedBox(height: 16),
                  Text(
                    '$selectedMinutes min',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Slider(
                    value: selectedMinutes.toDouble(),
                    min: 10,
                    max: 60,
                    divisions: 5, // 10, 20, 30, 40, 50, 60
                    label: '$selectedMinutes min',
                    onChanged: (val) {
                      setDialogState(() {
                        selectedMinutes = val.round();
                      });
                    },
                  ),
                  const Text(
                    'Increments of 10 min (Max: 1 hour)',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, selectedMinutes),
                  child: const Text('Open Valve'),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed != null) {
      final overrideUntil = DateTime.now()
          .add(Duration(minutes: confirmed))
          .millisecondsSinceEpoch;

      setState(() {
        _autoMode = false;
        _valveOpen = true;
        _addLog(
          'MANUAL',
          'Valve Opened Manually',
          'Operator set SG90 servo to 0° for $confirmed min.',
        );
      });

      await dbRef.update({
        'autoMode': false,
        'valveOpen': true,
        'overrideMinutes': confirmed,
        'overrideUntil': overrideUntil,
      });

      _overrideTimer?.cancel();
      _overrideTimer = Timer(Duration(minutes: confirmed), () async {
        if (mounted) {
          setState(() => _autoMode = true);
        }
        await dbRef.update({
          'autoMode': true,
          'overrideMinutes': 0,
          'overrideUntil': 0,
        });
      });

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Valve manually opened for $confirmed minutes.'),
          ),
        );
      }
    }
  }
  final DatabaseReference _dbRef = FirebaseDatabase.instance.ref();
  int _selectedIndex = 0;
  int _publicChipIndex = 0; // Live Feed, Safety Guide, Sensor Info
  int _detailTab = 0; // 0: Summary, 1: Sensor Breakdown
  bool _isLoggedIn = false;
  bool _isMaintenance = false;
  String _adminPin = '1234'; // Updated from Firebase if present
  final TextEditingController _pinController = TextEditingController();
  String _loginError = '';
  // Paste your Firebase Realtime Database URL here (no trailing slash)
  final String _dbUrl = 'https://sdg11-water-station-default-rtdb.asia-southeast1.firebasedatabase.app';

  // Shared mock sensor & actuator state
  double _ph = 7.2;
  double _turbidity = 1.5;
  bool _valveOpen = true;
  bool _autoMode = true;
  double _minPh = 6.5;
  double _maxPh = 8.5;
  double _maxTurbidity = 5.0;

  final List _alertLog = [
    {
      'time': 'Now',
      'tag': 'SYSTEM',
      'title': 'Monitoring Station #01 Initialized',
      'detail': 'ESP32-S3, pH (A5), Turbidity (A4), and Valve (A3) online.',
    },
  ];


  Timer? _mockTimer;
  int _mockStep = 0;

  @override
  void initState() {
    super.initState();
    _fetchFromFirebase();
    _mockTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      _fetchFromFirebase();
    });
  }

  Future _fetchFromFirebase() async {
    try {
      final url = Uri.parse('$_dbUrl/.json');
      final response = await http.get(url);
      if (response.statusCode == 200 && response.body != 'null') {
        final data = jsonDecode(response.body);
        if (!mounted) return;
        setState(() {
          _adminPin = (data['adminPin'] ?? _adminPin).toString();
          _ph = (data['ph'] ?? _ph).toDouble();
          _turbidity = (data['turbidity'] ?? _turbidity).toDouble();
          _valveOpen = data['valveOpen'] ?? _valveOpen;
          _autoMode = data['autoMode'] ?? _autoMode;
          _minPh = (data['minPh'] ?? _minPh).toDouble();
          _maxPh = (data['maxPh'] ?? _maxPh).toDouble();
          _maxTurbidity = (data['maxTurbidity'] ?? _maxTurbidity).toDouble();
        });
      }
    } catch (_) {
      // Keep last known values if temporarily offline
    }
  }

  Future _pushField(String key, dynamic value) async {
    try {
      final url = Uri.parse('$_dbUrl/$key.json');
      final res = await http.put(url, body: jsonEncode(value));
      print('PUSH $key -> ${res.statusCode}: ${res.body}');
    } catch (e) {
      print('PUSH ERROR: $e');
    }
  }

  void _addLog(String tag, String title, String detail) {
    final now = TimeOfDay.now().format(context);
    _alertLog.insert(0, {
      'time': now,
      'tag': tag,
      'title': title,
      'detail': detail,
    });
    if (_alertLog.length > 20) _alertLog.removeLast();
  }

  WaterStatus get _status {
    if (_ph < _minPh || _ph > _maxPh || _turbidity > _maxTurbidity) {
      return WaterStatus.unsafe;
    }
    if ((_ph - _minPh) < 0.3 ||
        (_maxPh - _ph) < 0.3 ||
        _turbidity > _maxTurbidity * 0.75) {
      return WaterStatus.caution;
    }
    return WaterStatus.safe;
  }

  Color get _statusColor => switch (_status) {
        WaterStatus.safe => kDarkBlue,
        WaterStatus.caution => kYellow,
        WaterStatus.unsafe => kAlertRed,
      };

  Color get _statusTextColor =>
      _status == WaterStatus.caution ? kDarkBlue : kCardWhite;

  String get _statusHeadline => switch (_status) {
        WaterStatus.safe => 'Water supply is safe and within optimal range',
        WaterStatus.caution => 'Water quality nearing threshold — monitor closely',
        WaterStatus.unsafe => 'Unsafe reading detected — automated valve closed',
      };

  String get _statusBadgeText => switch (_status) {
        WaterStatus.safe => 'SAFE',
        WaterStatus.caution => 'CAUTION',
        WaterStatus.unsafe => 'UNSAFE',
      };

  @override
  void dispose() {
    _mockTimer?.cancel();
    _pinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {

    if (!_isLoggedIn) {
      return _buildLoginScreen();
    }

    final screens = [
      _buildPublicFeedScreen(),
      _buildControlScreen(),
      _buildHistoryScreen(),
      _buildSettingsScreen(),
    ];

    return Scaffold(
      backgroundColor: kPageBg,
      appBar: AppBar(
      
        backgroundColor: kDarkBlue,
        foregroundColor: kCardWhite,
        title: Text(
          _isMaintenance ? 'MAINTENANCE' : 'CIVILIAN',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              setState(() {
                _isLoggedIn = false;
                _isMaintenance = false;
                _selectedIndex = 0;
              });
            },
            icon: const Icon(Icons.logout, color: kYellow, size: 18),
            label: const Text(
              'Log Out',
              style: TextStyle(color: kYellow, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),      
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFF0B2E78),
        foregroundColor: Colors.white,
        tooltip: 'View Live 3D Water Station',
        icon: const Icon(Icons.plumbing),
        label: const Text('3D Valve'),
        onPressed: () {
          showDialog(
            context: context,
            builder: (_) => const Water3DModal(),
          );
        },
      ),      
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                // Top Editorial Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _selectedIndex == 0
                                ? 'Live Station • Penang'
                                : _selectedIndex == 1
                                    ? 'Admin Override Panel'
                                    : _selectedIndex == 2
                                        ? 'Telemetry & Events'
                                        : 'System Configuration',
                            style: const TextStyle(
                              fontSize: 12,
                              color: kMutedText,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _selectedIndex == 0
                                ? 'Smart Water Quality Monitoring'
                                : _selectedIndex == 1
                                    ? 'Valve Control'
                                    : _selectedIndex == 2
                                        ? 'Station History'
                                        : 'Threshold Limits',
                            style: const TextStyle(
                              fontSize: 24,
                              color: kDarkBlue,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: kCardWhite,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.black12),
                        ),
                        child: Icon(
                          _autoMode ? Icons.autorenew : Icons.touch_app,
                          size: 20,
                          color: kDarkBlue,
                        ),
                      ),
                    ],
                  ),
                ),

                // Main Content
                Expanded(
                  child: _isMaintenance ? screens[_selectedIndex] : screens[0],
                ),
              ],
            ),

            // Floating Glass/Pill Bottom Navigation Bar (like reference)
          if (_isMaintenance)
            Positioned(
              left: 20,
              right: 20,
              bottom: 14,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: kDarkBlue.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(36),
                  boxShadow: [
                    BoxShadow(
                      color: kDarkBlue.withValues(alpha: 0.22),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _navItem(0, 'Feed', Icons.article_outlined),
                    _navItem(1, 'Control', Icons.tune),
                    _navItem(2, 'History', Icons.show_chart),
                    _navItem(3, 'Settings', Icons.settings_outlined),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

// ===================== LOGIN SCREEN (CIVILIAN vs MAINTENANCE) =====================
  Widget _buildLoginScreen() {
    return Scaffold(
      backgroundColor: kPageBg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Brand Header
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: const BoxDecoration(
                    color: kDarkBlue,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.water_drop, color: kYellow, size: 40),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Smart Water Quality Monitoring',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    color: kDarkBlue,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'SDG 11 Water Quality Station • Penang',
                  style: TextStyle(
                    fontSize: 13,
                    color: kMutedText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 32),

                // Option 1: Civilian (Read-Only)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: kCardWhite,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: Colors.black12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'PUBLIC ACCESS',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: kMutedText,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Civilian View',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: kDarkBlue,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Check live water status, safety alerts, and local hotlines.',
                        style: TextStyle(fontSize: 12, color: kMutedText),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: kLightBlue,
                            foregroundColor: kDarkBlue,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.public, size: 18),
                          label: const Text(
                            'Enter as Civilian',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                          onPressed: () {
                            setState(() {
                              _isLoggedIn = true;
                              _isMaintenance = false;
                              _selectedIndex = 0;
                              _loginError = '';
                            });
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Option 2: Maintenance Team (PIN Protected)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: kDarkBlue,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'AUTHORIZED PERSONNEL',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: kYellow,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Maintenance Team',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: kCardWhite,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Unlock manual servo override, history logs, and threshold limits.',
                        style: TextStyle(fontSize: 12, color: Colors.white70),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _pinController,
                        obscureText: true,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(
                          color: kDarkBlue,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 4,
                        ),
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: kCardWhite,
                          hintText: 'Enter Team PIN',
                          hintStyle: const TextStyle(
                            color: kMutedText,
                            fontSize: 12,
                            letterSpacing: 0,
                          ),
                          prefixIcon: const Icon(Icons.lock_outline, color: kDarkBlue),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      if (_loginError.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          _loginError,
                          style: const TextStyle(
                            color: kYellow,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: kYellow,
                            foregroundColor: kDarkBlue,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.admin_panel_settings, size: 18),
                          label: const Text(
                            'Login as Maintenance',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                          onPressed: () {
                            if (_pinController.text.trim() == _adminPin) {
                              setState(() {
                                _isLoggedIn = true;
                                _isMaintenance = true;
                                _selectedIndex = 1;
                                _loginError = '';
                                _pinController.clear();
                              });
                            } else {
                              setState(() {
                                _loginError = 'Incorrect PIN. Please try again.';
                              });
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
// ===================== SCREEN 1: INFORMATIVE PUBLIC FEED =====================
  Widget _buildPublicFeedScreen() {
    final chips = ['Live Feed', 'Safety Guide', 'Hardware Info'];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 96),
      children: [
        // Horizontal Filter Pills
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: chips.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final active = _publicChipIndex == i;
              return GestureDetector(
                onTap: () => setState(() => _publicChipIndex = i),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: active ? kDarkBlue : kCardWhite,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: active ? kDarkBlue : Colors.black12,
                    ),
                  ),
                  child: Text(
                    chips[i],
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: active ? kCardWhite : kDarkBlue,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 16),

        // ---- TAB 0: LIVE FEED ----
        if (_publicChipIndex == 0) ...[
          StreamBuilder<DatabaseEvent>(
            stream: _dbRef.onValue,
            builder: (context, snapshot) {
              // Start with your current fallback variables until Firebase responds
              double ph = _ph;
              double turbidity = _turbidity;
              bool valveOpen = _valveOpen;
              bool autoMode = _autoMode;
              double minPh = _minPh;
              double maxPh = _maxPh;
              double maxTurbidity = _maxTurbidity;

              if (snapshot.hasData && snapshot.data!.snapshot.value != null) {
                final data = Map<dynamic, dynamic>.from(
                  snapshot.data!.snapshot.value as Map,
                );

                ph = double.tryParse(data['ph']?.toString() ?? '') ?? _ph;
                turbidity =
                    double.tryParse(data['turbidity']?.toString() ?? '') ??
                        _turbidity;
                valveOpen = data['valveOpen'] == true;
                autoMode = data['autoMode'] == true;
                minPh =
                    double.tryParse(data['minPh']?.toString() ?? '') ?? _minPh;
                maxPh =
                    double.tryParse(data['maxPh']?.toString() ?? '') ?? _maxPh;
                maxTurbidity =
                    double.tryParse(data['maxTurbidity']?.toString() ?? '') ??
                        _maxTurbidity;
              }

              // Recompute status from the live values
              final bool isUnsafe =
                  ph < minPh || ph > maxPh || turbidity > 50.0;
              final bool isCaution = !isUnsafe && turbidity >= maxTurbidity;

              final Color statusColor = isUnsafe
                  ? kAlertRed
                  : isCaution
                      ? kYellow
                      : _statusColor;
              final Color statusTextColor = isUnsafe
                  ? kCardWhite
                  : isCaution
                      ? kDarkBlue
                      : _statusTextColor;
              final String statusBadgeText = isUnsafe
                  ? 'UNSAFE'
                  : isCaution
                      ? 'CAUTION'
                      : _statusBadgeText;
              final String statusHeadline = isUnsafe
                  ? 'Water quality outside safe limits — valve closed.'
                  : isCaution
                      ? 'Turbidity elevated — monitor water quality.'
                      : _statusHeadline;

              return Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: kLightBlue,
                      borderRadius: BorderRadius.circular(18),
                      border:
                          Border.all(color: kSkyBlue.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: kDarkBlue,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.water_drop,
                              color: kYellow, size: 22),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'SDG 11 Brief • ${autoMode ? 'Auto Mode Active' : 'Manual Override'}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: kDarkBlue,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                valveOpen
                                    ? 'Servo valve is OPEN (0°) — water flowing normally.'
                                    : 'Valve is CLOSED (90°) to isolate unsafe water.',
                                style: const TextStyle(
                                    fontSize: 12, color: kDarkBlue),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    decoration: BoxDecoration(
                      color: kCardWhite,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: Colors.black12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          height: 132,
                          width: double.infinity,
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: statusColor,
                            borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(21)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: isCaution ? kDarkBlue : kYellow,
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      statusBadgeText,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color:
                                            isCaution ? kYellow : kDarkBlue,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    valveOpen ? Icons.lock_open : Icons.lock,
                                    color: statusTextColor,
                                    size: 20,
                                  ),
                                ],
                              ),
                              Text(
                                statusHeadline,
                                style: TextStyle(
                                  color: statusTextColor,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  height: 1.25,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Text(
                                    'Station #01',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: kMutedText,
                                        fontWeight: FontWeight.w600),
                                  ),
                                  const Spacer(),
                                  const Icon(Icons.location_on_outlined,
                                      size: 14, color: kMutedText),
                                  const SizedBox(width: 2),
                                  const Text(
                                    'Gelugor, Penang',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: kMutedText,
                                        fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: kPageBg,
                                  borderRadius: BorderRadius.circular(24),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: GestureDetector(
                                        onTap: () =>
                                            setState(() => _detailTab = 0),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 8),
                                          decoration: BoxDecoration(
                                            color: _detailTab == 0
                                                ? kDarkBlue
                                                : Colors.transparent,
                                            borderRadius:
                                                BorderRadius.circular(20),
                                          ),
                                          alignment: Alignment.center,
                                          child: Text(
                                            'Summary',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: _detailTab == 0
                                                  ? kCardWhite
                                                  : kDarkBlue,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: GestureDetector(
                                        onTap: () =>
                                            setState(() => _detailTab = 1),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 8),
                                          decoration: BoxDecoration(
                                            color: _detailTab == 1
                                                ? kDarkBlue
                                                : Colors.transparent,
                                            borderRadius:
                                                BorderRadius.circular(20),
                                          ),
                                          alignment: Alignment.center,
                                          child: Text(
                                            'Sensor Breakdown',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: _detailTab == 1
                                                  ? kCardWhite
                                                  : kDarkBlue,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                              if (_detailTab == 0) ...[
                                _bulletPoint(
                                    'Current pH is ${ph.toStringAsFixed(2)} (safe operating band: ${minPh.toStringAsFixed(1)} – ${maxPh.toStringAsFixed(1)}).'),
                                _bulletPoint(
                                    'Optical turbidity is ${turbidity.toStringAsFixed(1)} NTU against a maximum limit of ${maxTurbidity.toStringAsFixed(1)} NTU.'),
                                _bulletPoint(valveOpen
                                    ? 'Automated SG90 valve remains OPEN at 0° allowing continuous flow.'
                                    : 'Automated SG90 valve shifted to CLOSED at 90° to protect downstream supply.'),
                              ] else ...[
                                _bulletPoint(
                                    'pH Probe (Po → Breadboard A10 / Feather A5)'),
                                _bulletPoint(
                                    'Turbidity Sensor (OUT → Breadboard A9 / Feather A4)'),
                                _bulletPoint(
                                    'Valve Servo (SIG → Breadboard A8 / Feather A3)'),
                              ],
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  Expanded(
                                    child: _metricPill(
                                        'pH ${ph.toStringAsFixed(1)}',
                                        kDarkBlue,
                                        kCardWhite),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: _metricPill(
                                        '${turbidity.toStringAsFixed(1)} NTU',
                                        kLightBlue,
                                        kDarkBlue),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: _metricPill(
                                      valveOpen ? 'OPEN 0°' : 'SHUT 90°',
                                      valveOpen ? kYellow : kAlertRed,
                                      valveOpen ? kDarkBlue : kCardWhite,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ]

        // ---- TAB 1: SAFETY GUIDE & LOCAL AUTHORITIES ----
        else if (_publicChipIndex == 1) ...[
          _sectionCard(
            badge: 'LOCAL AUTHORITIES',
            badgeBg: kAlertRed,
            badgeFg: kCardWhite,
            title: 'Penang & Malaysia Water Hotlines',
            subtitle: 'Report contaminated supply, pipe bursts, or illegal discharge.',
            children: [
              _contactRow('PBAPP Water Careline (Penang)', '04-255 8255',
                  '24-hour water supply & quality complaints'),
              _contactRow('SPAN (National Water Commission)', '03-8317 9333',
                  'Regulatory escalation for persistent issues'),
              _contactRow('Dept. of Environment (DOE Penang)', '04-384 0400',
                  'River & chemical pollution reporting'),
              _contactRow('Emergency Services (MERS 999)', '999',
                  'Immediate public health or flooding hazards'),
            ],
          ),
          const SizedBox(height: 14),
          _sectionCard(
            badge: 'ACTION PROTOCOL',
            badgeBg: kYellow,
            badgeFg: kDarkBlue,
            title: 'What To Do By Status Level',
            subtitle: 'Follow the station LEDs or live status banner.',
            children: [
              _bulletPoint('GREEN (SAFE): Water is clear (pH 6.5–8.5, low turbidity). Normal usage.'),
              _bulletPoint('YELLOW (CAUTION): Readings nearing threshold. Boil drinking water as precaution.'),
              _bulletPoint('RED (UNSAFE): Valve auto-closes (90°). Do NOT drink or cook. Call PBAPP if issue persists.'),
            ],
          ),
        ]

        // ---- TAB 2: HARDWARE INFO & PINOUT ----
        else ...[
          _sectionCard(
            badge: 'MICROCONTROLLER',
            badgeBg: kDarkBlue,
            badgeFg: kCardWhite,
            title: 'Cytron Maker Feather AIoT S3',
            subtitle: 'ESP32-S3 dual-core controller managing sensors, LEDs, and valve.',
            children: [
              _bulletPoint('Reads analog pH & turbidity voltages continuously via ADC pins.'),
              _bulletPoint('Drives status LEDs and SG90 servo valve automatically when limits are breached.'),
              _bulletPoint('Wi-Fi capable for real-time dashboard streaming and remote overrides.'),
            ],
          ),
          const SizedBox(height: 14),
          _sectionCard(
            badge: 'PIN MAPPING',
            badgeBg: kLightBlue,
            badgeFg: kDarkBlue,
            title: 'Sensors, Actuators & Indicators',
            subtitle: 'Active breadboard and Maker Feather AIoT S3 connections.',
            children: [
              _pinRow('pH Sensor (Po)', 'Breadboard a10 / A5', 'Measures acidity & alkalinity'),
              _pinRow('Turbidity Sensor (OUT)', 'Breadboard a9 / A4', 'Optical cloudiness (NTU)'),
              _pinRow('SG90 Servo Valve', 'Breadboard A8 / A3', '0° OPEN / 90° CLOSED'),
              _pinRow('Status LEDs', 'Pins 6 (G), 9 (Y), 10 (R)', 'Safe / Caution / Unsafe'),
              _pinRow('Push Buttons', 'Pins 38 & 39', 'Local manual test/reset'),
            ],
          ),
        ],
      ],
    );
  }

  // ===================== SCREEN 2: ADMIN CONTROL =====================
  Widget _buildControlScreen() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 96),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: kCardWhite,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.black12),
          ),
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Auto Mode (Sensor-Driven)',
              style: TextStyle(fontWeight: FontWeight.w800, color: kDarkBlue),
            ),
            subtitle: Text(
              _autoMode
                  ? 'Valve follows live pH & turbidity thresholds.'
                  : 'Manual override enabled — auto cycling paused.',
              style: const TextStyle(fontSize: 12, color: kMutedText),
            ),
            activeThumbColor: kDarkBlue,
            activeTrackColor: kYellow,
            value: _autoMode,
            onChanged: (v) {
              setState(() => _autoMode = v);
              _pushField('autoMode', v);
              if (v) {
                _overrideTimer?.cancel();
                _pushField('overrideMinutes', 0);
                _pushField('overrideUntil', 0);
              }
            },
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _infoStatCard(
                'Live pH Level',
                _ph.toStringAsFixed(2),
                'Target: ${_minPh.toStringAsFixed(1)}–${_maxPh.toStringAsFixed(1)}',
                Icons.water_drop,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _infoStatCard(
                'Turbidity',
                '${_turbidity.toStringAsFixed(1)} NTU',
                'Max: ${_maxTurbidity.toStringAsFixed(1)} NTU',
                Icons.blur_on,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: kCardWhite,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.black12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Manual Servo Valve Override',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: kDarkBlue),
              ),
              const SizedBox(height: 4),
              Text(
                _autoMode
                    ? 'Turn off Auto Mode above to manually move the SG90 valve.'
                    : 'Current position: ${_valveOpen ? 'OPEN (0°)' : 'CLOSED (90°)'}',
                style: const TextStyle(fontSize: 12, color: kMutedText),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kDarkBlue,
                        foregroundColor: kCardWhite,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.lock_open, size: 18),
                      label: const Text('OPEN (0°)',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                      onPressed: _autoMode
                          ? null
                          : () => _showManualOverrideDialog(context),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kYellow,
                        foregroundColor: kDarkBlue,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(Icons.lock, size: 18),
                      label: const Text('CLOSE (90°)',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                      onPressed: _autoMode
                          ? null
                          : () {
                              setState(() {
                                _valveOpen = false;
                                _addLog('MANUAL', 'Valve Closed Manually',
                                    'Operator set SG90 servo to 90°.');
                              });
                              _pushField('valveOpen', false);
                            },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ===================== SCREEN 3: HISTORY & LOG =====================
  Widget _buildHistoryScreen() {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 96),
      itemCount: _alertLog.length,
      itemBuilder: (context, i) {
        final item = _alertLog[i];
        final isAlert = item['tag'] == 'ALERT';
        final isCaution = item['tag'] == 'CAUTION';

        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: kCardWhite,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.black12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: isAlert
                      ? kAlertRed
                      : isCaution
                          ? kYellow
                          : kLightBlue,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  item['tag']!,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: isAlert ? kCardWhite : kDarkBlue,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            item['title']!,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: kDarkBlue,
                            ),
                          ),
                        ),
                        Text(
                          item['time']!,
                          style: const TextStyle(
                              fontSize: 11, color: kMutedText),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item['detail']!,
                      style:
                          const TextStyle(fontSize: 12, color: kMutedText),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ===================== SCREEN 4: SETTINGS & THRESHOLDS =====================
  Widget _buildSettingsScreen() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 96),
      children: [
        _sliderCard(
          title: 'Minimum Safe pH',
          subtitle: 'Triggers alert below this value',
          value: _minPh,
          min: 4.0,
          max: 7.0,
          divisions: 30,
          display: _minPh.toStringAsFixed(1),
          onChanged: (v) {
          setState(() => _minPh = v);
          _pushField('minPh', double.parse(v.toStringAsFixed(1)));
        },
        ),
        const SizedBox(height: 12),
        _sliderCard(
          title: 'Maximum Safe pH',
          subtitle: 'Triggers alert above this value',
          value: _maxPh,
          min: 7.0,
          max: 10.0,
          divisions: 30,
          display: _maxPh.toStringAsFixed(1),
          onChanged: (v) {
          setState(() => _maxPh = v);
          _pushField('maxPh', double.parse(v.toStringAsFixed(1)));
        },
        ),
        const SizedBox(height: 12),
        _sliderCard(
          title: 'Maximum Safe Turbidity',
          subtitle: 'Closes SG90 valve when exceeded',
          value: _maxTurbidity,
          min: 1.0,
          max: 15.0,
          divisions: 28,
          display: '${_maxTurbidity.toStringAsFixed(1)} NTU',
          onChanged: (v) {
          setState(() => _maxTurbidity = v);
          _pushField('maxTurbidity', double.parse(v.toStringAsFixed(1)));
        },
        ),
      ],
    );
  }

  // ===================== HELPER WIDGETS =====================
  Widget _bulletPoint(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 6),
            width: 6,
            height: 6,
            decoration:
                const BoxDecoration(color: kDarkBlue, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                  fontSize: 13, color: kDarkBlue, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
Widget _sectionCard({
    required String badge,
    required Color badgeBg,
    required Color badgeFg,
    required String title,
    required String subtitle,
    required List children,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kCardWhite,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.black12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: badgeBg,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              badge,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: badgeFg,
                letterSpacing: 0.6,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: kDarkBlue,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 12, color: kMutedText),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _contactRow(String name, String phone, String note) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kPageBg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: kLightBlue,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.phone_outlined, size: 18, color: kDarkBlue),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: kDarkBlue,
                  ),
                ),
                Text(note,
                    style: const TextStyle(fontSize: 11, color: kMutedText)),
              ],
            ),
          ),
          Text(
            phone,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w900,
              color: kDarkBlue,
            ),
          ),
        ],
      ),
    );
  }

  Widget _pinRow(String component, String pin, String role) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  component,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: kDarkBlue,
                  ),
                ),
                Text(role,
                    style: const TextStyle(fontSize: 11, color: kMutedText)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: kLightBlue,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              pin,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: kDarkBlue,
              ),
            ),
          ),
        ],
      ),
    );
  }
  Widget _metricPill(String label, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: fg,
        ),
      ),
    );
  }

  Widget _infoStatCard(
      String title, String value, String subtitle, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kCardWhite,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.black12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: kLightBlue,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: kDarkBlue, size: 18),
          ),
          const SizedBox(height: 12),
          Text(title,
              style: const TextStyle(
                  fontSize: 12,
                  color: kMutedText,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(value,
              style: const TextStyle(
                  fontSize: 22,
                  color: kDarkBlue,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(subtitle,
              style: const TextStyle(fontSize: 11, color: kMutedText)),
        ],
      ),
    );
  }

  Widget _sliderCard({
    required String title,
    required String subtitle,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required String display,
    required ValueChanged<double> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kCardWhite,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.black12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title,
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: kDarkBlue)),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: kLightBlue,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(display,
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: kDarkBlue)),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(subtitle,
              style: const TextStyle(fontSize: 12, color: kMutedText)),
          Slider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            activeColor: kDarkBlue,
            inactiveColor: kLightBlue,
            thumbColor: kYellow,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _navItem(int index, String label, IconData icon) {
    final active = _selectedIndex == index;
    return GestureDetector(
      onTap: () => setState(() => _selectedIndex = index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding:
            EdgeInsets.symmetric(horizontal: active ? 16 : 12, vertical: 8),
        decoration: BoxDecoration(
          color: active ? kYellow : Colors.transparent,
          borderRadius: BorderRadius.circular(28),
        ),
        child: Row(
          children: [
            Icon(icon, size: 19, color: active ? kDarkBlue : Colors.white70),
            if (active) ...[
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: kDarkBlue,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}