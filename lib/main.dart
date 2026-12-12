import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'agua_logic.dart';

void main() => runApp(const CorujaIsaApp());

const azul = Color(0xFF1E88E5);
const azulClaro = Color(0xFFE3F2FD);
const rosa = Color(0xFFEC407A);
const roxo = Color(0xFF5E35B1);

class CorujaIsaApp extends StatelessWidget {
  const CorujaIsaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Beba água com a Coruja Isa',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.light,
        colorSchemeSeed: azul,
        scaffoldBackgroundColor: const Color(0xFFF2F9FF),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class Lembrete {
  final int id;
  String texto;
  int hora;
  int minuto;
  bool ativo;
  Lembrete(this.id, this.texto, this.hora, this.minuto, this.ativo);

  Map<String, dynamic> toJson() => {
        'id': id,
        'texto': texto,
        'hora': hora,
        'minuto': minuto,
        'ativo': ativo,
      };

  factory Lembrete.fromJson(Map<String, dynamic> json) => Lembrete(
        (json['id'] as num).toInt(),
        json['texto'] as String,
        (json['hora'] as num).toInt(),
        (json['minuto'] as num).toInt(),
        json['ativo'] as bool? ?? true,
      );

  String get horario =>
      '${hora.toString().padLeft(2, '0')}:${minuto.toString().padLeft(2, '0')}';
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final notifications = FlutterLocalNotificationsPlugin();
  final tts = FlutterTts();
  Timer? voiceTimer;
  final spokenKeys = <String>{};

  int tab = 0;
  String userName = '';
  double pesoKg = 0;
  int alturaCm = 0;
  int idade = 0;
  int atividade = 0; // 0 pouca, 1 moderada, 2 intensa/calor
  bool nameLoaded = false;
  final nameController = TextEditingController();
  final pesoCadastroController = TextEditingController();
  final alturaCadastroController = TextEditingController();
  final idadeCadastroController = TextEditingController();
  int goalMl = 2000;
  Map<String, int> history = {};
  bool remindersOn = true;
  int intervalMinutes = 60;
  int startHour = 7;
  int endHour = 22;
  int lastAddedMl = 0;
  List<Lembrete> lembretes = [];
  bool vozAtiva = true;
  DateTime calendarMonth = DateTime.now();
  DateTime selectedDay = DateTime.now();

  static const dicas = [
    'Beber água ajuda a melhorar o foco, a pele e a saúde!',
    'Um copo de água ao acordar desperta o corpo.',
    'Deixe uma garrafinha sempre por perto.',
    'Sentiu dor de cabeça? Pode ser sede, beba água.',
    'Pequenos hábitos fazem grandes diferenças!',
    'Água antes das refeições ajuda na digestão.',
    'Sua pele agradece cada copo de água.',
  ];

  int get todayMl => history[dayKey(DateTime.now())] ?? 0;
  String get dicaDoDia => dicas[DateTime.now().day % dicas.length];

  @override
  void initState() {
    super.initState();
    load();
    voiceTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      checkVoiceReminders();
    });
  }

  @override
  void dispose() {
    voiceTimer?.cancel();
    super.dispose();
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
      vozAtiva = prefs.getBool('voz_ativa') ?? true;
      userName = prefs.getString('user_name') ?? '';
      pesoKg = prefs.getDouble('peso_kg') ?? 0;
      alturaCm = prefs.getInt('altura_cm') ?? 0;
      idade = prefs.getInt('idade') ?? 0;
      atividade = prefs.getInt('atividade') ?? 0;
      nameLoaded = true;
      final raw = prefs.getString('history_json');
      if (raw != null) {
        history = (jsonDecode(raw) as Map<String, dynamic>)
            .map((k, v) => MapEntry(k, (v as num).toInt()));
      }
      final rawLembretes = prefs.getString('lembretes_json');
      if (rawLembretes != null) {
        lembretes = (jsonDecode(rawLembretes) as List)
            .map((e) => Lembrete.fromJson(e as Map<String, dynamic>))
            .toList();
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
    await prefs.setBool('voz_ativa', vozAtiva);
    await prefs.setString('user_name', userName);
    await prefs.setDouble('peso_kg', pesoKg);
    await prefs.setInt('altura_cm', alturaCm);
    await prefs.setInt('idade', idade);
    await prefs.setInt('atividade', atividade);
    await prefs.setString('history_json', jsonEncode(history));
    await prefs.setString(
        'lembretes_json', jsonEncode(lembretes.map((l) => l.toJson()).toList()));
  }

  Future<void> initNotifications() async {
    tz_data.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('America/Fortaleza'));
    await notifications.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null && payload.isNotEmpty) speak(payload);
      },
    );
    await notifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    await tts.setLanguage('pt-BR');
    await tts.setSpeechRate(0.5);
  }

  Future<void> speak(String texto) async {
    if (!vozAtiva) return;
    await tts.stop();
    await tts.speak(texto);
  }

  void checkVoiceReminders() {
    if (!vozAtiva) return;
    final now = DateTime.now();
    for (final lembrete in lembretes) {
      if (!lembrete.ativo) continue;
      if (lembrete.hora == now.hour && lembrete.minuto == now.minute) {
        final key = '${lembrete.id}-${dayKey(now)}-${lembrete.horario}';
        if (spokenKeys.add(key)) speak(lembrete.texto);
      }
    }
  }

  Future<void> reschedule() async {
    await notifications.cancelAll();
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'lembretes_agua',
        'Lembretes da Coruja Isa',
        channelDescription: 'Avisos para beber água e lembretes pessoais',
        importance: Importance.high,
        priority: Priority.high,
      ),
    );
    if (remindersOn) {
      final times = upcomingReminders(
          DateTime.now(), startHour, endHour, intervalMinutes);
      for (var i = 0; i < times.length; i++) {
        await notifications.zonedSchedule(
          1000 + i,
          'Beba água com a Coruja Isa',
          'Ei! Você já bebeu água hoje? Vamos lá, não esquece!',
          tz.TZDateTime.from(times[i], tz.local),
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
        );
      }
    }
    for (final lembrete in lembretes) {
      if (!lembrete.ativo) continue;
      final now = DateTime.now();
      var when = DateTime(now.year, now.month, now.day, lembrete.hora,
          lembrete.minuto);
      if (!when.isAfter(now)) when = when.add(const Duration(days: 1));
      await notifications.zonedSchedule(
        5000 + lembrete.id,
        'Lembrete da Coruja Isa',
        lembrete.texto,
        tz.TZDateTime.from(when, tz.local),
        details,
        payload: lembrete.texto,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.time,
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
          content: Text('Meta do dia batida. A Coruja Isa está orgulhosa!')));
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

  int get streak {
    var count = 0;
    var day = DateTime.now();
    if ((history[dayKey(day)] ?? 0) < goalMl) {
      day = day.subtract(const Duration(days: 1));
    }
    while ((history[dayKey(day)] ?? 0) >= goalMl) {
      count++;
      day = day.subtract(const Duration(days: 1));
    }
    return count;
  }

  int get diasMetaBatida =>
      history.values.where((ml) => ml >= goalMl).length;

  Widget card({required Widget child}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
                color: azul.withValues(alpha: 0.12),
                blurRadius: 14,
                offset: const Offset(0, 5)),
          ],
        ),
        child: child,
      );

  Widget sectionTitle(String text, IconData icon) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Row(children: [
          Icon(icon, color: azul),
          const SizedBox(width: 8),
          Text(text,
              style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF14456E))),
        ]),
      );

  Widget header() => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
              colors: [Color(0xFFB3E5FC), Color(0xFFFCE4EC)]),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Image.asset('assets/images/coruja_isa.png',
                width: 92, height: 92, fit: BoxFit.cover),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (userName.isNotEmpty)
                  Text('Olá, $userName!',
                      style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: roxo)),
                const Text('Beba água com a',
                    style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                        color: azul)),
                Text('Coruja Isa!',
                    style: TextStyle(
                        fontSize: 27,
                        fontWeight: FontWeight.bold,
                        color: rosa)),
                Text('Cuide da sua saúde, beba água todos os dias!',
                    style: TextStyle(color: Color(0xFF455A64), fontSize: 13)),
              ],
            ),
          ),
        ]),
      );


  Widget welcomeScreen() {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: Image.asset('assets/images/coruja_isa.png',
                  height: 320, fit: BoxFit.cover),
            ),
            const SizedBox(height: 22),
            const Text('Beba água com a',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 24, fontWeight: FontWeight.bold, color: azul)),
            const Text('Coruja Isa!',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 36, fontWeight: FontWeight.bold, color: rosa)),
            const SizedBox(height: 10),
            const Text(
                'Cuide da sua saúde, beba água todos os dias! '
                'Pequenos hábitos fazem grandes diferenças.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF455A64))),
            const SizedBox(height: 28),
            const Text('Vamos te conhecer?',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const Text(
                'Pode ser aproximado. É só para calcular quanta '
                'água você precisa por dia.',
                style: TextStyle(color: Color(0xFF455A64))),
            const SizedBox(height: 18),
            const Text('Qual é o seu nome?',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            TextField(
              controller: nameController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                hintText: 'Digite seu nome',
                prefixIcon: Icon(Icons.person_outline),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(16))),
                filled: true,
                fillColor: Colors.white,
              ),
            ),
            const SizedBox(height: 16),
            const Text('Qual é a sua altura?',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            TextField(
              controller: alturaCadastroController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                hintText: 'Ex.: 170 cm',
                prefixIcon: Icon(Icons.height),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(16))),
                filled: true,
                fillColor: Colors.white,
              ),
            ),
            const SizedBox(height: 16),
            const Text('Qual é o seu peso?',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            TextField(
              controller: pesoCadastroController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                hintText: 'Ex.: 70 kg',
                prefixIcon: Icon(Icons.monitor_weight_outlined),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(16))),
                filled: true,
                fillColor: Colors.white,
              ),
            ),
            const SizedBox(height: 16),
            const Text('Qual é a sua idade?',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            TextField(
              controller: idadeCadastroController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                hintText: 'Ex.: 30 anos',
                prefixIcon: Icon(Icons.cake_outlined),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(16))),
                filled: true,
                fillColor: Colors.white,
              ),
              onSubmitted: (_) => saveName(),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: saveName,
              icon: const Icon(Icons.water_drop),
              label: const Text('Começar'),
              style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16)),
            ),
          ],
        ),
      ),
    );
  }

  void saveName() {
    final nome = nameController.text.trim();
    if (nome.isEmpty) return;
    setState(() {
      userName = nome;
      final peso = double.tryParse(
          pesoCadastroController.text.replaceAll(',', '.'));
      if (peso != null && peso > 0) pesoKg = peso;
      final altura = int.tryParse(alturaCadastroController.text);
      if (altura != null && altura > 0) alturaCm = altura;
      final anos = int.tryParse(idadeCadastroController.text);
      if (anos != null && anos > 0) idade = anos;
      if (metaSugeridaMl > 0) goalMl = metaSugeridaMl;
    });
    save();
    reschedule();
    speak('Olá, $nome! Vamos beber água juntos?');
  }

  Future<void> editName() async {
    nameController.text = userName;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Seu nome'),
        content: TextField(
          controller: nameController,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
              labelText: 'Qual é o seu nome?',
              border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Salvar')),
        ],
      ),
    );
    if (result == true) saveName();
  }


  // Faixas pesquisadas: ate 17 anos 40 ml/kg; 18 a 55 anos 35 ml/kg;
  // 55 a 65 anos 30 ml/kg; acima de 65 anos 25 ml/kg.
  // Atividade moderada soma 5 ml/kg; intensa ou calor soma 10 ml/kg.
  int get mlPorKgBase {
    if (idade > 0 && idade <= 17) return 40;
    if (idade > 65) return 25;
    if (idade > 55) return 30;
    return 35;
  }

  int get mlPorKg => mlPorKgBase + atividade * 5;
  int get metaSugeridaMl =>
      pesoKg <= 0 ? 0 : ((pesoKg * mlPorKg) / 50).round() * 50;
  int get faixaMinMl =>
      pesoKg <= 0 ? 0 : ((pesoKg * (mlPorKg - 5)) / 50).round() * 50;
  int get faixaMaxMl =>
      pesoKg <= 0 ? 0 : ((pesoKg * (mlPorKg + 5)) / 50).round() * 50;
  double get imc {
    if (pesoKg <= 0 || alturaCm <= 0) return 0;
    final alturaM = alturaCm / 100;
    return pesoKg / (alturaM * alturaM);
  }

  String get imcTexto {
    if (imc == 0) return '';
    if (imc < 18.5) return 'abaixo do peso';
    if (imc < 25) return 'peso adequado';
    if (imc < 30) return 'sobrepeso';
    return 'obesidade';
  }

  Future<void> editPerfil() async {
    final pesoController =
        TextEditingController(text: pesoKg > 0 ? pesoKg.toString() : '');
    final alturaController =
        TextEditingController(text: alturaCm > 0 ? '$alturaCm' : '');
    final idadeController =
        TextEditingController(text: idade > 0 ? '$idade' : '');
    var atividadeLocal = atividade;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Meu perfil'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: pesoController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'Peso (kg)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: alturaController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'Altura (cm), ex.: 170',
                  border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: idadeController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'Idade (anos)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            StatefulBuilder(
              builder: (context, setLocal) => DropdownButtonFormField<int>(
                value: atividadeLocal,
                decoration: const InputDecoration(
                    labelText: 'Atividade física',
                    border: OutlineInputBorder()),
                items: const [
                  DropdownMenuItem(value: 0, child: Text('Pouca')),
                  DropdownMenuItem(value: 1, child: Text('Moderada')),
                  DropdownMenuItem(
                      value: 2, child: Text('Intensa ou muito calor')),
                ],
                onChanged: (v) =>
                    setLocal(() => atividadeLocal = v ?? atividadeLocal),
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Salvar')),
        ],
      ),
    );
    if (result != true) return;
    setState(() {
      pesoKg =
          double.tryParse(pesoController.text.replaceAll(',', '.')) ?? pesoKg;
      alturaCm = int.tryParse(alturaController.text) ?? alturaCm;
      idade = int.tryParse(idadeController.text) ?? idade;
      atividade = atividadeLocal;
    });
    save();
  }

  Widget perfilCard() {
    return card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (pesoKg <= 0)
            const Text(
                'Informe peso, altura e idade para a Coruja Isa '
                'calcular sua meta de água.')
          else ...[
            Text(
                'Peso ${pesoKg.toStringAsFixed(1)} kg'
                '${alturaCm > 0 ? ' • Altura $alturaCm cm' : ''}'
                '${idade > 0 ? ' • $idade anos' : ''}'),
            if (imc > 0)
              Text('IMC ${imc.toStringAsFixed(1)} ($imcTexto)',
                  style: const TextStyle(color: Colors.black54)),
            const SizedBox(height: 8),
            Text(
                'Meta sugerida: ${(metaSugeridaMl / 1000).toStringAsFixed(2)} L por dia',
                style: const TextStyle(
                    fontSize: 18, fontWeight: FontWeight.bold, color: azul)),
            Text(
                'Faixa recomendada: ${(faixaMinMl / 1000).toStringAsFixed(2)} L '
                'a ${(faixaMaxMl / 1000).toStringAsFixed(2)} L '
                '($mlPorKg ml por kg, conforme idade e atividade)'),
            const Text(
                'Estimativa para pessoas saudáveis. Quem tem restrição '
                'de líquidos deve seguir orientação médica.',
                style: TextStyle(color: Colors.black54, fontSize: 12)),
          ],
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: editPerfil,
                icon: const Icon(Icons.person_outline),
                label: Text(pesoKg <= 0 ? 'Preencher perfil' : 'Editar perfil'),
              ),
            ),
            if (metaSugeridaMl > 0) ...[
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {
                    setState(() => goalMl = metaSugeridaMl);
                    save();
                    reschedule();
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(
                            'Meta ajustada para $metaSugeridaMl ml por dia')));
                  },
                  icon: const Icon(Icons.water_drop),
                  label: const Text('Usar como meta'),
                ),
              ),
            ],
          ]),
        ],
      ),
    );
  }

  Widget inicioTab() {
    final progress = progressOf(todayMl, goalMl);
    final coposTotal = (goalMl / 250).ceil();
    final coposCheios = (todayMl / 250).floor();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        header(),
        const SizedBox(height: 16),
        card(
          child: Column(children: [
            Row(children: [
              const Icon(Icons.water_drop, color: azul, size: 42),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Sua meta diária',
                        style: TextStyle(color: Colors.black54)),
                    Text('${(goalMl / 1000).toStringAsFixed(1)} L',
                        style: const TextStyle(
                            fontSize: 30, fontWeight: FontWeight.bold)),
                    Text('Você já bebeu: ${(todayMl / 1000).toStringAsFixed(1)} L',
                        style: const TextStyle(color: Colors.black54)),
                  ],
                ),
              ),
              SizedBox(
                width: 92,
                height: 92,
                child: Stack(alignment: Alignment.center, children: [
                  SizedBox(
                    width: 92,
                    height: 92,
                    child: CircularProgressIndicator(
                      value: progress,
                      strokeWidth: 11,
                      backgroundColor: azulClaro,
                      color: const Color(0xFF43A047),
                    ),
                  ),
                  Text('${(progress * 100).round()}%',
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold)),
                ]),
              ),
            ]),
            const SizedBox(height: 14),
            Wrap(
              spacing: 6,
              children: [
                for (var i = 0; i < coposTotal; i++)
                  Icon(Icons.local_drink,
                      size: 30,
                      color: i < coposCheios ? azul : Colors.black12),
              ],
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
        sectionTitle('Meu perfil e meta ideal', Icons.monitor_weight_outlined),
        perfilCard(),
        sectionTitle('Dicas da Coruja Isa', Icons.lightbulb_outline),
        card(
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.asset('assets/images/coruja_isa.png',
                  width: 76, height: 76, fit: BoxFit.cover),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text('Você sabia?\n$dicaDoDia',
                  style: const TextStyle(fontSize: 15)),
            ),
          ]),
        ),
        sectionTitle('Alertas de água', Icons.notifications_active_outlined),
        card(
          child: Column(children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Lembrar de beber água'),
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
              const SizedBox(width: 12),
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
            const Divider(),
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
                child: Text('Meta: $goalMl ml por dia',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold)),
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
          ]),
        ),
      ],
    );
  }

  Widget calendarioTab() {
    final first = DateTime(calendarMonth.year, calendarMonth.month, 1);
    final daysInMonth =
        DateTime(calendarMonth.year, calendarMonth.month + 1, 0).day;
    final startOffset = first.weekday - 1;
    const meses = [
      'Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho',
      'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro',
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        header(),
        sectionTitle('Meu Calendário', Icons.calendar_month),
        card(
          child: Column(children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => setState(() => calendarMonth =
                      DateTime(calendarMonth.year, calendarMonth.month - 1)),
                ),
                Text('${meses[calendarMonth.month - 1]} ${calendarMonth.year}',
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold)),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => setState(() => calendarMonth =
                      DateTime(calendarMonth.year, calendarMonth.month + 1)),
                ),
              ],
            ),
            Row(
              children: [
                for (final d in ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'])
                  Expanded(
                      child: Text(d,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Colors.black54))),
              ],
            ),
            const SizedBox(height: 8),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7),
              itemCount: startOffset + daysInMonth,
              itemBuilder: (context, index) {
                if (index < startOffset) return const SizedBox.shrink();
                final day = index - startOffset + 1;
                final date =
                    DateTime(calendarMonth.year, calendarMonth.month, day);
                final ml = history[dayKey(date)] ?? 0;
                final bateu = ml >= goalMl;
                final hoje = dayKey(date) == dayKey(DateTime.now());
                final selecionado = dayKey(date) == dayKey(selectedDay);
                return InkWell(
                  onTap: () => setState(() => selectedDay = date),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: hoje
                              ? azul
                              : selecionado
                                  ? azulClaro
                                  : Colors.transparent,
                        ),
                        child: Text('$day',
                            style: TextStyle(
                                color: hoje ? Colors.white : Colors.black87,
                                fontWeight:
                                    hoje ? FontWeight.bold : FontWeight.normal)),
                      ),
                      Icon(Icons.circle,
                          size: 6,
                          color: bateu
                              ? const Color(0xFF43A047)
                              : ml > 0
                                  ? azul
                                  : Colors.transparent),
                    ],
                  ),
                );
              },
            ),
            const Divider(),
            Text(
              '${selectedDay.day.toString().padLeft(2, '0')}/'
              '${selectedDay.month.toString().padLeft(2, '0')}: '
              '${history[dayKey(selectedDay)] ?? 0} ml de $goalMl ml'
              '${(history[dayKey(selectedDay)] ?? 0) >= goalMl ? ' — meta batida!' : ''}',
              style: const TextStyle(fontSize: 16),
            ),
          ]),
        ),
      ],
    );
  }

  Future<void> editLembrete([Lembrete? existente]) async {
    final controller = TextEditingController(text: existente?.texto ?? '');
    var hora = existente?.hora ?? 8;
    var minuto = existente?.minuto ?? 0;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(existente == null ? 'Novo lembrete' : 'Editar lembrete'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: controller,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Texto que será falado',
              hintText: 'Ex.: Isa, hora de tomar o remédio',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          StatefulBuilder(
            builder: (context, setLocal) => Row(children: [
              const Text('Horário: '),
              DropdownButton<int>(
                value: hora,
                items: [
                  for (var h = 0; h < 24; h++)
                    DropdownMenuItem(
                        value: h,
                        child: Text(h.toString().padLeft(2, '0'))),
                ],
                onChanged: (v) => setLocal(() => hora = v ?? hora),
              ),
              const Text(' : '),
              DropdownButton<int>(
                value: minuto,
                items: [
                  for (var m = 0; m < 60; m += 5)
                    DropdownMenuItem(
                        value: m,
                        child: Text(m.toString().padLeft(2, '0'))),
                ],
                onChanged: (v) => setLocal(() => minuto = v ?? minuto),
              ),
            ]),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Salvar')),
        ],
      ),
    );
    if (result != true || controller.text.trim().isEmpty) return;
    setState(() {
      if (existente == null) {
        final id = lembretes.isEmpty
            ? 1
            : lembretes.map((l) => l.id).reduce((a, b) => a > b ? a : b) + 1;
        lembretes.add(Lembrete(id, controller.text.trim(), hora, minuto, true));
      } else {
        existente.texto = controller.text.trim();
        existente.hora = hora;
        existente.minuto = minuto;
      }
      lembretes.sort((a, b) =>
          (a.hora * 60 + a.minuto).compareTo(b.hora * 60 + b.minuto));
    });
    save();
    reschedule();
  }

  Widget lembretesTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        header(),
        sectionTitle('Lembretes que falam', Icons.record_voice_over),
        card(
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Voz dos lembretes'),
            subtitle: Text(vozAtiva
                ? 'Ao despertar, o app fala o texto do lembrete'
                : 'Voz desligada, só notificação'),
            value: vozAtiva,
            onChanged: (v) {
              setState(() => vozAtiva = v);
              save();
              if (v) speak('Voz dos lembretes ativada');
            },
          ),
        ),
        const SizedBox(height: 14),
        if (lembretes.isEmpty)
          card(
            child: const Text(
                'Nenhum lembrete ainda. Toque em "Novo lembrete", '
                'escreva o texto e escolha o horário.'),
          ),
        for (final lembrete in lembretes)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: card(
              child: Row(children: [
                const Icon(Icons.alarm, color: roxo, size: 30),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(lembrete.horario,
                          style: const TextStyle(
                              fontSize: 20, fontWeight: FontWeight.bold)),
                      Text(lembrete.texto),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.play_arrow),
                  tooltip: 'Ouvir agora',
                  onPressed: () => speak(lembrete.texto),
                ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => editLembrete(lembrete),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, color: rosa),
                  onPressed: () {
                    setState(() => lembretes.remove(lembrete));
                    save();
                    reschedule();
                  },
                ),
                Switch(
                  value: lembrete.ativo,
                  onChanged: (v) {
                    setState(() => lembrete.ativo = v);
                    save();
                    reschedule();
                  },
                ),
              ]),
            ),
          ),
        const SizedBox(height: 6),
        FilledButton.icon(
          onPressed: () => editLembrete(),
          icon: const Icon(Icons.add_alarm),
          label: const Text('Novo lembrete'),
        ),
        const SizedBox(height: 10),
        const Text(
          'Com o app aberto, a voz fala na hora marcada. Com o app '
          'fechado, chega a notificação e a voz toca ao abrir por ela.',
          style: TextStyle(color: Colors.black54, fontSize: 12),
        ),
      ],
    );
  }

  Widget conquistasTab() {
    final badges = <(IconData, String, bool)>[
      (Icons.water_drop, 'Primeiro copo', history.values.any((ml) => ml > 0)),
      (Icons.flag, 'Meta batida 1 dia', diasMetaBatida >= 1),
      (Icons.local_fire_department, '3 dias seguidos', streak >= 3),
      (Icons.emoji_events, '7 dias seguidos', streak >= 7),
      (Icons.star, 'Meta batida 10 dias', diasMetaBatida >= 10),
      (Icons.diamond, 'Meta batida 30 dias', diasMetaBatida >= 30),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        header(),
        sectionTitle('Conquistas', Icons.emoji_events_outlined),
        card(
          child: Column(children: [
            Text('Sequência atual: $streak dia(s)',
                style: const TextStyle(
                    fontSize: 20, fontWeight: FontWeight.bold)),
            Text('Dias com meta batida: $diasMetaBatida',
                style: const TextStyle(color: Colors.black54)),
          ]),
        ),
        const SizedBox(height: 14),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.25,
          children: [
            for (final badge in badges)
              card(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(badge.$1,
                        size: 42,
                        color: badge.$3 ? rosa : Colors.black12),
                    const SizedBox(height: 8),
                    Text(badge.$2,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: badge.$3 ? Colors.black87 : Colors.black38,
                            fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget estatisticasTab() {
    final last7 = [
      for (var i = 6; i >= 0; i--) DateTime.now().subtract(Duration(days: i)),
    ];
    final total7 =
        last7.fold(0, (sum, day) => sum + (history[dayKey(day)] ?? 0));
    final totalGeral = history.values.fold(0, (a, b) => a + b);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        header(),
        sectionTitle('Estatísticas', Icons.bar_chart),
        card(
          child: Column(children: [
            for (final day in last7)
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
                      backgroundColor: azulClaro,
                      color: azul,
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
            const Divider(),
            Text('Média de 7 dias: ${(total7 / 7).round()} ml por dia'),
            Text('Total registrado: ${(totalGeral / 1000).toStringAsFixed(1)} L'),
          ]),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (nameLoaded && userName.isEmpty) return welcomeScreen();
    final tabs = [
      inicioTab(),
      calendarioTab(),
      lembretesTab(),
      conquistasTab(),
      estatisticasTab(),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Beba água com a Coruja Isa'),
        backgroundColor: azul,
        foregroundColor: Colors.white,
      ),
      body: tabs[tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (index) => setState(() => tab = index),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home), label: 'Início'),
          NavigationDestination(
              icon: Icon(Icons.calendar_month), label: 'Calendário'),
          NavigationDestination(icon: Icon(Icons.alarm), label: 'Lembretes'),
          NavigationDestination(
              icon: Icon(Icons.emoji_events), label: 'Conquistas'),
          NavigationDestination(
              icon: Icon(Icons.bar_chart), label: 'Estatísticas'),
        ],
      ),
    );
  }
}
