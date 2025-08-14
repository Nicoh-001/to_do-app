// lib/widgets/task_tile.dart
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/task.dart';

class TaskTile extends StatelessWidget {
  final Task task;
  final ValueChanged<bool?> onChanged;
  final VoidCallback onDelete;
  final VoidCallback onEdit;

  const TaskTile({
    super.key,
    required this.task,
    required this.onChanged,
    required this.onDelete,
    required this.onEdit,
  });

  Color _priorityColor(String p) {
    switch (p) {
      case 'High':
        return Colors.red;
      case 'Medium':
        return Colors.orange;
      default:
        return Colors.green;
    }
  }

  IconData _priorityIcon(String p) {
    switch (p) {
      case 'High':
        return Icons.priority_high;
      case 'Medium':
        return Icons.trending_up;
      default:
        return Icons.low_priority;
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final dueDT = task.dueDateTimeLocal();
    final overdue = (dueDT != null && !task.isDone && dueDT.isBefore(now));

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      elevation: 2,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        leading: Checkbox(
          value: task.isDone,
          onChanged: onChanged,
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                task.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  decoration: task.isDone ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
            const SizedBox(width: 8),
            if (task.priority.isNotEmpty)
              Tooltip(
                message: 'Priority: ${task.priority}',
                child: Icon(
                  _priorityIcon(task.priority),
                  size: 18,
                  color: _priorityColor(task.priority),
                ),
              ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (task.description != null && task.description!.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4.0, bottom: 6.0),
                child: Text(
                  task.description!.trim(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.black87),
                ),
              ),
            Wrap(
              spacing: 8,
              runSpacing: -8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (dueDT != null)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(DateFormat('EEE, MMM d • HH:mm').format(dueDT)),
                    avatar: Icon(
                      Icons.schedule,
                      size: 16,
                      color: overdue ? Colors.white : null,
                    ),
                    backgroundColor: overdue
                        ? Colors.red
                        : Theme.of(context).chipTheme.backgroundColor,
                    labelStyle: TextStyle(
                      color: overdue ? Colors.white : null,
                      fontWeight:
                          overdue ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                if ((task.category ?? '').isNotEmpty)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(task.category!),
                    avatar: const Icon(Icons.folder, size: 16),
                  ),
                if (task.attachments.isNotEmpty)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                        '${task.attachments.length} attachment${task.attachments.length > 1 ? 's' : ''}'),
                    avatar: const Icon(Icons.attachment, size: 16),
                  ),
                if (task.checklist.isNotEmpty)
                  Builder(builder: (context) {
                    final done = task.checklist
                        .where((e) => (e['done'] ?? false) == true)
                        .length;
                    return Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text('Checklist $done/${task.checklist.length}'),
                      avatar: const Icon(Icons.checklist, size: 16),
                    );
                  }),
              ],
            ),
          ],
        ),
        trailing: PopupMenuButton<String>(
          onSelected: (v) {
            if (v == 'edit') onEdit();
            if (v == 'delete') onDelete();
          },
          itemBuilder: (context) => const [
            PopupMenuItem(value: 'edit', child: Text('Edit')),
            PopupMenuItem(value: 'delete', child: Text('Delete')),
          ],
        ),
        onTap: onEdit,
      ),
    );
  }
}
