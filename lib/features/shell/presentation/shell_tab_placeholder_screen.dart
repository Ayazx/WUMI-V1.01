import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../widgets/shell_widgets.dart';

/// A reusable, honest empty-state screen for the role-shell tabs whose real
/// content lands in a later phase (doctor Patients, nurse Tasks, lab Results,
/// pharmacist Prescriptions, admin/super-admin Settings & Users & Audit).
///
/// Honest placeholder (ENGINEERING.md §2.1 / UI-SPEC 6.1 P2): a neutral icon + title +
/// forward-looking body, inside the shell's NavigationBar Scaffold. No fake data,
/// no functional controls — the tab is valid navigation scaffolding; its content
/// ships in a later phase.
class ShellTabPlaceholderScreen extends ConsumerWidget {
  const ShellTabPlaceholderScreen({
    super.key,
    required this.appBarTitle,
    required this.icon,
    required this.title,
    required this.body,
  });

  final String appBarTitle;
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: Text(appBarTitle)),
      body: ShellTabPlaceholder(icon: icon, title: title, body: body),
    );
  }
}
