import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/perms.dart';
import '../core/store.dart';
import '../core/util.dart';
import '../ui.dart';
import 'forms.dart';
import 'notifications_screen.dart';
import 'reports_screen.dart';
import 'users_screen.dart';
import 'backup_screen.dart';
import 'custom_screens.dart';

/// One module of the app (a tile on the phone dashboard, an entry in the Windows sidebar).
class Module {
  final IconData icon;
  final String label;
  final Color color;
  final bool Function() visible;
  final Widget Function() build;
  final bool badge; // pending-approval badge
  const Module(this.icon, this.label, this.color, this.visible, this.build, {this.badge = false});
}

List<Module> allModules() => [
      Module(Icons.badge_rounded, 'People', const Color(0xFF2EA66B), () => Perms.canRead(tPerson), () => EntityListScreen(spec: specPerson)),
      Module(Icons.fingerprint_rounded, 'Attendance', const Color(0xFF2F6AE0), () => Perms.canRead(tAttendance), () => EntityListScreen(spec: specAttendance, prefill: {'date': dateStr(today())})),
      Module(Icons.beach_access_rounded, 'Leave', const Color(0xFFF0668F), () => Perms.canRead(tLeave), () => EntityListScreen(spec: specLeave, prefill: {'status': 'Pending'})),
      Module(Icons.edit_calendar_rounded, 'Corrections', const Color(0xFFF08A24), () => Perms.canRead(tCorrection), () => EntityListScreen(spec: specCorrection, prefill: {'date': dateStr(today())})),
      Module(Icons.schedule_rounded, 'Shifts', const Color(0xFF2F6AE0), () => Perms.canRead(tShift), () => EntityListScreen(spec: specShift)),
      Module(Icons.celebration_rounded, 'Holidays', const Color(0xFF8B6CF0), () => Perms.canRead(tHoliday), () => EntityListScreen(spec: specHoliday)),
      Module(Icons.touch_app_rounded, 'Check in / out', accentGreen, () => true, () => const CheckInScreen()),
      Module(Icons.apartment_rounded, 'Branches', const Color(0xFF8B6CF0), () => Perms.canRead(tUnit), () => EntityListScreen(spec: specUnit)),
      Module(Icons.notifications_active_rounded, 'Alerts', accentViolet, () => true, () => const NotificationsScreen()),
      Module(Icons.insights_rounded, 'Reports', accentSky, () => Perms.reports, () => const ReportsScreen()),
      Module(Icons.manage_accounts_rounded, 'Users', accentViolet, () => AppState.instance.isAdmin, () => const UsersScreen()),
      Module(Icons.how_to_reg_rounded, 'Approvals', accentPink, () => AppState.instance.isAdmin, () => const UsersScreen(), badge: true),
      Module(Icons.backup_rounded, 'Backup', accentGreen, () => true, () => const BackupScreen()),
    ];

List<Module> visibleModules() => [for (final m in allModules()) if (m.visible()) m];

/// "+" shortcuts. Only what this person's roles may add.
List<(IconData, String, Color, Widget Function())> quickAddItems() => [
      if (Perms.canWrite(tAttendance)) (Icons.fingerprint_rounded, 'Mark attendance (for a person)', const Color(0xFF2F6AE0), () => EntityEditScreen(spec: specAttendance, prefill: {'date': dateStr(today())})),
      if (Perms.canWrite(tLeave)) (Icons.beach_access_rounded, 'Apply for leave', const Color(0xFFF0668F), () => EntityEditScreen(spec: specLeave, prefill: {'status': 'Pending'})),
      if (Perms.canWrite(tCorrection)) (Icons.edit_calendar_rounded, 'Request an attendance correction', const Color(0xFFF08A24), () => EntityEditScreen(spec: specCorrection, prefill: {'date': dateStr(today())})),
      if (Perms.canWrite(tPerson)) (Icons.person_add_alt_1, 'Add a person', const Color(0xFF2EA66B), () => EntityEditScreen(spec: specPerson)),
      if (Perms.canWrite(tHoliday)) (Icons.celebration_rounded, 'Add a holiday', const Color(0xFF8B6CF0), () => EntityEditScreen(spec: specHoliday)),
      (Icons.touch_app_rounded, 'Check in / out', const Color(0xFF2EA66B), () => const CheckInScreen()),
    ];
