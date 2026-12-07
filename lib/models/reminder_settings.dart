import 'dart:convert';

enum ReminderMode { gentle, normal, strong }

class ReminderTime {
  const ReminderTime({required this.hour, required this.minute});

  final int hour;
  final int minute;

  Map<String, dynamic> toJson() => {'hour': hour, 'minute': minute};

  factory ReminderTime.fromJson(Map<String, dynamic> json) {
    return ReminderTime(
      hour: (json['hour'] as num?)?.toInt() ?? 0,
      minute: (json['minute'] as num?)?.toInt() ?? 0,
    );
  }

  String format() {
    final h = hour % 24;
    final m = minute % 60;
    final suffix = h >= 12 ? 'PM' : 'AM';
    final hour12 = h == 0 ? 12 : (h > 12 ? h - 12 : h);
    return '$hour12:${m.toString().padLeft(2, '0')} $suffix';
  }
}

class ReminderSettings {
  const ReminderSettings({
    this.enabled = true,
    this.mode = ReminderMode.normal,
    this.nightBeforeTime = const ReminderTime(hour: 20, minute: 0),
    this.morningTime = const ReminderTime(hour: 6, minute: 0),
    this.strongFollowUpIntervalMinutes = 30,
    this.alarmStyle = false,
  });

  static const int maxStrongFollowUps = 3;
  static const ReminderTime dayEndCutoff = ReminderTime(hour: 21, minute: 0);

  final bool enabled;
  final ReminderMode mode;
  final ReminderTime nightBeforeTime;
  final ReminderTime morningTime;
  final int strongFollowUpIntervalMinutes;
  final bool alarmStyle;

  ReminderSettings copyWith({
    bool? enabled,
    ReminderMode? mode,
    ReminderTime? nightBeforeTime,
    ReminderTime? morningTime,
    int? strongFollowUpIntervalMinutes,
    bool? alarmStyle,
  }) {
    return ReminderSettings(
      enabled: enabled ?? this.enabled,
      mode: mode ?? this.mode,
      nightBeforeTime: nightBeforeTime ?? this.nightBeforeTime,
      morningTime: morningTime ?? this.morningTime,
      strongFollowUpIntervalMinutes:
          strongFollowUpIntervalMinutes ?? this.strongFollowUpIntervalMinutes,
      alarmStyle: alarmStyle ?? this.alarmStyle,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'mode': mode.name,
        'nightBeforeTime': nightBeforeTime.toJson(),
        'morningTime': morningTime.toJson(),
        'strongFollowUpIntervalMinutes': strongFollowUpIntervalMinutes,
        'alarmStyle': alarmStyle,
      };

  factory ReminderSettings.fromJson(Map<String, dynamic> json) {
    final modeName = json['mode'] as String?;
    final mode = ReminderMode.values.firstWhere(
      (m) => m.name == modeName,
      orElse: () => ReminderMode.normal,
    );
    final interval = (json['strongFollowUpIntervalMinutes'] as num?)?.toInt() ?? 30;
    return ReminderSettings(
      enabled: json['enabled'] as bool? ?? true,
      mode: mode,
      nightBeforeTime: json['nightBeforeTime'] is Map<String, dynamic>
          ? ReminderTime.fromJson(json['nightBeforeTime'] as Map<String, dynamic>)
          : const ReminderTime(hour: 20, minute: 0),
      morningTime: json['morningTime'] is Map<String, dynamic>
          ? ReminderTime.fromJson(json['morningTime'] as Map<String, dynamic>)
          : const ReminderTime(hour: 6, minute: 0),
      strongFollowUpIntervalMinutes: interval.clamp(5, 180),
      alarmStyle: json['alarmStyle'] as bool? ?? false,
    );
  }

  String encode() => jsonEncode(toJson());

  factory ReminderSettings.decode(String source) {
    return ReminderSettings.fromJson(jsonDecode(source) as Map<String, dynamic>);
  }
}
