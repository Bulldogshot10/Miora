package com.bulldogshot10.miora;

/** JNI boundary only; cycle validation and all database operations stay in C++. */
public final class MioraWidgetNative {
    static {
        System.loadLibrary("miora_widget");
    }

    private MioraWidgetNative() {}

    public static native String getDailyCheckin(
            String databasePath, byte[] databaseKey, String date, String today);

    public static native void saveDailyCheckin(
            String databasePath, byte[] databaseKey,
            String date, String today, int mood, int energy, String symptoms);
}
