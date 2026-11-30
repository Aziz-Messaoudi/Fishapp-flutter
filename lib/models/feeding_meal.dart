class FeedingMeal {
  final String time;
  final bool cancelled;

  const FeedingMeal({required this.time, this.cancelled = false});

  static const defaults = [
    FeedingMeal(time: '08:00'),
    FeedingMeal(time: '10:00'),
    FeedingMeal(time: '12:00'),
    FeedingMeal(time: '14:00'),
    FeedingMeal(time: '16:00'),
    FeedingMeal(time: '18:00'),
    FeedingMeal(time: '20:00'),
  ];
}
