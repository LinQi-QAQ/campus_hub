import 'package:material_ui/material_ui.dart';

import '../../core/ui.dart';
import '../schedule/schedule.dart';
import '../schedule/universal_import.dart';

class ImportMappingPage extends StatefulWidget {
  const ImportMappingPage({
    required this.candidate,
    required this.term,
    super.key,
  });

  final ImportCandidate candidate;
  final TermSettings term;

  @override
  State<ImportMappingPage> createState() => _ImportMappingPageState();
}

class _ImportMappingPageState extends State<ImportMappingPage> {
  late final Map<String, Object?> _samples = {
    for (final row in widget.candidate.unmapped.reversed)
      for (final entry in row.entries)
        if (entry.key.isNotEmpty) entry.key: entry.value,
  };
  final _mapping = <ImportField, String>{};
  String? _error;

  void _parse() {
    final candidate = importMappedSchedule(
      widget.candidate,
      widget.term,
      _mapping,
    );
    if (candidate.courses.isNotEmpty) {
      Navigator.pop(context, candidate);
      return;
    }
    setState(
      () => _error = candidate.reasons.isEmpty
          ? '没有可导入的课程'
          : candidate.reasons.join('\n'),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('自定义字段映射')),
    body: PageColumn(
      children: [
        Text('从文件实际字段中选择课程名、星期和节次。周次留空时按当前学期处理。'),
        const SizedBox(height: 14),
        for (final field in const [
          ImportField.title,
          ImportField.day,
          ImportField.slots,
          ImportField.firstSlot,
          ImportField.lastSlot,
          ImportField.span,
          ImportField.startTime,
          ImportField.endTime,
          ImportField.weeks,
          ImportField.firstWeek,
          ImportField.lastWeek,
          ImportField.pattern,
          ImportField.room,
          ImportField.teacher,
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _selector(field),
          ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        FilledButton(onPressed: _parse, child: const Text('预览导入')),
      ],
    ),
  );

  Widget _selector(ImportField field) => DropdownButtonFormField<String>(
    key: ValueKey('import-field-${field.name}'),
    initialValue: _mapping[field] ?? '',
    decoration: InputDecoration(labelText: field.label),
    isExpanded: true,
    items: [
      const DropdownMenuItem(value: '', child: Text('自动识别 / 未指定')),
      for (final MapEntry(:key, :value) in _samples.entries)
        DropdownMenuItem(
          value: key,
          child: Text(
            '$key · ${_sample(value)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ],
    onChanged: (value) => setState(() {
      if (value == null || value.isEmpty) {
        _mapping.remove(field);
      } else {
        _mapping[field] = value;
      }
      _error = null;
    }),
  );

  String _sample(Object? value) {
    final text = value?.toString().replaceAll(RegExp(r'\s+'), ' ') ?? '空';
    return text.length > 50 ? '${text.substring(0, 50)}…' : text;
  }
}
