import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../common.dart';
import '../../models/favorite_drive.dart';
import '../../models/favorite_transfer.dart';
import '../../models/platform_model.dart';

enum _Action { exportJson, importJson, drive, logout }

// Session only. Rebuilding the favorites tab must not discard the login.
FavoriteDrive? _drive;
bool _syncing = false;

class FavoriteTransferMenu extends StatefulWidget {
  const FavoriteTransferMenu({super.key});

  @override
  State<FavoriteTransferMenu> createState() => _FavoriteTransferMenuState();
}

class _FavoriteTransferMenuState extends State<FavoriteTransferMenu> {
  bool busy = false;

  Map<String, String> savedNames() {
    final raw = bind.getLocalFlutterOption(k: importedNamesKey);
    return raw.isEmpty ? {} : Map<String, String>.from(jsonDecode(raw));
  }

  Future<int> addFavorites(Map<String, String> incoming) async {
    final ids = await bind.mainGetFav();
    final additions = newFavorites(ids, incoming);
    if (additions.isNotEmpty) {
      final names = savedNames()..addAll(additions);
      await bind.setLocalFlutterOption(
        k: importedNamesKey,
        v: jsonEncode(names),
      );
      await bind.mainStoreFav(favs: [...ids, ...additions.keys]);
      await bind.mainLoadFavPeers();
    }
    return additions.length;
  }

  Future<Map<String, String>> localFavorites() async {
    final ids = await bind.mainGetFav();
    final names = savedNames();
    final visible = {
      for (final p in gFFI.favoritePeersModel.peers)
        p.id: p.alias.isEmpty ? p.hostname : p.alias,
    };
    return {
      for (final id in ids)
        id:
            visible[id] ??
            names[id] ??
            bind.mainGetPeerOptionSync(id: id, key: 'alias'),
    };
  }

  Future<FavoriteDrive?> login() async {
    var id = driveClientId;
    var secret = const String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_SECRET');
    if (id.isEmpty) {
      final file = await FilePicker.platform.pickFiles(
        dialogTitle: "Google Cloud · OAuth 2.0 Desktop JSON",
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (file == null) return null;
      final config = jsonDecode(
        await File(file.files.single.path!).readAsString(),
      );
      final installed = config['installed'];
      if (installed is! Map || installed['client_id'] is! String) {
        throw const FormatException();
      }
      id = installed['client_id'];
      secret = installed['client_secret'] ?? '';
    }
    final client = http.Client();
    try {
      return await FavoriteDrive.login(
        client,
        (url) => launchUrl(url, mode: LaunchMode.externalApplication),
        clientId: id,
        clientSecret: secret,
      );
    } catch (_) {
      client.close();
      rethrow;
    }
  }

  Future<void> sync() async {
    if (_syncing) return;
    _syncing = true;
    try {
      if (_drive?.expired == true) logout();
      _drive ??= await login();
      final drive = _drive;
      if (drive == null || !mounted) return;
      final remote = await drive.fetch();
      final local = await localFavorites();
      final up = newFavorites(remote.keys, local);
      final down = newFavorites(local.keys, remote);
      if (!mounted) return;
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text("Google Drive · ${translate('Favorites')}"),
          content: Text(
            "${drive.email}\n\n↑ Google Drive   +${up.length}\n↓ RustDesk   +${down.length}\n\nID + ${translate('Name')}",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(translate('Cancel')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(translate('Continue')),
            ),
          ],
        ),
      );
      if (confirm != true) return;
      await drive.upload(up);
      final count = await addFavorites(down);
      showToast("${translate('Successful')}   ↑ ${up.length}   ↓ $count");
    } on DriveError catch (error) {
      if (error.status == 401) logout();
      showToast("Google Drive · ${translate('Failed')} (${error.status})");
    } finally {
      _syncing = false;
    }
  }

  void logout() {
    _drive?.close();
    _drive = null;
  }

  Future<void> transfer(_Action action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (action == _Action.logout) {
        logout();
      } else if (action == _Action.drive) {
        await sync();
      } else if (action == _Action.importJson) {
        final selection = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['json'],
        );
        if (selection == null) return;
        final incoming = await readFavorites(
          File(selection.files.single.path!),
        );
        final count = await addFavorites(incoming);
        showToast("${translate('Add to Favorites')} +$count");
      } else {
        final path = await FilePicker.platform.saveFile(
          type: FileType.custom,
          allowedExtensions: ['json'],
          fileName: 'rustdesk-favorites.json',
        );
        if (path == null) return;
        final local = await localFavorites();
        final data = encodeFavorites(local);
        await File(path).writeAsString(data, flush: true);
        showToast("${translate('Successful')} (${local.length})");
      }
    } on FormatException {
      showToast(translate('Invalid format'));
    } catch (_) {
      showToast(translate('Failed'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<_Action>(
    enabled: !busy,
    tooltip: "${translate('Favorites')} · Google Drive / JSON",
    padding: EdgeInsets.zero,
    icon: const Icon(Icons.import_export, size: 20),
    onSelected: transfer,
    itemBuilder: (_) => [
      PopupMenuItem(
        value: _Action.drive,
        enabled: !_syncing,
        child: Text(
          _drive == null || _drive!.expired
              ? "${translate('Login')} · Google Drive"
              : "↑↓ Google Drive · ${translate('Favorites')}",
        ),
      ),
      if (_drive != null)
        PopupMenuItem(
          value: _Action.logout,
          enabled: !_syncing,
          child: Text("${translate('Logout')} · Google Drive"),
        ),
      const PopupMenuDivider(),
      PopupMenuItem(
        value: _Action.exportJson,
        child: Text("${translate('Export')} · JSON"),
      ),
      PopupMenuItem(
        value: _Action.importJson,
        child: Text("${translate('Add to Favorites')} · JSON"),
      ),
    ],
  );
}
