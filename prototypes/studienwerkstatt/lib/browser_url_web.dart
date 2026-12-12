import 'dart:js_interop';

@JS('history.replaceState')
external void _replaceState(JSAny? data, JSString title, JSString url);

void setPreviewAddress(Uri uri) =>
    _replaceState(null, ''.toJS, uri.toString().toJS);
