import 'package:equatable/equatable.dart';

enum HistoryKind { read, write, emulate }

class HistoryEntry extends Equatable {
  const HistoryEntry({
    required this.id,
    required this.kind,
    required this.summary,
    required this.occurredAt,
  });

  final String id;
  final HistoryKind kind;
  final String summary;
  final DateTime occurredAt;

  @override
  List<Object?> get props => [id, kind, summary, occurredAt];
}
