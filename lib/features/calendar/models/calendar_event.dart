import '../../tasks/models/group_task.dart';

// Event jadwal yang sudah di-resolve untuk tanggal tertentu di kalender
class CalendarEvent {
  const CalendarEvent({
    required this.scheduleId,
    required this.groupId,
    required this.groupName,
    required this.title,
    required this.date,
    required this.startTime,
    required this.endTime,
    this.description,
    this.location,
    this.isPrivate = false,
    this.isCancelled = false,
    this.isRescheduled = false,
    this.note,
    this.task,
    this.originalDate,
  });

  final String scheduleId;
  final String groupId;
  final String groupName;
  final String title;
  final DateTime date;
  final String startTime;
  final String endTime;
  final String? description;
  final String? location;
  final bool isPrivate;
  final bool isCancelled;
  final bool isRescheduled;
  final String? note;
  final GroupTask? task;
  final DateTime? originalDate;

  bool get isTask => task != null;
}
