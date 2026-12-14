import 'package:equatable/equatable.dart';

import 'ndef_payload.dart';

class TagProfile extends Equatable {
  const TagProfile({
    required this.id,
    required this.label,
    required this.payload,
    required this.updatedAt,
    this.isVirtual = false,
  });

  final String id;
  final String label;
  final NdefPayload payload;
  final DateTime updatedAt;
  final bool isVirtual;

  TagProfile copyWith({
    String? id,
    String? label,
    NdefPayload? payload,
    DateTime? updatedAt,
    bool? isVirtual,
  }) {
    return TagProfile(
      id: id ?? this.id,
      label: label ?? this.label,
      payload: payload ?? this.payload,
      updatedAt: updatedAt ?? this.updatedAt,
      isVirtual: isVirtual ?? this.isVirtual,
    );
  }

  @override
  List<Object?> get props => [id, label, payload, updatedAt, isVirtual];
}
