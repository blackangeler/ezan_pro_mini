import 'dart:async';
import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ezan Pro Mini',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
      ),
      home: const PrayerHomePage(),
    );
  }
}

// --- MODEL ---

class PrayerTimes {
  final String city;
  final String dateReadable;
  final Map<String, String> times; // Fajr, Dhuhr, Asr...

  PrayerTimes({
    required this.city,
    required this.dateReadable,
    required this.times,
  });
}

// --- API ---

Future<PrayerTimes> fetchPrayerTimes(String city) async {
  // Türkiye için method=13 (Diyanet’e yakın)
  final uri = Uri.parse(
    'https://api.aladhan.com/v1/timingsByCity?city=$city&country=Turkey&method=13',
  );

  final res = await http.get(uri);
  if (res.statusCode != 200) {
    throw Exception('API error: ${res.statusCode}');
  }

  final json = jsonDecode(res.body) as Map<String, dynamic>;
  final data = json['data'] as Map<String, dynamic>;
  final timings = (data['timings'] as Map<String, dynamic>).map(
        (key, value) => MapEntry(key.toString(), value.toString()),
  );
  final date = data['date'] as Map<String, dynamic>;

  return PrayerTimes(
    city: city,
    dateReadable: date['readable'] as String,
    times: {
      'Fajr': timings['Fajr'] ?? '',
      'Sunrise': timings['Sunrise'] ?? '',
      'Dhuhr': timings['Dhuhr'] ?? '',
      'Asr': timings['Asr'] ?? '',
      'Maghrib': timings['Maghrib'] ?? '',
      'Isha': timings['Isha'] ?? '',
    },
  );
}

// --- UI ---

class PrayerHomePage extends StatefulWidget {
  const PrayerHomePage({super.key});

  @override
  State<PrayerHomePage> createState() => _PrayerHomePageState();
}

class _PrayerHomePageState extends State<PrayerHomePage> {
  final _cities = const ['Istanbul', 'Ankara', 'Izmir', 'Bursa', 'Antalya'];
  late String _selectedCity;
  late Future<PrayerTimes> _futureTimes;
  final AudioPlayer _player = AudioPlayer();

  @override
  void initState() {
    super.initState();
    _selectedCity = _cities.first;
    _futureTimes = fetchPrayerTimes(_selectedCity);
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  void _reloadForCity(String city) {
    setState(() {
      _selectedCity = city;
      _futureTimes = fetchPrayerTimes(_selectedCity);
    });
  }

  /// String "18:45" -> bugün için DateTime
  DateTime _parseToday(String hhmm) {
    final now = DateTime.now();
    final parts = hhmm.split(':');
    final h = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 0;
    return DateTime(now.year, now.month, now.day, h, m);
  }

  /// Sıradaki vakti bul (şu andan sonra olan en küçük saat)
  MapEntry<String, String>? _findNextPrayer(Map<String, String> times) {
    final now = DateTime.now();
    final entries = times.entries.toList();

    entries.sort((a, b) {
      final ta = _parseToday(a.value);
      final tb = _parseToday(b.value);
      return ta.compareTo(tb);
    });

    for (final e in entries) {
      if (_parseToday(e.value).isAfter(now)) {
        return e;
      }
    }
    // Hepsi geçtiyse null
    return null;
  }

  Duration _timeLeft(String hhmm) {
    final now = DateTime.now();
    final t = _parseToday(hhmm);
    return t.difference(now);
  }

  Future<void> _playAzan() async {
    try {
      await _player.stop();
      await _player.play(AssetSource('azan.mp3'));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not play azan: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ezan Pro Mini'),
        centerTitle: true,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _playAzan,
        icon: const Icon(Icons.volume_up),
        label: const Text('Play Azan (demo)'),
      ),
      body: FutureBuilder<PrayerTimes>(
        future: _futureTimes,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          } else if (snapshot.hasError) {
            return Center(
              child: Text(
                'Error loading times:\n${snapshot.error}',
                textAlign: TextAlign.center,
              ),
            );
          } else if (!snapshot.hasData) {
            return const Center(child: Text('No data'));
          }

          final times = snapshot.data!;
          final nextPrayer = _findNextPrayer(times.times);

          return Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // city + dropdown + date
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          times.city,
                          style: Theme.of(context)
                              .textTheme
                              .headlineMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(times.dateReadable),
                      ],
                    ),
                    DropdownButton<String>(
                      value: _selectedCity,
                      items: _cities
                          .map(
                            (c) => DropdownMenuItem(
                          value: c,
                          child: Text(c),
                        ),
                      )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) _reloadForCity(value);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 24),

                // Next prayer card
                if (nextPrayer != null)
                  Builder(builder: (context) {
                    final left = _timeLeft(nextPrayer.value);
                    final hours = left.inHours;
                    final mins = left.inMinutes.remainder(60);

                    return Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(width: 1),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Next Prayer',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${nextPrayer.key} - ${nextPrayer.value}',
                            style: const TextStyle(fontSize: 20),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Time left: ${hours.abs()}h ${mins.abs()}m',
                            style: const TextStyle(fontSize: 14),
                          ),
                        ],
                      ),
                    );
                  })
                else
                  const Text('All prayers passed for today.'),
                const SizedBox(height: 24),

                // list
                Expanded(
                  child: ListView(
                    children: times.times.entries.map((e) {
                      final isNext = nextPrayer != null &&
                          e.key == nextPrayer.key &&
                          e.value == nextPrayer.value;
                      return Card(
                        color: isNext
                            ? Colors.green.withOpacity(0.1)
                            : null,
                        child: ListTile(
                          title: Text(e.key),
                          trailing: Text(
                            e.value,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          onTap: () {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  '${e.key} selected – ${e.value}',
                                ),
                                duration: const Duration(seconds: 2),
                              ),
                            );
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
