import 'dart:convert';
import 'dart:typed_data';

class ParcelIdentitySnapshot {
  const ParcelIdentitySnapshot({
    required this.barcodeBytes,
    required this.capturedAt,
    this.codeText = '',
    this.hint = '',
  });

  final Uint8List barcodeBytes;
  final String codeText;
  final String hint;
  final DateTime capturedAt;
}

enum ParcelIdentityProbeStatus { loading, ready, interactive, failed }

class ParcelIdentityProbeResult {
  const ParcelIdentityProbeResult(this.status, {this.snapshot});

  final ParcelIdentityProbeStatus status;
  final ParcelIdentitySnapshot? snapshot;
}

bool isParcelIdentityCodePageUri(Uri uri) {
  if (!_isOfficialHttps(uri)) return false;
  return switch (uri.host) {
    'page.cainiao.com' => uri.path.contains('/identity-code'),
    'market.m.taobao.com' => uri.path.toLowerCase().contains('authcode'),
    _ => false,
  };
}

bool isParcelIdentityAuthUri(Uri uri) {
  if (!_isOfficialHttps(uri)) return false;
  final host = uri.host;
  return (host.endsWith('.taobao.com') || host.endsWith('.cainiao.com')) &&
      const {
        'login',
        'passport',
        'havana',
        'auth',
        'oauth',
        'sso',
      }.contains(host.split('.').first);
}

bool _isOfficialHttps(Uri uri) =>
    uri.isScheme('https') && uri.port == 443 && !uri.authority.contains('@');

const _maxImageBytes = 256 * 1024;
const _maxEncodedBytes = ((_maxImageBytes + 2) ~/ 3) * 4;
const _maxPayloadLength = _maxEncodedBytes * 2 + 1024;
const _pngPrefix = 'data:image/png;base64,';
const _pngMagic = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
const _failed = ParcelIdentityProbeResult(ParcelIdentityProbeStatus.failed);
final _safeBase64 = RegExp(r'^[A-Za-z0-9+/]+={0,2}$');
final _safeCode = RegExp(r'^[A-Za-z0-9\-\s]{6,32}$');
final _codeSeparators = RegExp(r'[-\s]+');
final _phone = RegExp(r'^(?:(?:00)?86)?1[3-9]\d{9}$');
final _timer = RegExp(r'^\d{1,2}:[0-5]\d$');
final _hintWords = RegExp(r'有效|刷新|剩余');
final _hintCharacters = RegExp(r'^[\d\s:：.。!！()（）秒分小时天内有效剩余刷新失过期后自动码将已更新约-]+$');

String _cleanCode(Object? value) {
  if (value is! String || value.length > 32) return '';
  final code = value.trim();
  if (!_safeCode.hasMatch(code)) return '';
  final compact = code.replaceAll(_codeSeparators, '');
  return compact.length >= 6 && !_phone.hasMatch(compact) ? code : '';
}

String formatParcelIdentityCode(String value) {
  final code = _cleanCode(value).replaceAll(_codeSeparators, '');
  return RegExp(r'.{1,4}').allMatches(code).map((part) => part[0]!).join(' ');
}

String _cleanHint(Object? value) {
  if (value is! String || value.length > 24) return '';
  final hint = value.trim();
  return _timer.hasMatch(hint) ||
          (_hintWords.hasMatch(hint) && _hintCharacters.hasMatch(hint))
      ? hint
      : '';
}

ParcelIdentityProbeResult parseParcelIdentityProbe(
  Object? raw, {
  required DateTime now,
}) {
  try {
    var payload = raw;
    for (var depth = 0; depth < 2 && payload is String; depth++) {
      if (payload.length > _maxPayloadLength) return _failed;
      payload = jsonDecode(payload);
    }
    if (payload is! Map<String, dynamic>) return _failed;
    final status = switch (payload['status']) {
      'loading' => ParcelIdentityProbeStatus.loading,
      'interactive' => ParcelIdentityProbeStatus.interactive,
      'ready' => ParcelIdentityProbeStatus.ready,
      _ => ParcelIdentityProbeStatus.failed,
    };
    if (status != ParcelIdentityProbeStatus.ready) {
      return ParcelIdentityProbeResult(status);
    }
    final image = payload['barcode'];
    if (image is! String ||
        !image.startsWith(_pngPrefix) ||
        image.length > _pngPrefix.length + _maxEncodedBytes) {
      return _failed;
    }
    final encoded = image.substring(_pngPrefix.length);
    if (encoded.length % 4 != 0 || !_safeBase64.hasMatch(encoded)) {
      return _failed;
    }
    final bytes = base64Decode(encoded);
    if (bytes.length < 33 || bytes.length > _maxImageBytes) return _failed;
    for (final (index, byte) in _pngMagic.indexed) {
      if (bytes[index] != byte) return _failed;
    }
    // Check the IHDR dimensions before passing compressed data to the UI codec.
    final header = ByteData.sublistView(bytes);
    if (header.getUint32(8) != 13 || header.getUint32(12) != 0x49484452) {
      return _failed;
    }
    final width = header.getUint32(16);
    final height = header.getUint32(20);
    if (width == 0 ||
        height == 0 ||
        width > 4096 ||
        height > 4096 ||
        width * height > 4 * 1024 * 1024) {
      return _failed;
    }
    return ParcelIdentityProbeResult(
      status,
      snapshot: ParcelIdentitySnapshot(
        barcodeBytes: bytes,
        codeText: _cleanCode(payload['codeText']),
        hint: _cleanHint(payload['hint']),
        capturedAt: now,
      ),
    );
  } on FormatException {
    return _failed;
  }
}

const parcelIdentityExtractionScript = r'''
(() => {
  const {protocol, hostname, port, pathname} = window.location;
  const allowed = protocol === 'https:' && (!port || port === '443') &&
    ((hostname === 'page.cainiao.com' && pathname.includes('/identity-code')) ||
     (hostname === 'market.m.taobao.com' && pathname.toLowerCase().includes('authcode')));
  if (!allowed) return JSON.stringify({status: 'failed'});

  const pngPrefix = 'data:image/png;base64,';
  const maxLength = pngPrefix.length + 349528;
  function visible(node) {
    if (!node || !node.getClientRects().length) return false;
    for (let parent = node; parent; parent = parent.parentElement) {
      const style = getComputedStyle(parent);
      if (style.display === 'none' || style.visibility !== 'visible' ||
          Number(style.opacity) === 0 || parent.getAttribute('aria-hidden') === 'true') return false;
    }
    const rect = node.getBoundingClientRect();
    return rect.width > 0 && rect.height > 0;
  }
  function pixelsAllowed(width, height) {
    return width > 0 && height > 0 && width * height <= 4 * 1024 * 1024;
  }
  function barcodeFrom(node) {
    if (!visible(node)) return '';
    let value = '';
    if (node.tagName === 'IMG' && node.complete &&
        pixelsAllowed(node.naturalWidth, node.naturalHeight)) {
      value = node.currentSrc || node.getAttribute('src') || '';
    } else if (node.tagName === 'CANVAS' && pixelsAllowed(node.width, node.height)) {
      try { value = node.toDataURL('image/png'); } catch (_) { return ''; }
    }
    return value.startsWith(pngPrefix) && value.length <= maxLength ? value : '';
  }
  function directText(node, limit) {
    let text = '';
    for (const child of node.childNodes) {
      if (child.nodeType !== 3) continue;
      text += child.nodeValue || '';
      if (text.length > limit) return '';
    }
    return text.trim();
  }
  function shortText(container) {
    const codePattern = /^[A-Za-z0-9\-\s]{6,32}$/;
    const phonePattern = /^(?:(?:00)?86)?1[3-9]\d{9}$/;
    const hintPattern = /^[\d\s:：.。!！()（）秒分小时天内有效剩余刷新失过期后自动码将已更新约-]+$/;
    let codeText = '', hint = '';
    const fields = container
      ? [container, ...container.querySelectorAll('div,p,span,b,strong,em,small,label')].slice(0, 32)
      : [];
    for (const node of fields) {
      if (!visible(node) || node.closest(
        '[class*="nick" i],[id*="nick" i],[class*="phone" i],[id*="phone" i],[class*="username" i]'
      )) continue;
      const text = directText(node, 32);
      if (!codeText && codePattern.test(text) && !phonePattern.test(text.replace(/[-\s]+/g, ''))) {
        codeText = text;
      }
      if (!hint && text.length <= 24 &&
          (/^\d{1,2}:[0-5]\d$/.test(text) || (/有效|刷新|剩余/.test(text) && hintPattern.test(text)))) {
        hint = text;
      }
    }
    return {codeText, hint};
  }

  const primary = document.getElementById('auth-code-id');
  let node = primary && (primary.matches('img,canvas') ? primary : primary.querySelector('img,canvas'));
  let barcode = barcodeFrom(node);
  if (!primary) {
    const main = document.querySelector('main,[role="main"]') || document.querySelector('#root,#app');
    if (main) {
      const candidates = [];
      for (const item of main.querySelectorAll('img[src^="data:image/png;base64,"],canvas')) {
        const rect = item.getBoundingClientRect();
        if (rect.width >= 100 && rect.height >= 40 && visible(item)) {
          candidates.push(item);
        }
      }
      const nextToDetails = candidates.filter(item => {
        const container = item.parentElement;
        return container && (container.querySelector('[class*="home-details"]') ||
          container.parentElement?.querySelector('[class*="home-details"]'));
      });
      const ranked = nextToDetails.length ? nextToDetails : candidates;
      if (ranked.length === 1) {
        node = ranked[0];
        barcode = barcodeFrom(node);
      }
    }
  }
  const frames = document.querySelectorAll('iframe[src*="login" i],iframe[src*="passport" i]');
  const buttons = document.querySelectorAll('button,[role="button"],[role="dialog"] a,[class*="button" i]');
  const authLabel = /^(授权申请|同意并授权|同意授权|确认授权|立即授权|授权登录|立即登录|去登录|请登录)$/;
  const interactive = [...frames].some(visible) || [...buttons].some(node =>
    visible(node) && (authLabel.test(directText(node, 24)) ||
      [...node.querySelectorAll('span,strong,b')].some(label =>
        visible(label) && authLabel.test(directText(label, 24)))));
  if (interactive) return JSON.stringify({status: 'interactive'});
  if (!barcode) return JSON.stringify({status: 'loading'});
  const scope = node.parentElement;
  const details = scope?.closest('[class*="home-details"]') ||
    scope?.querySelector('[class*="home-details"]') ||
    scope?.parentElement?.querySelector('[class*="home-details"]') ||
    document.querySelector('[class*="home-details"]') || scope;
  return JSON.stringify({status: 'ready', barcode, ...shortText(details)});
})()
''';
