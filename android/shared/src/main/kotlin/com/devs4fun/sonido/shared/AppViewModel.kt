package com.devs4fun.sonido.shared

import android.app.Application
import android.os.Build
import android.provider.Settings
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.devs4fun.sonido.core.account.AccountStore
import com.devs4fun.sonido.core.account.SessionService
import com.devs4fun.sonido.core.app.AppModel
import kotlinx.coroutines.launch

/** Owns the app's [AppModel] for the activity's lifetime (survives rotation). Both apps use it. */
class AppViewModel(application: Application) : AndroidViewModel(application) {
    val model = AppModel(
        SessionService(AccountStore(KeystoreSecureStore(application)), deviceName(application)),
        viewModelScope,
    )

    init {
        viewModelScope.launch { model.start() }
    }

    fun retry() {
        viewModelScope.launch { model.start() }
    }

    private companion object {
        /** The name the user gave the device ("Gabriel's Pixel"), else the model. Shown in Plex's device list. */
        fun deviceName(application: Application): String =
            Settings.Global.getString(application.contentResolver, Settings.Global.DEVICE_NAME)?.takeIf { it.isNotBlank() }
                ?: Build.MODEL
    }
}
