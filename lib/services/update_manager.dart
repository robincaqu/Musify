/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/gokadzev/Musify
 */

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/version.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/url_launcher.dart';
import 'package:musify/widgets/auto_format_text.dart';
import 'package:path_provider/path_provider.dart';

const String checkUrl =
    'https://raw.githubusercontent.com/gokadzev/Musify/update/check.json';
const String releasesUrl =
    'https://api.github.com/repos/gokadzev/Musify/releases/latest';

Future<void> checkAppUpdates() async {
  if (isPersonalBuild) {
    await _checkPersonalUpdate();
    return;
  }
  // A personal build on a platform without its own updater (Windows, Linux):
  // never offer the official download, which lacks this fork's changes.
  if (personalRepo != '') return;
  try {
    final response = await http.get(Uri.parse(checkUrl));

    if (response.statusCode != 200) {
      logger.log(
        'Fetch update API (checkUrl) call returned status code ${response.statusCode}',
      );
      return;
    }

    final map = json.decode(response.body) as Map<String, dynamic>;
    announcementURL.value = map['announcementurl'];
    final latestVersion = map['version'].toString();

    if (!isLatestVersionHigher(appVersion, latestVersion)) {
      return;
    }

    final releasesRequest = await http.get(Uri.parse(releasesUrl));

    if (releasesRequest.statusCode != 200) {
      logger.log(
        'Fetch update API (releasesUrl) call returned status code ${response.statusCode}',
      );
      return;
    }

    final releasesResponse =
        json.decode(releasesRequest.body) as Map<String, dynamic>;

    await _showUpdateDialog(
      version: latestVersion,
      notes: releasesResponse['body']?.toString() ?? '',
      onDownload: (context) {
        getDownloadUrl(map).then(
          (url) => {launchURL(Uri.parse(url)), Navigator.pop(context)},
        );
      },
    );
  } catch (e, stackTrace) {
    logger.log('Error in checkAppUpdates', error: e, stackTrace: stackTrace);
  }
}

// Personal builds: set at build time by the personal APK workflow, which
// publishes each build as a GitHub release tagged personal-<number>.

const int personalBuildNumber = int.fromEnvironment('PERSONAL_BUILD');
const String personalRepo = String.fromEnvironment('PERSONAL_REPO');
const String _personalApkName = 'Musify.apk';

bool get isPersonalBuild =>
    isAndroidPlatform && personalBuildNumber > 0 && personalRepo != '';

Future<void> _checkPersonalUpdate() async {
  try {
    final response = await http.get(
      Uri.parse('https://api.github.com/repos/$personalRepo/releases/latest'),
    );
    if (response.statusCode != 200) {
      logger.log(
        'Personal update check returned status code ${response.statusCode}',
      );
      return;
    }
    final release = json.decode(response.body) as Map<String, dynamic>;
    final tag = release['tag_name']?.toString() ?? '';
    final latest = int.tryParse(tag.replaceFirst('personal-', '')) ?? 0;
    if (latest <= personalBuildNumber) return;

    final assets = release['assets'] as List? ?? const [];
    final apkUrl = assets
        .whereType<Map>()
        .where((asset) => asset['name'] == _personalApkName)
        .map((asset) => asset['browser_download_url']?.toString())
        .firstWhere((url) => url != null, orElse: () => null);
    if (apkUrl == null) return;

    await _showUpdateDialog(
      version: '$appVersion (build $latest)',
      notes: release['body']?.toString() ?? '',
      onDownload: (context) {
        Navigator.pop(context);
        unawaited(_downloadAndInstall(apkUrl));
      },
    );
  } catch (e, stackTrace) {
    logger.log('Error in personal update check', error: e, stackTrace: stackTrace);
  }
}

const _installerChannel = MethodChannel('musify/installer');

/// Downloads the APK and hands it to Android's package installer. Falls back
/// to opening the download link in the browser if anything goes wrong.
Future<void> _downloadAndInstall(String apkUrl) async {
  final context = NavigationManager().context;
  var progressShown = false;
  try {
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const PopScope(
          canPop: false,
          child: Center(child: CircularProgressIndicator()),
        ),
      ),
    );
    progressShown = true;

    final response = await http.get(Uri.parse(apkUrl));
    if (response.statusCode != 200) {
      throw HttpException('APK download returned ${response.statusCode}');
    }
    final dir = Directory('${(await getTemporaryDirectory()).path}/updates');
    await dir.create(recursive: true);
    final file = File('${dir.path}/$_personalApkName');
    await file.writeAsBytes(response.bodyBytes, flush: true);

    if (progressShown) {
      Navigator.of(NavigationManager().context).pop();
      progressShown = false;
    }
    await _installerChannel.invokeMethod<bool>('installApk', {
      'path': file.path,
    });
  } catch (e, stackTrace) {
    logger.log('Update install failed', error: e, stackTrace: stackTrace);
    if (progressShown) Navigator.of(NavigationManager().context).pop();
    await launchURL(Uri.parse(apkUrl));
  }
}

Future<void> _showUpdateDialog({
  required String version,
  required String notes,
  required void Function(BuildContext context) onDownload,
}) async {
  await showDialog(
      context: NavigationManager().context,
      builder: (BuildContext context) {
        final colorScheme = Theme.of(context).colorScheme;

        return AlertDialog(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  FluentIcons.arrow_download_24_regular,
                  color: colorScheme.onPrimaryContainer,
                  size: 32,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                context.l10n!.appUpdateIsAvailable,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'V$version',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height / 2.5,
                ),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: SingleChildScrollView(
                  child: AutoFormatText(text: notes),
                ),
              ),
            ],
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: <Widget>[
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: colorScheme.outline),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(context.l10n!.cancel),
            ),
            FilledButton.icon(
              onPressed: () => onDownload(context),
              icon: const Icon(FluentIcons.arrow_download_20_regular),
              label: Text(context.l10n!.download),
            ),
          ],
        );
      },
    );
}

void showUpdateCheckDialog(BuildContext context) {
  final colorScheme = Theme.of(context).colorScheme;

  showDialog(
    context: context,
    builder: (context) {
      return AlertDialog(
        icon: const Icon(FluentIcons.arrow_sync_circle_24_regular, size: 40),
        title: Text(
          context.l10n!.checkForUpdates,
          style: TextStyle(
            color: colorScheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
          textAlign: TextAlign.center,
        ),
        content: Text(
          context.l10n!.enableUpdateChecksDescription,
          style: TextStyle(color: colorScheme.onSurfaceVariant),
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          OutlinedButton(
            onPressed: () {
              shouldWeCheckUpdates.value = false;
              addOrUpdateData<bool>('settings', 'shouldWeCheckUpdates', false);
              Navigator.of(context).pop();
            },
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: colorScheme.outline),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(context.l10n!.no),
          ),
          FilledButton(
            onPressed: () {
              shouldWeCheckUpdates.value = true;
              addOrUpdateData<bool>('settings', 'shouldWeCheckUpdates', true);
              if (!isFdroidBuild && kReleaseMode && !offlineMode.value) {
                checkAppUpdates();
                isUpdateChecked = true;
              }
              Navigator.of(context).pop();
            },
            child: Text(context.l10n!.yes),
          ),
        ],
      );
    },
  );
}

bool isLatestVersionHigher(String appVersion, String latestVersion) {
  final parsedAppVersion = appVersion.split('.');
  final parsedAppLatestVersion = latestVersion.split('.');
  final length = parsedAppVersion.length > parsedAppLatestVersion.length
      ? parsedAppVersion.length
      : parsedAppLatestVersion.length;
  for (var i = 0; i < length; i++) {
    final value1 = i < parsedAppVersion.length
        ? int.parse(parsedAppVersion[i])
        : 0;
    final value2 = i < parsedAppLatestVersion.length
        ? int.parse(parsedAppLatestVersion[i])
        : 0;
    if (value2 > value1) {
      return true;
    } else if (value2 < value1) {
      return false;
    }
  }

  return false;
}

Future<String> getCPUArchitecture() async {
  final info = await Process.run('uname', ['-m']);
  final cpu = info.stdout.toString().replaceAll('\n', '');

  return cpu;
}

Future<String> getDownloadUrl(Map<String, dynamic> map) async {
  final version = map['version'];

  final filename = isLinuxPlatform
      ? 'Musify-linux-x64.tar.gz'
      : isWindowsPlatform
      ? 'Musify-windows-x64.zip'
      : isAndroidPlatform && await getCPUArchitecture() == 'aarch64'
      ? 'Musify-arm64-v8a.apk'
      : 'Musify.apk';

  return 'https://github.com/gokadzev/Musify/releases/download/$version/$filename';
}

/// Fetch only the announcement URL from the `check.json` file and set the
/// global `announcementURL` ValueNotifier. This does not trigger releases
/// fetching or any update dialogs/downloads and is safe to call for F‑Droid
/// builds where update prompts are not allowed.
Future<void> fetchAnnouncementOnly() async {
  try {
    final response = await http.get(Uri.parse(checkUrl));

    if (response.statusCode != 200) {
      logger.log(
        'Fetch announcement (checkUrl) call returned status code ${response.statusCode}',
      );
      return;
    }

    final map = json.decode(response.body) as Map<String, dynamic>;
    final ann = map['announcementurl'];
    if (ann != null) {
      announcementURL.value = ann.toString();
    }
  } catch (e, stackTrace) {
    logger.log(
      'Error in fetchAnnouncementOnly',
      error: e,
      stackTrace: stackTrace,
    );
  }
}
