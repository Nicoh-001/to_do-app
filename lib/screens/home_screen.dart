import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../models/task.dart';
import '../widgets/task_tile.dart';

class HomeScreen extends StatefulWidget {
  final String username;
  const HomeScreen({super.key, required this.username});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}


class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  // Storage

  late Box _taskBox;
String get _username => widget.username;


  // Form controllers
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();
  final TextEditingController _tagCtrl = TextEditingController();

  // Form state
  DateTime? _selectedDate;
  TimeOfDay? _selectedTime;
  String _selectedPriority = 'Low';
  String _selectedRecurrence = 'none';
  int? _customIntervalDays;
  String? _selectedCategory;
  List<String> _tags = [];
  List<Map<String, dynamic>> _checklist = [];
  List<String> _attachments = [];

  // Search & sort
  String _searchQuery = '';
  String _sortBy = 'date'; // date | priority | category

  // Tabs
  late final TabController _tabController;

  // Notifications
  final FlutterLocalNotificationsPlugin _localNotifs = FlutterLocalNotificationsPlugin();
  AndroidNotificationChannel? _androidChannel;
  bool _tzInited = false;

@override
void initState() {
  super.initState();
  _tabController = TabController(length: 2, vsync: this);
  _initNotifications();
  _openUserBox();
}

Future<void> _openUserBox() async {
  final name = 'tasks_$_username';
  if (!Hive.isBoxOpen(name)) {
    await Hive.openBox(name);
  }
  _taskBox = Hive.box(name);
  setState(() {});
}

  
  // ---------------- NOTIFICATIONS ----------------

  Future<void> _initNotifications() async {
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidInit);
    await _localNotifs.initialize(initSettings);

    // Request iOS permissions (if running on iOS)
    await _localNotifs
        .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, badge: true, sound: true);

    // Android 13+ notification permission (runtime)
    if (Platform.isAndroid) {
      if (await Permission.notification.isDenied) {
        await Permission.notification.request();
      }
    }

    _androidChannel = const AndroidNotificationChannel(
      'task_reminders',
      'Task Reminders',
      description: 'Reminders for task due dates',
      importance: Importance.high,
      playSound: true,
      enableVibration: true,
    );

    await _localNotifs
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(_androidChannel!);
  }

  Future<void> _ensureTZInit() async {
    if (_tzInited) return;
    tzdata.initializeTimeZones();
    // Nairobi by default (user’s TZ). Change if you want dynamic device TZ.
    tz.setLocalLocation(tz.getLocation('Africa/Nairobi'));
    _tzInited = true;
  }

  Future<int?> _scheduleReminder(Task task) async {
    final due = task.dueDateTimeLocal();
    if (due == null) return null;

    await _ensureTZInit();
    final tzDue = tz.TZDateTime.from(due, tz.local);
    final id = tzDue.millisecondsSinceEpoch & 0x7fffffff;

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _androidChannel!.id,
        _androidChannel!.name,
        channelDescription: _androidChannel!.description,
        importance: Importance.high,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        icon: '@mipmap/ic_launcher',
      ),
    );

    await _localNotifs.zonedSchedule(
      id,
      'Task due: ${task.title}',
      (task.description ?? '').isEmpty ? 'Due now' : task.description,
      tzDue,
      details,
      uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      matchDateTimeComponents: null,
    );

    return id;
  }

  Future<void> _cancelReminderById(int? id) async {
    if (id == null) return;
    try {
      await _localNotifs.cancel(id);
    } catch (_) {}
  }

  // ---------------- CRUD ----------------

  Map<String, dynamic> _taskToMap(Task t) => t.toMap();

  Task _mapToTask(Map v) => Task.fromMap(v);

  Future<void> _addOrUpdateTask({int? key}) async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      _showSnack('Please enter a title');
      return;
    }

    final dueTimeStr = _selectedTime != null
        ? '${_selectedTime!.hour.toString().padLeft(2, '0')}:${_selectedTime!.minute.toString().padLeft(2, '0')}'
        : null;

    // If editing, preserve createdAt and cancel old notification
    DateTime? createdAt;
    int? existingNotifId;
    if (key != null) {
      final existing = Task.fromMap(Map<String, dynamic>.from(_taskBox.get(key)));
      createdAt = existing.createdAt;
      existingNotifId = existing.notificationId;
      await _cancelReminderById(existingNotifId);
    }

    var task = Task(
      title: title,
      description: _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
      dueDate: _selectedDate,
      dueTime: dueTimeStr,
      priority: _selectedPriority,
      recurrence: _selectedRecurrence,
      customIntervalDays: _selectedRecurrence == 'custom' ? _customIntervalDays : null,
      category: _selectedCategory,
      tags: _tags,
      checklist: _checklist,
      attachments: _attachments,
      isDone: false,
      isArchived: false,
      createdAt: createdAt,
      updatedAt: DateTime.now(),
    );

    if (key == null) {
      // Add first, then attach notificationId
      final newKey = await _taskBox.add(_taskToMap(task));
      try {
        final nid = await _scheduleReminder(task);
        if (nid != null) {
          task = task.copyWith(notificationId: nid);
          await _taskBox.put(newKey, _taskToMap(task));
        }
      } catch (_) {}
      _showSnack('Task added');
    } else {
      // Update base data
      await _taskBox.put(key, _taskToMap(task));
      // Reschedule
      try {
        final nid = await _scheduleReminder(task);
        if (nid != null) {
          task = task.copyWith(notificationId: nid);
          await _taskBox.put(key, _taskToMap(task));
        }
      } catch (_) {}
      _showSnack('Task updated');
    }

    _clearForm();
    if (mounted) Navigator.of(context).maybePop();
  }

  void _toggleDone(int key, Map value) async {
    var t = Task.fromMap(Map<String, dynamic>.from(value));

    // If marking complete and has recurrence, roll to next due date instead
    if (!t.isDone && t.recurrence != 'none') {
      final next = t.nextRecurrenceDate();
      var updated = t.copyWith(
        dueDate: next,
        isDone: false,
        updatedAt: DateTime.now(),
      );
      // cancel previous
      await _cancelReminderById(t.notificationId);
      // schedule next
      try {
        final nid = await _scheduleReminder(updated);
        updated = updated.copyWith(notificationId: nid);
      } catch (_) {}
      await _taskBox.put(key, updated.toMap());
      _showSnack('Repeated for next ${t.recurrence}');
      return;
    }

    if (!t.isDone) {
      // Completing -> cancel alarm
      await _cancelReminderById(t.notificationId);
    } else {
      // Un-completing -> reschedule if due exists
      try {
        final nid = await _scheduleReminder(t);
        t = t.copyWith(notificationId: nid);
      } catch (_) {}
    }

    final updated = t.copyWith(
      isDone: !t.isDone,
      isArchived: (!t.isDone && t.recurrence == 'none') ? true : t.isArchived,
      updatedAt: DateTime.now(),
    );
    await _taskBox.put(key, updated.toMap());
  }

  void _deleteTask(int key) async {
    final existing = _taskBox.get(key);
    if (existing != null) {
      final t = Task.fromMap(Map<String, dynamic>.from(existing));
      await _cancelReminderById(t.notificationId);
    }
    await _taskBox.delete(key);
    _showSnack('Task deleted');
  }

  // ---------------- FILTER / SORT / SEARCH ----------------

  List<MapEntry<int, Map<String, dynamic>>> _entries() {
    final List<MapEntry<int, Map<String, dynamic>>> list = [];
    for (int i = 0; i < _taskBox.length; i++) {
      final key = _taskBox.keyAt(i) as int;
      final value = Map<String, dynamic>.from(_taskBox.getAt(i));
      list.add(MapEntry(key, value));
    }
    return list;
  }

  List<MapEntry<int, Map<String, dynamic>>> _filteredSortedEntries(bool archived) {
    final q = _searchQuery.toLowerCase();

    final filtered = _entries().where((e) {
      final t = _mapToTask(e.value);
      if (t.isArchived != archived) return false;

      if (q.isNotEmpty) {
        final hay = [
          t.title,
          t.description ?? '',
          t.category ?? '',
          ...t.tags,
        ].join(' ').toLowerCase();
        if (!hay.contains(q)) return false;
      }

      return true;
    }).toList();

    // Sort
    filtered.sort((a, b) {
      final ta = _mapToTask(a.value);
      final tb = _mapToTask(b.value);

      switch (_sortBy) {
        case 'priority':
          int ord(String p) => p == 'High' ? 3 : (p == 'Medium' ? 2 : 1);
          return ord(tb.priority).compareTo(ord(ta.priority));
        case 'category':
          return (ta.category ?? '').toLowerCase().compareTo((tb.category ?? '').toLowerCase());
        default: // date
          final ad = ta.dueDateTimeLocal() ?? DateTime(2100);
          final bd = tb.dueDateTimeLocal() ?? DateTime(2100);
          return ad.compareTo(bd);
      }
    });

    return filtered;
  }

  // ---------------- UI HELPERS ----------------

  void _clearForm() {
    _titleCtrl.clear();
    _descCtrl.clear();
    _selectedDate = null;
    _selectedTime = null;
    _selectedPriority = 'Low';
    _selectedRecurrence = 'none';
    _customIntervalDays = null;
    _selectedCategory = null;
    _tags = [];
    _checklist = [];
    _attachments = [];
    _tagCtrl.clear();
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ---------------- PICKERS ----------------

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (picked != null) setState(() => _selectedDate = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _selectedTime ?? TimeOfDay.now(),
    );
    if (picked != null) setState(() => _selectedTime = picked);
  }

  Future<void> _pickAttachments() async {
    final res = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (res != null) {
      final paths = res.paths.whereType<String>().toList();
      setState(() => _attachments.addAll(paths));
    }
  }

  // ---------------- ADD / EDIT SHEET ----------------

  void _openTaskDialog({int? key, Map<String, dynamic>? existing}) {
    _clearForm();

    if (existing != null) {
      final t = Task.fromMap(existing);
      _titleCtrl.text = t.title;
      _descCtrl.text = t.description ?? '';
      _selectedDate = t.dueDate;
      if (t.dueTime != null && t.dueTime!.contains(':')) {
        final parts = t.dueTime!.split(':');
        _selectedTime = TimeOfDay(
          hour: int.tryParse(parts[0]) ?? 0,
          minute: int.tryParse(parts[1]) ?? 0,
        );
      }
      _selectedPriority = t.priority;
      _selectedRecurrence = t.recurrence;
      _customIntervalDays = t.customIntervalDays;
      _selectedCategory = t.category;
      _tags = List<String>.from(t.tags);
      _checklist =
          List<Map<String, dynamic>>.from(t.checklist.map((e) => Map<String, dynamic>.from(e)));
      _attachments = List<String>.from(t.attachments);
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        final media = MediaQuery.of(ctx);
        return Padding(
          padding: EdgeInsets.only(
            bottom: media.viewInsets.bottom + 12,
            left: 16,
            right: 16,
            top: 8,
          ),
          child: SingleChildScrollView(
            child: Column(
              children: [
                Text(key == null ? 'Add Task' : 'Edit Task',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                TextField(
                  controller: _titleCtrl,
                  decoration:
                      const InputDecoration(labelText: 'Title *', prefixIcon: Icon(Icons.title)),
                  textInputAction: TextInputAction.next,
                ),
                TextField(
                  controller: _descCtrl,
                  decoration:
                      const InputDecoration(labelText: 'Description', prefixIcon: Icon(Icons.notes)),
                  maxLines: 3,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickDate,
                        icon: const Icon(Icons.calendar_today),
                        label: Text(
                          _selectedDate == null
                              ? 'Pick date'
                              : DateFormat('EEE, MMM d, yyyy').format(_selectedDate!),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickTime,
                        icon: const Icon(Icons.access_time),
                        label: Text(
                            _selectedTime == null ? 'Pick time' : _selectedTime!.format(context)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _selectedPriority,
                        decoration: const InputDecoration(labelText: 'Priority'),
                        items: const [
                          DropdownMenuItem(value: 'Low', child: Text('Low')),
                          DropdownMenuItem(value: 'Medium', child: Text('Medium')),
                          DropdownMenuItem(value: 'High', child: Text('High')),
                        ],
                        onChanged: (v) => setState(() => _selectedPriority = v ?? 'Low'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _selectedRecurrence,
                        decoration: const InputDecoration(labelText: 'Repeat'),
                        items: const [
                          DropdownMenuItem(value: 'none', child: Text('None')),
                          DropdownMenuItem(value: 'daily', child: Text('Daily')),
                          DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
                          DropdownMenuItem(value: 'monthly', child: Text('Monthly')),
                          DropdownMenuItem(value: 'custom', child: Text('Custom…')),
                        ],
                        onChanged: (v) => setState(() => _selectedRecurrence = v ?? 'none'),
                      ),
                    ),
                  ],
                ),
                if (_selectedRecurrence == 'custom') ...[
                  const SizedBox(height: 8),
                  TextFormField(
                    initialValue: _customIntervalDays?.toString() ?? '',
                    decoration: const InputDecoration(
                      labelText: 'Custom interval (days)',
                      prefixIcon: Icon(Icons.repeat),
                    ),
                    keyboardType: TextInputType.number,
                    onChanged: (v) => _customIntervalDays = int.tryParse(v),
                  ),
                ],
                const SizedBox(height: 8),
                TextFormField(
                  initialValue: _selectedCategory ?? '',
                  decoration: const InputDecoration(
                    labelText: 'Category (e.g., Work, Home)',
                    prefixIcon: Icon(Icons.folder),
                  ),
                  onChanged: (v) => _selectedCategory = v.trim().isEmpty ? null : v.trim(),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _tagCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Add tag',
                          prefixIcon: Icon(Icons.tag),
                        ),
                        onSubmitted: (v) {
                          final t = v.trim();
                          if (t.isNotEmpty) {
                            setState(() {
                              _tags.add(t);
                              _tagCtrl.clear();
                            });
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: () {
                        final t = _tagCtrl.text.trim();
                        if (t.isNotEmpty) {
                          setState(() {
                            _tags.add(t);
                            _tagCtrl.clear();
                          });
                        }
                      },
                      icon: const Icon(Icons.add_circle),
                    ),
                  ],
                ),
                if (_tags.isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 6,
                      children: _tags
                          .map((t) => Chip(
                                label: Text(t),
                                onDeleted: () => setState(() => _tags.remove(t)),
                              ))
                          .toList(),
                    ),
                  ),
                const SizedBox(height: 8),
                // Checklist editor
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Checklist', style: TextStyle(fontWeight: FontWeight.w600)),
                    TextButton.icon(
                      onPressed: () => setState(() => _checklist.add({'text': '', 'done': false})),
                      icon: const Icon(Icons.add),
                      label: const Text('Add item'),
                    ),
                  ],
                ),
                ..._checklist.asMap().entries.map((e) {
                  final idx = e.key;
                  final item = e.value;
                  return Row(
                    children: [
                      Checkbox(
                        value: (item['done'] ?? false) == true,
                        onChanged: (v) => setState(() => _checklist[idx]['done'] = v ?? false),
                      ),
                      Expanded(
                        child: TextFormField(
                          initialValue: item['text'] ?? '',
                          decoration: const InputDecoration(hintText: 'Checklist item'),
                          onChanged: (v) => _checklist[idx]['text'] = v,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() => _checklist.removeAt(idx)),
                      ),
                    ],
                  );
                }),
                const SizedBox(height: 8),
                // Attachments
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Attachments', style: TextStyle(fontWeight: FontWeight.w600)),
                    TextButton.icon(
                      onPressed: _pickAttachments,
                      icon: const Icon(Icons.attach_file),
                      label: const Text('Pick files'),
                    ),
                  ],
                ),
                if (_attachments.isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Column(
                      children: _attachments
                          .map((p) => Row(
                                children: [
                                  const Icon(Icons.insert_drive_file, size: 18),
                                  const SizedBox(width: 6),
                                  Expanded(
                                      child:
                                          Text(p, maxLines: 1, overflow: TextOverflow.ellipsis)),
                                  IconButton(
                                    icon: const Icon(Icons.close),
                                    onPressed: () => setState(() => _attachments.remove(p)),
                                  ),
                                ],
                              ))
                          .toList(),
                    ),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          _clearForm();
                          Navigator.of(context).pop();
                        },
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => _addOrUpdateTask(key: key),
                        child: Text(key == null ? 'Add Task' : 'Save Changes'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
  }

  // ---------------- BUILD ----------------

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('To-Do'),
          bottom: TabBar(
            controller: _tabController,
            tabs: const [
              Tab(text: 'Active'),
              Tab(text: 'History'),
            ],
          ),
          actions: [
            // Search
            IconButton(
              icon: const Icon(Icons.search),
              onPressed: () async {
                final q = await showSearch<String?>(
                  context: context,
                  delegate: _TaskSearchDelegate(initialQuery: _searchQuery),
                );
                if (q != null) setState(() => _searchQuery = q);
              },
            ),
            PopupMenuButton<String>(
              tooltip: 'Sort',
              onSelected: (v) => setState(() => _sortBy = v),
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'date', child: Text('Sort by Due Date')),
                PopupMenuItem(value: 'priority', child: Text('Sort by Priority')),
                PopupMenuItem(value: 'category', child: Text('Sort by Category')),
              ],
              icon: const Icon(Icons.sort),
            ),
          ],
        ),
        body: ValueListenableBuilder(
          valueListenable: _taskBox.listenable(),
          builder: (context, box, _) {
            final active = _filteredSortedEntries(false);
            final archived = _filteredSortedEntries(true);

            return TabBarView(
              controller: _tabController,
              children: [
                _buildList(active, emptyText: 'No active tasks. Add one!'),
                _buildList(archived, emptyText: 'No history yet.'),
              ],
            );
          },
        ),
        floatingActionButton: FloatingActionButton.extended(
          icon: const Icon(Icons.add),
          label: const Text('Add Task'),
          onPressed: () => _openTaskDialog(),
        ),
      ),
    );
  }

  Widget _buildList(List<MapEntry<int, Map<String, dynamic>>> entries, {required String emptyText}) {
    if (entries.isEmpty) {
      return Center(child: Text(emptyText));
    }
    return ListView.builder(
      itemCount: entries.length,
      itemBuilder: (context, i) {
        final key = entries[i].key;
        final value = entries[i].value;
        final task = _mapToTask(value);

        return Dismissible(
          key: ValueKey(key),
          background: Container(
            color: Colors.green,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.only(left: 16),
            child: const Icon(Icons.check, color: Colors.white),
          ),
          secondaryBackground: Container(
            color: Colors.red,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 16),
            child: const Icon(Icons.delete, color: Colors.white),
          ),
          confirmDismiss: (direction) async {
            if (direction == DismissDirection.startToEnd) {
              _toggleDone(key, value); // complete or recur
              return false; // keep item (UI will rebuild from listenable)
            } else {
              _deleteTask(key);
              return true;
            }
          },
          child: TaskTile(
            task: task,
            onChanged: (_) => _toggleDone(key, value),
            onDelete: () => _deleteTask(key),
            onEdit: () => _openTaskDialog(key: key, existing: Map<String, dynamic>.from(value)),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _tagCtrl.dispose();
    super.dispose();
  }
}

// ---------------- SEARCH DELEGATE ----------------

class _TaskSearchDelegate extends SearchDelegate<String?> {
  _TaskSearchDelegate({String? initialQuery}) {
    query = initialQuery ?? '';
  }

  @override
  List<Widget>? buildActions(BuildContext context) {
    return [
      if (query.isNotEmpty)
        IconButton(onPressed: () => query = '', icon: const Icon(Icons.clear)),
    ];
  }

  @override
  Widget? buildLeading(BuildContext context) {
    return IconButton(onPressed: () => close(context, null), icon: const Icon(Icons.arrow_back));
  }

  @override
  Widget buildResults(BuildContext context) {
    close(context, query);
    return const SizedBox.shrink();
  }

  @override
  Widget buildSuggestions(BuildContext context) {
    return const SizedBox.shrink();
  }
}
