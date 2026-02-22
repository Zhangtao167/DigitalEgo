import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../providers/schedule_provider.dart';
import '../providers/settings_provider.dart';

class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings = context.watch<SettingsProvider>();
    if (!_initialized && settings.storagePath.isNotEmpty) {
      _initialized = true;
      context.read<ScheduleProvider>().init(settings.storagePath);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Consumer<ScheduleProvider>(
          builder: (context, schedule, _) {
            final dateStr =
                DateFormat('yyyy-MM-dd (EEEE)').format(schedule.selectedDate);
            return GestureDetector(
              onTap: () => _pickDate(context),
              child: Text(dateStr, style: const TextStyle(fontSize: 16)),
            );
          },
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            onPressed: () => _changeDay(-1),
          ),
          IconButton(
            icon: const Icon(Icons.today),
            tooltip: 'Today',
            onPressed: () {
              context.read<ScheduleProvider>().selectDate(DateTime.now());
            },
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            onPressed: () => _changeDay(1),
          ),
        ],
      ),
      body: Consumer<ScheduleProvider>(
        builder: (context, schedule, _) {
          if (schedule.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          final items = schedule.currentDaySchedule?.items ?? [];

          if (items.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.event_available,
                    size: 64,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'No schedule for this day',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: Theme.of(context).colorScheme.outline,
                        ),
                  ),
                ],
              ),
            );
          }

          return ReorderableListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            onReorder: (oldIndex, newIndex) {
              schedule.reorderItems(oldIndex, newIndex);
            },
            itemBuilder: (context, index) {
              final item = items[index];
              return _buildScheduleItem(context, schedule, item, index);
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showAddItemDialog(context),
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _buildScheduleItem(
      BuildContext context, ScheduleProvider schedule, ScheduleItem item, int index) {
    return Dismissible(
      key: ValueKey('schedule_${item.title}_${item.time}_$index'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 16),
        color: Theme.of(context).colorScheme.error,
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      onDismissed: (_) => schedule.removeItem(index),
      child: Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _showItemDetailScreen(context, item, index),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Row(
              children: [
                Checkbox(
                  value: item.isCompleted,
                  onChanged: (_) => schedule.toggleItemComplete(index),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        style: item.isCompleted
                            ? const TextStyle(decoration: TextDecoration.lineThrough)
                            : const TextStyle(fontWeight: FontWeight.w500),
                      ),
                      if (item.time != null && item.time!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Row(
                            children: [
                              Icon(Icons.access_time,
                                  size: 14,
                                  color: Theme.of(context).colorScheme.primary),
                              const SizedBox(width: 4),
                              Text(item.time!, style: const TextStyle(fontSize: 13)),
                            ],
                          ),
                        ),
                      if (item.location != null && item.location!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Row(
                            children: [
                              Icon(Icons.location_on,
                                  size: 14,
                                  color: Theme.of(context).colorScheme.primary),
                              const SizedBox(width: 4),
                              Text(item.location!, style: const TextStyle(fontSize: 13)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right,
                    size: 20,
                    color: Theme.of(context).colorScheme.outline),
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _changeDay(int delta) {
    final schedule = context.read<ScheduleProvider>();
    final newDate = schedule.selectedDate.add(Duration(days: delta));
    schedule.selectDate(newDate);
  }

  Future<void> _pickDate(BuildContext context) async {
    final schedule = context.read<ScheduleProvider>();
    final picked = await showDatePicker(
      context: context,
      initialDate: schedule.selectedDate,
      firstDate: DateTime.now().subtract(const Duration(days: 365 * 3)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
    );
    if (picked != null) {
      schedule.selectDate(picked);
    }
  }

  void _showAddItemDialog(BuildContext context) {
    _showItemFormDialog(context, null, null);
  }

  void _showItemFormDialog(
      BuildContext context, ScheduleItem? existing, int? index) {
    final titleController =
        TextEditingController(text: existing?.title ?? '');
    final timeController =
        TextEditingController(text: existing?.time ?? '');
    final locationController =
        TextEditingController(text: existing?.location ?? '');
    final descController =
        TextEditingController(text: existing?.description ?? '');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add Schedule Item' : 'Edit Item'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleController,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Title *',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: timeController,
                decoration: InputDecoration(
                  labelText: 'Time',
                  hintText: 'e.g., 09:00-10:00',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.access_time),
                    onPressed: () async {
                      final time = await showTimePicker(
                        context: ctx,
                        initialTime: TimeOfDay.now(),
                      );
                      if (time != null && ctx.mounted) {
                        timeController.text = time.format(ctx);
                      }
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: locationController,
                decoration: const InputDecoration(
                  labelText: 'Location',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: descController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final title = titleController.text.trim();
              if (title.isEmpty) return;

              final newItem = ScheduleItem(
                title: title,
                time: timeController.text.trim(),
                location: locationController.text.trim(),
                description: descController.text.trim(),
                isCompleted: existing?.isCompleted ?? false,
              );

              final schedule = context.read<ScheduleProvider>();
              if (index != null) {
                schedule.updateItem(index, newItem);
              } else {
                schedule.addItem(newItem);
              }
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showItemDetailScreen(
      BuildContext context, ScheduleItem item, int index) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _ScheduleDetailScreen(
          item: item,
          index: index,
          onSave: (updatedItem) {
            context.read<ScheduleProvider>().updateItem(index, updatedItem);
          },
          onDelete: () {
            context.read<ScheduleProvider>().removeItem(index);
          },
        ),
      ),
    );
  }
}

/// Detail screen for viewing and editing a schedule item
class _ScheduleDetailScreen extends StatefulWidget {
  final ScheduleItem item;
  final int index;
  final void Function(ScheduleItem) onSave;
  final VoidCallback onDelete;

  const _ScheduleDetailScreen({
    required this.item,
    required this.index,
    required this.onSave,
    required this.onDelete,
  });

  @override
  State<_ScheduleDetailScreen> createState() => _ScheduleDetailScreenState();
}

class _ScheduleDetailScreenState extends State<_ScheduleDetailScreen> {
  late TextEditingController _titleController;
  late TextEditingController _timeController;
  late TextEditingController _locationController;
  late TextEditingController _descController;
  bool _isEditing = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.item.title);
    _timeController = TextEditingController(text: widget.item.time ?? '');
    _locationController =
        TextEditingController(text: widget.item.location ?? '');
    _descController =
        TextEditingController(text: widget.item.description ?? '');
  }

  @override
  void dispose() {
    _titleController.dispose();
    _timeController.dispose();
    _locationController.dispose();
    _descController.dispose();
    super.dispose();
  }

  void _saveChanges() {
    final title = _titleController.text.trim();
    if (title.isEmpty) return;

    final updatedItem = ScheduleItem(
      title: title,
      time: _timeController.text.trim(),
      location: _locationController.text.trim(),
      description: _descController.text.trim(),
      isCompleted: widget.item.isCompleted,
    );
    widget.onSave(updatedItem);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit Item' : 'Schedule Detail'),
        actions: [
          if (!_isEditing)
            IconButton(
              icon: const Icon(Icons.edit),
              tooltip: 'Edit',
              onPressed: () => setState(() => _isEditing = true),
            ),
          if (_isEditing) ...[
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Cancel',
              onPressed: () => setState(() {
                _titleController.text = widget.item.title;
                _timeController.text = widget.item.time ?? '';
                _locationController.text = widget.item.location ?? '';
                _descController.text = widget.item.description ?? '';
                _isEditing = false;
              }),
            ),
            IconButton(
              icon: const Icon(Icons.save),
              tooltip: 'Save',
              onPressed: _saveChanges,
            ),
          ],
          if (!_isEditing)
            IconButton(
              icon: Icon(Icons.delete,
                  color: Theme.of(context).colorScheme.error),
              tooltip: 'Delete',
              onPressed: () {
                showDialog(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Delete Item'),
                    content: const Text('Delete this schedule item?'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor:
                              Theme.of(context).colorScheme.error,
                        ),
                        onPressed: () {
                          widget.onDelete();
                          Navigator.pop(ctx); // close dialog
                          Navigator.pop(context); // close detail screen
                        },
                        child: const Text('Delete'),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
      body: _isEditing ? _buildEditView() : _buildDetailView(),
    );
  }

  Widget _buildDetailView() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Title
          Text(
            widget.item.title,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  decoration: widget.item.isCompleted
                      ? TextDecoration.lineThrough
                      : null,
                ),
          ),
          const SizedBox(height: 16),
          // Status
          Row(
            children: [
              Icon(
                widget.item.isCompleted
                    ? Icons.check_circle
                    : Icons.radio_button_unchecked,
                color: widget.item.isCompleted ? Colors.green : Colors.grey,
              ),
              const SizedBox(width: 8),
              Text(widget.item.isCompleted ? 'Completed' : 'Pending'),
            ],
          ),
          const SizedBox(height: 16),
          // Time
          if (widget.item.time != null && widget.item.time!.isNotEmpty) ...[
            _buildInfoRow(
              Icons.access_time,
              'Time',
              widget.item.time!,
            ),
            const SizedBox(height: 12),
          ],
          // Location
          if (widget.item.location != null &&
              widget.item.location!.isNotEmpty) ...[
            _buildInfoRow(
              Icons.location_on,
              'Location',
              widget.item.location!,
            ),
            const SizedBox(height: 12),
          ],
          // Description
          if (widget.item.description != null &&
              widget.item.description!.isNotEmpty) ...[
            const Divider(height: 32),
            Text(
              'Description',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              widget.item.description!,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).colorScheme.outline,
                    )),
            Text(value, style: Theme.of(context).textTheme.bodyLarge),
          ],
        ),
      ],
    );
  }

  Widget _buildEditView() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          TextField(
            controller: _titleController,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Title *',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _timeController,
            decoration: InputDecoration(
              labelText: 'Time',
              hintText: 'e.g., 09:00-10:00',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: const Icon(Icons.access_time),
                onPressed: () async {
                  final time = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay.now(),
                  );
                  if (time != null && mounted) {
                    _timeController.text = time.format(context);
                  }
                },
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _locationController,
            decoration: const InputDecoration(
              labelText: 'Location',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _descController,
            maxLines: 5,
            decoration: const InputDecoration(
              labelText: 'Description',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
    );
  }
}
