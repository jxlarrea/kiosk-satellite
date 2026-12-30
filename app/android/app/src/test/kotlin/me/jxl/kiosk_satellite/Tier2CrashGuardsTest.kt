package me.jxl.kiosk_satellite

import android.app.Application
import android.content.ComponentName
import android.content.ContextWrapper
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import io.flutter.plugin.common.MethodChannel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], manifest = Config.NONE, application = Application::class)
class Tier2CrashGuardsTest {
    @Test
    fun deliverScreenCaptureResultFallsBackToNullOnOutOfMemoryError() {
        val replies = mutableListOf<Any?>()
        val result = object : MethodChannel.Result {
            override fun success(answer: Any?) {
                if (answer != null) {
                    throw OutOfMemoryError("Failed to allocate 8388624 byte envelope")
                }
                replies += answer
            }

            override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
                throw AssertionError("Unexpected error reply: $errorCode")
            }

            override fun notImplemented() {
                throw AssertionError("Unexpected notImplemented reply")
            }
        }

        deliverScreenCaptureResult(result, ByteArray(1024))
        assertEquals(1, replies.size)
        assertNull(replies.single())
    }

    @Test
    fun updateRelaunchReceiverStartsServiceAndSwallowsCrossUserStartActivityFailure() {
        val app = RuntimeEnvironment.getApplication()
        val launchIntent = Intent(app, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        var serviceStarted = false
        var startActivityAttempted = false

        @Suppress("DEPRECATION")
        val pm = object : android.content.pm.PackageManager() {
            private val delegate = app.packageManager
            override fun getLaunchIntentForPackage(packageName: String): Intent? =
                if (packageName == app.packageName) launchIntent else delegate.getLaunchIntentForPackage(packageName)

            override fun getComponentEnabledSetting(componentName: ComponentName): Int =
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED

            override fun getPackageInfo(packageName: String, flags: Int) = delegate.getPackageInfo(packageName, flags)
            override fun getPackageInfo(versionedPackage: android.content.pm.VersionedPackage, flags: Int) =
                delegate.getPackageInfo(versionedPackage, flags)
            override fun currentToCanonicalPackageNames(names: Array<out String>) = delegate.currentToCanonicalPackageNames(names)
            override fun canonicalToCurrentPackageNames(names: Array<out String>) = delegate.canonicalToCurrentPackageNames(names)
            override fun getLeanbackLaunchIntentForPackage(packageName: String) = delegate.getLeanbackLaunchIntentForPackage(packageName)
            override fun getPackageGids(packageName: String) = delegate.getPackageGids(packageName)
            override fun getPackageGids(packageName: String, flags: Int) = delegate.getPackageGids(packageName, flags)
            override fun getPackageUid(packageName: String, flags: Int) = delegate.getPackageUid(packageName, flags)
            override fun getPermissionInfo(permName: String, flags: Int) = delegate.getPermissionInfo(permName, flags)
            override fun queryPermissionsByGroup(permissionGroup: String?, flags: Int) =
                delegate.queryPermissionsByGroup(permissionGroup, flags)
            override fun getPermissionGroupInfo(groupName: String, flags: Int) = delegate.getPermissionGroupInfo(groupName, flags)
            override fun getAllPermissionGroups(flags: Int) = delegate.getAllPermissionGroups(flags)
            override fun getApplicationInfo(packageName: String, flags: Int) = delegate.getApplicationInfo(packageName, flags)
            override fun getActivityInfo(component: ComponentName, flags: Int) = delegate.getActivityInfo(component, flags)
            override fun getReceiverInfo(component: ComponentName, flags: Int) = delegate.getReceiverInfo(component, flags)
            override fun getServiceInfo(component: ComponentName, flags: Int) = delegate.getServiceInfo(component, flags)
            override fun getProviderInfo(component: ComponentName, flags: Int) = delegate.getProviderInfo(component, flags)
            override fun getInstalledPackages(flags: Int) = delegate.getInstalledPackages(flags)
            override fun getPackagesHoldingPermissions(permissions: Array<out String>, flags: Int) =
                delegate.getPackagesHoldingPermissions(permissions, flags)
            override fun checkPermission(permName: String, packageName: String) = delegate.checkPermission(permName, packageName)
            override fun isPermissionRevokedByPolicy(permName: String, packageName: String) =
                delegate.isPermissionRevokedByPolicy(permName, packageName)
            override fun addPermission(info: android.content.pm.PermissionInfo) = delegate.addPermission(info)
            override fun addPermissionAsync(info: android.content.pm.PermissionInfo) = delegate.addPermissionAsync(info)
            override fun removePermission(permName: String) = delegate.removePermission(permName)
            override fun checkSignatures(packageName1: String, packageName2: String) =
                delegate.checkSignatures(packageName1, packageName2)
            override fun checkSignatures(uid1: Int, uid2: Int) = delegate.checkSignatures(uid1, uid2)
            override fun getPackagesForUid(uid: Int) = delegate.getPackagesForUid(uid)
            override fun getNameForUid(uid: Int) = delegate.getNameForUid(uid)
            override fun getInstalledApplications(flags: Int) = delegate.getInstalledApplications(flags)
            override fun isInstantApp() = delegate.isInstantApp
            override fun isInstantApp(packageName: String) = delegate.isInstantApp(packageName)
            override fun getInstantAppCookieMaxBytes() = delegate.instantAppCookieMaxBytes
            override fun getInstantAppCookie() = delegate.instantAppCookie
            override fun clearInstantAppCookie() = delegate.clearInstantAppCookie()
            override fun updateInstantAppCookie(cookie: ByteArray?) = delegate.updateInstantAppCookie(cookie)
            override fun getSystemSharedLibraryNames() = delegate.systemSharedLibraryNames
            override fun getSharedLibraries(flags: Int) = delegate.getSharedLibraries(flags)
            override fun getChangedPackages(sequenceNumber: Int) = delegate.getChangedPackages(sequenceNumber)
            override fun getSystemAvailableFeatures() = delegate.systemAvailableFeatures
            override fun hasSystemFeature(featureName: String) = delegate.hasSystemFeature(featureName)
            override fun hasSystemFeature(featureName: String, version: Int) = delegate.hasSystemFeature(featureName, version)
            override fun resolveActivity(intent: Intent, flags: Int) = delegate.resolveActivity(intent, flags)
            override fun queryIntentActivities(intent: Intent, flags: Int) = delegate.queryIntentActivities(intent, flags)
            override fun queryIntentActivityOptions(caller: ComponentName?, specifics: Array<out Intent>?, intent: Intent, flags: Int) =
                delegate.queryIntentActivityOptions(caller, specifics, intent, flags)
            override fun queryBroadcastReceivers(intent: Intent, flags: Int) = delegate.queryBroadcastReceivers(intent, flags)
            override fun resolveService(intent: Intent, flags: Int) = delegate.resolveService(intent, flags)
            override fun queryIntentServices(intent: Intent, flags: Int) = delegate.queryIntentServices(intent, flags)
            override fun queryIntentContentProviders(intent: Intent, flags: Int) = delegate.queryIntentContentProviders(intent, flags)
            override fun resolveContentProvider(authority: String, flags: Int) = delegate.resolveContentProvider(authority, flags)
            override fun queryContentProviders(processName: String?, uid: Int, flags: Int) =
                delegate.queryContentProviders(processName, uid, flags)
            override fun getInstrumentationInfo(className: ComponentName, flags: Int) =
                delegate.getInstrumentationInfo(className, flags)
            override fun queryInstrumentation(targetPackage: String, flags: Int) = delegate.queryInstrumentation(targetPackage, flags)
            override fun getDrawable(packageName: String, resid: Int, appInfo: android.content.pm.ApplicationInfo?) =
                delegate.getDrawable(packageName, resid, appInfo)
            override fun getActivityIcon(activityName: ComponentName) = delegate.getActivityIcon(activityName)
            override fun getActivityIcon(intent: Intent) = delegate.getActivityIcon(intent)
            override fun getActivityBanner(activityName: ComponentName) = delegate.getActivityBanner(activityName)
            override fun getActivityBanner(intent: Intent) = delegate.getActivityBanner(intent)
            override fun getDefaultActivityIcon() = delegate.defaultActivityIcon
            override fun getApplicationIcon(info: android.content.pm.ApplicationInfo) = delegate.getApplicationIcon(info)
            override fun getApplicationIcon(packageName: String) = delegate.getApplicationIcon(packageName)
            override fun getApplicationBanner(info: android.content.pm.ApplicationInfo) = delegate.getApplicationBanner(info)
            override fun getApplicationBanner(packageName: String) = delegate.getApplicationBanner(packageName)
            override fun getActivityLogo(activityName: ComponentName) = delegate.getActivityLogo(activityName)
            override fun getActivityLogo(intent: Intent) = delegate.getActivityLogo(intent)
            override fun getApplicationLogo(info: android.content.pm.ApplicationInfo) = delegate.getApplicationLogo(info)
            override fun getApplicationLogo(packageName: String) = delegate.getApplicationLogo(packageName)
            override fun getUserBadgedIcon(icon: android.graphics.drawable.Drawable, user: android.os.UserHandle) =
                delegate.getUserBadgedIcon(icon, user)
            override fun getUserBadgedDrawableForDensity(
                drawable: android.graphics.drawable.Drawable,
                user: android.os.UserHandle,
                badgeLocation: android.graphics.Rect?,
                badgeDensity: Int,
            ) = delegate.getUserBadgedDrawableForDensity(drawable, user, badgeLocation, badgeDensity)
            override fun getUserBadgedLabel(label: CharSequence, user: android.os.UserHandle) =
                delegate.getUserBadgedLabel(label, user)
            override fun getText(packageName: String, resid: Int, appInfo: android.content.pm.ApplicationInfo?) =
                delegate.getText(packageName, resid, appInfo)
            override fun getXml(packageName: String, resid: Int, appInfo: android.content.pm.ApplicationInfo?) =
                delegate.getXml(packageName, resid, appInfo)
            override fun getApplicationLabel(info: android.content.pm.ApplicationInfo) = delegate.getApplicationLabel(info)
            override fun getResourcesForActivity(activityName: ComponentName) = delegate.getResourcesForActivity(activityName)
            override fun getResourcesForApplication(app: android.content.pm.ApplicationInfo) = delegate.getResourcesForApplication(app)
            override fun getResourcesForApplication(packageName: String) = delegate.getResourcesForApplication(packageName)
            override fun verifyPendingInstall(id: Int, verificationCode: Int) = delegate.verifyPendingInstall(id, verificationCode)
            override fun extendVerificationTimeout(id: Int, verificationCodeAtTimeout: Int, millisecondsToDelay: Long) =
                delegate.extendVerificationTimeout(id, verificationCodeAtTimeout, millisecondsToDelay)
            override fun setInstallerPackageName(targetPackage: String, installerPackageName: String?) =
                delegate.setInstallerPackageName(targetPackage, installerPackageName)
            override fun getInstallerPackageName(packageName: String) = delegate.getInstallerPackageName(packageName)
            override fun addPackageToPreferred(packageName: String) = delegate.addPackageToPreferred(packageName)
            override fun removePackageFromPreferred(packageName: String) = delegate.removePackageFromPreferred(packageName)
            override fun getPreferredPackages(flags: Int) = delegate.getPreferredPackages(flags)
            override fun addPreferredActivity(filter: android.content.IntentFilter, match: Int, set: Array<out ComponentName>?, activity: ComponentName) =
                delegate.addPreferredActivity(filter, match, set, activity)
            override fun clearPackagePreferredActivities(packageName: String) = delegate.clearPackagePreferredActivities(packageName)
            override fun getPreferredActivities(outFilters: MutableList<android.content.IntentFilter>, outActivities: MutableList<ComponentName>, packageName: String?) =
                delegate.getPreferredActivities(outFilters, outActivities, packageName)
            override fun setComponentEnabledSetting(componentName: ComponentName, newState: Int, flags: Int) =
                delegate.setComponentEnabledSetting(componentName, newState, flags)
            override fun setApplicationEnabledSetting(packageName: String, newState: Int, flags: Int) =
                delegate.setApplicationEnabledSetting(packageName, newState, flags)
            override fun getApplicationEnabledSetting(packageName: String) = delegate.getApplicationEnabledSetting(packageName)
            override fun isSafeMode() = delegate.isSafeMode
            override fun setApplicationCategoryHint(packageName: String, categoryHint: Int) =
                delegate.setApplicationCategoryHint(packageName, categoryHint)
            override fun getPackageInstaller() = delegate.packageInstaller
            override fun canRequestPackageInstalls() = delegate.canRequestPackageInstalls()
        }

        // Robolectric's default 480x800 display passes Headless.active() as false.
        shadowOf(app)
        val context = object : ContextWrapper(app) {
            override fun getPackageManager(): PackageManager = pm

            override fun startService(service: Intent?): ComponentName? {
                if (service?.component?.className == KioskSatelliteService::class.java.name) {
                    serviceStarted = true
                }
                return service?.component
            }

            override fun startForegroundService(service: Intent?): ComponentName? {
                if (service?.component?.className == KioskSatelliteService::class.java.name) {
                    serviceStarted = true
                }
                return service?.component
            }

            override fun startActivity(intent: Intent?) {
                startActivityAttempted = true
                throw SecurityException(
                    "Permission Denial: starting Intent requires android.permission.INTERACT_ACROSS_USERS",
                )
            }

            override fun startActivity(intent: Intent?, options: Bundle?) {
                startActivity(intent)
            }
        }

        ActivityState.resumed = false
        UpdateRelaunchReceiver().onReceive(context, Intent(Intent.ACTION_MY_PACKAGE_REPLACED))

        assertTrue(serviceStarted)
        assertTrue(startActivityAttempted)
    }
}
