import 'package:flutter/material.dart';

import '../models/reminder_settings.dart';
import '../services/notification_service.dart';
import '../services/reminder_service.dart';
import '../theme/app_colors.dart';

class ReminderSettingsScreen extends StatefulWidget {
  const ReminderSettingsScreen({super.key});

  @override
  State<ReminderSettingsScreen> createState() => _ReminderSettingsScreenState();
}

class _ReminderSettingsScreenState extends State<ReminderSettingsScreen> {
  bool _loading = true;
  ReminderSettings _settings = const ReminderSettings();
  bool _saving = false;

  Color get _accent => AppColors.lightDarkPrimaryBlue;

  Color get _secondaryText => AppColors.lightSecondaryText;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final settings = await ReminderService.instance.getSettings();
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _loading = false;
    });
  }

  Future<void> _save(ReminderSettings settings) async {
    setState(() {
      _settings = settings;
      _saving = true;
    });
    try {
      if (settings.enabled) {
        await NotificationService.instance.requestPermissions();
      }
      await ReminderService.instance.saveSettings(settings);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Reminder settings saved')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save settings: $error')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  Future<void> _pickTime({
    required ReminderTime initial,
    required ValueChanged<ReminderTime> onPicked,
  }) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial.hour, minute: initial.minute),
    );
    if (picked == null || !mounted) return;
    onPicked(ReminderTime(hour: picked.hour, minute: picked.minute));
  }

  String _modeLabel(ReminderMode mode) {
    switch (mode) {
      case ReminderMode.gentle:
        return 'Gentle';
      case ReminderMode.normal:
        return 'Normal';
      case ReminderMode.strong:
        return 'Strong';
    }
  }

  String _modeDescription(ReminderMode mode) {
    switch (mode) {
      case ReminderMode.gentle:
        return 'Night-before reminder only.';
      case ReminderMode.normal:
        return 'Night-before and morning reminders.';
      case ReminderMode.strong:
        return 'Night-before, morning, and up to 3 follow-ups while items remain unchecked.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = _secondaryText;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text(
          'Reminder Settings',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: [
                  Text(
                    'Reminders',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'reminder helps you pack before class.',
                    style: TextStyle(color: secondary, fontSize: 13),
                  ),
                  const SizedBox(height: 14),
                  Card(
                    elevation: 0,
                    child: Column(
                      children: [
                        SwitchListTile(
                          value: _settings.enabled,
                          onChanged: _saving
                              ? null
                              : (value) =>
                                    _save(_settings.copyWith(enabled: value)),
                          title: const Text('Enable reminders'),
                        ),
                        Divider(
                          height: 1,
                          color: theme.colorScheme.outline.withValues(
                            alpha: 0.2,
                          ),
                        ),
                        ListTile(
                          title: const Text('Reminder mode'),
                          subtitle: Text(_modeDescription(_settings.mode)),
                          trailing: DropdownButton<ReminderMode>(
                            value: _settings.mode,
                            underline: const SizedBox.shrink(),
                            onChanged: _saving || !_settings.enabled
                                ? null
                                : (value) {
                                    if (value != null) {
                                      _save(_settings.copyWith(mode: value));
                                    }
                                  },
                            items: ReminderMode.values
                                .map(
                                  (mode) => DropdownMenuItem(
                                    value: mode,
                                    child: Text(_modeLabel(mode)),
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    elevation: 0,
                    child: Column(
                      children: [
                        ListTile(
                          leading: Icon(
                            Icons.nightlight_outlined,
                            color: _accent,
                          ),
                          title: const Text('Night-before reminder'),
                          subtitle: Text(
                            'Default 8:00 PM. Used by Gentle, Normal, and Strong.',
                            style: TextStyle(color: secondary, fontSize: 12),
                          ),
                          trailing: TextButton(
                            onPressed: _saving || !_settings.enabled
                                ? null
                                : () => _pickTime(
                                    initial: _settings.nightBeforeTime,
                                    onPicked: (time) => _save(
                                      _settings.copyWith(nightBeforeTime: time),
                                    ),
                                  ),
                            child: Text(_settings.nightBeforeTime.format()),
                          ),
                        ),
                        Divider(
                          height: 1,
                          indent: 56,
                          color: theme.colorScheme.outline.withValues(
                            alpha: 0.2,
                          ),
                        ),
                        ListTile(
                          leading: Icon(
                            Icons.wb_sunny_outlined,
                            color: _accent,
                          ),
                          title: const Text('Morning reminder'),
                          subtitle: Text(
                            'Default 6:00 AM. Used by Normal and Strong.',
                            style: TextStyle(color: secondary, fontSize: 12),
                          ),
                          trailing: TextButton(
                            onPressed: _saving || !_settings.enabled
                                ? null
                                : () => _pickTime(
                                    initial: _settings.morningTime,
                                    onPicked: (time) => _save(
                                      _settings.copyWith(morningTime: time),
                                    ),
                                  ),
                            child: Text(_settings.morningTime.format()),
                          ),
                        ),
                        Divider(
                          height: 1,
                          indent: 56,
                          color: theme.colorScheme.outline.withValues(
                            alpha: 0.2,
                          ),
                        ),
                        ListTile(
                          leading: Icon(Icons.repeat, color: _accent),
                          title: const Text('Strong follow-ups'),
                          subtitle: Text(
                            'Up to 3 reminders every ${_settings.strongFollowUpIntervalMinutes} minutes while items remain unchecked. Never scheduled beyond 9:00 PM.',
                            style: TextStyle(color: secondary, fontSize: 12),
                          ),
                          trailing: DropdownButton<int>(
                            value: _settings.strongFollowUpIntervalMinutes,
                            underline: const SizedBox.shrink(),
                            onChanged:
                                _saving ||
                                    !_settings.enabled ||
                                    _settings.mode != ReminderMode.strong
                                ? null
                                : (value) {
                                    if (value != null) {
                                      _save(
                                        _settings.copyWith(
                                          strongFollowUpIntervalMinutes: value,
                                        ),
                                      );
                                    }
                                  },
                            items: const [15, 30, 45, 60]
                                .map(
                                  (m) => DropdownMenuItem(
                                    value: m,
                                    child: Text('${m}m'),
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    elevation: 0,
                    child: SwitchListTile(
                      value: _settings.alarmStyle,
                      onChanged: _saving || !_settings.enabled
                          ? null
                          : (value) =>
                                _save(_settings.copyWith(alarmStyle: value)),
                      title: const Text('Stronger alarm-style notification'),
                      subtitle: Text(
                        'Uses a higher-priority notification channel with sound and vibration. Android permissions and device settings may still limit behavior.',
                        style: TextStyle(color: secondary, fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
