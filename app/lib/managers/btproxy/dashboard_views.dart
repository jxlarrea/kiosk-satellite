import '../home_assistant/custom_pages.dart';

/// The start of a native dashboard's link, and of its select options.
const nativeDashboardLinkPrefix = 'ks://dashboard/';

/// Whether a select option names a native dashboard view.
bool isNativeDashboardOption(String option) =>
    option.startsWith(nativeDashboardLinkPrefix);

/// The dashboard-view select option a URL corresponds to, or null when it
/// is none of them. A bare dashboard url renders that dashboard's first
/// view, so it maps to the first option under that url_path.
/// Origin-agnostic on purpose: with the secure context proxy on, the page
/// lives on a loopback origin and only the path is trustworthy.
///
/// The ESPHome Dashboard select derives its state from the current URL
/// through this, so the option list and the page agree on what a view is.
String? matchDashboardView(String url, List<String> options) {
  if (options.isEmpty) return null;
  // A native dashboard is an option by its own ks://dashboard link, and a
  // link without a view reads as its first view, as a bare url_path does.
  if (url.trim().toLowerCase().startsWith(nativeDashboardLinkPrefix)) {
    final link = url
        .trim()
        .toLowerCase()
        .split(RegExp('[?#]'))
        .first
        .replaceFirst(RegExp(r'/+$'), '');
    if (options.contains(link)) return link;
    if (link.substring(nativeDashboardLinkPrefix.length).contains('/')) {
      return null;
    }
    final first = options.firstWhere(
      (o) => o.startsWith('$link/'),
      orElse: () => '',
    );
    return first.isEmpty ? null : first;
  }
  final uri = Uri.tryParse(url);
  // A custom page on another server is an option by its whole URL.
  final external = uri == null || !uri.hasAuthority
      ? null
      : externalPageUrl(uri);
  if (external != null &&
      options.contains('$customPagesDashboardPath/$external')) {
    return '$customPagesDashboardPath/$external';
  }
  // A custom page keeps its query and fragment, which pick its layout.
  final path = uri == null ? '' : navPathOfUri(uri);
  if (path.isEmpty) return null;
  if (options.contains(path)) return path;
  if (path.contains('/')) return null;
  final first = options.firstWhere(
    (o) => o.startsWith('$path/'),
    orElse: () => '',
  );
  return first.isEmpty ? null : first;
}
