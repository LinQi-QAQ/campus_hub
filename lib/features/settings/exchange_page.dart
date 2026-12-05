import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/campus_data.dart';
import '../../core/campus_session.dart';
import '../../core/ui.dart';
import '../schedule/import_plan.dart';
import '../schedule/import_term.dart';
import '../schedule/schedule.dart';
import '../schedule/schedule_exchange.dart';
import '../schedule/universal_import.dart';
import 'import_mapping_page.dart';

class ExchangePage extends StatefulWidget {
  const ExchangePage({required this.session, super.key});
  final CampusSession session;

  @override
  State<ExchangePage> createState() => _ExchangePageState();
}

class _ExchangePageState extends State<ExchangePage> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) inform(context, messageFor(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _pick(String title) async {
    final file = await FilePicker.pickFile(dialogTitle: title);
    if (file == null) return null;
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
    return decodeImportText(content.takeBytes());
  }

  Future<void> _save(String name, String text, String mime) async {
    final result = await FilePicker.saveFile(
      fileName: name,
      bytes: Uint8List.fromList(utf8.encode(text)),
      mimeType: mime,
    );
    if (result != null && mounted) inform(context, '文件已保存');
  }

  Future<void> _copy(String text, String feedback) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) inform(context, feedback);
  }

  Future<void> _importFile(String title, {bool preferReplace = false}) async {
    final text = await _pick(title);
    if (text != null && mounted) {
      await _importText(text, preferReplace: preferReplace);
    }
  }

  Future<void> _paste({bool preferReplace = false}) async {
    var text = '';
    final pasted = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(preferReplace ? '导入班级分享口令' : '粘贴课表文本 / JSON 导入'),
        scrollable: true,
        content: TextField(
          autofocus: true,
          minLines: 4,
          maxLines: 8,
          onChanged: (value) => text = value,
          decoration: const InputDecoration(
            hintText: '粘贴 JSON、WakeUp 分享文本、CSV 或 CH1 班级口令',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, text),
            child: const Text('识别课表'),
          ),
        ],
      ),
    );
    if (pasted != null && mounted) {
      await _importText(pasted, preferReplace: preferReplace);
    }
  }

  Future<void> _importText(String text, {required bool preferReplace}) async {
    final existing = widget.session.data.schedule;
    var candidate = importScheduleText(text, existing.term);
    if (candidate.unmapped.isNotEmpty) {
      final mapped = await Navigator.of(context).push<ImportCandidate>(
        MaterialPageRoute(
          builder: (_) =>
              ImportMappingPage(candidate: candidate, term: existing.term),
        ),
      );
      if (mapped == null || !mounted) return;
      candidate = mapped;
    }
    final replace = preferReplace && candidate.classShare;
    if (candidate.courses.isEmpty && (!replace || candidate.skipped > 0)) {
      throw FormatException(['未识别到可导入的课程', ...candidate.reasons].join('\n'));
    }
    final plan = await showDialog<ImportPlan>(
      context: context,
      builder: (context) => _ImportPreview(
        existing: existing,
        candidate: candidate,
        replace: replace,
      ),
    );
    if (!mounted || plan == null) return;
    await widget.session.update((data) {
      if (!identical(data.schedule, existing)) {
        throw const FormatException('当前课表在预览期间发生变化，请重新导入');
      }
      return data.copyWith(schedule: plan.schedule);
    });
    if (mounted) inform(context, replace ? '班级课表已应用' : '已导入 ${plan.count} 条课程');
  }

  Future<void> _restore() async {
    final text = await _pick('选择完整备份 JSON');
    if (text == null || !mounted) return;
    final data = CampusData.fromJson(jsonDecode(withoutBom(text)));
    final okay = await confirm(
      context,
      title: '恢复本机备份',
      message: '这会替换当前课表、作息、考试与倒计时、软件偏好、一卡通与快递记录。',
      action: '恢复备份',
    );
    if (!okay || !mounted) return;
    await widget.session.update((_) => data);
    if (mounted) inform(context, '备份已恢复');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('导入、分享与备份')),
    body: PageColumn(
      children: [
        if (_busy && ModalRoute.isCurrentOf(context) == true)
          const LinearProgressIndicator(),
        const SectionTitle('导入课程'),
        Card(
          color: Theme.of(context).colorScheme.primaryContainer,
          child: ListTile(
            leading: const Icon(Icons.file_open_outlined),
            title: const Text('智能导入课表文件'),
            subtitle: const Text('自动识别 JSON、WakeUp、CSV 和 ICS'),
            onTap: _busy ? null : () => _run(() => _importFile('选择课表文件')),
          ),
        ),
        const SizedBox(height: 6),
        _tile('粘贴课表文本 / JSON 导入', Icons.content_paste_outlined, () => _paste()),
        _tile(
          '导入 ICS',
          Icons.calendar_month_outlined,
          () => _importFile('选择课表 ICS 文件'),
          detail: '教务系统或 WakeUp 日历',
        ),
        _tile(
          '导入 CSV',
          Icons.table_chart_outlined,
          () => _importFile('选择课表 CSV 文件'),
        ),
        _tile(
          '导入 JSON',
          Icons.data_object_rounded,
          () => _importFile('选择课表 JSON 文件'),
        ),
        const SectionTitle('课程模板与导出'),
        _template('CSV 模板', csvTemplate, 'campus-hub-template.csv', 'text/csv'),
        const SizedBox(height: 6),
        _template(
          'JSON 模板',
          jsonTemplate,
          'campus-hub-template.json',
          'application/json',
        ),
        _tile(
          '导出当前课程 CSV',
          Icons.download_outlined,
          () => _save(
            'campus-hub-courses.csv',
            exportCourseCsv(widget.session.data.schedule),
            'text/csv',
          ),
        ),
        const SectionTitle('班级课表分享'),
        _tile(
          '复制分享口令',
          Icons.content_copy_outlined,
          () => _copy(
            ClassPack.encode(widget.session.data.schedule),
            '已复制班级课表口令',
          ),
        ),
        _tile(
          '粘贴分享口令',
          Icons.content_paste_outlined,
          () => _paste(preferReplace: true),
        ),
        _tile(
          '导出班级课表 JSON',
          Icons.download_outlined,
          () => _save(
            'campus-hub-class.json',
            jsonEncoder.convert(ClassPack.toJson(widget.session.data.schedule)),
            'application/json',
          ),
        ),
        _tile(
          '导入班级课表 JSON',
          Icons.file_open_outlined,
          () => _importFile('选择班级课表 JSON', preferReplace: true),
        ),
        const SectionTitle('本机备份'),
        _tile(
          '导出完整备份',
          Icons.save_outlined,
          () => _save(
            'campus-hub-backup.json',
            jsonEncoder.convert(widget.session.data.toJson()),
            'application/json',
          ),
          detail: '包含课表、考试与倒计时、软件偏好、一卡通与校园服务备忘，文件为明文 JSON',
        ),
        _tile('从完整备份恢复', Icons.settings_backup_restore_rounded, _restore),
      ],
    ),
  );

  Widget _tile(
    String title,
    IconData icon,
    Future<void> Function() action, {
    String? detail,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Card(
      child: ListTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: detail == null ? null : Text(detail),
        onTap: _busy ? null : () => _run(action),
      ),
    ),
  );

  Widget _template(String label, String text, String name, String mime) => Card(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          IconButton(
            tooltip: '复制$label',
            icon: const Icon(Icons.content_copy_outlined),
            onPressed: _busy
                ? null
                : () => _run(() => _copy(text, '已复制$label')),
          ),
          IconButton(
            tooltip: '导出$label',
            icon: const Icon(Icons.download_outlined),
            onPressed: _busy ? null : () => _run(() => _save(name, text, mime)),
          ),
        ],
      ),
    ),
  );
}

class _ImportPreview extends StatefulWidget {
  const _ImportPreview({
    required this.existing,
    required this.candidate,
    required this.replace,
  });

  final Schedule existing;
  final ImportCandidate candidate;
  final bool replace;

  @override
  State<_ImportPreview> createState() => _ImportPreviewState();
}

class _ImportPreviewState extends State<_ImportPreview> {
  bool _useSuggestion = true;

  @override
  Widget build(BuildContext context) {
    final candidate = widget.candidate;
    final suggestion = candidate.suggestedTerm;
    final canChoose =
        suggestion != null &&
        !candidate.absoluteWeeks &&
        !termEquals(suggestion, widget.existing.term);
    ImportPlan? plan;
    String? error;
    try {
      plan = planScheduleImport(
        widget.existing,
        candidate,
        useSuggestion: _useSuggestion,
        replace: widget.replace,
      );
    } on FormatException catch (failure) {
      error = failure.message;
    }
    final ready = plan;
    return AlertDialog(
      title: Text(widget.replace ? '应用班级课表' : '预览课表导入'),
      scrollable: true,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('来源：${candidate.source}'),
          if (ready != null)
            Text(
              widget.replace
                  ? '用 ${ready.count} 条课程替换当前课表'
                  : '将添加 ${ready.count} 条课程',
            ),
          if (candidate.skipped > 0) ...[
            const SizedBox(height: 8),
            Text('跳过 ${candidate.skipped} 条无效记录'),
            for (final reason in candidate.reasons) Text(reason),
          ],
          if (ready != null && ready.duplicates > 0)
            Text('跳过 ${ready.duplicates} 条重复记录'),
          if (ready != null && ready.conflicts > 0)
            Text('${ready.conflicts} 条课程存在节次冲突'),
          if (canChoose)
            CheckboxListTile(
              value: _useSuggestion,
              contentPadding: EdgeInsets.zero,
              title: const Text('采用文件中的学期和作息'),
              onChanged: (value) =>
                  setState(() => _useSuggestion = value ?? true),
            ),
          if (ready != null && ready.changes.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text(
              '同时更新学期设置',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            for (final change in ready.changes) Text('• $change'),
          ],
          if (ready?.retainedEarlierMonday == true)
            const Text('保留较早的开学周，以保留已有课程的上课日期。'),
          if (error != null)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: ready == null || (ready.count == 0 && !widget.replace)
              ? null
              : () => Navigator.pop(context, ready),
          child: Text(widget.replace ? '替换课表' : '导入'),
        ),
      ],
    );
  }
}
