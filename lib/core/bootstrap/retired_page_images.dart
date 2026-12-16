import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The folder the retired 604 page **images** were stored in.
///
/// Frozen on purpose: it names a directory that exists on phones that used an
/// older build, so it is a historical fact and not a constant any more — the
/// code that created it is gone, and only this sweep still refers to it.
const String _retiredImagesFolder = 'mushaf_hafs_v1';

/// The marker that says the sweep has already run.
const String _retiredMarker = 'mushaf_images_retired_v1';

/// Reclaims the storage the retired page images took.
///
/// The reader draws the mushaf from the bundled QCF pack and downloads its page
/// **fonts** now, so the 604 downloaded PNGs are dead weight — up to about
/// 120 MB on a phone that had fetched them, and space that must not be spent
/// twice. They are deleted once, at startup, and the app records that it
/// happened so the sweep never runs again: a folder an older build
/// re-created (an OTA rollback, a restored backup) is swept on the next launch.
///
/// Nothing of the member's own is touched. The reading position, the page and
/// ayah bookmarks, the reading direction and the reminders are preferences and
/// are left exactly where they are.
///
/// It never throws: reclaiming space must not be able to stop the app.
Future<void> discardRetiredPageImages(SharedPreferences preferences) async {
  try {
    if (preferences.getBool(_retiredMarker) ?? false) return;
    for (final directory in await _candidateFolders()) {
      if (directory.existsSync()) {
        await directory.delete(recursive: true);
      }
    }
    await preferences.setBool(_retiredMarker, true);
  } on Object {
    // A sweep that cannot run is a sweep that runs next launch.
  }
}

/// Every place an older build could have put the page images.
Future<List<Directory>> _candidateFolders() async {
  final support = await _supportDirectory();
  final folders = <Directory>[
    Directory('${support.path}/$_retiredImagesFolder'),
  ];
  try {
    final cache = await getApplicationCacheDirectory();
    if (cache.path != support.path) {
      folders.add(Directory('${cache.path}/$_retiredImagesFolder'));
    }
  } on Object {
    // A platform without a cache directory simply has one place to sweep.
  }
  return folders;
}

Future<Directory> _supportDirectory() async {
  try {
    return await getApplicationSupportDirectory();
  } on Object {
    return Directory.systemTemp;
  }
}
