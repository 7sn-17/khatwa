import 'dart:io';

import 'package:khatwa/features/mushaf/data/mushaf_page_store.dart';
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'mushaf_storage.g.dart';

/// The folder that holds the 604 page images.
///
/// Resolved during startup and overridden in `main()`, exactly like
/// `sharedPreferencesProvider`. That is what lets the reader ask for a page
/// file **synchronously**: a page that is already on the phone is on screen in
/// the very first frame, with no spinner and no flash. The thrown default keeps
/// it from being read before startup finished.
@Riverpod(keepAlive: true)
Directory mushafPagesDirectory(Ref ref) =>
    throw UnimplementedError('Override in main()');

/// Resolves the folder the page images live in, for the startup holder.
///
/// The app's **support** directory, not the cache directory: the system may
/// clear the cache at any time, and the pages must survive that. Never throws —
/// the pages are a cache of the published mushaf, so if the platform somehow
/// cannot hand out its support directory the app still starts and keeps working
/// from the temporary one instead of failing launch over a downloadable.
Future<Directory> resolveMushafPagesDirectory() async {
  try {
    final support = await getApplicationSupportDirectory();
    return Directory('${support.path}/${MushafPageStore.folderName}');
  } on Object {
    return Directory(
      '${Directory.systemTemp.path}/${MushafPageStore.folderName}',
    );
  }
}
