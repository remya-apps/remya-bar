const tasksClockPreferenceKey = 'tasks-clock';

const tasksClockDefaults = <String, Object>{
  'visible-lists': <String>[],
  'visible-lists-account': '',
  'upcoming-days': 7,
  'show-assigned': true,
  'stale-after': 60,
};

class TasksPreferences {
  const TasksPreferences({
    this.visibleLists = const [],
    this.visibleListsAccount = '',
    this.upcomingDays = 7,
    this.showAssigned = true,
    this.staleAfter = 60,
  });

  factory TasksPreferences.fromJson(Map value) => TasksPreferences(
    visibleLists: List<String>.unmodifiable(
      (value['visible-lists'] as List).cast<String>(),
    ),
    visibleListsAccount: value['visible-lists-account'] as String,
    upcomingDays: value['upcoming-days'] as int,
    showAssigned: value['show-assigned'] as bool,
    staleAfter: value['stale-after'] as int,
  );

  final List<String> visibleLists;
  final String visibleListsAccount;
  final int upcomingDays;
  final bool showAssigned;
  final int staleAfter;

  List<String> visibleListsFor(String? accountId) =>
      accountId == visibleListsAccount ? visibleLists : const [];
}
