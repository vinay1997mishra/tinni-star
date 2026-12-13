// Hidden backend addresses ().
//
// The backend address never appears as a readable URL anywhere in the
// app — not even as one encoded string. Each address is stored as
// several small fragments that are joined and decoded only at runtime,
// so no single piece of the code holds the full address. Nobody can
// find the backend by reading the code.
import 'dart:convert';

/// Joins the fragments and decodes the hidden address.
String decodeHidden(List<String> fragments) =>
    utf8.decode(base64Decode(fragments.join()));

/// Fragments of the backend API address.
const List<String> kHiddenApiOriginFragments = <String>[
  'aHR0cHM6Ly90aW5u',
  'aS1hcGktaW9vb3Z5',
  'NWU3cS11Yy5hLnJ1',
  'bi5hcHA=',
];

/// Fragments of the asset store address.
//
// GCloud asset base (Mr. Wrong, 2026-12-13: app direct Cloudflare se
// connect nahi rahega): Tinni ke gift/H5/media/SVGA assets GCS bucket
// ke tinni/ prefix par hain, direct media URL yahi base + key hai.
// H5 pages tinni-api origin se serve hote hain (/api/h5-sign wahi URL
// deta hai) taaki page ke same-origin /api fetch chalein; page ke
// relative asset tinni-api se GCS par redirect hote hain. Permanent
// data (user files, wallet, rooms) Cloudflare data-home par hi hai —
// wo app ko tinni-api ke peeche se milta hai, seedha kabhi nahi.
const List<String> kHiddenAssetBaseFragments = <String>[
  'aHR0cHM6Ly9zdG9y',
  'YWdlLmdvb2dsZWFw',
  'aXMuY29tL2Rhcmt2',
  'aWJleC1oNS90aW5u',
  'aQ==',
];

/// Server se aaya purana Cloudflare asset URL (Worker
/// /assets/<secret>/<key>, /assets/signed/<key>, ya public R2
/// <host>.r2.dev/<key>) GCloud asset base par badal deta hai, taaki
/// app kisi bhi haal me seedha Cloudflare se connect na ho. Baaki
/// URL jaise ke taise wapas.
String rewriteLegacyAssetUrl(String url) {
  final String trimmed = url.trim();
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme) return trimmed;
  final String host = uri.host.toLowerCase();
  final List<String> segments = uri.pathSegments
      .where((String s) => s.isNotEmpty)
      .toList();
  String? key;
  if (host.endsWith('.r2.dev') && segments.isNotEmpty) {
    key = segments.join('/');
  } else if (host.endsWith('.workers.dev') &&
      segments.length >= 3 &&
      segments.first == 'assets') {
    // /assets/<secret>/<key...> ya /assets/signed/<key...>; H5
    // one-time link /assets/<secret>/h5/<id>/<key...> ka asal key
    // aakhir wala hissa hai.
    final List<String> rest = segments.sublist(2);
    key = (rest.length >= 3 && rest.first == 'h5')
        ? rest.sublist(2).join('/')
        : rest.join('/');
  }
  if (key == null || key.isEmpty) return trimmed;
  return '${decodeHidden(kHiddenAssetBaseFragments)}/$key';
}

