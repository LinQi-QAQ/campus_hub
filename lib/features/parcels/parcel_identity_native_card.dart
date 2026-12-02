import 'package:material_ui/material_ui.dart';

import '../../core/ui.dart' show tabularFigures;
import 'parcel_identity_code.dart';

class ParcelIdentityNativeCard extends StatefulWidget {
  const ParcelIdentityNativeCard({
    required this.snapshot,
    required this.failed,
    required this.boosted,
    required this.onRefresh,
    required this.onShowWeb,
    required this.onLogin,
    required this.onUseAlternate,
    super.key,
  });

  final ParcelIdentitySnapshot? snapshot;
  final bool failed;
  final bool boosted;
  final VoidCallback? onRefresh;
  final VoidCallback? onShowWeb;
  final VoidCallback? onLogin;
  final VoidCallback? onUseAlternate;

  @override
  State<ParcelIdentityNativeCard> createState() =>
      _ParcelIdentityNativeCardState();
}

class _ParcelIdentityNativeCardState extends State<ParcelIdentityNativeCard> {
  @override
  void didUpdateWidget(covariant ParcelIdentityNativeCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(
      oldWidget.snapshot?.barcodeBytes,
      widget.snapshot?.barcodeBytes,
    )) {
      _evict(oldWidget.snapshot);
    }
  }

  @override
  void dispose() {
    _evict(widget.snapshot);
    super.dispose();
  }

  void _evict(ParcelIdentitySnapshot? snapshot) {
    if (snapshot != null) {
      PaintingBinding.instance.imageCache.evict(
        MemoryImage(snapshot.barcodeBytes),
      );
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: switch (widget.snapshot) {
                final snapshot? => _ready(context, snapshot),
                null => _waiting(context),
              },
            ),
          ),
        ),
      ),
    ),
  );

  Widget _ready(BuildContext context, ParcelIdentitySnapshot snapshot) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final code = formatParcelIdentityCode(snapshot.codeText);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                child: Text(
                  widget.boosted ? '实时动态码 · 已自动提亮' : '实时动态码',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onPrimaryContainer,
                  ),
                ),
              ),
            ),
            if (snapshot.hint.isNotEmpty)
              Text(
                snapshot.hint,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontFeatures: tabularFigures,
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        ColoredBox(
          key: const ValueKey('parcel-identity-scan-area'),
          color: Colors.white,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 180),
                  child: Image.memory(
                    snapshot.barcodeBytes,
                    width: double.infinity,
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.none,
                    gaplessPlayback: true,
                    semanticLabel: '菜鸟身份码条码',
                    errorBuilder: (context, error, stackTrace) => const Text(
                      '身份码图片无法显示',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xff111827)),
                    ),
                  ),
                ),
                if (code.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    code,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: const Color(0xff111827),
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w700,
                      fontFeatures: tabularFigures,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text('动态身份码仅在内存中实时同步，不保存到本地', style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        _actions([_refreshButton('刷新身份码'), _webButton('查看原网页')]),
      ],
    );
  }

  Widget _waiting(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (!widget.failed) ...[
        const SizedBox.square(
          dimension: 24,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
        const SizedBox(height: 12),
      ],
      Text(
        widget.failed ? '暂时无法获取身份码' : '正在获取菜鸟动态身份码…',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      _actions(
        widget.failed
            ? [
                _refreshButton('重新获取'),
                _webButton('打开原网页查看'),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed: widget.onUseAlternate,
                  child: const Text('切换备用入口'),
                ),
              ]
            : [
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed: widget.onLogin,
                  child: const Text('切换到网页登录'),
                ),
              ],
      ),
    ],
  );

  Widget _actions(List<Widget> buttons) =>
      Wrap(spacing: 8, runSpacing: 4, children: buttons);

  Widget _refreshButton(String label) => FilledButton.tonalIcon(
    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
    onPressed: widget.onRefresh,
    icon: const Icon(Icons.refresh_rounded),
    label: Text(label),
  );

  Widget _webButton(String label) => TextButton(
    style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
    onPressed: widget.onShowWeb,
    child: Text(label),
  );
}
