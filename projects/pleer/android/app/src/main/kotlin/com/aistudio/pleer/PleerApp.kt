package com.aistudio.pleer

import android.app.Application

class PleerApp : Application() {
    override fun onCreate() {
        super.onCreate()
        CrashLog.install(this)
    }
}
