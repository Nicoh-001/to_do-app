import 'dart:convert';

import 'package:intl/intl.dart';

import '../services/notification_service.dart';

class Task {
  String title;
  String? description;
  DateTime? dueDate;
  String? dueTime; // "HH:mm"
  String priority;
  String recurrence;
  int? customIntervalDays;
  String? category;
  List<String> tags;
  List<Map<String, dynamic>> checklist;
  List<String> attachments;
  bool isDone;
  bool isArchived;
  int? notificationId; // <-- for cancel/reschedule
  DateTime createdAt;
  DateTime updatedAt;

  Task({
    required this.title,
    this.description,
    this.dueDate,
    this.dueTime,
    this.priority = 'Low',
    this.recurrence = 'none',
    this.customIntervalDays,
    this.category,
    List<String>? tags,
    List<Map<String, dynamic>>? checklist,
    List<String>? attachments,
    this.isDone = false,
    this.isArchived = false,
    this.notificationId,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : tags = tags ?? <String>[],
        checklist = checklist ?? <Map<String, dynamic>>[],
        attachments = attachments ?? <String>[],
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  factory Task.fromMap(Map map) {
    return Task(
      title: map['title'] ?? '',
      description: map['description'],
      dueDate: map['dueDate'] != null ? DateTime.tryParse(map['dueDate']) : null,
      dueTime: map['dueTime'],
      priority: map['priority'] ?? 'Low',
      recurrence: map['recurrence'] ?? 'none',
      customIntervalDays: map['customIntervalDays'],
      category: map['category'],
      tags: (map['tags'] is List) ? List<String>.from(map['tags']) : <String>[],
      checklist: (map['checklist'] is List)
          ? List<Map<String, dynamic>>.from(
              (map['checklist'] as List).map((e) => Map<String, dynamic>.from(e)))
          : <Map<String, dynamic>>[],
      attachments: (map['attachments'] is List)
          ? List<String>.from(map['attachments'])
          : <String>[],
      isDone: map['isDone'] ?? false,
      isArchived: map['isArchived'] ?? false,
      notificationId: (map['notificationId'] is int)
          ? map['notificationId'] as int
          : int.tryParse((map['notificationId'] ?? '').toString()),
      createdAt: map['createdAt'] != null
          ? DateTime.tryParse(map['createdAt'])
          : DateTime.now(),
      updatedAt: map['updatedAt'] != null
          ? DateTime.tryParse(map['updatedAt'])
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'title': title,
      'description': description,
      'dueDate': dueDate?.toIso8601String(),
      'dueTime': dueTime,
      'priority': priority,
      'recurrence': recurrence,
      'customIntervalDays': customIntervalDays,
      'category': category,
      'tags': List<String>.from(tags),
      'checklist': checklist.map((e) => Map<String, dynamic>.from(e)).toList(),
      'attachments': List<String>.from(attachments),
      'isDone': isDone,
      'isArchived': isArchived,
      'notificationId': notificationId,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  Task copyWith({
    String? title,
    String? description,
    DateTime? dueDate,
    String? dueTime,
    String? priority,
    String? recurrence,
    int? customIntervalDays,
    String? category,
    List<String>? tags,
    List<Map<String, dynamic>>? checklist,
    List<String>? attachments,
    bool? isDone,
    bool? isArchived,
    int? notificationId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Task(
      title: title ?? this.title,
      description: description ?? this.description,
      dueDate: dueDate ?? this.dueDate,
      dueTime: dueTime ?? this.dueTime,
      priority: priority ?? this.priority,
      recurrence: recurrence ?? this.recurrence,
      customIntervalDays: customIntervalDays ?? this.customIntervalDays,
      category: category ?? this.category,
      tags: tags ?? List<String>.from(this.tags),
      checklist: checklist ??
          List<Map<String, dynamic>>.from(
            this.checklist.map((e) => Map<String, dynamic>.from(e)),
          ),
      attachments: attachments ?? List<String>.from(this.attachments),
      isDone: isDone ?? this.isDone,
      isArchived: isArchived ?? this.isArchived,
      notificationId: notificationId ?? this.notificationId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  bool get hasDueDateTime {
    if (dueDate == null) return false;
    if (dueTime == null || dueTime!.trim().isEmpty) return false;
    return dueTime!.contains(':') && dueTime!.length >= 4;
  }

  DateTime? dueDateTimeLocal() {
    if (!hasDueDateTime) return null;
    final parts = dueTime!.split(':');
    final h = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 0;
    return DateTime(
      dueDate!.year,
      dueDate!.month,
      dueDate!.day,
      h,
      m,
    );
  }

  bool get isOverdue {
    final dt = dueDateTimeLocal();
    if (dt == null) return false;
    return DateTime.now().isAfter(dt) && !isDone && !isArchived;
  }

  String get dueDateTimeFormatted {
    final dt = dueDateTimeLocal();
    if (dt == null) return '';
    return DateFormat('EEE, d MMM • HH:mm').format(dt);
  }

  DateTime? nextRecurrenceDate() {
    if (dueDate == null) return null;
    switch (recurrence) {
      case 'daily':
        return dueDate!.add(const Duration(days: 1));
      case 'weekly':
        return dueDate!.add(const Duration(days: 7));
      case 'monthly':
        return DateTime(dueDate!.year, dueDate!.month + 1, dueDate!.day);
      case 'custom':
        final days = customIntervalDays ?? 0;
        return days > 0 ? dueDate!.add(Duration(days: days)) : null;
      default:
        return null;
    }
  }

  /// Generate a unique notification ID
  static int generateNotificationId() {
    return DateTime.now().millisecondsSinceEpoch.remainder(100000);
  }

  /// Schedule a notification for this task
  Future<void> scheduleAlarm() async {
    final dt = dueDateTimeLocal();
    if (dt == null) return;
    notificationId = generateNotificationId();
    await NotificationService.scheduleAlarm(
      id: notificationId!,
      title: title,
      body: description ?? '',
      scheduledTime: dt,
    );
  }

  /// Cancel the notification for this task
  Future<void> cancelAlarm() async {
    if (notificationId != null) {
      await NotificationService.cancelAlarm(notificationId!);
      notificationId = null;
    }
  }

  @override
  String toString() => jsonEncode(toMap());
}
