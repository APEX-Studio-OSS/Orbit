part of '../../app/workspace.dart';

extension _SettingsNavigation on _WorkspaceState {
  Widget avatar(double radius) => ProfilePhoto(radius, prefs['avatar'] ?? '');

  Future<void> saveIdentity(int token, String key, String value) async {
    if (!mounted ||
        token != generation ||
        !foreground ||
        editingChat ||
        identitySaving) {
      throw const Problem('Unable to save right now. Try again.');
    }
    identitySaving = true;
    try {
      await ask('profile', {key: value});
      if (mounted && token == generation) redraw(() => prefs[key] = value);
    } finally {
      identitySaving = false;
      if (mounted && tileWaiting) scheduleMicrotask(handleTile);
    }
  }

  Future<String?> choosePhoto(BuildContext sheet, int token) async {
    bool current() =>
        mounted &&
        sheet.mounted &&
        token == generation &&
        !editingChat &&
        foreground &&
        ModalRoute.of(sheet)?.isCurrent == true;

    if (!current()) return null;
    final data = await documents.invokeMethod<Uint8List>('photo');
    if (data == null) return null;
    // Android can deliver a picker result while the window is still inactive.
    // A frame may finish before focus returns, so wait for the lifecycle event.
    if (!foreground && mounted && sheet.mounted && token == generation) {
      final resumed = Completer<void>();
      final listener = AppLifecycleListener(
        onResume: () {
          if (!resumed.isCompleted) resumed.complete();
        },
      );
      try {
        await resumed.future.timeout(const Duration(seconds: 12));
      } on TimeoutException {
        return null;
      } finally {
        listener.dispose();
      }
    }
    if (!current()) return null;
    final codec = await ui.instantiateImageCodec(data);
    final ui.Image image;
    try {
      image = (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
    if (!current()) {
      image.dispose();
      return null;
    }
    final crop = await pushPage<Uint8List>((_) => CropAvatar(image));
    return crop != null && current() ? base64Encode(crop) : null;
  }

  Widget identityCard() {
    final token = generation;
    return IdentityEditor(
      prefs: prefs,
      portrait: () => avatar(50),
      save: (key, value) => saveIdentity(token, key, value),
      pick: (sheet) => choosePhoto(sheet, token),
    );
  }

  void settings() => safe(() async {
    final token = generation;
    if (!await prepareSwitch() || !mounted || token != generation) return;
    final Map<String, int> days = await ask('activity');
    if (!mounted || token != generation) return;
    await uniquePage<void>(
      'Settings',
      (c) => SettingsPage('Settings', [
        identityCard(),
        ActivityCard(days),
        AboutSection(
          info: buildInfo,
          launch: (key) => documents.invokeMethod<void>('website', key),
        ),
      ]),
    );
  });
}
