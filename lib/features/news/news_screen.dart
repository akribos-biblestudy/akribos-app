import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/app_scope.dart';
import '../../widgets/common.dart';
import '../../widgets/remote_page.dart';

class NewsScreen extends StatefulWidget {
  const NewsScreen({super.key, required this.path});

  final String path;

  @override
  State<NewsScreen> createState() => _NewsScreenState();
}

class _NewsScreenState extends State<NewsScreen> {
  bool _saving = false;
  final _linkedEntry = GlobalKey();
  bool _positioned = false;

  void _positionLinkedEntry() {
    if (_positioned) return;
    _positioned = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final anchor = _linkedEntry.currentContext;
      if (mounted && anchor != null) {
        Scrollable.ensureVisible(anchor, alignment: 0.05);
      }
    });
  }

  Future<void> _submit(
    String action,
    Json fields,
    Future<void> Function() reload,
  ) async {
    if (_saving) return;
    final scope = AppScope.of(context);
    setState(() => _saving = true);
    try {
      await runAction(
        context,
        '/news',
        action,
        fields,
        reload: () async {
          await reload();
          if (mounted && action == 'read') await scope.refreshSession();
        },
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => RemotePage(
    path: widget.path,
    builder: (context, data, reload) {
      final entries = asMaps(data['entries']);
      final target = Uri.parse(widget.path).queryParameters['entry'];
      if (target != null && entries.any((entry) => entry['id'] == target)) {
        _positionLinkedEntry();
      }
      final page = asInt(data['pageNumber'], 1);
      final pages = asInt(data['pageCount'], 1);
      final scope = AppScope.of(context);
      return PageBody(
        maxWidth: 720,
        children: [
          Text(
            'Neuigkeiten',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Newsletter per E-Mail'),
            subtitle: const Text(
              'Neuigkeiten und Hinweise von Akribos erhalten.',
            ),
            value: data['newsletterSubscribed'] == true,
            onChanged: _saving
                ? null
                : (value) => _submit('subscription', {
                    'subscribed': value.toString(),
                  }, reload),
          ),
          const Divider(),
          if (entries.isEmpty)
            const Text('Hier sind noch keine Neuigkeiten erschienen.'),
          for (final entry in entries) ...[
            SectionCard(
              key: target != null && target == entry['id']
                  ? _linkedEntry
                  : null,
              title: asString(entry['title']),
              children: [
                if (DateTime.tryParse(asString(entry['publishedAt']))
                    case final date?)
                  Text(
                    MaterialLocalizations.of(context)
                        .formatMediumDate(date.toLocal()),
                  ),
                const SizedBox(height: 8),
                SelectableText(
                  asString(entry['body']),
                  style: readingTextStyle(context),
                ),
                if (entry['read'] != true)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: _saving
                          ? null
                          : () => _submit('read', {'id': entry['id']}, reload),
                      icon: const Icon(Icons.done),
                      label: const Text('Als gelesen markieren'),
                    ),
                  ),
              ],
            ),
          ],
          if (pages > 1)
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Vorherige Seite',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: page > 1
                      ? () => scope.open('/news?page=${page - 1}')
                      : null,
                ),
                Text('Seite $page von $pages'),
                IconButton(
                  tooltip: 'Nächste Seite',
                  icon: const Icon(Icons.arrow_forward),
                  onPressed: page < pages
                      ? () => scope.open('/news?page=${page + 1}')
                      : null,
                ),
              ],
            ),
        ],
      );
    },
  );
}
