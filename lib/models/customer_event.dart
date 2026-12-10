class CustomerEvent {
  final String time;
  final int customersInside;
  final String densityStatus;
  final DateTime? timestamp;
  final int maxCapacity;

  const CustomerEvent({
    required this.time,
    required this.customersInside,
    required this.densityStatus,
    this.timestamp,
    this.maxCapacity = 40,
  });
}

class AnalyticsSummary {
  final String averageVisitors;
  final String busiestHour;
  final String highestDensity;
  final String lowestDensity;

  const AnalyticsSummary({
    required this.averageVisitors,
    required this.busiestHour,
    required this.highestDensity,
    required this.lowestDensity,
  });
}
