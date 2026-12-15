import 'package:dio/dio.dart';

import 'app_updates.dart';

/// The native news feed follows the installed release, even if a newer
/// version is already offered by the store.
class InstalledVersionHeader extends Interceptor {
  InstalledVersionHeader(this._updates);

  final AppUpdateController _updates;
  static final _release = RegExp(r'^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$');

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final uri = options.uri;
    if (uri.path.startsWith('/api/app/') &&
        uri.origin == Uri.parse(options.baseUrl).origin) {
      final version = await _updates.installedVersion();
      if (version != null && _release.hasMatch(version)) {
        options.headers['x-akribos-installed-version'] = version;
      }
    }
    handler.next(options);
  }
}
