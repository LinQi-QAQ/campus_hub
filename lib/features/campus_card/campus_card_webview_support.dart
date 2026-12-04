import 'dart:convert';

import 'campus_card_parser.dart';

const _textMarker = 'campus-card:';

const campusCardNoCacheHeaders = <String, String>{
  'Cache-Control': 'no-cache',
  'Pragma': 'no-cache',
};

final _invalidNavigation = RegExp(r'[\s\x00-\x1f\x7f\\]|%(?![0-9a-fA-F]{2})');
const _blockedNavigationSchemes = {
  'javascript',
  'vbscript',
  'data',
  'file',
  'content',
  'intent',
  'android-app',
  'blob',
  'about',
  'view-source',
  'chrome',
  'chrome-extension',
  'resource',
  'jar',
  'shell',
  'app-settings',
  'tel',
  'sms',
  'smsto',
};

Uri? campusCardNavigationUri(String value) {
  final url = value.trim();
  if (_invalidNavigation.hasMatch(url)) return null;
  final uri = Uri.tryParse(url);
  if (uri == null ||
      !uri.hasScheme ||
      uri.userInfo.isNotEmpty ||
      url.length == uri.scheme.length + 1 ||
      _blockedNavigationSchemes.contains(uri.scheme)) {
    return null;
  }
  if ((uri.hasAuthority || uri.isScheme('http') || uri.isScheme('https')) &&
      uri.host.isEmpty) {
    return null;
  }
  return uri;
}

String campusCardVisibleTextScript(String origin) =>
    '''
(() => {
  const expectedOrigin = ${jsonEncode(origin)};
  const auth = new RegExp(${jsonEncode(campusCardAuthRoutePattern)}, 'i');
  const routeSelectors = ${jsonEncode(campusCardRouteSelectors)};
  const limit = $campusCardTextLimit;

  function isBusinessPage(view, doc) {
    if (!view || !doc || doc.readyState !== 'complete') return false;
    const page = view.location;
    if (page.origin !== expectedOrigin ||
        auth.test(decodeURIComponent(page.pathname)) ||
        auth.test(decodeURIComponent(page.hash))) return false;
    // Only examine the named routing selectors to reject login pages.
    // Do not decode, capture or return unrelated query values.
    for (const part of page.search.slice(1).split('&')) {
      const equals = part.indexOf('=');
      if (equals < 0) continue;
      const key = decodeURIComponent(part.slice(0, equals)).toLowerCase();
      if (routeSelectors.includes(key) &&
          auth.test(decodeURIComponent(part.slice(equals + 1).split('+').join(' ')))) {
        return false;
      }
    }
    return true;
  }

  try {
    if (!isBusinessPage(window, document)) return '';
  } catch (_) {
    return '';
  }
  let visible = (document.body?.innerText ?? '').slice(0, limit);
  for (const frame of document.querySelectorAll('iframe')) {
    if (visible.length + 2 >= limit) break;
    try {
      const rect = frame.getBoundingClientRect();
      const style = getComputedStyle(frame);
      if (rect.width <= 0 || rect.height <= 0 ||
          style.visibility !== 'visible' || style.opacity === '0') continue;
      const doc = frame.contentDocument;
      if (!isBusinessPage(frame.contentWindow, doc)) continue;
      const bodyText = doc.body?.innerText;
      if (bodyText) visible += '\\n\\n' + bodyText.slice(0, limit - visible.length - 2);
    } catch (_) {
      // Cross-origin and navigating frames are intentionally skipped.
    }
  }
  return '$_textMarker' + visible;
})()
''';

String decodeCampusCardVisibleText(Object result) {
  if (result is! String) return '';
  // Android can return a JSON-quoted string, whereas WKWebView returns it raw.
  final decoded = result.startsWith('"') ? jsonDecode(result) : result;
  return decoded is String && decoded.startsWith(_textMarker)
      ? decoded.substring(_textMarker.length)
      : '';
}
