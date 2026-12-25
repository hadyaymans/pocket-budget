{{flutter_js}}
{{flutter_build_config}}

// Flutter's own service worker is left out on purpose: it would compete with offline.js for the
// same page and make it reload again and again.
_flutter.loader.load();
