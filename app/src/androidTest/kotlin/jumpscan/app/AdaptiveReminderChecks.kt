package jumpscan.app

import android.app.Instrumentation
import java.time.LocalDate

internal fun adaptiveReminderChecks(test: Instrumentation) {
    val context = test.targetContext
    val accounts = context.getSharedPreferences("account", 0)
    val reminders = context.getSharedPreferences("reminder", 0)
    withTestPreferences(accounts, reminders) {
        reminders.edit().clear().commit()
        accounts.edit().clear().putLong("user_id", 710L).putString("server", "http://127.0.0.1:9")
            .putString("token", "test").commit()
        val owner = requireNotNull(context.todayAccount())
        val start = LocalDate.of(2026, 12, 1)
        fun record(offset: Long, hour: Int) {
            val day = start.plusDays(offset)
            context.recordReminderHour(owner, day.toString(), day.atTime(hour, 20))
        }
        record(0, 8)
        context.setReminderLearning(owner, true)
        record(1, 8)
        record(2, 8)
        record(2, 11)
        check(context.suggestedReminder(owner, start.plusDays(2)) == null)
        record(3, 8)
        check(context.suggestedReminder(owner, start.plusDays(3)) == 480)
        check(context.reminderMinutes(owner) == null)
        check(context.suggestedReminder(owner, start.plusDays(17)) == null)
        accounts.edit().putLong("user_id", 711L).commit()
        check(context.suggestedReminder(requireNotNull(context.todayAccount()), start.plusDays(3)) == null)
        accounts.edit().putLong("user_id", 710L).commit()
        record(4, 11)
        check(context.suggestedReminder(owner, start.plusDays(4)) == null)
        context.setReminderLearning(owner, false)
        context.setReminderLearning(owner, true)
        check(context.suggestedReminder(owner, start.plusDays(3)) == null)
    }
}
