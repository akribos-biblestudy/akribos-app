import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/app_scope.dart';
import '../../widgets/action_form.dart';
import '../../widgets/common.dart';
import '../../widgets/remote_page.dart';

Future<void> _finishAuthentication(AppScope scope, String destination) async {
  try {
    await scope.authenticationChanged();
  } finally {
    // The auth response already succeeded; a failed bootstrap must neither keep
    // the old private screen nor strand the form after its session changed.
    await scope.open(destination);
  }
}

class AuthScreen extends StatelessWidget {
  const AuthScreen({super.key, required this.path});
  final String path;
  @override
  Widget build(BuildContext context) {
    if (Uri.parse(path).path == '/logout') {
      return PageBody(
        maxWidth: 560,
        children: [
          ActionForm(
            title: 'Abmelden',
            path: '/logout',
            action: 'default',
            fields: const [],
            submitLabel: 'Auf diesem Gerät abmelden',
            onResult: (result) async {
              if (result.isSuccess || result.isRedirect) {
                final scope = AppScope.of(context);
                try {
                  await scope.api.clearSession();
                } finally {
                  await _finishAuthentication(scope, '/Joh1');
                }
              }
            },
          ),
        ],
      );
    }
    return RemotePage(
      path: path,
      builder: (context, data, reload) {
        final route = Uri.parse(path).path;
        if (route == '/login' || route == '/register') {
          return _LoginForm(
            key: ValueKey(path),
            path: path,
            data: data,
            reload: reload,
          );
        }
        if (route == '/register/check-email') {
          return const PageBody(
            maxWidth: 560,
            children: [
              Text(
                'Bitte prüfe dein E-Mail-Postfach und bestätige deine Adresse.',
              ),
            ],
          );
        }
        final reset = route.startsWith('/password-reset/');
        final verify =
            route.startsWith('/login/verify/') ||
            route.startsWith('/register/verify/');
        final pending = asMap(data['pending']);
        if (verify &&
            (route.startsWith('/login/verify/')
                ? pending.isEmpty
                : data['valid'] != true)) {
          return PageBody(
            maxWidth: 560,
            children: [
              const Text(
                'Dieser Link ist ungültig, abgelaufen oder wurde bereits verwendet.',
              ),
              TextButton(
                onPressed: () => AppScope.of(context).open('/login?restart=1'),
                child: const Text('Neue Anmeldung starten'),
              ),
            ],
          );
        }
        return PageBody(
          maxWidth: 560,
          children: [
            if (verify)
              Text(
                asString(pending['email']),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ActionForm(
              title: reset
                  ? 'Neues Passwort'
                  : verify
                  ? 'E-Mail bestätigen'
                  : 'Passwort zurücksetzen',
              path: path,
              action: 'default',
              shouldSaveAutofill: reset
                  ? (result) =>
                        result.isRedirect &&
                        Uri.parse(result.location!).path == '/account'
                  : null,
              fields: reset
                  ? const [
                      FormFieldSpec(
                        'password',
                        'Neues Passwort',
                        kind: FieldKind.password,
                        autofillHints: [AutofillHints.newPassword],
                        required: true,
                      ),
                      FormFieldSpec(
                        'passwordRepeat',
                        'Passwort wiederholen',
                        kind: FieldKind.password,
                        autofillHints: [AutofillHints.newPassword],
                        required: true,
                      ),
                    ]
                  : verify
                  ? const []
                  : const [
                      FormFieldSpec(
                        'email',
                        'E-Mail-Adresse',
                        kind: FieldKind.email,
                        autofillHints: [
                          AutofillHints.username,
                          AutofillHints.email,
                        ],
                        required: true,
                      ),
                    ],
              submitLabel: verify
                  ? 'Bestätigen'
                  : reset
                  ? 'Passwort speichern'
                  : 'Link senden',
              onResult: (result) async {
                if (result.isRedirect) {
                  final scope = AppScope.of(context);
                  await _finishAuthentication(scope, result.location!);
                } else if (result.isSuccess && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Die Anfrage wurde verarbeitet. Bitte prüfe gegebenenfalls dein Postfach.',
                      ),
                    ),
                  );
                }
              },
            ),
          ],
        );
      },
    );
  }
}

class _LoginForm extends StatefulWidget {
  const _LoginForm({
    super.key,
    required this.path,
    required this.data,
    required this.reload,
  });
  final String path;
  final Json data;
  final Future<void> Function() reload;
  @override
  State<_LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends State<_LoginForm> {
  String _step = 'email', _email = '';
  bool _unverified = false;
  @override
  void initState() {
    super.initState();
    _readPending();
  }

  @override
  void didUpdateWidget(_LoginForm old) {
    super.didUpdateWidget(old);
    if (old.data != widget.data) _readPending();
  }

  void _readPending() {
    final pending = asMap(widget.data['pending']);
    if (pending.isNotEmpty) {
      _step = 'code';
      _email = asString(pending['email']);
    } else {
      _step = 'email';
    }
  }

  String _failureMessage(ApiResult result) =>
      result.data['error'] == 'unavailable'
      ? 'Die Anmeldung ist mit dieser Adresse derzeit nicht möglich.'
      : result.message;

  Future<void> _result(ApiResult result) async {
    if (!mounted) return;
    if (result.isRedirect) {
      if (result.location == widget.path) {
        await widget.reload();
      } else if (result.location!.startsWith('/login')) {
        await AppScope.of(context).open(result.location!);
      } else {
        final scope = AppScope.of(context);
        await _finishAuthentication(scope, result.location!);
      }
    } else if (result.data['step'] != null) {
      setState(() {
        _step = asString(result.data['step']);
        _email = asString(result.data['email'], _email);
        _unverified = result.data['error'] == 'unverified';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final redirectTo = asString(widget.data['redirectTo'], '/');
    return PageBody(
      maxWidth: 520,
      children: [
        const SizedBox(height: 24),
        Icon(
          Icons.auto_stories_rounded,
          size: 48,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(height: 16),
        Text(
          'Willkommen bei Akribos',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Text(
            'Deine Bibel. Deine Gedanken. Auf allen Geräten.',
            textAlign: TextAlign.center,
          ),
        ),
        if (_step == 'code')
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(_email, textAlign: TextAlign.center),
          ),
        ActionForm(
          key: ValueKey(_step),
          title: switch (_step) {
            'password' => 'Mit Passwort anmelden',
            'code' => 'Code aus deiner E-Mail',
            _ => 'Anmelden oder Konto erstellen',
          },
          path: '/login',
          action: switch (_step) {
            'password' => 'login',
            'code' => 'code',
            _ => 'start',
          },
          hidden: {
            'redirectTo': redirectTo,
            if (_step == 'code') 'email': _email,
            'company': '',
          },
          fields: switch (_step) {
            'password' => [
              FormFieldSpec(
                'email',
                'E-Mail-Adresse',
                value: _email,
                kind: FieldKind.email,
                autofillHints: const [
                  AutofillHints.username,
                  AutofillHints.email,
                ],
                textInputAction: TextInputAction.next,
                required: true,
              ),
              const FormFieldSpec(
                'password',
                'Passwort',
                kind: FieldKind.password,
                autofillHints: [AutofillHints.password],
                required: true,
              ),
            ],
            'code' => const [
              FormFieldSpec(
                'code',
                'Sechsstelliger Code',
                kind: FieldKind.number,
                autofillHints: [AutofillHints.oneTimeCode],
                required: true,
              ),
            ],
            _ => [
              FormFieldSpec(
                'email',
                'E-Mail-Adresse',
                value: _email,
                kind: FieldKind.email,
                autofillHints: const [
                  AutofillHints.username,
                  AutofillHints.email,
                ],
                required: true,
              ),
            ],
          },
          submitLabel: _step == 'email' ? 'Weiter' : 'Anmelden',
          shouldSaveAutofill: (result) =>
              _step == 'password' &&
              result.isRedirect &&
              !Uri.parse(result.location!).path.startsWith('/login'),
          failureMessage: _failureMessage,
          onResult: _result,
        ),
        if (_step == 'code')
          ActionButton(
            label: 'Neuen Code senden',
            onPressed: () async {
              final result = await AppScope.of(context).api.action(
                '/login',
                'start',
                {'email': _email, 'redirectTo': redirectTo},
              );
              if (!result.isSuccess && !result.isRedirect && context.mounted) {
                showError(context, _failureMessage(result));
              }
              await _result(result);
            },
          ),
        if (_step == 'password')
          TextButton(
            onPressed: () => AppScope.of(context).open('/password-reset'),
            child: const Text('Passwort vergessen?'),
          ),
        if (_step == 'password' && _unverified)
          ActionButton(
            label: 'Aktivierungslink erneut senden',
            onPressed: () async {
              final result = await AppScope.of(context).api
                  .action('/login', 'resend', {'email': _email});
              if (context.mounted) {
                showError(
                  context,
                  result.isSuccess
                      ? 'Bitte prüfe dein E-Mail-Postfach.'
                      : result.message,
                );
              }
            },
          ),
        if (_step != 'email')
          TextButton(
            onPressed: () => AppScope.of(context).open(
              '/login?restart=1&redirectTo=${Uri.encodeComponent(redirectTo)}',
            ),
            child: const Text('Andere E-Mail-Adresse verwenden'),
          ),
        TextButton(
          onPressed: () => AppScope.of(context).open('/Joh1'),
          child: const Text('Ohne Anmeldung lesen'),
        ),
      ],
    );
  }
}
