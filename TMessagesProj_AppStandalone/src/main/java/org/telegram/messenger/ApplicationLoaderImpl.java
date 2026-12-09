package org.telegram.messenger;

import android.app.Activity;

import org.telegram.messenger.web.BuildConfig;

public class ApplicationLoaderImpl extends ApplicationLoader {
    @Override
    protected String onGetApplicationId() {
        return BuildConfig.APPLICATION_ID;
    }

    @Override
    protected boolean isStandalone() {
        return true;
    }

    @Override
    protected void startAppCenterInternal(Activity context) {

    }

    @Override
    protected void checkForUpdatesInternal() {

    }

    protected void appCenterLogInternal(Throwable e) {

    }

    protected void logDualCameraInternal(boolean success, boolean vendor) {

    }

    @Override
    public boolean usesOwnTelegramApiCredentials() {
        return true;
    }

    @Override
    public boolean supportsFirebaseLoginSms() {
        return false;
    }

    @Override
    public boolean supportsAutomaticLoginCalls() {
        return false;
    }

    @Override
    public boolean supportsApkInstallation() {
        return false;
    }
}
