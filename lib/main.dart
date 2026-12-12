import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'agua_logic.dart';

void main() => runApp(const AlertaAguaApp());

class AlertaAguaApp extends StatelessWidget {
  const AlertaAguaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Alerta Água',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF2196F3),
        scaffoldBackgroundColor: const Color(0xFF0B1D2E),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final notifications = FlutterLocalNotificationsPlugin();

  int goalMl = 2000;
  Map<String, int> history = {};
  bool remindersOn = true;
  int intervalMinutes = 60;
  int startHour = 7;
  int endHour = 22;
  int lastAddedMl = 0;

  int get todayMl => history[dayKey(DateTime.now())] ?? 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      goalMl = prefs.getInt('goal_ml') ?? 2000;
      remindersOn = prefs.getBool('reminders_on') ?? true;
      intervalMinutes = prefs.getInt('interval_minutes') ?? 60;
      startHour = prefs.getInt('start_hour') ?? 7;
      endHour = prefs.getInt('end_hour') ?? 22;
      final raw = prefs.getString('history_json');
      if (raw != null) {
        history = (jsonDecode(raw) as Map<String, dynamic>)
            .map((k, v) => MapEntry(k, (v as num).toInt()));
      }
    });
    await initNotifications();
    await reschedule();
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('goal_ml', goalMl);
    await prefs.setBool('reminders_on', remindersOn);
    await prefs.setInt('interval_minutes', intervalMinutes);
    await prefs.setInt('start_hour', startHour);
    await prefs.setInt('end_hour', endHour);
    await prefs.setString('history_json', jsonEncode(history));
  }

  Future<void> initNotifications() async {
    tz_data.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('America/Fortaleza'));
    await notifications.initialize(const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    ));
    await notifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  }

  Future<void> reschedule() async {
    await notifications.cancelAll();
    if (!remindersOn) return;
    final times =
        upcomingReminders(DateTime.now(), startHour, endHour, intervalMinutes);
    for (var i = 0; i < times.length; i++) {
      await notifications.zonedSchedule(
        1000 + i,
        'Hora de beber água',
        'Faltam ${remainingMl(todayMl, goalMl)} ml para a meta de hoje.',
        tz.TZDateTime.from(times[i], tz.local),
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'lembretes_agua',
            'Lembretes de água',
            channelDescription: 'Avisos para beber água ao longo do dia',
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    }
  }

  void addWater(int ml) {
    setState(() {
      final key = dayKey(DateTime.now());
      history[key] = (history[key] ?? 0) + ml;
      lastAddedMl = ml;
    });
    save();
    reschedule();
    if (todayMl >= goalMl && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Meta do dia batida. Parabéns!')));
    }
  }

  void undoLast() {
    if (lastAddedMl == 0) return;
    setState(() {
      final key = dayKey(DateTime.now());
      final value = (history[key] ?? 0) - lastAddedMl;
      history[key] = value < 0 ? 0 : value;
      lastAddedMl = 0;
    });
    save();
    reschedule();
  }

  Widget sectionTitle(String text, IconData icon) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Row(children: [
          Icon(icon, color: const Color(0xFF42CFFF)),
          const SizedBox(width: 8),
          Text(text,
              style:
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        ]),
      );

  Widget panel({required Widget child}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF12293F),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFF1E4A6B)),
        ),
        child: child,
      );

  @override
  Widget build(BuildContext context) {
    final progress = progressOf(todayMl, goalMl);
    final lastDays = [
      for (var i = 6; i >= 0; i--)
        DateTime.now().subtract(Duration(days: i)),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Alerta Água'),
        backgroundColor: Colors.transparent,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          panel(
            child: Column(children: [
              SizedBox(
                width: 190,
                height: 190,
                child: Stack(alignment: Alignment.center, children: [
                  SizedBox(
                    width: 190,
                    height: 190,
                    child: CircularProgressIndicator(
                      value: progress,
                      strokeWidth: 16,
                      backgroundColor: Colors.white12,
                      color: const Color(0xFF42CFFF),
                    ),
                  ),
                  Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.water_drop,
                        size: 40, color: Color(0xFF42CFFF)),
                    Text('$todayMl ml',
                        style: const TextStyle(
                            fontSize: 30, fontWeight: FontWeight.bold)),
                    Text('de $goalMl ml',
                        style: const TextStyle(color: Colors.white60)),
                  ]),
                ]),
              ),
              const SizedBox(height: 12),
              Text(
                todayMl >= goalMl
                    ? 'Meta batida hoje!'
                    : 'Faltam ${remainingMl(todayMl, goalMl)} ml',
                style: const TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 16),
              Row(children: [
                for (final ml in [200, 300, 500]) ...[
                  Expanded(
                    child: FilledButton(
                      onPressed: () => addWater(ml),
                      child: Text('+$ml ml'),
                    ),
                  ),
                  if (ml != 500) const SizedBox(width: 10),
                ],
              ]),
              if (lastAddedMl > 0)
                TextButton.icon(
                  onPressed: undoLast,
                  icon: const Icon(Icons.undo),
                  label: Text('Desfazer último copo ($lastAddedMl ml)'),
                ),
            ]),
          ),
          sectionTitle('Lembretes', Icons.notifications_active_outlined),
          panel(
            child: Column(children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Alertas de beber água'),
                subtitle: Text(remindersOn
                    ? 'A cada $intervalMinutes min, das ${startHour}h às ${endHour}h'
                    : 'Desligados'),
                value: remindersOn,
                onChanged: (v) {
                  setState(() => remindersOn = v);
                  save();
                  reschedule();
                },
              ),
              const Divider(),
              Row(children: [
                const Expanded(child: Text('Intervalo')),
                DropdownButton<int>(
                  value: intervalMinutes,
                  items: const [
                    DropdownMenuItem(value: 30, child: Text('30 min')),
                    DropdownMenuItem(value: 45, child: Text('45 min')),
                    DropdownMenuItem(value: 60, child: Text('1 hora')),
                    DropdownMenuItem(value: 90, child: Text('1h30')),
                    DropdownMenuItem(value: 120, child: Text('2 horas')),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => intervalMinutes = v);
                    save();
                    reschedule();
                  },
                ),
              ]),
              Row(children: [
                const Expanded(child: Text('Começa às')),
                DropdownButton<int>(
                  value: startHour,
                  items: [
                    for (var h = 4; h <= 12; h++)
                      DropdownMenuItem(value: h, child: Text('${h}h')),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => startHour = v);
                    save();
                    reschedule();
                  },
                ),
                const SizedBox(width: 16),
                const Text('termina às'),
                const SizedBox(width: 8),
                DropdownButton<int>(
                  value: endHour,
                  items: [
                    for (var h = 16; h <= 23; h++)
                      DropdownMenuItem(value: h, child: Text('${h}h')),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => endHour = v);
                    save();
                    reschedule();
                  },
                ),
              ]),
            ]),
          ),
          sectionTitle('Meta diária', Icons.flag_outlined),
          panel(
            child: Column(children: [
              Row(children: [
                IconButton(
                  onPressed: goalMl > 500
                      ? () {
                          setState(() => goalMl -= 250);
                          save();
                          reschedule();
                        }
                      : null,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Expanded(
                  child: Text('$goalMl ml por dia',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold)),
                ),
                IconButton(
                  onPressed: goalMl < 5000
                      ? () {
                          setState(() => goalMl += 250);
                          save();
                          reschedule();
                        }
                      : null,
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ]),
              const Text(
                'Referência comum: cerca de 35 ml por kg de peso. '
                'Ajuste conforme sua rotina e orientação de saúde.',
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ]),
          ),
          sectionTitle('Últimos 7 dias', Icons.bar_chart),
          panel(
            child: Column(children: [
              for (final day in lastDays)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    SizedBox(
                      width: 86,
                      child: Text(
                          '${day.day.toString().padLeft(2, '0')}/'
                          '${day.month.toString().padLeft(2, '0')}'),
                    ),
                    Expanded(
                      child: LinearProgressIndicator(
                        value: progressOf(history[dayKey(day)] ?? 0, goalMl),
                        minHeight: 10,
                        backgroundColor: Colors.white12,
                        color: const Color(0xFF42CFFF),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 76,
                      child: Text('${history[dayKey(day)] ?? 0} ml',
                          textAlign: TextAlign.end),
                    ),
                  ]),
                ),
            ]),
          ),
        ],
      ),
    );
  }
}
