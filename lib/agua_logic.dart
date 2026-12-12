/// Regras puras do Alerta Água, testáveis sem interface.

String dayKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// Progresso do dia entre 0 e 1.
double progressOf(int intakeMl, int goalMl) {
  if (goalMl <= 0) return 0;
  return (intakeMl / goalMl).clamp(0.0, 1.0);
}

int remainingMl(int intakeMl, int goalMl) =>
    goalMl > intakeMl ? goalMl - intakeMl : 0;

/// Horários dos lembretes de um dia: do horário inicial ao final,
/// de intervalo em intervalo, incluindo os dois extremos quando cabem.
List<DateTime> reminderTimes(
    DateTime day, int startHour, int endHour, int intervalMinutes) {
  if (intervalMinutes <= 0 || endHour < startHour) return const [];
  final times = <DateTime>[];
  var minutes = startHour * 60;
  while (minutes <= endHour * 60) {
    times.add(DateTime(day.year, day.month, day.day, minutes ~/ 60,
        minutes % 60));
    minutes += intervalMinutes;
  }
  return times;
}

/// Próximos lembretes a partir de agora, cobrindo hoje e amanhã.
List<DateTime> upcomingReminders(DateTime now, int startHour, int endHour,
    int intervalMinutes) {
  final all = [
    ...reminderTimes(now, startHour, endHour, intervalMinutes),
    ...reminderTimes(
        now.add(const Duration(days: 1)), startHour, endHour, intervalMinutes),
  ];
  return all.where((t) => t.isAfter(now)).toList();
}
