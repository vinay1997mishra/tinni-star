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
  'aS1zdGFyLWFwaS50',
  'aW5uaXN0YXJjaGF0',
  'LndvcmtlcnMuZGV2',
];

/// Fragments of the asset store address.
//
// Worker auth (Vinay, 2026-12-03): assets NO LONGER load from the public
// R2 URL — the R2 bucket is private. Assets load ONLY through the Worker
// at /assets/<secret>/..., so nobody can find or open R2 directly. The
// secret is a path segment, so every URL built from this base (H5 pages,
// images, SVGA, videos) carries it automatically — including relative
// asset URLs inside H5 pages.
const List<String> kHiddenAssetBaseFragments = <String>[
  'aHR0cHM6Ly90aW5u',
  'aS1zdGFyLWFwaS50',
  'aW5uaXN0YXJjaGF0',
  'LndvcmtlcnMuZGV2',
  'L2Fzc2V0cy8zODM5',
  'MjZlNjM2NmFmZjk4',
  'NDFjZjgyYzAxMDJk',
  'Mzc5NDZjZGM2Njkz',
  'M2M0NTZlMDE5ZDUx',
  'OGIxMDU3MzM0MzNj',
];

