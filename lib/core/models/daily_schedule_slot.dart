/// Single block in the zero-decision daily protocol for the 90-day plan.
class DailyScheduleSlot {
  const DailyScheduleSlot({
    required this.id,
    required this.title,
    required this.timeWindow,
    required this.modeLabel,
    required this.actionSummary,
    required this.presetConfig,
    required this.isCore,
    required this.order,
  });

  final String id;
  final String title;
  final String timeWindow;
  final String modeLabel;
  final String actionSummary;
  final String presetConfig;
  final bool isCore;
  final int order;

  static const String coreMorningId = 'core_morning';
  static const String coreCommuteId = 'core_commute';
  static const String coreMiddayId = 'core_midday';
  static const String coreEveningId = 'core_evening';

  static const List<DailyScheduleSlot> defaultCoreSlots = [
    DailyScheduleSlot(
      id: coreMorningId,
      title: 'Poranek: Rozruch & Shadowing',
      timeWindow: '07:00 - 07:30',
      modeLabel: 'Shadowing (Autopilot)',
      actionSummary:
          'ZAKAZ Active Recall rano! Zalanie ucha dźwiękiem podczas mycia zębów i kawy.',
      presetConfig: 'Shadowing | Reps: 2x-3x | Pause: 1.5s | Tekst odsłonięty',
      isCore: true,
      order: 0,
    ),
    DailyScheduleSlot(
      id: coreCommuteId,
      title: 'Dojazd / Przemieszczanie się',
      timeWindow: '08:00 - 08:40',
      modeLabel: 'Audio Hands-Free',
      actionSummary:
          'Głośne powtarzanie w aucie lub ciche powtarzanie w myślach w transporcie.',
      presetConfig: 'Shadowing | Reps: 1x | Pause: 1.0s',
      isCore: true,
      order: 1,
    ),
    DailyScheduleSlot(
      id: coreMiddayId,
      title: 'Przerwa w ciągu dnia / Obiad',
      timeWindow: '13:00 - 13:20',
      modeLabel: 'Active Recall Sprint (10-15 min)',
      actionSummary:
          'Mózg na obrotach. Tłumacz z pamięci na głos przed odsłonięciem odpowiedzi.',
      presetConfig: 'Recall | Think Time: 2.0s-2.5s',
      isCore: true,
      order: 2,
    ),
    DailyScheduleSlot(
      id: coreEveningId,
      title: 'Wieczór przed snem',
      timeWindow: '21:30 - 22:15',
      modeLabel: 'Główny Trening & Słabe Punkty',
      actionSummary:
          'Active Recall + filtr trudnych zdań (<4★) z Reps 5x. Nocna konsolidacja pamięci.',
      presetConfig: 'Recall + filtr słabych zdań | Reps: 5x',
      isCore: true,
      order: 3,
    ),
  ];

  /// Allowed task types when adding a custom break slot.
  static const String customTypeShortShadowing =
      'Krótki Shadowing (Autopilot)';
  static const String customTypeRecallSprint = 'Active Recall Sprint (10 min)';

  static const List<String> allowedCustomTaskTypes = [
    customTypeShortShadowing,
    customTypeRecallSprint,
  ];

  DailyScheduleSlot copyWith({
    String? id,
    String? title,
    String? timeWindow,
    String? modeLabel,
    String? actionSummary,
    String? presetConfig,
    bool? isCore,
    int? order,
  }) {
    return DailyScheduleSlot(
      id: id ?? this.id,
      title: title ?? this.title,
      timeWindow: timeWindow ?? this.timeWindow,
      modeLabel: modeLabel ?? this.modeLabel,
      actionSummary: actionSummary ?? this.actionSummary,
      presetConfig: presetConfig ?? this.presetConfig,
      isCore: isCore ?? this.isCore,
      order: order ?? this.order,
    );
  }

  factory DailyScheduleSlot.fromMap(Map<String, dynamic> map) {
    return DailyScheduleSlot(
      id: map['id'] as String? ?? '',
      title: map['title'] as String? ?? '',
      timeWindow: map['timeWindow'] as String? ?? '',
      modeLabel: map['modeLabel'] as String? ?? '',
      actionSummary: map['actionSummary'] as String? ?? '',
      presetConfig: map['presetConfig'] as String? ?? '',
      isCore: map['isCore'] as bool? ?? false,
      order: map['order'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'timeWindow': timeWindow,
      'modeLabel': modeLabel,
      'actionSummary': actionSummary,
      'presetConfig': presetConfig,
      'isCore': isCore,
      'order': order,
    };
  }

  /// Builds a user-defined break block from the modal form.
  static DailyScheduleSlot customFromForm({
    required String id,
    required String title,
    required String timeWindow,
    required String taskType,
    required int order,
  }) {
    switch (taskType) {
      case customTypeRecallSprint:
        return DailyScheduleSlot(
          id: id,
          title: title,
          timeWindow: timeWindow,
          modeLabel: customTypeRecallSprint,
          actionSummary:
              'Mówi na głos z pamięci. Odsłoń odpowiedź dopiero po próbie.',
          presetConfig: 'Recall | Think Time: 2.0s | Tekst ukryty',
          isCore: false,
          order: order,
        );
      case customTypeShortShadowing:
      default:
        return DailyScheduleSlot(
          id: id,
          title: title,
          timeWindow: timeWindow,
          modeLabel: 'Shadowing (Autopilot)',
          actionSummary:
              'Włóż słuchawki, włącz Play, nie analizuj gramatyki.',
          presetConfig: 'Shadowing | Reps: 2x | Pause: 1.5s | Tekst odsłonięty',
          isCore: false,
          order: order,
        );
    }
  }

  /// Parses the start of [timeWindow] (e.g. `07:00 - 07:30`) for sorting.
  static int startMinutesFromTimeWindow(String timeWindow) {
    final match = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(timeWindow.trim());
    if (match == null) return 0;
    final hour = (int.tryParse(match.group(1) ?? '') ?? 0).clamp(0, 23);
    final minute = (int.tryParse(match.group(2) ?? '') ?? 0).clamp(0, 59);
    return hour * 60 + minute;
  }

  /// Parses the end of [timeWindow] (e.g. `07:00 - 07:30` -> `450`).
  /// If no second timestamp exists, defaults to `start + 30` minutes.
  static int endMinutesFromTimeWindow(String timeWindow) {
    final matches =
        RegExp(r'(\d{1,2}):(\d{2})').allMatches(timeWindow.trim()).toList();
    if (matches.isEmpty) return 30;
    if (matches.length == 1) {
      return (startMinutesFromTimeWindow(timeWindow) + 30).clamp(0, 24 * 60);
    }
    final last = matches.last;
    final hour = (int.tryParse(last.group(1) ?? '') ?? 0).clamp(0, 23);
    final minute = (int.tryParse(last.group(2) ?? '') ?? 0).clamp(0, 59);
    final end = hour * 60 + minute;
    final start = startMinutesFromTimeWindow(timeWindow);
    return end >= start ? end : (start + 30).clamp(0, 24 * 60);
  }

  /// Classifies the slot into one of the semantic daily windows.
  ScheduleSlotKind get slotKind {
    switch (id) {
      case coreMorningId:
        return ScheduleSlotKind.morning;
      case coreCommuteId:
        return ScheduleSlotKind.commute;
      case coreMiddayId:
        return ScheduleSlotKind.midday;
      case coreEveningId:
        return ScheduleSlotKind.evening;
    }
    final lower = '$title $modeLabel'.toLowerCase();
    if (lower.contains('poran') || lower.contains('morning')) {
      return ScheduleSlotKind.morning;
    }
    if (lower.contains('dojazd') || lower.contains('commute')) {
      return ScheduleSlotKind.commute;
    }
    if (lower.contains('obiad') ||
        lower.contains('połud') ||
        lower.contains('midday')) {
      return ScheduleSlotKind.midday;
    }
    if (lower.contains('wiecz') || lower.contains('evening')) {
      return ScheduleSlotKind.evening;
    }
    return ScheduleSlotKind.custom;
  }

  /// Resolves the active (or nearest relevant) schedule slot for [nowLocal],
  /// handling gaps between explicit slot windows safely.
  static ActiveScheduleResolution resolveActiveSlot(
    List<DailyScheduleSlot> slots,
    DateTime nowLocal,
  ) {
    final effective = sortedByTime(slots.isEmpty ? defaultCoreSlots : slots);
    final nowMinutes = nowLocal.hour * 60 + nowLocal.minute;

    // 1. Exact window match
    for (final slot in effective) {
      final start = startMinutesFromTimeWindow(slot.timeWindow);
      final end = endMinutesFromTimeWindow(slot.timeWindow);
      if (nowMinutes >= start && nowMinutes <= end) {
        return ActiveScheduleResolution(
          slot: slot,
          kind: slot.slotKind,
          isExactWindowMatch: true,
        );
      }
    }

    // 2. Gap handling: if before first slot, attach to first slot; otherwise
    // choose the most recently started slot if within its semantic phase, or
    // the upcoming slot if closer.
    DailyScheduleSlot? previous;
    DailyScheduleSlot? next;
    for (final slot in effective) {
      final start = startMinutesFromTimeWindow(slot.timeWindow);
      if (start <= nowMinutes) {
        previous = slot;
      } else {
        next ??= slot;
      }
    }

    if (previous == null) {
      final first = effective.first;
      return ActiveScheduleResolution(
        slot: first,
        kind: first.slotKind,
        isExactWindowMatch: false,
      );
    }

    if (next == null) {
      return ActiveScheduleResolution(
        slot: previous,
        kind: previous.slotKind,
        isExactWindowMatch: false,
      );
    }

    final prevEnd = endMinutesFromTimeWindow(previous.timeWindow);
    final nextStart = startMinutesFromTimeWindow(next.timeWindow);
    final distToPrev = (nowMinutes - prevEnd).abs();
    final distToNext = (nextStart - nowMinutes).abs();

    // If we are still before midday and previous was morning/commute, keep morning phase
    final chosen = distToNext < distToPrev ? next : previous;
    return ActiveScheduleResolution(
      slot: chosen,
      kind: chosen.slotKind,
      isExactWindowMatch: false,
    );
  }

  /// Determines whether [nowLocal] falls inside the morning no-Recall lock
  /// window based on the user's configured morning/commute slots (with fallback
  /// `06:00–12:00`).
  static bool isMorningWindow(
    List<DailyScheduleSlot> slots,
    DateTime nowLocal,
  ) {
    final nowMinutes = nowLocal.hour * 60 + nowLocal.minute;
    final effective = sortedByTime(slots.isEmpty ? defaultCoreSlots : slots);

    DailyScheduleSlot? morningSlot;
    DailyScheduleSlot? middaySlot;
    for (final slot in effective) {
      if (slot.slotKind == ScheduleSlotKind.morning) {
        morningSlot ??= slot;
      } else if (slot.slotKind == ScheduleSlotKind.midday) {
        middaySlot ??= slot;
      }
    }

    if (morningSlot != null) {
      final morningStart = startMinutesFromTimeWindow(morningSlot.timeWindow);
      final morningEnd = endMinutesFromTimeWindow(morningSlot.timeWindow);
      // Include explicit morning slot window and pre-midday morning phase
      // bounded by the configured midday start (or 12:00 fallback).
      final middayStart = middaySlot != null
          ? startMinutesFromTimeWindow(middaySlot.timeWindow)
          : 12 * 60;
      final upperBound = middayStart > morningEnd
          ? middayStart.clamp(morningEnd, 12 * 60)
          : morningEnd;
      final lowerBound = morningStart < 6 * 60 ? morningStart : 6 * 60;
      return nowMinutes >= lowerBound && nowMinutes < upperBound;
    }

    // Fallback when user removed/renamed the morning slot
    return nowMinutes >= 6 * 60 && nowMinutes < 12 * 60;
  }

  static List<DailyScheduleSlot> sortedByTime(
    Iterable<DailyScheduleSlot> slots,
  ) {
    final list = List<DailyScheduleSlot>.from(slots);
    list.sort((a, b) {
      final byTime = startMinutesFromTimeWindow(a.timeWindow)
          .compareTo(startMinutesFromTimeWindow(b.timeWindow));
      if (byTime != 0) return byTime;
      return a.order.compareTo(b.order);
    });
    return list;
  }
}

/// Semantic category for a [DailyScheduleSlot].
enum ScheduleSlotKind {
  morning,
  commute,
  midday,
  evening,
  custom,
}

/// Result of resolving which schedule slot applies at a given local timestamp.
class ActiveScheduleResolution {
  const ActiveScheduleResolution({
    required this.slot,
    required this.kind,
    required this.isExactWindowMatch,
  });

  final DailyScheduleSlot slot;
  final ScheduleSlotKind kind;
  final bool isExactWindowMatch;
}

