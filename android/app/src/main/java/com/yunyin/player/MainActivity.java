package com.yunyin.player;

import android.Manifest;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.graphics.Color;
import android.os.Build;
import android.os.Bundle;
import android.util.Log;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.WebSettings;
import android.webkit.WebView;
import com.getcapacitor.BridgeActivity;
import com.getcapacitor.WebViewListener;

public class MainActivity extends BridgeActivity {

    private static final String TAG = "YinxuMain";

    @Override
    public void onCreate(Bundle savedInstanceState) {
        Log.d(TAG, "onCreate savedState=" + (savedInstanceState != null));
        // Must register before super.onCreate so Capacitor picks it up
        registerPlugin(NativeAudioPlugin.class);
        registerPlugin(AppUpdaterPlugin.class);
        super.onCreate(savedInstanceState);
        if (this.bridge != null) {
            WebView webView = this.bridge.getWebView();
            if (webView != null) {
                webView.setBackgroundColor(Color.parseColor("#0b0b0d"));
                WebSettings settings = webView.getSettings();
                // Belt-and-suspenders: Capacitor already sets this when allowMixedContent=true
                settings.setMixedContentMode(WebSettings.MIXED_CONTENT_ALWAYS_ALLOW);
                settings.setMediaPlaybackRequiresUserGesture(false);
                settings.setDomStorageEnabled(true);
                settings.setAllowFileAccess(true);
                settings.setAllowContentAccess(true);
                webView.setKeepScreenOn(true);
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    // 熄屏/后台播放时防止系统降低 WebView 渲染进程优先级导致 JS 被冻结
                    webView.setRendererPriorityPolicy(WebView.RENDERER_PRIORITY_IMPORTANT, false);
                }
            }

            // 捕获 WebView 渲染进程异常退出，避免未处理导致系统强杀整个 App 进程
            this.bridge.addWebViewListener(
                new WebViewListener() {
                    @Override
                    public boolean onRenderProcessGone(WebView view, RenderProcessGoneDetail detail) {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && detail != null) {
                            Log.w(
                                TAG,
                                "WebView render process gone didCrash=" +
                                detail.didCrash() +
                                " priority=" +
                                detail.rendererPriorityAtExit()
                            );
                        } else {
                            Log.w(TAG, "WebView render process gone");
                        }
                        if (!isFinishing() && !isDestroyed()) {
                            runOnUiThread(() -> {
                                if (!isFinishing() && !isDestroyed()) {
                                    recreate();
                                }
                            });
                        }
                        return true;
                    }
                }
            );
        }

        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(new String[] { Manifest.permission.POST_NOTIFICATIONS }, 4102);
        }
    }

    @Override
    public void onConfigurationChanged(Configuration newConfig) {
        super.onConfigurationChanged(newConfig);
        Log.d(TAG, "onConfigurationChanged: " + newConfig);
    }
}
