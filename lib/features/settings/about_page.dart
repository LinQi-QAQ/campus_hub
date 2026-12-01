import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_info.dart';
import '../../core/open_source_meta.dart';
import '../../core/ui.dart';

class AboutPage extends StatefulWidget {
  const AboutPage({
    required this.appInfo,
    this.repositoryUrl = OpenSourceMeta.repositoryUrl,
    this.issuesUrl = OpenSourceMeta.issuesUrl,
    this.licenseName = OpenSourceMeta.licenseName,
    this.licenseAssetPath = OpenSourceMeta.licenseAssetPath,
    super.key,
  });

  final AppInfo appInfo;
  final String repositoryUrl;
  final String issuesUrl;
  final String licenseName;
  final String licenseAssetPath;

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  late final _runtime = Future<AppRuntimeInfo>.sync(widget.appInfo.read);

  Uri? _httpsUrl(String value) {
    final url = Uri.tryParse(value.trim());
    if (url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty) {
      return null;
    }
    return url;
  }

  Future<void> _open(Uri url) async {
    try {
      if (!await launchUrl(url, mode: LaunchMode.externalApplication) &&
          mounted) {
        inform(context, '无法打开系统浏览器');
      }
    } catch (error) {
      if (mounted) inform(context, messageFor(error));
    }
  }

  Future<void> _copy(Uri url) async {
    try {
      await Clipboard.setData(ClipboardData(text: url.toString()));
      if (mounted) inform(context, '仓库链接已复制');
    } catch (error) {
      if (mounted) inform(context, messageFor(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = _httpsUrl(widget.repositoryUrl);
    final issues = _httpsUrl(widget.issuesUrl);
    return Scaffold(
      appBar: AppBar(title: const Text('关于与开源')),
      body: FutureBuilder<AppRuntimeInfo>(
        future: _runtime,
        builder: (context, snapshot) {
          final info = snapshot.data;
          return PageColumn(
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        OpenSourceMeta.appDisplayName,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 4),
                      if (info != null) ...[
                        Text(info.versionLabel),
                        Text(info.packageName),
                      ] else
                        Text(snapshot.hasError ? '暂无法读取应用运行信息' : '正在读取应用运行信息…'),
                      const SizedBox(height: 8),
                      const Text(OpenSourceMeta.projectSummary),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('本项目开源协议'),
                  subtitle: Text(widget.licenseName),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => _ProjectLicensePage(
                        name: widget.licenseName,
                        assetPath: widget.licenseAssetPath,
                      ),
                    ),
                  ),
                ),
              ),
              const SectionTitle('GitHub 开源仓库'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (repo == null)
                        const Text('即将开源至 GitHub 仓库')
                      else
                        SelectableText(repo.toString()),
                      if (repo != null || issues != null)
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            if (repo != null) ...[
                              TextButton.icon(
                                onPressed: () => _open(repo),
                                icon: const Icon(Icons.open_in_new_rounded),
                                label: const Text('打开仓库'),
                              ),
                              TextButton.icon(
                                onPressed: () => _copy(repo),
                                icon: const Icon(Icons.content_copy_outlined),
                                label: const Text('复制仓库链接'),
                              ),
                            ],
                            if (issues != null)
                              TextButton.icon(
                                onPressed: () => _open(issues),
                                icon: const Icon(Icons.bug_report_outlined),
                                label: const Text('打开反馈页面'),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.integration_instructions_outlined),
                  title: const Text('第三方开源组件许可'),
                  subtitle: const Text('Flutter 及依赖包'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => showLicensePage(
                    context: context,
                    applicationName: OpenSourceMeta.appDisplayName,
                    applicationVersion: info?.versionLabel,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ProjectLicensePage extends StatefulWidget {
  const _ProjectLicensePage({required this.name, required this.assetPath});
  final String name;
  final String assetPath;

  @override
  State<_ProjectLicensePage> createState() => _ProjectLicensePageState();
}

class _ProjectLicensePageState extends State<_ProjectLicensePage> {
  AssetBundle? _bundle;
  Future<String?>? _text;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bundle = DefaultAssetBundle.of(context);
    if (!identical(bundle, _bundle)) {
      _bundle = bundle;
      _text = _load(bundle);
    }
  }

  Future<String?> _load(AssetBundle bundle) async {
    try {
      final text = await bundle.loadString(widget.assetPath);
      return text.trim().isEmpty ? null : text;
    } on FlutterError {
      return null;
    } on FormatException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('本项目开源协议')),
    body: FutureBuilder<String?>(
      future: _text,
      builder: (context, snapshot) => PageColumn(
        children: [
          SectionTitle(widget.name),
          if (snapshot.data case final text?)
            SelectableText(text)
          else if (snapshot.connectionState == ConnectionState.done)
            const Text('暂无法读取项目协议全文。')
          else
            const Text('正在读取协议…'),
        ],
      ),
    ),
  );
}
