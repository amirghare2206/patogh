import 'package:flutter/material.dart';
import 'package:patogh/widgets/role_operations_panel.dart';

class AdminEventsPage extends StatelessWidget {
  const AdminEventsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('بررسی و مدیریت رویدادها'),
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: const [
          Text(
            'رویدادهای پیش‌نویس، ارسال‌شده و منتشرشده',
            style: TextStyle(color: Colors.white70, height: 1.6),
          ),
          SizedBox(height: 12),
          RoleOperationsPanel(
            role: 'admin',
            heading: 'صف بررسی و عملیات رویداد',
          ),
        ],
      ),
    );
  }
}
