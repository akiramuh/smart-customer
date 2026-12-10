import 'package:cloud_firestore/cloud_firestore.dart';

/// Perintah yang dikirim aplikasi Flutter ke proses Computer Vision.
class VisitorCommand {
  final int? maxCapacity;
  final int? alertThreshold;
  final int? resetOccupancyAt;
  final bool? cameraEnabled;
  final bool? alertsEnabled;
  final DateTime? updatedAt;

  const VisitorCommand({
    this.maxCapacity,
    this.alertThreshold,
    this.resetOccupancyAt,
    this.cameraEnabled,
    this.alertsEnabled,
    this.updatedAt,
  });

  factory VisitorCommand.fromMap(Map<String, dynamic> data) {
    return VisitorCommand(
      maxCapacity: _readInt(data['maxCapacity']),
      alertThreshold: _readInt(data['alertThreshold']),
      resetOccupancyAt: _readInt(data['resetOccupancyAt']),
      cameraEnabled: _readBool(data['cameraEnabled']),
      alertsEnabled: _readBool(data['alertsEnabled']),
      updatedAt: _readTime(data['updatedAt']),
    );
  }

  static int? _readInt(Object? value) {
    if (value is num && value.isFinite) return value.toInt();
    return null;
  }

  static bool? _readBool(Object? value) => value is bool ? value : null;

  static DateTime? _readTime(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  VisitorCommand copyWith({
    int? maxCapacity,
    int? alertThreshold,
    int? resetOccupancyAt,
    bool? cameraEnabled,
    bool? alertsEnabled,
  }) {
    return VisitorCommand(
      maxCapacity: maxCapacity ?? this.maxCapacity,
      alertThreshold: alertThreshold ?? this.alertThreshold,
      resetOccupancyAt: resetOccupancyAt ?? this.resetOccupancyAt,
      cameraEnabled: cameraEnabled ?? this.cameraEnabled,
      alertsEnabled: alertsEnabled ?? this.alertsEnabled,
      updatedAt: updatedAt,
    );
  }

  int get resetKey => resetOccupancyAt ?? 0;

  @override
  bool operator ==(Object other) {
    return other is VisitorCommand &&
        other.maxCapacity == maxCapacity &&
        other.alertThreshold == alertThreshold &&
        other.resetOccupancyAt == resetOccupancyAt &&
        other.cameraEnabled == cameraEnabled &&
        other.alertsEnabled == alertsEnabled;
  }

  @override
  int get hashCode => Object.hash(
        maxCapacity,
        alertThreshold,
        resetOccupancyAt,
        cameraEnabled,
        alertsEnabled,
      );
}
