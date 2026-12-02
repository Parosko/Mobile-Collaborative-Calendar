import 'package:flutter/material.dart';

class CalendarAccentColors {
  CalendarAccentColors._();

  static const _scheduleColors = [
    Color(0xFF5C6BC0),
    Color(0xFF00897B),
    Color(0xFFEF6C00),
    Color(0xFF8E24AA),
    Color(0xFF039BE5),
    Color(0xFF7CB342),
    Color(0xFFD81B60),
    Color(0xFF6D4C41),
  ];

  static const _groupColors = [
    Color(0xFF3949AB),
    Color(0xFF00796B),
    Color(0xFFEF6C00),
    Color(0xFF7B1FA2),
    Color(0xFF0277BD),
    Color(0xFF558B2F),
    Color(0xFFC2185B),
    Color(0xFF5D4037),
  ];

  static Color forSchedule(String scheduleId) =>
      _scheduleColors[_indexFor(scheduleId, _scheduleColors.length)];

  static Color forGroup(String groupId) =>
      _groupColors[_indexFor(groupId, _groupColors.length)];

  static int _indexFor(String value, int length) {
    var hash = 0;
    for (final codeUnit in value.codeUnits) {
      hash = (hash * 31 + codeUnit) & 0x7fffffff;
    }
    return hash % length;
  }
}
