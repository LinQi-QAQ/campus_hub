import 'package:material_ui/material_ui.dart';

import '../../core/campus_session.dart';
import '../../core/ui.dart';
import 'schedule.dart';

Future<void> openCourseEditor(
  BuildContext context,
  CampusSession session, {
  required int day,
  required int slot,
  required int week,
  Course? course,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => _CourseEditor(
      session: session,
      day: day,
      slot: slot,
      week: week,
      course: course,
    ),
  ),
);

class _CourseEditor extends StatefulWidget {
  const _CourseEditor({
    required this.session,
    required this.day,
    required this.slot,
    required this.week,
    required this.course,
  });

  final CampusSession session;
  final int day;
  final int slot;
  final int week;
  final Course? course;

  @override
  State<_CourseEditor> createState() => _CourseEditorState();
}

class _CourseEditorState extends State<_CourseEditor> {
  late final _name = TextEditingController(text: widget.course?.title);
  late final _room = TextEditingController(text: widget.course?.room);
  late final _teacher = TextEditingController(text: widget.course?.teacher);
  late final _fromSlot = TextEditingController(
    text: '${widget.course?.firstSlot ?? widget.slot}',
  );
  late final _toSlot = TextEditingController(
    text: '${widget.course?.lastSlot ?? widget.slot}',
  );
  late final _fromWeek = TextEditingController(
    text: '${widget.course?.firstWeek ?? widget.week}',
  );
  late final _toWeek = TextEditingController(
    text: '${widget.course?.lastWeek ?? widget.week}',
  );
  late int _day = widget.course?.day ?? widget.day;
  late int _color = widget.course?.color ?? courseColors.first;
  late WeekPattern _pattern = widget.course?.pattern ?? WeekPattern.all;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final controller in [
      _name,
      _room,
      _teacher,
      _fromSlot,
      _toSlot,
      _fromWeek,
      _toWeek,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final candidate = Course(
        id: widget.course?.id,
        title: _name.text,
        room: _room.text,
        teacher: _teacher.text,
        day: _day,
        firstSlot: _number(_fromSlot),
        lastSlot: _number(_toSlot),
        firstWeek: _number(_fromWeek),
        lastWeek: _number(_toWeek),
        pattern: _pattern,
        color: _color,
      );
      final conflicts = widget.session.data.schedule.conflictsFor(candidate);
      if (conflicts.isNotEmpty) {
        final okay = await confirm(
          context,
          title: '课程时间冲突',
          message:
              '这门课与${conflicts.map((item) => '「${item.title}」').toSet().join('、')}的节次重叠。仍然保存吗？',
          action: '仍然保存',
        );
        if (!okay || !mounted) return;
      }
      await widget.session.update(
        (data) => data.copyWith(
          schedule: Schedule(data.schedule.term, [
            ...data.schedule.courses.where((item) => item.id != candidate.id),
            candidate,
          ]),
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) setState(() => _error = messageFor(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final course = widget.course!;
    final okay = await confirm(
      context,
      title: '删除课程',
      message: '删除「${course.title}」的全部周次？',
      action: '删除',
    );
    if (!mounted || !okay) return;
    setState(() => _busy = true);
    try {
      await widget.session.update(
        (data) => data.copyWith(
          schedule: Schedule(
            data.schedule.term,
            data.schedule.courses.where((item) => item.id != course.id),
          ),
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = messageFor(error);
        });
      }
    }
  }

  int _number(TextEditingController input) =>
      int.tryParse(input.text.trim()) ??
      (throw const FormatException('请填入有效的节次和周次'));

  @override
  Widget build(BuildContext context) {
    final term = widget.session.data.schedule.term;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.course == null ? '添加课程' : '课程详情'),
        actions: [
          if (widget.course != null)
            IconButton(
              onPressed: _busy ? null : _delete,
              tooltip: '删除课程',
              icon: const Icon(Icons.delete_outline_rounded),
            ),
        ],
      ),
      body: PageColumn(
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: '课程名称'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _room,
            decoration: const InputDecoration(labelText: '教室'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _teacher,
            decoration: const InputDecoration(labelText: '教师'),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<int>(
            initialValue: _day,
            decoration: const InputDecoration(labelText: '星期'),
            items: List.generate(
              7,
              (index) => DropdownMenuItem(
                value: index + 1,
                child: Text(weekdays[index]),
              ),
            ),
            onChanged: _busy ? null : (value) => setState(() => _day = value!),
          ),
          const SizedBox(height: 12),
          _range(_fromSlot, _toSlot, '起始节次', '结束节次', term.slots.length),
          const SizedBox(height: 12),
          _range(_fromWeek, _toWeek, '起始周次', '结束周次', term.weeks),
          const SizedBox(height: 12),
          DropdownButtonFormField<WeekPattern>(
            initialValue: _pattern,
            decoration: const InputDecoration(labelText: '单双周'),
            items: WeekPattern.values
                .map(
                  (item) =>
                      DropdownMenuItem(value: item, child: Text(item.label)),
                )
                .toList(),
            onChanged: _busy
                ? null
                : (value) => setState(() => _pattern = value!),
          ),
          const SectionTitle('课程配色'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (index, color) in {...courseColors, _color}.indexed)
                ChoiceChip(
                  label: Icon(
                    _color == color ? Icons.check_circle : Icons.circle,
                    color: Color(color),
                  ),
                  selected: _color == color,
                  showCheckmark: false,
                  tooltip: '颜色 ${index + 1}',
                  onSelected: _busy
                      ? null
                      : (_) => setState(() => _color = color),
                ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 18),
          FormActions(onSave: _save, busy: _busy),
        ],
      ),
    );
  }

  Widget _range(
    TextEditingController start,
    TextEditingController end,
    String from,
    String to,
    int maximum,
  ) => Row(
    children: [
      for (final (input, label) in [(start, from), (end, to)]) ...[
        if (input == end) const SizedBox(width: 12),
        Expanded(
          child: TextField(
            controller: input,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: label,
              helperText: '1–$maximum',
            ),
          ),
        ),
      ],
    ],
  );
}
