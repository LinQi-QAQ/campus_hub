import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show Clipboard;
import 'package:material_ui/material_ui.dart';

import '../../core/campus_session.dart';
import '../../core/ui.dart';
import '../schedule/schedule.dart' show dateLabel;
import '../schedule/universal_import.dart'
    show maxImportBytes, decodeImportText;
import 'exam_models.dart';
import 'exam_parser.dart';

Future<bool> reviewExamImport(
  BuildContext context,
  CampusSession session,
  List<CountdownEntry> entries,
  DateTime Function() now,
) async {
  if (entries.isEmpty) {
    inform(context, '本次未识别到有效考试');
    return false;
  }
  final chosen = await showDialog<List<CountdownEntry>>(
    context: context,
    builder: (_) => _ExamImportPreview(entries),
  );
  if (chosen == null || chosen.isEmpty || !context.mounted) return false;
  var message = '';
  try {
    await session.update((data) {
      final result = data.exams.mergeImported(chosen, now());
      message =
          '新增 ${result.added} 条 · 补全 ${result.updated} 条 · 跳过 ${result.skipped} 条';
      return identical(result.center, data.exams)
          ? data
          : data.copyWith(exams: result.center);
    });
    if (context.mounted) inform(context, message);
    return true;
  } catch (error) {
    if (context.mounted) inform(context, messageFor(error));
    return false;
  }
}

class _ExamImportPreview extends StatefulWidget {
  const _ExamImportPreview(this.entries);
  final List<CountdownEntry> entries;

  @override
  State<_ExamImportPreview> createState() => _ExamImportPreviewState();
}

class _ExamImportPreviewState extends State<_ExamImportPreview> {
  late final _selected = widget.entries.map((item) => item.id).toSet();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('预览并导入'),
    content: SizedBox(
      width: 440,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .52,
        ),
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: widget.entries.length,
          itemBuilder: (_, index) {
            final entry = widget.entries[index];
            return CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(entry.title),
              subtitle: Text(examEntryDetail(entry)),
              value: _selected.contains(entry.id),
              onChanged: (checked) => setState(() {
                if (checked == true) {
                  _selected.add(entry.id);
                } else {
                  _selected.remove(entry.id);
                }
              }),
            );
          },
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: _selected.isEmpty
            ? null
            : () => Navigator.pop(
                context,
                widget.entries
                    .where((entry) => _selected.contains(entry.id))
                    .toList(),
              ),
        child: Text('确认导入 (${_selected.length})'),
      ),
    ],
  );
}

String examEntryDetail(CountdownEntry entry) => [
  '${dateLabel(entry.date)} ${entry.timeRangeLabel}',
  if (entry.location.isNotEmpty) entry.location,
  if (entry.seat.isNotEmpty) '座位 ${entry.seat}',
].join(' · ');

Future<void> openExamImport(
  BuildContext context,
  CampusSession session,
  DateTime Function() now,
) async {
  final items = await showModalBottomSheet<List<CountdownEntry>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _ExamImportSheet(now),
  );
  if (items != null && context.mounted) {
    await reviewExamImport(context, session, items, now);
  }
}

class _ExamImportSheet extends StatefulWidget {
  const _ExamImportSheet(this.now);
  final DateTime Function() now;
  @override
  State<_ExamImportSheet> createState() => _ExamImportSheetState();
}

class _ExamImportSheetState extends State<_ExamImportSheet> {
  final _text = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit(String text) {
    final calendar = text.trimLeft().toUpperCase().startsWith(
      'BEGIN:VCALENDAR',
    );
    final items = calendar
        ? parseExamsFromIcs(text, now: widget.now())
        : parseExamsFromText(text, now: widget.now());
    if (items.isEmpty) throw const FormatException('未识别到考试，请检查科目及日期');
    Navigator.pop(context, items);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = messageFor(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    if (data?.text case final String text when text.trim().isNotEmpty) {
      _text.text = text;
    } else {
      throw const FormatException('剪贴板里没有可导入的文本');
    }
  }

  Future<void> _pick() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['ics'],
      dialogTitle: '选择考试 ICS 文件',
    );
    if (file == null || !mounted) return;
    if ((file.lengthSync() ?? 0) > maxImportBytes) {
      throw const FormatException('文件大小不能超过 8 MB');
    }
    final content = BytesBuilder(copy: false);
    await for (final chunk in file.readAsByteStream()) {
      if (content.length + chunk.length > maxImportBytes) {
        throw const FormatException('文件大小不能超过 8 MB');
      }
      content.add(chunk);
    }
    if (!mounted) return;
    final items = parseExamsFromIcs(
      decodeImportText(content.takeBytes()),
      now: widget.now(),
    );
    if (items.isEmpty) throw const FormatException('日历中没有可导入的考试');
    Navigator.pop(context, items);
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      16,
      0,
      16,
      16 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('粘贴 / ICS 导入'),
        TextField(
          controller: _text,
          minLines: 4,
          maxLines: 7,
          decoration: const InputDecoration(labelText: '考试通知或表格文本'),
        ),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed: _busy ? null : () => _run(_paste),
              icon: const Icon(Icons.content_paste_outlined),
              label: const Text('粘贴剪贴板'),
            ),
            TextButton.icon(
              onPressed: _busy ? null : () => _run(_pick),
              icon: const Icon(Icons.folder_open_outlined),
              label: const Text('选择 ICS 文件'),
            ),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async => _submit(_text.text)),
              child: const Text('识别并预览'),
            ),
          ],
        ),
      ],
    ),
  );
}
