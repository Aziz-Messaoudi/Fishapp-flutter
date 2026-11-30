class Tank {
  final String id;
  final String name;
  String mode;
  String status;

  Tank({
    required this.id,
    required this.name,
    this.mode = "AUTO (Vision)",
    this.status = "NOMINAL",
  });
}

class ReadingPoint {
  final DateTime timestamp;
  final int count;
  ReadingPoint(this.timestamp, this.count);
}
