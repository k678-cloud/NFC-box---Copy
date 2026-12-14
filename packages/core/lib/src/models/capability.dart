class Capability {
  const Capability({
    required this.platform,
    required this.canRead,
    required this.canWrite,
    required this.canEmulate,
  });

  final String platform;
  final bool canRead;
  final bool canWrite;
  final bool canEmulate;

  String describe() {
    final ops = [
      if (canRead) 'read',
      if (canWrite) 'write',
      if (canEmulate) 'emulate',
    ].join('/');
    return '$platform: ${ops.isEmpty ? 'no NFC access' : ops}';
  }

  Capability copyWith({
    String? platform,
    bool? canRead,
    bool? canWrite,
    bool? canEmulate,
  }) {
    return Capability(
      platform: platform ?? this.platform,
      canRead: canRead ?? this.canRead,
      canWrite: canWrite ?? this.canWrite,
      canEmulate: canEmulate ?? this.canEmulate,
    );
  }

  static const unknown = Capability(
    platform: 'unknown',
    canRead: false,
    canWrite: false,
    canEmulate: false,
  );
}
