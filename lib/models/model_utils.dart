String dateOnlyString(DateTime date) {
  final year = date.year.toString().padLeft(4, '0');
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}

DateTime dateOnly(DateTime date) {
  return DateTime(date.year, date.month, date.day);
}

DateTime parseDateOnly(Object? value) {
  final text = value as String;
  final parts = text.split('-');
  return DateTime(
    int.parse(parts[0]),
    int.parse(parts[1]),
    int.parse(parts[2]),
  );
}

String timestampString(DateTime value) {
  return value.toUtc().toIso8601String();
}

DateTime parseTimestamp(Object? value) {
  return DateTime.parse(value as String).toUtc();
}

int intValue(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.parse(value as String);
}

int? nullableIntValue(Object? value) {
  if (value == null) return null;
  return intValue(value);
}

bool boolValue(Object? value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  return value == 'true' || value == '1';
}

int boolToInt(bool value) => value ? 1 : 0;
