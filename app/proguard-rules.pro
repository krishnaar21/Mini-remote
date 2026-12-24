# OkHttp, Okio, coroutines, Compose, AndroidSVG and Play Billing bring the rules they need. Nothing in
# this app is looked up by name, so the rest can be shrunk and renamed.
-dontwarn okhttp3.**
-dontwarn okio.**

# The troubleshooting log names the error that happened: keep those names readable.
-keepnames class * extends java.lang.Throwable

# Crash reports: line numbers survive; Play turns the names back with the mapping inside the bundle.
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile
