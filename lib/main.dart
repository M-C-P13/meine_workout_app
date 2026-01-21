import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();

  const AndroidInitializationSettings initializationSettingsAndroid =
      AndroidInitializationSettings('@mipmap/ic_launcher');
  const DarwinInitializationSettings initializationSettingsDarwin =
      DarwinInitializationSettings();
  const InitializationSettings initializationSettings = InitializationSettings(
    android: initializationSettingsAndroid,
    iOS: initializationSettingsDarwin,
  );

  await flutterLocalNotificationsPlugin.initialize(initializationSettings);
  runApp(const WorkoutApp());
}

class WorkoutApp extends StatelessWidget {
  const WorkoutApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Mein Training',
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF121212),
        cardColor: const Color(0xFF1E1E1E),
        appBarTheme:
            const AppBarTheme(backgroundColor: Color(0xFF1E1E1E), elevation: 0),
        colorScheme: const ColorScheme.dark(
            primary: Colors.blueAccent, secondary: Colors.greenAccent),
      ),
      home: const HomeScreen(),
    );
  }
}

// ==========================================
// HAUPTBILDSCHIRM (Startseite)
// ==========================================

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  _HomeScreenState createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Map<String, dynamic>> plans = [];
  List<Map<String, dynamic>> bodyWeightHistory = [];
  TextEditingController weightController = TextEditingController();

  bool _notificationsEnabled = false;
  TimeOfDay _notificationTime = const TimeOfDay(hour: 05, minute: 30);

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    final String? dataString = prefs.getString('workout_data');
    if (dataString != null)
      setState(() {
        plans = List<Map<String, dynamic>>.from(json.decode(dataString));
      });

    final String? weightString = prefs.getString('body_weight_data');
    if (weightString != null)
      setState(() {
        bodyWeightHistory =
            List<Map<String, dynamic>>.from(json.decode(weightString));
      });

    setState(() {
      _notificationsEnabled = prefs.getBool('notify_enabled') ?? false;
      _notificationTime = TimeOfDay(
          hour: prefs.getInt('notify_hour') ?? 5,
          minute: prefs.getInt('notify_minute') ?? 30);
    });
  }

  Future<void> _saveData() async {
    final prefs = await SharedPreferences.getInstance();
    prefs.setString('workout_data', json.encode(plans));
    prefs.setString('body_weight_data', json.encode(bodyWeightHistory));
  }

  void _showWeightGraph() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) {
        return Container(
          padding: const EdgeInsets.all(20),
          height: 350,
          child: Column(
            children: [
              const Text("Gewichtsverlauf",
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.blueAccent)),
              const SizedBox(height: 20),
              Expanded(
                child: bodyWeightHistory.length < 2
                    ? const Center(
                        child: Text(
                            "Trage an mindestens zwei Tagen dein Gewicht ein.",
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey)))
                    : MyLineChart(
                        data: bodyWeightHistory, color: Colors.blueAccent),
              ),
            ],
          ),
        );
      },
    );
  }

  String _getTodayWeightDisplay() {
    final String today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    try {
      final entry = bodyWeightHistory.firstWhere((e) => e['date'] == today);
      return "${entry['weight']} kg";
    } catch (e) {
      return "-- kg";
    }
  }

  // --- BENACHRICHTIGUNGEN ---
  void _showNotificationDialog() {
    bool tempEnabled = _notificationsEnabled;
    TimeOfDay tempTime = _notificationTime;
    showDialog(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (context, setStateDialog) => AlertDialog(
                  title: const Text("Erinnerung"),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    SwitchListTile(
                        title: const Text("Aktiv"),
                        value: tempEnabled,
                        activeColor: Colors.greenAccent,
                        onChanged: (val) =>
                            setStateDialog(() => tempEnabled = val)),
                    if (tempEnabled)
                      ListTile(
                          title: const Text("Uhrzeit"),
                          trailing: Text(tempTime.format(context),
                              style: const TextStyle(
                                  color: Colors.blueAccent,
                                  fontWeight: FontWeight.bold)),
                          onTap: () async {
                            final TimeOfDay? picked = await showTimePicker(
                                context: context, initialTime: tempTime);
                            if (picked != null)
                              setStateDialog(() => tempTime = picked);
                          }),
                  ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text("Abbrechen")),
                    ElevatedButton(
                        onPressed: () {
                          _saveNotificationSettings(tempEnabled, tempTime);
                          Navigator.pop(context);
                        },
                        child: const Text("Speichern"))
                  ],
                )));
  }

  Future<void> _saveNotificationSettings(bool enabled, TimeOfDay time) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _notificationsEnabled = enabled;
      _notificationTime = time;
    });
    await prefs.setBool('notify_enabled', enabled);
    await prefs.setInt('notify_hour', time.hour);
    await prefs.setInt('notify_minute', time.minute);
    await flutterLocalNotificationsPlugin.cancelAll();
    if (enabled) {
      _scheduleDailyNotification();
    }
  }

  Future<void> _scheduleDailyNotification() async {
    final now = tz.TZDateTime.now(tz.local);
    var sched = tz.TZDateTime(tz.local, now.year, now.month, now.day,
        _notificationTime.hour, _notificationTime.minute);
    if (sched.isBefore(now)) sched = sched.add(const Duration(days: 1));
    await flutterLocalNotificationsPlugin.zonedSchedule(
        0,
        'Wiegezeit! ⚖️',
        'Vergiss nicht dein Gewicht einzutragen.',
        sched,
        const NotificationDetails(
            android: AndroidNotificationDetails('weight_id', 'Erinnerung',
                importance: Importance.max, priority: Priority.high)),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.time);
  }

  // --- BACKUP (CSV) ---
  Future<void> _exportCSV() async {
    String csv = "Typ;Datum;Plan;Uebung;Wert(kg)\n";
    for (var p in plans) {
      for (var ex in (p['exercises'] ?? [])) {
        for (var h in (ex['history'] ?? [])) {
          csv +=
              "Training;${h['date']};${p['name']};${ex['name']};${h['weight']}\n";
        }
      }
    }
    for (var b in bodyWeightHistory)
      csv += "Koerpergewicht;${b['date']};Bodyweight;-;${b['weight']}\n";
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/backup.csv');
    await file.writeAsString(csv);
    await Share.shareXFiles([XFile(file.path)]);
  }

  Future<void> _importCSV() async {
    FilePickerResult? res = await FilePicker.platform
        .pickFiles(type: FileType.custom, allowedExtensions: ['csv']);
    if (res != null) {
      String content = await File(res.files.single.path!).readAsString();
      List<String> lines = content.split('\n');
      int count = 0;
      for (int i = 1; i < lines.length; i++) {
        List<String> p = lines[i].split(';');
        if (p.length < 5) continue;
        double? val = double.tryParse(p[4].replaceAll(',', '.'));
        if (val == null) continue;
        if (p[0] == "Koerpergewicht")
          _mergeWeight(p[1], val);
        else
          _mergeWorkout(p[1], p[2], p[3], val);
        count++;
      }
      _saveData();
      setState(() {});
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("$count Einträge importiert")));
    }
  }

  void _mergeWeight(String d, double w) {
    int idx = bodyWeightHistory.indexWhere((e) => e['date'] == d);
    if (idx != -1)
      bodyWeightHistory[idx]['weight'] = w;
    else
      bodyWeightHistory.add({'date': d, 'weight': w});
    bodyWeightHistory.sort((a, b) => a['date'].compareTo(b['date']));
  }

  void _mergeWorkout(String d, String pN, String eN, double w) {
    var p = plans.firstWhere((pl) => pl['name'] == pN, orElse: () {
      var n = {'name': pN, 'exercises': []};
      plans.add(n);
      return n;
    });
    var ex =
        (p['exercises'] as List).firstWhere((e) => e['name'] == eN, orElse: () {
      var n = {
        'name': eN,
        'sets': '',
        'reps': '',
        'weight': w.toString(),
        'history': []
      };
      p['exercises'].add(n);
      return n;
    });
    List h = ex['history'];
    int hI = h.indexWhere((e) => e['date'] == d);
    if (hI != -1)
      h[hI]['weight'] = w;
    else
      h.add({'date': d, 'weight': w});
    h.sort((a, b) => a['date'].compareTo(b['date']));
    ex['weight'] = h.last['weight'].toString();
  }

  void _addWeight() {
    double? w = double.tryParse(weightController.text.replaceAll(',', '.'));
    if (w != null) {
      _mergeWeight(DateFormat('yyyy-MM-dd').format(DateTime.now()), w);
      weightController.clear();
      _saveData();
      FocusScope.of(context).unfocus();
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Mein Training"), actions: [
        PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'exp') _exportCSV();
              if (v == 'imp') _importCSV();
              if (v == 'not') _showNotificationDialog();
            },
            itemBuilder: (c) => [
                  const PopupMenuItem(
                      value: 'not',
                      child: Row(children: [
                        Icon(Icons.notifications, color: Colors.greenAccent),
                        SizedBox(width: 8),
                        Text("Erinnerung")
                      ])),
                  const PopupMenuItem(
                      value: 'exp',
                      child: Row(children: [
                        Icon(Icons.upload, color: Colors.white),
                        SizedBox(width: 8),
                        Text("Export")
                      ])),
                  const PopupMenuItem(
                      value: 'imp',
                      child: Row(children: [
                        Icon(Icons.download, color: Colors.white),
                        SizedBox(width: 8),
                        Text("Import")
                      ])),
                ]),
      ]),
      body: Stack(
        children: [
          Column(children: [
            Expanded(
                child: plans.isEmpty
                    ? const Center(child: Text("Keine Pläne vorhanden."))
                    : ListView.builder(
                        itemCount: plans.length,
                        itemBuilder: (c, i) => Dismissible(
                            key: ObjectKey(plans[i]),
                            direction: DismissDirection.endToStart,
                            background: Container(
                                color: Colors.redAccent,
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.only(right: 20),
                                child: const Icon(Icons.delete)),
                            confirmDismiss: (d) async => await showDialog(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                        title: const Text("Plan löschen?"),
                                        actions: [
                                          TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(ctx, false),
                                              child: const Text("Nein")),
                                          TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(ctx, true),
                                              child: const Text("Ja",
                                                  style: TextStyle(
                                                      color: Colors.red)))
                                        ])),
                            onDismissed: (d) {
                              setState(() {
                                plans.removeAt(i);
                              });
                              _saveData();
                            },
                            child: Card(
                                margin: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 8),
                                child: ListTile(
                                    title: Text(plans[i]['name'],
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold)),
                                    trailing: const Icon(
                                        Icons.arrow_forward_ios,
                                        size: 14),
                                    onTap: () async {
                                      await Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                              builder: (c) => PlanDetailScreen(
                                                  plan: plans[i],
                                                  onSave: _saveData)));
                                      setState(() {});
                                    }))))),
            Container(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
                decoration: const BoxDecoration(
                    color: Color(0xFF1E1E1E),
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(30)),
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black54,
                          blurRadius: 10,
                          offset: Offset(0, -5))
                    ]),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text("Körpergewicht",
                                  style: TextStyle(
                                      color: Colors.grey, fontSize: 12)),
                              Text(_getTodayWeightDisplay(),
                                  style: const TextStyle(
                                      fontSize: 26,
                                      fontWeight: FontWeight.bold))
                            ]),
                        IconButton(
                            icon: const Icon(Icons.show_chart,
                                color: Colors.blueAccent, size: 30),
                            onPressed: _showWeightGraph),
                      ]),
                  const SizedBox(height: 15),
                  TextField(
                      controller: weightController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                          hintText: "Gewicht eintragen",
                          filled: true,
                          fillColor: const Color(0xFF121212),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(15),
                              borderSide: BorderSide.none),
                          suffixIcon: IconButton(
                              icon: const Icon(Icons.check,
                                  color: Colors.blueAccent),
                              onPressed: _addWeight))),
                ])),
          ]),
          Positioned(
              right: 20,
              bottom: 160,
              child: FloatingActionButton(
                  onPressed: () {
                    var con = TextEditingController();
                    showDialog(
                        context: context,
                        builder: (c) => AlertDialog(
                                title: const Text("Neuer Plan"),
                                content:
                                    TextField(controller: con, autofocus: true),
                                actions: [
                                  TextButton(
                                      onPressed: () => Navigator.pop(c),
                                      child: const Text("Abbrechen")),
                                  ElevatedButton(
                                      onPressed: () {
                                        if (con.text.isNotEmpty) {
                                          setState(() {
                                            plans.add({
                                              'name': con.text,
                                              'exercises': []
                                            });
                                          });
                                          _saveData();
                                          Navigator.pop(c);
                                        }
                                      },
                                      child: const Text("Ok"))
                                ]));
                  },
                  backgroundColor: Colors.blueAccent,
                  child: const Icon(Icons.add, color: Colors.white, size: 30))),
        ],
      ),
    );
  }
}

// ==========================================
// ÜBUNGS ANSICHT
// ==========================================

class PlanDetailScreen extends StatefulWidget {
  final Map<String, dynamic> plan;
  final Function onSave;
  const PlanDetailScreen({super.key, required this.plan, required this.onSave});
  @override
  _PlanDetailScreenState createState() => _PlanDetailScreenState();
}

class _PlanDetailScreenState extends State<PlanDetailScreen> {
  late List exercises;
  @override
  void initState() {
    super.initState();
    exercises = widget.plan['exercises'];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.plan['name'])),
      body: Column(children: [
        Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: const [
              Expanded(
                  flex: 3,
                  child: Text("Übung",
                      style: TextStyle(fontSize: 12, color: Colors.grey))),
              Expanded(
                  child: Center(
                      child: Text("Sätze",
                          style: TextStyle(fontSize: 12, color: Colors.grey)))),
              Expanded(
                  child: Center(
                      child: Text("Wdh.",
                          style: TextStyle(fontSize: 12, color: Colors.grey)))),
              Expanded(
                  child: Center(
                      child: Text("kg",
                          style: TextStyle(fontSize: 12, color: Colors.grey)))),
              SizedBox(width: 48)
            ])),
        Expanded(
            child: ListView.builder(
                itemCount: exercises.length,
                itemBuilder: (c, i) => Dismissible(
                    key: ObjectKey(exercises[i]),
                    direction: DismissDirection.endToStart,
                    background: Container(
                        color: Colors.redAccent,
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 20),
                        child: const Icon(Icons.delete)),
                    // --- DER BESTÄTIGUNGS-DIALOG FÜR DIE ÜBUNG ---
                    confirmDismiss: (d) async => await showDialog(
                        context: context,
                        builder: (ctx) => AlertDialog(
                                title: const Text("Übung löschen?"),
                                actions: [
                                  TextButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, false),
                                      child: const Text("Nein")),
                                  TextButton(
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: const Text("Ja",
                                          style: TextStyle(color: Colors.red)))
                                ])),
                    onDismissed: (d) {
                      setState(() {
                        exercises.removeAt(i);
                      });
                      widget.onSave();
                    },
                    child: Card(
                        margin: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        child: Padding(
                            padding: const EdgeInsets.all(4.0),
                            child: Row(children: [
                              Expanded(
                                  flex: 3,
                                  child: TextFormField(
                                      initialValue: exercises[i]['name'],
                                      decoration: const InputDecoration(
                                          hintText: "Name",
                                          border: InputBorder.none,
                                          contentPadding:
                                              EdgeInsets.only(left: 8)),
                                      onChanged: (v) {
                                        exercises[i]['name'] = v;
                                        widget.onSave();
                                      })),
                              Expanded(
                                  child: TextFormField(
                                      initialValue: exercises[i]['sets'],
                                      textAlign: TextAlign.center,
                                      decoration: const InputDecoration(
                                          hintText: "0",
                                          border: InputBorder.none),
                                      onChanged: (v) {
                                        exercises[i]['sets'] = v;
                                        widget.onSave();
                                      })),
                              Expanded(
                                  child: TextFormField(
                                      initialValue: exercises[i]['reps'],
                                      textAlign: TextAlign.center,
                                      decoration: const InputDecoration(
                                          hintText: "0",
                                          border: InputBorder.none),
                                      onChanged: (v) {
                                        exercises[i]['reps'] = v;
                                        widget.onSave();
                                      })),
                              Expanded(
                                  child: TextFormField(
                                      initialValue: exercises[i]['weight'],
                                      textAlign: TextAlign.center,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                          hintText: "kg",
                                          border: InputBorder.none),
                                      onChanged: (v) {
                                        exercises[i]['weight'] = v;
                                        widget.onSave();
                                      })),
                              IconButton(
                                  icon: const Icon(Icons.show_chart,
                                      color: Colors.greenAccent),
                                  onPressed: () {
                                    showModalBottomSheet(
                                        context: context,
                                        backgroundColor:
                                            const Color(0xFF1E1E1E),
                                        builder: (c) => Container(
                                            padding: const EdgeInsets.all(20),
                                            child: Column(children: [
                                              Text(exercises[i]['name'],
                                                  style: const TextStyle(
                                                      fontSize: 18,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color:
                                                          Colors.greenAccent)),
                                              const SizedBox(height: 20),
                                              Expanded(
                                                  child: (exercises[i][
                                                                      'history'] ??
                                                                  [])
                                                              .length <
                                                          2
                                                      ? const Center(
                                                          child: Text(
                                                              "Zu wenig Daten."))
                                                      : MyLineChart(
                                                          data: List<
                                                                  Map<String,
                                                                      dynamic>>.from(
                                                              exercises[i]
                                                                  ['history']),
                                                          color: Colors
                                                              .greenAccent))
                                            ])));
                                  }),
                            ])))))),
        Container(
            padding: const EdgeInsets.all(20),
            width: double.infinity,
            child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.greenAccent,
                    padding: const EdgeInsets.all(15)),
                onPressed: () {
                  String d = DateFormat('yyyy-MM-dd').format(DateTime.now());
                  for (var ex in exercises) {
                    double? w = double.tryParse(
                        ex['weight'].toString().replaceAll(',', '.'));
                    if (w != null) {
                      List h = ex['history'] ?? [];
                      int idx = h.indexWhere((e) => e['date'] == d);
                      if (idx != -1)
                        h[idx]['weight'] = w;
                      else
                        h.add({'date': d, 'weight': w});
                      ex['history'] = h;
                    }
                  }
                  widget.onSave();
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text("Training gespeichert!")));
                },
                child: const Text("Training beenden",
                    style: TextStyle(
                        color: Colors.black, fontWeight: FontWeight.bold)))),
      ]),
      floatingActionButton: Padding(
          padding: const EdgeInsets.only(bottom: 80),
          child: FloatingActionButton(
              mini: true,
              onPressed: () {
                setState(() {
                  exercises.add({
                    'name': '',
                    'sets': '',
                    'reps': '',
                    'weight': '',
                    'history': []
                  });
                });
                widget.onSave();
              },
              child: const Icon(Icons.add))),
    );
  }
}

class MyLineChart extends StatelessWidget {
  final List<Map<String, dynamic>> data;
  final Color color;
  const MyLineChart({super.key, required this.data, required this.color});
  @override
  Widget build(BuildContext context) {
    List<FlSpot> spots = List.generate(data.length,
        (i) => FlSpot(i.toDouble(), (data[i]['weight'] as num).toDouble()));
    double minY = spots.map((e) => e.y).reduce((a, b) => a < b ? a : b) - 5;
    double maxY = spots.map((e) => e.y).reduce((a, b) => a > b ? a : b) + 5;
    return LineChart(LineChartData(
      gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (v) => FlLine(color: Colors.white10)),
      titlesData: FlTitlesData(
        leftTitles: AxisTitles(
            sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 40,
                getTitlesWidget: (v, m) => Text(v.toInt().toString(),
                    style: const TextStyle(fontSize: 10)))),
        bottomTitles: AxisTitles(
            sideTitles: SideTitles(
                showTitles: true,
                getTitlesWidget: (v, m) {
                  int i = v.toInt();
                  if (i >= 0 && i < data.length) {
                    var d = DateTime.parse(data[i]['date']);
                    return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text("${d.day}.${d.month}.",
                            style: const TextStyle(fontSize: 10)));
                  }
                  return const Text("");
                })),
        rightTitles: const AxisTitles(),
        topTitles: const AxisTitles(),
      ),
      borderData: FlBorderData(show: false),
      minY: minY.clamp(0, double.infinity),
      maxY: maxY,
      lineBarsData: [
        LineChartBarData(
            spots: spots,
            isCurved: true,
            color: color,
            barWidth: 3,
            dotData: const FlDotData(show: true),
            belowBarData:
                BarAreaData(show: true, color: color.withOpacity(0.1)))
      ],
    ));
  }
}
