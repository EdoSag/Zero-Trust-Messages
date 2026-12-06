# Signal's library (private chat) is half native code, which finds these
# classes, their fields and their methods by name. Renaming or removing
# any of them breaks it only when a message is handled, so keep them all.
-keep class org.signal.libsignal.** { *; }

# UnifiedPush (waking private chat without Google): its receiver base
# class and the distributor messages are found by name.
-keep class org.unifiedpush.android.connector.** { *; }
