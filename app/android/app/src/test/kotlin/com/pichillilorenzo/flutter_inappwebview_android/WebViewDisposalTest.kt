package com.pichillilorenzo.flutter_inappwebview_android

import android.app.Application
import android.webkit.RenderProcessGoneDetail
import android.widget.FrameLayout
import com.pichillilorenzo.flutter_inappwebview_android.webview.in_app_webview.InAppWebView
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, application = Application::class, sdk = [28, 33])
class WebViewDisposalTest {
    private val context = RuntimeEnvironment.getApplication()
    private val view = InAppWebView(context)
    @Suppress("DEPRECATION")
    private val rendererKilled = object : RenderProcessGoneDetail() {
        override fun didCrash() = false
        override fun rendererPriorityAtExit() = 0
    }

    @Test fun handlesSharedRendererExitWhileWaitingForBlankPage() {
        val parent = FrameLayout(context)
        parent.addView(view)
        view.dispose()
        assertEquals("about:blank", shadowOf(view).lastLoadedUrl)
        assertFalse(shadowOf(view).wasDestroyCalled())

        assertTrue(view.webViewClient.onRenderProcessGone(view, rendererKilled))
        assertNull(view.parent)
        assertTrue(shadowOf(view).wasDestroyCalled())
    }

    @Test fun normalDisposalFinishesWhenBlankPageLoads() {
        view.dispose()
        view.webViewClient.onPageFinished(view, "about:blank")
        assertTrue(shadowOf(view).wasDestroyCalled())
    }
}
