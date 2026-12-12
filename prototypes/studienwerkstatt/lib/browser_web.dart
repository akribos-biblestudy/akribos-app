import 'dart:js_interop';

@JS('history.replaceState')
external void _replaceState(JSAny? data, JSString title, JSString url);

void setPreviewAddress(Uri uri) =>
    _replaceState(null, ''.toJS, uri.toString().toJS);

@JS('window.isSecureContext')
external bool get secureContext;
bool get useBrowserCopy => !secureContext;
@JS('copyStudyTemplate')
external bool _copyTemplate(JSString value);
bool copyInBrowser(String value) => _copyTemplate(value.toJS);
