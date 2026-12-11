import 'package:flutter/material.dart';

/// Project-independent content passed into a reusable UI Kit component.
///
/// IDs must remain stable for reordering. The parent owns business data,
/// images, navigation, permissions and persistence; the UI Kit owns none.
@immutable
class UiItem<T> {
  const UiItem({
    required this.id,
    required this.title,
    this.subtitle,
    this.icon,
    this.image,
    this.badge,
    this.detail,
    this.color,
    this.value,
    this.enabled = true,
  });

  final String id;
  final String title;
  final String? subtitle;
  final IconData? icon;
  final ImageProvider? image;
  final String? badge;
  final String? detail;
  final Color? color;
  final T? value;
  final bool enabled;
}
