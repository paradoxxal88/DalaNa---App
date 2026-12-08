import 'package:dalana_app/models/reminder_settings.dart';
import 'package:dalana_app/services/category_service.dart';
import 'package:dalana_app/services/checklist_service.dart';
import 'package:dalana_app/services/notification_service.dart';
import 'package:dalana_app/services/reminder_service.dart';
import 'package:dalana_app/services/template_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_database.dart';

void main() {
  late int refreshCalls;

  setUp(() async {
    await initTestDatabase();
    refreshCalls = 0;
    Future<void> hook() async {
      refreshCalls++;
    }

    ChecklistService.instance.resetMutationListenerForTesting();
    TemplateService.instance.resetMutationListenerForTesting();
    CategoryService.instance.resetMutationListenerForTesting();
    ChecklistService.instance.setMutationListener(hook);
    TemplateService.instance.setMutationListener(hook);
    CategoryService.instance.setMutationListener(hook);
  });

  tearDown(() {
    ChecklistService.instance.resetMutationListenerForTesting();
    TemplateService.instance.resetMutationListenerForTesting();
    CategoryService.instance.resetMutationListenerForTesting();
    ReminderService.instance.onSettingsChanged = null;
  });

  test('successful checklist mutations trigger widget refresh hook', () async {
    final existing = await ChecklistService.instance.getChecklistForWeekday(1);
    if (existing != null) {
      await ChecklistService.instance.deleteChecklist(existing.id);
    }
    refreshCalls = 0;

    final checklist = await ChecklistService.instance.createChecklist(
      name: 'Monday',
      weekday: 1,
    );
    expect(refreshCalls, 1);

    final item = await ChecklistService.instance.addItem(
      checklistId: checklist.id,
      category: 'Clothing',
      name: 'Keys',
    );
    expect(refreshCalls, 2);

    await ChecklistService.instance.updateItem(item.id, name: 'Wallet');
    expect(refreshCalls, 3);

    await ChecklistService.instance.reorderItems(
      checklistId: checklist.id,
      category: 'Clothing',
      orderedItemIds: [item.id],
    );
    expect(refreshCalls, 4);

    await ChecklistService.instance.setItemCompleted(
      date: DateTime(2026, 12, 7),
      item: item,
      isCompleted: true,
    );
    expect(refreshCalls, 5);

    await ChecklistService.instance.deleteItem(item.id);
    expect(refreshCalls, 6);

    await ChecklistService.instance.deleteChecklist(checklist.id);
    expect(refreshCalls, 7);
  });

  test('failed or no-op checklist mutations do not trigger refresh', () async {
    await ChecklistService.instance.deleteChecklist(999999);
    await ChecklistService.instance.deleteItem(999999);
    await ChecklistService.instance.updateItem(999999, name: 'Nope');

    expect(refreshCalls, 0);
    await expectLater(
      () => ChecklistService.instance.createChecklist(name: 'Bad', weekday: 9),
      throwsArgumentError,
    );
    expect(refreshCalls, 0);
  });

  test('template apply triggers refresh only on success', () async {
    final existing = await ChecklistService.instance.getChecklistForWeekday(2);
    if (existing != null) {
      await ChecklistService.instance.deleteChecklist(existing.id);
    }
    final checklist = await ChecklistService.instance.createChecklist(
      name: 'Tuesday',
      weekday: 2,
    );
    refreshCalls = 0;

    final ok = await TemplateService.instance.applyTemplate(
      checklistId: checklist.id,
      templateId: 999999,
      replace: false,
    );
    expect(ok, false);
    expect(refreshCalls, 0);

    final created = await TemplateService.instance.addTemplate('Work', {
      'Clothing': ['ID'],
    });
    expect(created, true);
    final templates = await TemplateService.instance.getTemplates();
    final templateId = templates.singleWhere((t) => t.name == 'Work').id;

    final applied = await TemplateService.instance.applyTemplate(
      checklistId: checklist.id,
      templateId: templateId,
      replace: false,
    );
    expect(applied, true);
    expect(refreshCalls, 1);
  });

  test('category mutations trigger refresh on success but not on failure',
      () async {
    final category = await CategoryService.instance.createCategory('Work');
    refreshCalls = 0;

    await CategoryService.instance.renameCategory(category.id, 'Office');
    expect(refreshCalls, 1);

    await expectLater(
      () => CategoryService.instance.deleteCategory(
        999999,
        mode: CategoryDeleteMode.deleteItems,
      ),
      throwsA(isA<StateError>()),
    );
    expect(refreshCalls, 1);
  });

  test('reminder settings change triggers widget refresh hook', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var hookCalls = 0;
    final service = ReminderService.instance;
    service.configureForTesting(
      notificationService: _NoopNotificationService(),
      prefsFactory: () async => prefs,
      now: () => DateTime(2026, 12, 4, 9, 0),
      itemsForWeekday: (_) async => [],
      isCompleteForDate: (_) async => false,
    );
    service.onSettingsChanged = () async {
      hookCalls++;
    };

    await service.saveSettings(const ReminderSettings(enabled: false));

    expect(hookCalls, 1);
    service.resetForTesting();
  });
}

class _NoopNotificationService extends NotificationService {
  _NoopNotificationService() : super();

  @override
  Future<void> init() async {}

  @override
  Future<bool> requestPermissions() async => true;

  @override
  Future<bool> canScheduleExact() async => false;

  @override
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledLocal,
    required bool alarmStyle,
  }) async {}

  @override
  Future<void> cancel(int id) async {}

  @override
  Future<void> cancelIds(Iterable<int> ids) async {}

  @override
  Future<void> cancelAll() async {}
}
