package com.azaman.app

import android.app.Application

class AzamanApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        IncomingAlert.prepareBackgroundChannel(this)
    }
}
