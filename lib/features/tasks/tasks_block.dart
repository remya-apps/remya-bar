import 'dart:async';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_ui/remya_ui.dart';

import '../../l10n/l10n.dart';
import '../clock/calendar_dates.dart';
import '../../widgets/bar_setup_prompt.dart';
import '../../widgets/bar_undo.dart';
import '../../widgets/data_freshness.dart';
import '../clock/clock_card_controls.dart';
import '../google/google_links.dart';
import 'tasks_links.dart';
import 'tasks_preferences.dart';
import 'tasks_store.dart';

part 'tasks_rows.dart';

class TasksBlock extends StatefulWidget {
  const TasksBlock({
    super.key,
    required this.store,
    required this.preferences,
    required this.onSettings,
    required this.now,
    this.scrollable = true,
  });

  final TasksStore store;
  final TasksPreferences preferences;
  final VoidCallback onSettings;
  final DateTime now;
  final bool scrollable;

  @override
  State<TasksBlock> createState() => _TasksBlockState();
}

class _TasksBlockState extends State<TasksBlock> {
  final _rowsFocus = FocusScopeNode(traversalEdgeBehavior: .parentScope);
  final _scroll = ScrollController();
  Timer? _noticeTimer;
  String? _notice;
  String? _noticeAccount;
  bool _fade = false;
  bool _watching = false;

  TasksStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _watch();
  }

  @override
  void didUpdateWidget(TasksBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != _store) {
      if (_watching) oldWidget.store.setCardOpen(this, false);
      _watching = false;
      _watch();
    }
    if (oldWidget.scrollable != widget.scrollable) _fade = false;
  }

  void _watch() {
    final store = _store;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _store != store) return;
      _watching = true;
      store.setCardOpen(this, true);
    });
  }

  @override
  void dispose() {
    if (_watching) _store.setCardOpen(this, false);
    _scroll.dispose();
    _rowsFocus.dispose();
    _noticeTimer?.cancel();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.hasClients) _updateFade(_scroll.position);
  }

  void _updateFade(ScrollMetrics metrics) {
    final fade = metrics.extentAfter > 1;
    if (_fade != fade) setState(() => _fade = fade);
  }

  Future<void> _act(Future<void> Function() action, String fallback) async {
    final store = _store;
    final account = store.account?.accountId;
    try {
      await action();
    } on Object catch (error) {
      if (!mounted || _store != store || store.account?.accountId != account) {
        return;
      }
      _noticeTimer?.cancel();
      setState(() {
        _noticeAccount = account;
        _notice = error is TasksEditException ? error.message : fallback;
      });
      _noticeTimer = Timer(const Duration(seconds: 5), () {
        setState(() => _notice = null);
      });
    }
  }

  void _home() => unawaited(
    _act(
      () => openGoogleTasks(email: _store.account?.email),
      l10n.couldntOpenGoogleTasks,
    ),
  );

  void _refresh() => unawaited(_act(_store.retry, l10n.couldntSyncYourTasks));

  void _undoCompletion() {
    if (_store.undoTask == null) return;
    unawaited(_act(_store.undoCompletion, l10n.couldntUndo));
  }

  void _connect() =>
      unawaited(_act(_store.connect, l10n.couldntOpenGoogleSignIn));

  Widget? _banner() {
    final pending = _store.pendingCount;
    final signInPending = _store.account?.pending == true;
    final lastSync = _store.lastSync;
    final age = lastSync == null
        ? null
        : updatedAgo(widget.now.difference(lastSync));
    return switch (_store.state) {
      .offline => BarStatusBanner(
        message: pending == 0
            ? l10n.offline
            : l10n.offlinePending(count: pending),
        detail: age,
        icon: Icons.cloud_off_outlined,
        action: l10n.retry,
        onAction: _refresh,
        error: true,
      ),
      .authRequired => BarStatusBanner(
        message: l10n.reconnectToSyncYourChanges,
        detail: age,
        icon: Icons.lock_outline,
        action: l10n.retry,
        onAction: signInPending ? null : _connect,
        error: true,
      ),
      .error => BarStatusBanner(
        message: pending == 0
            ? l10n.couldntSync
            : l10n.couldntSyncYourChangesAreSavedOn,
        detail: age,
        icon: Icons.error_outline,
        action: l10n.retry,
        onAction: _refresh,
        error: true,
      ),
      .ready
          when isStale(lastSync, widget.now, widget.preferences.staleAfter) =>
        BarStatusBanner(
          message: l10n.showingSavedTasks,
          detail: age,
          icon: Icons.cloud_off_outlined,
          action: l10n.retry,
          onAction: _refresh,
        ),
      _ => null,
    };
  }

  List<Widget> _items() {
    final store = _store;
    if (store.state == .loading && store.lastSync == null) {
      return [const _TaskSkeleton()];
    }
    if (store.state == .disconnected) {
      final pending = store.account?.pending == true;
      final configured = store.account?.configured == true;
      return [
        BarSetupPrompt(
          inline: true,
          icon: Icons.task_alt_rounded,
          title: l10n.connectGoogleTasks,
          detail: pending
              ? l10n.finishSigningInInYourBrowser
              : configured
              ? l10n.seeYourTasksUnderTheClock
              : l10n.googleSignInIsUnavailableOnThis,
          action: pending ? l10n.cancelSignIn : l10n.connect,
          tonal: pending,
          onAction: pending
              ? () => unawaited(
                  _act(_store.cancelAuthorization, l10n.couldntCancelSignIn),
                )
              : configured
              ? _connect
              : null,
        ),
      ];
    }

    final preferences = widget.preferences;
    final today = calendarDay(widget.now);
    final visibleLists = preferences.visibleListsFor(store.account?.accountId);
    final groups = <_TaskGroup, List<GoogleTask>>{
      for (final group in _TaskGroup.values) group: [],
    };
    final workingOn = store.workingOnIds;
    for (final task in store.tasks) {
      if (task.deleted ||
          task.hidden ||
          (task.completed && !task.completionUndoable) ||
          (task.assigned && !preferences.showAssigned) ||
          (visibleLists.isNotEmpty && !visibleLists.contains(task.listId))) {
        continue;
      }
      final date = task.scheduled;
      final days = date == null
          ? null
          : calendarDay(date).difference(today).inDays;
      if (workingOn.contains(task.id)) {
        groups[_TaskGroup.workingOn]!.add(task);
      } else if (days == 0) {
        groups[_TaskGroup.today]!.add(task);
      } else if (days == null ||
          (days > 0 && days <= preferences.upcomingDays)) {
        groups[_TaskGroup.upcoming]!.add(task);
      } else if (days > preferences.upcomingDays) {
        groups[_TaskGroup.later]!.add(task);
      }
    }

    _sortByScheduled(groups[_TaskGroup.upcoming]!);
    _sortByScheduled(groups[_TaskGroup.later]!);

    final nonEmpty = groups.entries.where((group) => group.value.isNotEmpty);
    final local = MaterialLocalizations.of(context);
    final formats = RemyaFormats.of(context);
    final email = store.account?.email;
    final theme = Theme.of(context);
    return [
      for (final (index, MapEntry(key: group, value: rows))
          in nonEmpty.indexed) ...[
        if (index > 0) const SizedBox(height: 16),
        Semantics(
          header: true,
          child: Text(
            group.label,
            style: theme.textTheme.bodySmallEmphasized?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 18 / 13,
            ),
          ),
        ),
        const SizedBox(height: 8),
        for (final (index, task) in rows.indexed)
          _TaskRow(
            key: ValueKey(task.key),
            task: task,
            dueLabel: task.scheduled == null
                ? null
                : local.formatFullDate(task.scheduled!),
            dateLabel:
                (group == _TaskGroup.upcoming || group == _TaskGroup.later) &&
                    task.scheduled != null
                ? _dateLabel(task.scheduled!, today, group, formats)
                : null,
            first: index == 0,
            last: index == rows.length - 1,
            workingOn: group == _TaskGroup.workingOn,
            onBookmark: !task.completed
                ? () => unawaited(
                    _act(
                      () => store.toggleWorkingOn(task),
                      l10n.couldntUpdateWorkingOn,
                    ),
                  )
                : null,
            onComplete:
                !task.assigned && (!task.completed || task.completionUndoable)
                ? () => unawaited(
                    _act(
                      () => store.setCompleted(task, !task.completed),
                      l10n.couldntUpdateThisTask,
                    ),
                  )
                : null,
            onOpen: googleBrowserLink(task.webViewLink) == null
                ? null
                : () => unawaited(
                    _act(
                      () => openGoogleTask(task, email: email),
                      l10n.couldntOpenThisTask,
                    ),
                  ),
            onSource:
                !task.assigned || googleBrowserLink(task.sourceLink) == null
                ? null
                : () => unawaited(
                    _act(
                      () => openTaskSource(task, email: email),
                      l10n.couldntOpenTheSource,
                    ),
                  ),
          ),
      ],
    ];
  }

  Widget _list(List<Widget> items) {
    if (items.isEmpty) {
      if (_store.lastSync == null &&
          switch (_store.state) {
            .offline || .authRequired || .error => true,
            _ => false,
          }) {
        return const SizedBox.shrink();
      }
      return Center(
        child: Padding(
          padding: const .symmetric(vertical: 24),
          child: Text(
            l10n.noTasks,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    if (!widget.scrollable) {
      return Column(crossAxisAlignment: .stretch, children: items);
    }
    final keys = {for (final (index, item) in items.indexed) ?item.key: index};
    return ClockCardScrollFade(
      bottom: _fade,
      child: ClipRect(
        clipper: const _TaskListClip(),
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (notification) {
            if (notification.depth == 0) _updateFade(notification.metrics);
            return false;
          },
          child: ListView.builder(
            controller: _scroll,
            padding: const .only(bottom: 4),
            clipBehavior: .none,
            itemCount: items.length,
            findChildIndexCallback: (key) => keys[key],
            itemBuilder: (_, index) => items[index],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) {
      final banner = _banner();
      final colors = Theme.of(context).colorScheme;
      final notice = _noticeAccount == _store.account?.accountId
          ? _notice
          : null;
      final items = FocusScope(node: _rowsFocus, child: _list(_items()));
      final content = Column(
        mainAxisSize: widget.scrollable ? .max : .min,
        crossAxisAlignment: .stretch,
        spacing: 16,
        children: [
          ClockCardHeader(
            title: l10n.tasks,
            newTooltip: l10n.newTask,
            googleLabel: l10n.openInGoogleTasks,
            onNew: _home,
            onGoogle: _home,
            onRefresh: _refresh,
            onSettings: widget.onSettings,
          ),
          ?banner,
          if (notice != null)
            Semantics(
              liveRegion: true,
              child: Text(notice, style: TextStyle(color: colors.error)),
            ),
          if (widget.scrollable) Expanded(child: items) else items,
          if (_store.undoMessage case final message?)
            BarUndoBar(message: message, onUndo: _undoCompletion),
        ],
      );
      return CallbackShortcuts(
        bindings: {
          barUndoKey: _undoCompletion,
          const SingleActivator(LogicalKeyboardKey.keyN): _home,
          const SingleActivator(LogicalKeyboardKey.keyG): _home,
          const SingleActivator(LogicalKeyboardKey.keyR): _refresh,
        },
        child: Focus(autofocus: true, skipTraversal: true, child: content),
      );
    },
  );
}

class _TaskListClip extends CustomClipper<Rect> {
  const _TaskListClip();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(-4, 0, size.width + 4, size.height);

  @override
  bool shouldReclip(_TaskListClip oldClipper) => false;
}

enum _TaskGroup {
  workingOn,
  today,
  upcoming,
  later;

  String get label => switch (this) {
    .workingOn => l10n.workingOn,
    .today => l10n.today,
    .upcoming => l10n.upcoming,
    .later => l10n.later,
  };
}

void _sortByScheduled(List<GoogleTask> list) {
  final order = {for (final (index, task) in list.indexed) task.key: index};
  list.sort((a, b) {
    final due = switch ((a.scheduled, b.scheduled)) {
      (final a?, final b?) => a.compareTo(b),
      (null, null) => 0,
      (null, _) => 1,
      (_, null) => -1,
    };
    return due != 0 ? due : order[a.key]!.compareTo(order[b.key]!);
  });
}

String _dateLabel(
  DateTime due,
  DateTime today,
  _TaskGroup group,
  RemyaFormats formats,
) {
  if (group == _TaskGroup.upcoming) {
    final offset = calendarDay(due).difference(today).inDays;
    return DateFormat(
      offset <= 3 ? 'EEE' : 'EEE d',
      remyaIntlLocale,
    ).format(due);
  }
  return due.year == today.year
      ? formats.monthDay(due)
      : formats.shortDate(due);
}

class _TaskSkeleton extends StatelessWidget {
  const _TaskSkeleton();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHigh;
    return Semantics(
      label: l10n.loadingTasks,
      child: Column(
        spacing: 2,
        children: [
          for (var i = 0; i < 3; i++)
            SizedBox(
              width: double.infinity,
              height: 48,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: connectedClockRowRadius(
                    first: i == 0,
                    last: i == 2,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
