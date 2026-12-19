package ir.patogh.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                "patogh_notifications",
                "اعلان‌های پاتوق",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "یادآوری‌ها، دعوت‌نامه‌ها و فعالیت‌های پاتوق"
            }
            getSystemService(NotificationManager::class.java)
                .createNotificationChannel(channel)
        }
    }
}
