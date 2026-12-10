package com.aruna.snapmacros.app

import io.flutter.embedding.android.FlutterFragmentActivity

class MainActivity : FlutterFragmentActivity() {
    // Health Connect's "privacy policy" link: show the in-app Privacy page.
    override fun getInitialRoute(): String? =
        if (intent?.action == "androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE") {
            "/privacy"
        } else {
            super.getInitialRoute()
        }
}
