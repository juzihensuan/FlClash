import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:flutter_rust_bridge_hooks/flutter_rust_bridge_hooks.dart';
import 'package:setup_hooks/setup_hooks.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (input.userDefines['build_assets'] == false) {
      stdout.writeln('Skipping the Rust build: user-define build_assets=false');
      return;
    }
    await FlutterRustBridgeNativeAssetsBuilder(
      cratePath: _cratePath,
      extraCargoEnvironmentVariables: {
        ..._bindgenEnvironment(input),
        ..._trimmedPathEnvironment(input),
      },
    ).run(input: input, output: output);
  });
}

const _cratePath = 'rust';

Map<String, String> _trimmedPathEnvironment(BuildInput input) {
  if (!input.config.buildCodeAssets) return const {};
  return trimmedPathEnvironment(
    checkoutDir: Directory.fromUri(input.packageRoot.resolve('../..')).path,
    toolchainDir: Directory.fromUri(input.packageRoot.resolve(_cratePath)).path,
    targetTriple: rustTargetTriple(input.config.code),
  );
}

// rquickjs runs bindgen on Android and iOS, which need libclang and target SDK headers.
Map<String, String> _bindgenEnvironment(BuildInput input) {
  if (!input.config.buildCodeAssets) {
    return const {};
  }
  final code = input.config.code;
  if (code.targetOS == OS.android) {
    final compiler = code.cCompiler?.compiler;
    if (compiler == null) {
      return const {};
    }
    final llvmRoot = File.fromUri(compiler).parent.parent;
    for (final name in const ['lib', 'lib64']) {
      final directory = Directory(
        '${llvmRoot.path}${Platform.pathSeparator}$name',
      );
      if (directory.existsSync() && directory.listSync().any(_isLibclang)) {
        return {'LIBCLANG_PATH': directory.path};
      }
    }
    throw StateError(
      'No libclang under ${llvmRoot.path} (lib or lib64); the NDK Flutter '
      'passed cannot run bindgen for rquickjs',
    );
  }
  if (code.targetOS == OS.iOS) {
    return _iosBindgenEnvironment(code);
  }
  return const {};
}

Map<String, String> _iosBindgenEnvironment(CodeConfig code) {
  final deploymentTarget = '${code.iOS.targetVersion}.0';
  final env = <String, String>{'IPHONEOS_DEPLOYMENT_TARGET': deploymentTarget};
  final libclangDir = _findAppleLibclangDir(code.cCompiler?.compiler);
  if (libclangDir != null) {
    env['LIBCLANG_PATH'] = libclangDir;
  }
  final sdk = code.iOS.targetSdk;
  final sdkPath = _xcrunOutput(['--sdk', sdk.type, '--show-sdk-path']);
  if (sdkPath != null && sdkPath.isNotEmpty) {
    final triple = rustTargetTriple(code);
    final clangTarget = switch ((code.targetArchitecture, sdk)) {
      (Architecture.arm64, IOSSdk.iPhoneOS) =>
        'arm64-apple-ios$deploymentTarget',
      (Architecture.arm64, IOSSdk.iPhoneSimulator) =>
        'arm64-apple-ios$deploymentTarget-simulator',
      (Architecture.x64, IOSSdk.iPhoneSimulator) =>
        'x86_64-apple-ios$deploymentTarget-simulator',
      _ => triple,
    };
    final args = '-isysroot $sdkPath --target=$clangTarget';
    final key = 'BINDGEN_EXTRA_CLANG_ARGS_${triple.replaceAll('-', '_')}';
    final existing = Platform.environment[key] ?? '';
    env[key] = existing.isEmpty ? args : '$existing $args';
  }
  return env;
}

String? _findAppleLibclangDir(Uri? compiler) {
  final fromEnv = Platform.environment['LIBCLANG_PATH'];
  if (fromEnv != null &&
      fromEnv.isNotEmpty &&
      Directory(fromEnv).existsSync()) {
    return fromEnv;
  }
  final candidates = <String>[
    if (compiler != null)
      '${File.fromUri(compiler).parent.parent.path}${Platform.pathSeparator}lib',
    if (_xcodeSelectPath() case final devDir?)
      '$devDir/Toolchains/XcodeDefault.xctoolchain/usr/lib',
    '/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/lib',
    '/opt/homebrew/opt/llvm/lib',
    '/usr/local/opt/llvm/lib',
  ];
  for (final path in candidates) {
    final directory = Directory(path);
    if (directory.existsSync() && directory.listSync().any(_isLibclang)) {
      return directory.path;
    }
  }
  return null;
}

String? _xcodeSelectPath() {
  try {
    final result = Process.runSync('xcode-select', ['-p']);
    if (result.exitCode == 0) {
      final path = (result.stdout as String).trim();
      if (path.isNotEmpty) return path;
    }
  } on ProcessException {
    return null;
  }
  return null;
}

String? _xcrunOutput(List<String> args) {
  try {
    final result = Process.runSync('xcrun', args);
    if (result.exitCode == 0) {
      return (result.stdout as String).trim();
    }
  } on ProcessException {
    return null;
  }
  return null;
}

bool _isLibclang(FileSystemEntity entity) {
  return entity.path.split(Platform.pathSeparator).last.startsWith('libclang.');
}
