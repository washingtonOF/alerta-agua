import 'package:alerta_agua/agua_logic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('progresso e restante', () {
    expect(progressOf(1000, 2000), 0.5);
    expect(progressOf(3000, 2000), 1.0);
    expect(progressOf(100, 0), 0);
    expect(remainingMl(500, 2000), 1500);
    expect(remainingMl(2500, 2000), 0);
  });

  test('horarios de lembrete do dia', () {
    final times = reminderTimes(DateTime(2026, 12, 12), 7, 22, 60);
    expect(times.length, 16);
    expect(times.first.hour, 7);
    expect(times.last.hour, 22);
  });

  test('proximos lembretes cobrem hoje e amanha', () {
    final now = DateTime(2026, 12, 12, 21, 30);
    final times = upcomingReminders(now, 7, 22, 60);
    expect(times.first, DateTime(2026, 12, 12, 22));
    expect(times.last, DateTime(2026, 12, 13, 22));
  });

  test('chave do dia', () {
    expect(dayKey(DateTime(2026, 1, 5)), '2026-01-05');
  });
}
