import 'package:material_ui/material_ui.dart';

import '../../core/campus_session.dart';
import '../../core/ui.dart';
import 'parcel_actions.dart';
import 'parcel_models.dart';
import 'parcel_parser.dart';

Future<void> openParcelEditor(
  BuildContext context,
  CampusSession session,
  DateTime Function() now, {
  ParcelItem? item,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _ParcelEditor(session: session, now: now, item: item),
);

class _ParcelEditor extends StatefulWidget {
  const _ParcelEditor({required this.session, required this.now, this.item});

  final CampusSession session;
  final DateTime Function() now;
  final ParcelItem? item;

  @override
  State<_ParcelEditor> createState() => _ParcelEditorState();
}

class _ParcelEditorState extends State<_ParcelEditor> {
  late final _code = TextEditingController(text: widget.item?.code);
  late final _station = TextEditingController(text: widget.item?.station);
  late final _brand = TextEditingController(text: widget.item?.carrier);
  late final _note = TextEditingController(text: widget.item?.note);
  final _message = TextEditingController();
  bool _useText = false;
  bool _saving = false;
  String? _error;
  List<ParsedParcel> _preview = const [];

  @override
  void dispose() {
    for (final field in [_code, _station, _brand, _note, _message]) {
      field.dispose();
    }
    super.dispose();
  }

  void _parse() {
    final settings = widget.session.data.parcels.settings;
    setState(() {
      _preview = const ParcelParser().parse(
        _message.text,
        rules: settings.customRules,
      );
      _error = _preview.isEmpty && _message.text.trim().isNotEmpty
          ? '未识别到有效取件码'
          : null;
    });
  }

  Future<void> _save() async {
    final existing = widget.item;
    final code = normalizeParcelCode(_code.text);
    if (!_useText && !isParcelCode(code)) {
      setState(() => _error = '请输入有效取件码，例如 12-3-4058 或 805613');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      var added = 0;
      await updateParcels(widget.session, (center) {
        if (existing != null) {
          return center.updateItem(
            existing.id,
            code: code,
            station: _station.text,
            carrier: _brand.text,
            note: _note.text,
          );
        }
        final parsed = _useText
            ? _preview
            : [
                ParsedParcel(
                  code: code,
                  station: _station.text,
                  carrier: _brand.text,
                  note: _note.text,
                  source: ParcelSource.manual,
                  sourceLabel: '手动',
                ),
              ];
        final updated = center.addParsed(parsed, now: widget.now());
        added = updated.items.length - center.items.length;
        return updated;
      });
      if (!mounted) return;
      if (existing == null && added == 0) {
        setState(() => _error = '这些取件码已在记录中');
        return;
      }
      Navigator.pop(context);
      if (existing == null) inform(context, '已添加 $added 件待取快递');
    } on Exception catch (error) {
      if (mounted) setState(() => _error = messageFor(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(widget.item == null ? '添加取件码' : '编辑取件记录'),
          if (widget.item == null) ...[
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('手工输入')),
                ButtonSegment(value: true, label: Text('短信文本')),
              ],
              selected: {_useText},
              onSelectionChanged: _saving
                  ? null
                  : (values) {
                      setState(() {
                        _useText = values.single;
                        _error = null;
                      });
                      if (_useText) _parse();
                    },
            ),
            const SizedBox(height: 14),
          ],
          if (_useText) ...[
            TextField(
              controller: _message,
              onChanged: (_) => _parse(),
              enabled: !_saving,
              minLines: 3,
              maxLines: 5,
              maxLength: 1200,
              decoration: const InputDecoration(labelText: '粘贴快递短信'),
            ),
            ParcelPreview(parcels: _preview),
          ] else ...[
            _field(_code, '取件码', 32),
            _field(_station, '驿站或柜点（选填）', 24),
            _field(_brand, '快递品牌（选填）', 24),
            _field(_note, '备注（选填）', 120),
          ],
          if (_error case final error?)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _saving || (_useText && _preview.isEmpty) ? null : _save,
            child: Text(_useText ? '确认入库' : '保存'),
          ),
        ],
      ),
    ),
  );

  Widget _field(TextEditingController controller, String label, int limit) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          maxLength: limit,
          enabled: !_saving,
          decoration: InputDecoration(labelText: label, counterText: ''),
        ),
      );
}

class ParcelPreview extends StatelessWidget {
  const ParcelPreview({required this.parcels, super.key});
  final List<ParsedParcel> parcels;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final parcel in parcels)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(parcel.code),
          subtitle: Text(
            [
              parcel.station,
              if (parcel.carrier.isNotEmpty) parcel.carrier,
            ].join(' · '),
          ),
        ),
    ],
  );
}
