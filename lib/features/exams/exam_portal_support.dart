import 'dart:convert';

import '../campus_card/campus_card_parser.dart';
import '../campus_card/campus_card_webview_support.dart';
import 'exam_models.dart';

final _officialSites = [
  Uri.parse(defaultExamPortalUrl),
  Uri.parse(scuecPortalHomeUrl),
  Uri.https('webvpn.scuec.edu.cn'),
];
const _authHosts = {'id', 'auth', 'sso', 'login', 'cas', 'passport'};
const _authPattern =
    r'(^|[/#])(?:authserver|login|log-in|signin|sign-in|oauth2?|cas|sso|passport)(?:$|[/._?;#-])';
final _authRoute = RegExp(_authPattern, caseSensitive: false);

Uri? examPortalNavigationUri(String raw) {
  final uri = campusCardNavigationUri(raw);
  return uri != null &&
          (uri.isScheme('http') || uri.isScheme('https')) &&
          !uri.authority.contains('@')
      ? uri
      : null;
}

bool isExamPortalAuthUri(Uri url, Uri configured) =>
    _authHosts.contains(url.host.split('.').first) ||
    isAuthenticationPage(url, configured) ||
    _authRoute.hasMatch(url.path) ||
    _authRoute.hasMatch(url.fragment);

bool canReadExamPortal(Uri current, Uri configured) =>
    examPortalNavigationUri(current.toString()) != null &&
    !isExamPortalAuthUri(current, configured) &&
    [
      configured,
      ..._officialSites,
    ].any((site) => canReadCampusCardPage(current, site));

String examPortalExtractionScript(String origin) =>
    '''
(() => {
  const origin = ${jsonEncode(origin)};
  const auth = new RegExp(${jsonEncode(_authPattern)}, 'i');
  const authHost = ${jsonEncode(_authHosts.toList())};
  const selectors = ${jsonEncode(campusCardRouteSelectors)};
  const clean = (text, limit) => String(text || '').trim().slice(0, limit);
  let budget = 70000;
  function allowed(view, doc) {
    if (!view || !doc || doc.readyState !== 'complete') return false;
    const url = view.location;
    if (url.origin !== origin || authHost.includes(url.hostname.split('.')[0]) ||
        auth.test(decodeURIComponent(url.pathname)) || auth.test(decodeURIComponent(url.hash))) return false;
    for (const part of url.search.slice(1).split('&')) {
      const equals = part.indexOf('=');
      if (equals < 0) continue;
      const key = decodeURIComponent(part.slice(0, equals)).toLowerCase();
      if (selectors.includes(key) && auth.test(decodeURIComponent(part.slice(equals + 1)))) return false;
    }
    return !Array.from(doc.querySelectorAll('form[action]')).some(form => {
      const action = new URL(form.getAttribute('action'), url.origin);
      return visible(view, form) &&
        (authHost.includes(action.hostname.split('.')[0]) || auth.test(action.pathname));
    });
  }
  function visible(view, element) {
    const rect = element.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) return false;
    for (let node = element; node; node = node.parentElement) {
      const style = view.getComputedStyle(node);
      if (style.display === 'none' || style.visibility !== 'visible' || Number(style.opacity) === 0) {
        return false;
      }
    }
    return true;
  }
  function takeText(value, maximum) {
    const text = clean(value, Math.min(budget, maximum));
    budget -= text.length;
    return text;
  }
  function extract(view, doc) {
    if (!allowed(view, doc)) return null;
    const context = clean(doc.title, 120);
    const tables = [];
    for (const table of Array.from(doc.querySelectorAll('table')).slice(0, 30)) {
      if (budget <= 0) break;
      if (!visible(view, table)) continue;
      const rows = Array.from(table.rows).slice(0, 250)
        .filter(row => visible(view, row));
      const cells = row => Array.from(row.cells).slice(0, 32)
        .map(cell => visible(view, cell) ? takeText(cell.innerText, 300) : '');
      const header = rows.slice(0, 6).findIndex(row => cells(row).some(value =>
        /^(课程名称|考试科目|科目|课程|名称|Course)\$/i.test(value)));
      if (header < 0) continue;
      const headers = cells(rows[header]);
      const values = [];
      for (const row of rows.slice(header + 1)) {
        if (budget <= 0) break;
        values.push(cells(row));
      }
      tables.push({headers, rows: values, caption: clean(table.caption?.innerText, 120)});
    }
    const text = tables.length ? '' : takeText(doc.body?.innerText, 20000);
    return {context, tables, text};
  }
  try {
    const payload = extract(window, document);
    if (!payload) return '';
    const frames = [];
    for (const frame of Array.from(document.querySelectorAll('iframe')).slice(0, 8)) {
      if (budget <= 0) break;
      try {
        if (!visible(window, frame)) continue;
        const value = extract(frame.contentWindow, frame.contentDocument);
        if (value) frames.push(value);
      } catch (_) {
        // Cross-origin or navigating frame.
      }
    }
    return JSON.stringify({...payload, frames});
  } catch (_) {
    return '';
  }
})()
''';
