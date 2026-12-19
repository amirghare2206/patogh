import 'package:flutter/material.dart';
import 'package:patogh/theme/patogh_theme.dart';

class AdminFinancePage extends StatelessWidget {
  const AdminFinancePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('مالی و پرداخت‌ها'),
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: PatoghTheme.surface,
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.account_balance_wallet_outlined, size: 44, color: PatoghTheme.orange),
                  SizedBox(height: 14),
                  Text(
                    'دفترکل مالی هنوز به درگاه Production متصل نشده است',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                  ),
                  SizedBox(height: 10),
                  Text(
                    'تا زمان انتخاب و اتصال درگاه، پیاده‌سازی تأیید تراکنش و ثبت تسویه، هیچ مبلغ یا وضعیت پرداختی به‌صورت نمونه نمایش داده نمی‌شود. این بخش پس از تکمیل اتصال مالی فعال خواهد شد.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70, height: 1.7),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
