import 'dart:io';

void main() async {
  final root = File.fromUri(Platform.script).parent.parent;
  final desired = ['android', 'ios'];
  final missing = desired.where((name) => !Directory(_join(root.path, name)).existsSync()).toList();
  if (!missing.contains('ios')) _configurePhotoPermissions(root.path);
  if (missing.isEmpty) {
    stdout.writeln('Android and iOS platform folders already exist.');
    return;
  }

  final staging = Directory.systemTemp.createTempSync('chatalorie-platforms-');
  try {
    final target = _join(staging.path, 'chatalorie');
    final flutter = Platform.isWindows ? 'flutter.bat' : 'flutter';
    final process = await Process.start(flutter, [
      'create',
      '--no-pub',
      '--platforms=${missing.join(',')}',
      '--org=org.chatalorie',
      '--project-name=chatalorie',
      target,
    ], runInShell: Platform.isWindows, mode: ProcessStartMode.inheritStdio);
    if (await process.exitCode != 0) {
      throw StateError('flutter create failed');
    }

    if (missing.contains('android')) _configureAndroid(target);
    if (missing.contains('ios')) _configureIos(target);
    for (final name in missing) {
      final destination = _join(root.path, name);
      if (FileSystemEntity.typeSync(destination) != FileSystemEntityType.notFound) {
        throw StateError('Platform directory appeared during generation: $destination');
      }
      _copy(Directory(_join(target, name)), Directory(destination));
    }
    stdout.writeln('Generated ${missing.join(' and ')}. Run flutter pub get from ${root.path}.');
  } finally {
    staging.deleteSync(recursive: true);
  }
}

String _join(String parent, String child) => '$parent${Platform.pathSeparator}$child';

void _copy(Directory source, Directory destination) {
  destination.createSync();
  for (final item in source.listSync(followLinks: false)) {
    final name = item.path.split(Platform.pathSeparator).last;
    final target = _join(destination.path, name);
    if (item is Directory) {
      _copy(item, Directory(target));
    } else if (item is File) {
      item.copySync(target);
    }
  }
}

void _configureAndroid(String root) {
  final manifest = File(_join(root, 'android/app/src/main/AndroidManifest.xml'));
  var xml = manifest.readAsStringSync();
  if (!xml.contains('<application')) throw StateError('Unknown Android manifest template');
  xml = xml.replaceFirst('<application',
      '<uses-permission android:name="android.permission.INTERNET" />\n    '
      '<application\n        android:allowBackup="false"');
  manifest.writeAsStringSync(xml.replaceFirst('android:label="chatalorie"', 'android:label="Chatalorie"'));
}

void _configureIos(String root) {
  _configurePhotoPermissions(root);
  File(_join(root, 'ios/Runner/Runner.entitlements')).writeAsStringSync(r'''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>keychain-access-groups</key>
  <array>
    <string>$(AppIdentifierPrefix)$(CFBundleIdentifier)</string>
  </array>
</dict>
</plist>
''');

  final project = File(_join(root, 'ios/Runner.xcodeproj/project.pbxproj'));
  final pbx = project.readAsStringSync();
  const bundle = 'PRODUCT_BUNDLE_IDENTIFIER = org.chatalorie.chatalorie;';
  if (!pbx.contains(bundle)) throw StateError('Unknown iOS project template');
  project.writeAsStringSync(pbx.replaceAll(bundle,
      'CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;\n\t\t\t\t$bundle'));
}

void _configurePhotoPermissions(String root) {
  final plist = File(_join(root, 'ios/Runner/Info.plist'));
  var xml = plist.readAsStringSync();
  final old = xml;
  const entries = {
    'NSCameraUsageDescription': 'Take a photo to attach to a chat.',
    'NSPhotoLibraryUsageDescription': 'Select a photo to attach to a chat.',
  };
  for (final entry in entries.entries) {
    if (!xml.contains('<key>${entry.key}</key>')) {
      xml = xml.replaceFirst('<dict>', '<dict>\n\t<key>${entry.key}</key>\n\t<string>${entry.value}</string>');
    }
  }
  if (xml != old) plist.writeAsStringSync(xml);
}
