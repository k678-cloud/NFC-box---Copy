import 'package:equatable/equatable.dart';

enum ActionType {
  launchApp,
  openUrl,
  sendSms,
  sendEmail,
  toggleWifi,
  toggleBluetooth,
  toggleAirplaneMode,
  webhook,
  nfcNdefWrite,
  nfcMifareClassicWrite,
  nfcRead,
  nfcEmulate,
}

class ActionStep extends Equatable {
  const ActionStep({required this.type, this.payload = const {}});

  final ActionType type;
  final Map<String, Object?> payload;

  @override
  List<Object?> get props => [type, payload];
}

class ActionSequence extends Equatable {
  const ActionSequence({
    required this.id,
    required this.label,
    required this.steps,
    required this.updatedAt,
  });

  final String id;
  final String label;
  final List<ActionStep> steps;
  final DateTime updatedAt;

  ActionSequence copyWith({
    String? id,
    String? label,
    List<ActionStep>? steps,
    DateTime? updatedAt,
  }) {
    return ActionSequence(
      id: id ?? this.id,
      label: label ?? this.label,
      steps: steps ?? this.steps,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [id, label, steps, updatedAt];
}
