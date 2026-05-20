import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
void main() {
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: "Weather App",
      theme: ThemeData(fontFamily: 'Roboto', useMaterial3: true),
      home: const WeatherScreen(),
    );
  }
}
Future<void> requestCameraPermission() async {
  var status = await Permission.camera.status;
  if (!status.isGranted) {
    await Permission.camera.request();
  }
}

class WeatherData {
  final String city, region, country, condition, conditionIcon;
  final double temp, feelsLike;
  final int humidity;
  final double wind, uv, pressure;
  final bool isDay;

  WeatherData({
    required this.city,
    required this.region,
    required this.country,
    required this.condition,
    required this.conditionIcon,
    required this.temp,
    required this.feelsLike,
    required this.humidity,
    required this.wind,
    required this.uv,
    required this.pressure,
    required this.isDay,
  });

  factory WeatherData.fromJson(Map<String, dynamic> json) {
    return WeatherData(
      city: json['location']['name'],
      region: json['location']['region'],
      country: json['location']['country'],
      condition: json['current']['condition']['text'],
      conditionIcon: 'https:${json['current']['condition']['icon']}',
      temp: (json['current']['temp_c'] as num).toDouble(),
      feelsLike: (json['current']['feelslike_c'] as num).toDouble(),
      humidity: json['current']['humidity'],
      wind: (json['current']['wind_kph'] as num).toDouble(),
      uv: (json['current']['uv'] as num).toDouble(),
      pressure: (json['current']['pressure_mb'] as num).toDouble(),
      isDay: json['current']['is_day'] == 1,
    );
  }
}

class WeatherScreen extends StatefulWidget {
  const WeatherScreen({super.key});

  @override
  State<WeatherScreen> createState() => _WeatherScreenState();
}

class _WeatherScreenState extends State<WeatherScreen>
    with TickerProviderStateMixin {
  final TextEditingController _controller = TextEditingController();
  WeatherData? _weatherData;
  bool _isLoading = false;
  bool _isLocating = false;
  String? _error;
  String? _lastSearched;

  late AnimationController _cardAnimController;
  late AnimationController _pulseController;
  late Animation<double> _cardAnim;
  late Animation<double> _pulseAnim;

  static const String _apiKey = "a3cccde2bc864e5caa944106262204";
  static const String _prefKey = "last_searched_city";

  @override
  void initState() {
    super.initState();

    _cardAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);

    _cardAnim = CurvedAnimation(
      parent: _cardAnimController,
      curve: Curves.easeOutCubic,
    );
    _pulseAnim = Tween<double>(begin: 0.95, end: 1.05).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _loadLastSearched();
  }

  @override
  void dispose() {
    _cardAnimController.dispose();
    _pulseController.dispose();
    _controller.dispose();
    super.dispose();
  }

  // ─── SharedPreferences ────────────────────────────────────────────────────

  Future<void> _loadLastSearched() async {
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getString(_prefKey);
    if (last != null && last.isNotEmpty) {
      setState(() => _lastSearched = last);
    }
  }

  Future<void> _saveLastSearched(String city) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, city);
    setState(() => _lastSearched = city);
  }

  // ─── GPS Location ─────────────────────────────────────────────────────────

  Future<void> _fetchByLocation() async {
    setState(() {
      _isLocating = true;
      _error = null;
      _weatherData = null;
    });
    _cardAnimController.reset();

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        setState(() {
          _error = "Location services are disabled.";
          _isLocating = false;
        });
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          setState(() {
            _error = "Location permission denied.";
            _isLocating = false;
          });
          return;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        setState(() {
          _error = "Location permission permanently denied.\nEnable it in app settings.";
          _isLocating = false;
        });
        return;
      }

      final Position pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      await _fetchWeatherByQuery("${pos.latitude},${pos.longitude}");
    } catch (e) {
      setState(() {
        _error = "Could not get location.";
        _isLocating = false;
      });
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  // ─── Weather API ──────────────────────────────────────────────────────────

  Future<void> _fetchWeather() async {
    final place = _controller.text.trim();
    if (place.isEmpty) return;
    await _fetchWeatherByQuery(place);
  }

  Future<void> _fetchWeatherByQuery(String query) async {
    setState(() {
      _isLoading = true;
      _error = null;
      _weatherData = null;
    });
    _cardAnimController.reset();

    try {
      final response = await Dio().get(
        "http://api.weatherapi.com/v1/current.json",
        queryParameters: {"key": _apiKey, "q": query},
      );

      if (response.statusCode == 200) {
        final data = WeatherData.fromJson(response.data);
        await _saveLastSearched(data.city);
        _controller.text = data.city;
        setState(() {
          _weatherData = data;
          _isLoading = false;
        });
        _cardAnimController.forward();
      }
    } catch (e) {
      setState(() {
        _error = "Location not found. Try again.";
        _isLoading = false;
      });
    }
  }

  // ─── Gradient ─────────────────────────────────────────────────────────────

  List<Color> get _gradientColors {
    if (_weatherData == null) {
      return [const Color(0xFF1a1a2e), const Color(0xFF16213e), const Color(0xFF0f3460)];
    }
    final cond = _weatherData!.condition.toLowerCase();
    if (cond.contains('sunny') || cond.contains('clear')) {
      return _weatherData!.isDay
          ? [const Color(0xFF2980B9), const Color(0xFF6DD5FA), const Color(0xFFFFD89B)]
          : [const Color(0xFF0F0C29), const Color(0xFF302B63), const Color(0xFF24243E)];
    } else if (cond.contains('rain') || cond.contains('drizzle')) {
      return [const Color(0xFF373B44), const Color(0xFF4286f4), const Color(0xFF373B44)];
    } else if (cond.contains('snow') || cond.contains('blizzard')) {
      return [const Color(0xFFe0eafc), const Color(0xFFcfdef3), const Color(0xFFa8edea)];
    } else if (cond.contains('cloud') || cond.contains('overcast')) {
      return [const Color(0xFF606c88), const Color(0xFF3f4c6b), const Color(0xFF2c3e50)];
    } else if (cond.contains('thunder') || cond.contains('storm')) {
      return [const Color(0xFF232526), const Color(0xFF414345), const Color(0xFF1c1c2e)];
    } else if (cond.contains('fog') || cond.contains('mist') || cond.contains('haze')) {
      return [const Color(0xFF757F9A), const Color(0xFFD7DDE8), const Color(0xFF757F9A)];
    }
    return [const Color(0xFF1a1a2e), const Color(0xFF16213e), const Color(0xFF0f3460)];
  }

  // ─── BUILD ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 800),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: _gradientColors,
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              _buildHeader(),
              _buildSearchBar(),
              if (_lastSearched != null && _weatherData == null && !_isLoading && !_isLocating)
                _buildLastSearchedChip(),
              Expanded(child: _buildBody()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.15),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withOpacity(0.2)),
            ),
            child: const Icon(Icons.wb_sunny_rounded, color: Colors.white, size: 22),
          ),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "WeatherLens",
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
              Text(
                "Real-time forecasts",
                style: TextStyle(
                  color: Colors.white.withOpacity(0.6),
                  fontSize: 12,
                  letterSpacing: 0.3,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
      child: Column(
        children: [
          // Search row
          Container(
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.15),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withOpacity(0.25)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.2),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                )
              ],
            ),
            child: Row(
              children: [
                const SizedBox(width: 16),
                Icon(Icons.search_rounded,
                    color: Colors.white.withOpacity(0.7), size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w500),
                    decoration: InputDecoration(
                      hintText: "Search city or region...",
                      hintStyle: TextStyle(
                          color: Colors.white.withOpacity(0.4), fontSize: 15),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 18),
                    ),
                    onSubmitted: (_) => _fetchWeather(),
                  ),
                ),
                GestureDetector(
                  onTap: _fetchWeather,
                  child: Container(
                    margin: const EdgeInsets.all(6),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.25),
                      borderRadius: BorderRadius.circular(14),
                      border:
                      Border.all(color: Colors.white.withOpacity(0.3)),
                    ),
                    child: const Text(
                      "Go",
                      style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 14),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // Use My Location button
          GestureDetector(
            onTap: _isLocating ? null : _fetchByLocation,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 13),
              decoration: BoxDecoration(
                color: _isLocating
                    ? Colors.white.withOpacity(0.06)
                    : Colors.white.withOpacity(0.13),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _isLocating
                      ? Colors.white.withOpacity(0.12)
                      : Colors.white.withOpacity(0.28),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _isLocating
                      ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white.withOpacity(0.6),
                    ),
                  )
                      : Icon(Icons.my_location_rounded,
                      color: Colors.white.withOpacity(0.85), size: 18),
                  const SizedBox(width: 10),
                  Text(
                    _isLocating ? "Getting location..." : "Use My Location",
                    style: TextStyle(
                      color: Colors.white
                          .withOpacity(_isLocating ? 0.45 : 0.85),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Last searched chip — tappable to reload that city
  Widget _buildLastSearchedChip() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: GestureDetector(
        onTap: () {
          _controller.text = _lastSearched!;
          _fetchWeather();
        },
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.07),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withOpacity(0.14)),
          ),
          child: Row(
            children: [
              Icon(Icons.history_rounded,
                  color: Colors.white.withOpacity(0.45), size: 30),
              const SizedBox(width: 10),
              Text(
                "Last searched: ",
                style: TextStyle(
                    color: Colors.white.withOpacity(0.4), fontSize: 13),
              ),
              Text(
                _lastSearched!,
                style: TextStyle(
                  color: Colors.white.withOpacity(0.85),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Icon(Icons.arrow_forward_ios_rounded,
                  color: Colors.white.withOpacity(0.3), size: 13),
            ],
          ),
        ),
      ),
    );
  }

  // ─── Body States ──────────────────────────────────────────────────────────

  Widget _buildBody() {
    if (_isLoading || _isLocating) return _buildLoading();
    if (_error != null) return _buildError();
    if (_weatherData == null) return _buildPlaceholder();
    return _buildWeatherContent();
  }

  Widget _buildLoading() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ScaleTransition(
            scale: _pulseAnim,
            child: Container(
              width: 70,
              height: 70,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.15),
                shape: BoxShape.circle,
                border:
                Border.all(color: Colors.white.withOpacity(0.3)),
              ),
              child: const Center(
                child: SizedBox(
                  width: 32,
                  height: 32,
                  child: CircularProgressIndicator(
                      color: Colors.white, strokeWidth: 2.5),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            _isLocating
                ? "Getting your location..."
                : "Fetching weather...",
            style: TextStyle(
                color: Colors.white.withOpacity(0.7),
                fontSize: 15,
                fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 70,
              height: 70,
              decoration: BoxDecoration(
                color: Colors.red.withOpacity(0.2),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.red.withOpacity(0.4)),
              ),
              child: const Icon(Icons.location_off_rounded,
                  color: Colors.redAccent, size: 32),
            ),
            const SizedBox(height: 16),
            Text(
              _error!,
              style: const TextStyle(color: Colors.white70, fontSize: 15),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 18),
            GestureDetector(
              onTap: () => setState(() => _error = null),
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 24, vertical: 11),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: Colors.white.withOpacity(0.25)),
                ),
                child: const Text(
                  "Try Again",
                  style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlaceholder() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ScaleTransition(
            scale: _pulseAnim,
            child: Container(
              width: 90,
              height: 90,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.1),
                shape: BoxShape.circle,
                border: Border.all(
                    color: Colors.white.withOpacity(0.2), width: 1.5),
              ),
              child: Icon(Icons.cloud_outlined,
                  color: Colors.white.withOpacity(0.6), size: 42),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            "Search for a location",
            style: TextStyle(
                color: Colors.white.withOpacity(0.8),
                fontSize: 18,
                fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(
            "Or tap 'Use My Location'",
            style: TextStyle(
                color: Colors.white.withOpacity(0.4), fontSize: 14),
          ),
        ],
      ),
    );
  }

  // ─── Weather Content ──────────────────────────────────────────────────────

  Widget _buildWeatherContent() {
    final w = _weatherData!;
    return FadeTransition(
      opacity: _cardAnim,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.1),
          end: Offset.zero,
        ).animate(_cardAnim),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildMainCard(w),
              const SizedBox(height: 14),
              _buildStatsGrid(w),
              const SizedBox(height: 14),
              _buildUVCard(w),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMainCard(WeatherData w) {
    return Container(
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.12),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Colors.white.withOpacity(0.2)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.2),
            blurRadius: 30,
            offset: const Offset(0, 12),
          )
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(Icons.location_pin,
                  color: Colors.white.withOpacity(0.7), size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  "${w.city}, ${w.country}",
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.8),
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              _dayNightBadge(w),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RichText(
                    text: TextSpan(children: [
                      TextSpan(
                        text: w.temp.toStringAsFixed(0),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 80,
                          fontWeight: FontWeight.w800,
                          height: 0.9,
                          letterSpacing: -4,
                        ),
                      ),
                      const TextSpan(
                        text: "°C",
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 32,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    w.condition,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.75),
                      fontSize: 17,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              Image.network(
                w.conditionIcon.replaceAll('64x64', '128x128'),
                width: 90,
                height: 90,
                errorBuilder: (_, __, ___) => Icon(
                  Icons.cloud,
                  color: Colors.white.withOpacity(0.5),
                  size: 80,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Divider(color: Colors.white.withOpacity(0.15)),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _miniStat(Icons.water_drop_outlined,
                  "${w.humidity}%", "Humidity"),
              _vertDivider(),
              _miniStat(
                  Icons.air, "${w.wind.toStringAsFixed(0)} km/h", "Wind"),
              _vertDivider(),
              _miniStat(Icons.compress,
                  "${w.pressure.toStringAsFixed(0)} mb", "Pressure"),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dayNightBadge(WeatherData w) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: w.isDay
            ? Colors.orangeAccent.withOpacity(0.25)
            : Colors.indigoAccent.withOpacity(0.25),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: w.isDay
              ? Colors.orangeAccent.withOpacity(0.4)
              : Colors.indigoAccent.withOpacity(0.4),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            w.isDay
                ? Icons.wb_sunny_rounded
                : Icons.nightlight_round,
            color: w.isDay ? Colors.orangeAccent : Colors.indigo[200],
            size: 12,
          ),
          const SizedBox(width: 4),
          Text(
            w.isDay ? "Day" : "Night",
            style: TextStyle(
              color:
              w.isDay ? Colors.orangeAccent : Colors.indigo[200],
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _vertDivider() => Container(
      height: 36, width: 1, color: Colors.white.withOpacity(0.15));

  Widget _miniStat(IconData icon, String value, String label) {
    return Column(
      children: [
        Icon(icon, color: Colors.white.withOpacity(0.7), size: 18),
        const SizedBox(height: 6),
        Text(value,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w700)),
        Text(label,
            style: TextStyle(
                color: Colors.white.withOpacity(0.5), fontSize: 11)),
      ],
    );
  }

  Widget _buildStatsGrid(WeatherData w) {
    return Row(
      children: [
        Expanded(
          child: _statCard(Icons.thermostat, "Feels Like",
              "${w.feelsLike.toStringAsFixed(1)}°C", Colors.deepOrangeAccent),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _statCard(Icons.wb_sunny_outlined, "UV Index",
              _uvLabel(w.uv), _uvColor(w.uv)),
        ),
      ],
    );
  }

  Widget _statCard(
      IconData icon, String label, String value, Color accent) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.1),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withOpacity(0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: accent.withOpacity(0.2),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: accent, size: 18),
          ),
          const SizedBox(height: 14),
          Text(value,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(label,
              style: TextStyle(
                  color: Colors.white.withOpacity(0.5),
                  fontSize: 12,
                  fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  Widget _buildUVCard(WeatherData w) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.1),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withOpacity(0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.wb_sunny_outlined,
                  color: Colors.white.withOpacity(0.6), size: 16),
              const SizedBox(width: 8),
              Text(
                "UV Index",
                style: TextStyle(
                    color: Colors.white.withOpacity(0.6),
                    fontSize: 13,
                    fontWeight: FontWeight.w500),
              ),
              const Spacer(),
              Text(
                "${w.uv.toStringAsFixed(1)} — ${_uvLabel(w.uv)}",
                style: TextStyle(
                    color: _uvColor(w.uv),
                    fontSize: 13,
                    fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: (w.uv / 11).clamp(0, 1),
              minHeight: 8,
              backgroundColor: Colors.white.withOpacity(0.1),
              valueColor:
              AlwaysStoppedAnimation<Color>(_uvColor(w.uv)),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text("Low",
                  style: TextStyle(
                      color: Colors.white.withOpacity(0.35),
                      fontSize: 11)),
              Text("Moderate",
                  style: TextStyle(
                      color: Colors.white.withOpacity(0.35),
                      fontSize: 11)),
              Text("Extreme",
                  style: TextStyle(
                      color: Colors.white.withOpacity(0.35),
                      fontSize: 11)),
            ],
          ),
        ],
      ),
    );
  }

  String _uvLabel(double uv) {
    if (uv <= 2) return "Low";
    if (uv <= 5) return "Moderate";
    if (uv <= 7) return "High";
    if (uv <= 10) return "Very High";
    return "Extreme";
  }

  Color _uvColor(double uv) {
    if (uv <= 2) return Colors.greenAccent;
    if (uv <= 5) return Colors.yellowAccent;
    if (uv <= 7) return Colors.orangeAccent;
    if (uv <= 10) return Colors.redAccent;
    return Colors.purpleAccent;
  }
}