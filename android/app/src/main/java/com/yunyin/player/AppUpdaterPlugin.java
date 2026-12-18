package com.yunyin.player;

import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import androidx.core.content.FileProvider;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import java.io.BufferedReader;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLDecoder;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Checks GitHub releases (preferring the non-rate-limited releases/latest redirect +
 * expanded_assets HTML, with GitHub REST API as fallback), downloads the APK, and opens
 * the Android package installer.
 */
@CapacitorPlugin(name = "AppUpdater")
public class AppUpdaterPlugin extends Plugin {

    private static final String REPO = "kk1181958464/yinxu-player";
    private static final String LATEST_PAGE_URL = "https://github.com/" + REPO + "/releases/latest";
    private static final String RELEASE_API_URL = "https://api.github.com/repos/" + REPO + "/releases/latest";
    private static final String USER_AGENT = "Yinxu-Android-Updater";
    private static final Pattern TAG_PATTERN = Pattern.compile(
        "/releases/(?:tag|expanded_assets)/([^\"'?#\\s<>]+)"
    );
    private static final Pattern APK_HREF_PATTERN = Pattern.compile(
        "href=\"([^\"]*?/releases/download/[^\"]*?Yinxu-(\\d+(?:\\.\\d+)+)\\.apk[^\"]*)\"",
        Pattern.CASE_INSENSITIVE
    );
    private static final Pattern APK_NAME_PATTERN = Pattern.compile(
        "Yinxu-(\\d+(?:\\.\\d+)+)\\.apk$",
        Pattern.CASE_INSENSITIVE
    );

    private static final class ApkRelease {
        final String version;
        final String url;

        ApkRelease(String version, String url) {
            this.version = version;
            this.url = url;
        }
    }

    @PluginMethod
    public void checkLatest(PluginCall call) {
        new Thread(() -> {
            try {
                ApkRelease latest = null;
                Exception htmlErr = null;
                try {
                    latest = findLatestFromHtml();
                } catch (Exception e) {
                    htmlErr = e;
                }
                if (latest == null) {
                    try {
                        latest = findLatestFromApi();
                    } catch (Exception apiErr) {
                        if (htmlErr != null) {
                            throw htmlErr;
                        }
                        throw apiErr;
                    }
                }
                if (latest == null) {
                    call.reject("最新版本没有找到 APK 安装包");
                    return;
                }
                JSObject result = new JSObject();
                result.put("version", latest.version);
                result.put("url", latest.url);
                call.resolve(result);
            } catch (Exception e) {
                String msg = e.getMessage();
                call.reject(msg == null || msg.trim().isEmpty() ? "检查更新失败" : msg);
            }
        }).start();
    }

    private ApkRelease findLatestFromHtml() throws Exception {
        String tag = resolveLatestTag();
        if (tag == null || tag.isEmpty()) {
            throw new Exception("无法识别最新版本");
        }
        String encodedTag = URLEncoder.encode(tag, "UTF-8").replace("+", "%20");
        String assetsUrl = "https://github.com/" + REPO + "/releases/expanded_assets/" + encodedTag;
        String html = httpGetText(assetsUrl, "text/html");
        Matcher matcher = APK_HREF_PATTERN.matcher(html);
        ApkRelease best = null;
        while (matcher.find()) {
            String href = matcher.group(1).replace("&amp;", "&");
            String version = matcher.group(2);
            String fullUrl = href.startsWith("http") ? href : "https://github.com" + href;
            if (best == null || compareVersions(version, best.version) > 0) {
                best = new ApkRelease(version, fullUrl);
            }
        }
        return best;
    }

    private String resolveLatestTag() throws Exception {
        // 优先拦截 302 直接读 Location，避免在移动网络下下载 140KB+ 的完整页面
        HttpURLConnection conn = null;
        try {
            conn = (HttpURLConnection) new URL(LATEST_PAGE_URL).openConnection();
            conn.setRequestMethod("GET");
            conn.setInstanceFollowRedirects(false);
            conn.setConnectTimeout(15000);
            conn.setReadTimeout(15000);
            conn.setRequestProperty("User-Agent", USER_AGENT);
            int code = conn.getResponseCode();
            String location = conn.getHeaderField("Location");
            String fromLoc = extractTag(location);
            if (!fromLoc.isEmpty()) return fromLoc;
            if (code >= 200 && code < 300) {
                String body = readStream(conn.getInputStream());
                String fromBody = extractTag(body);
                if (!fromBody.isEmpty()) return fromBody;
            }
        } finally {
            if (conn != null) conn.disconnect();
        }
        return "";
    }

    private ApkRelease findLatestFromApi() throws Exception {
        String raw = httpGetText(RELEASE_API_URL, "application/vnd.github+json");
        JSONObject json = new JSONObject(raw);
        JSONArray assets = json.optJSONArray("assets");
        if (assets == null) return null;
        ApkRelease best = null;
        for (int i = 0; i < assets.length(); i++) {
            JSONObject asset = assets.optJSONObject(i);
            if (asset == null) continue;
            String name = asset.optString("name", "");
            String url = asset.optString("browser_download_url", "");
            if (name.isEmpty() || url.isEmpty()) continue;
            Matcher m = APK_NAME_PATTERN.matcher(name);
            if (!m.find()) continue;
            String version = m.group(1);
            if (best == null || compareVersions(version, best.version) > 0) {
                best = new ApkRelease(version, url);
            }
        }
        return best;
    }

    private String httpGetText(String targetUrl, String accept) throws Exception {
        HttpURLConnection conn = openWithRedirects(targetUrl, accept, 15000, 15000);
        try {
            int status = conn.getResponseCode();
            if (status < 200 || status >= 300) {
                throw new Exception("GitHub 返回 " + status);
            }
            return readStream(conn.getInputStream());
        } finally {
            conn.disconnect();
        }
    }

    private HttpURLConnection openWithRedirects(
        String startUrl,
        String accept,
        int connectTimeoutMs,
        int readTimeoutMs
    ) throws Exception {
        String currentUrl = startUrl;
        for (int hop = 0; hop < 6; hop++) {
            HttpURLConnection conn = (HttpURLConnection) new URL(currentUrl).openConnection();
            conn.setInstanceFollowRedirects(false);
            conn.setConnectTimeout(connectTimeoutMs);
            conn.setReadTimeout(readTimeoutMs);
            conn.setRequestProperty("User-Agent", USER_AGENT);
            if (accept != null && !accept.isEmpty()) {
                conn.setRequestProperty("Accept", accept);
            }
            conn.connect();
            int code = conn.getResponseCode();
            if (code == 301 || code == 302 || code == 303 || code == 307 || code == 308) {
                String location = conn.getHeaderField("Location");
                conn.disconnect();
                if (location == null || location.isEmpty()) {
                    throw new Exception("重定向地址缺失");
                }
                currentUrl = new URL(new URL(currentUrl), location).toString();
                continue;
            }
            return conn;
        }
        throw new Exception("重定向次数过多");
    }

    private String readStream(InputStream input) throws Exception {
        StringBuilder sb = new StringBuilder();
        try (BufferedReader reader = new BufferedReader(new InputStreamReader(input, StandardCharsets.UTF_8))) {
            char[] buf = new char[4096];
            int n;
            while ((n = reader.read(buf)) != -1) {
                sb.append(buf, 0, n);
            }
        }
        return sb.toString();
    }

    private String extractTag(String text) {
        if (text == null || text.isEmpty()) return "";
        Matcher m = TAG_PATTERN.matcher(text);
        if (!m.find()) return "";
        try {
            return URLDecoder.decode(m.group(1), "UTF-8");
        } catch (Exception ignored) {
            return m.group(1);
        }
    }

    private int compareVersions(String a, String b) {
        int[] left = parseVersion(a);
        int[] right = parseVersion(b);
        int len = Math.max(left.length, right.length);
        for (int i = 0; i < len; i++) {
            int l = i < left.length ? left[i] : 0;
            int r = i < right.length ? right[i] : 0;
            if (l != r) return l - r;
        }
        return 0;
    }

    private int[] parseVersion(String value) {
        if (value == null) return new int[0];
        String cleaned = value.replaceFirst("^[vV]", "");
        String[] parts = cleaned.split("[.+-]");
        int[] out = new int[parts.length];
        for (int i = 0; i < parts.length; i++) {
            String digits = parts[i].replaceAll("\\D", "");
            try {
                out[i] = digits.isEmpty() ? 0 : Integer.parseInt(digits);
            } catch (Exception ignored) {
                out[i] = 0;
            }
        }
        return out;
    }

    @PluginMethod
    public void downloadAndInstall(PluginCall call) {
        String url = call.getString("url");
        if (url == null || url.trim().isEmpty()) {
            call.reject("缺少更新下载地址");
            return;
        }

        Context context = getContext();
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !context.getPackageManager().canRequestPackageInstalls()
        ) {
            try {
                Intent settings = new Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:" + context.getPackageName())
                );
                settings.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                context.startActivity(settings);
            } catch (Exception ignored) {
                // Fall through to the error below.
            }
            call.reject("请先允许音序安装未知应用，然后再点一次更新");
            return;
        }

        JSObject started = new JSObject();
        started.put("started", true);
        call.resolve(started);

        new Thread(() -> download(context, url)).start();
    }

    private void download(Context context, String url) {
        File dir = new File(context.getCacheDir(), "updates");
        if (!dir.exists() && !dir.mkdirs()) {
            emitError("无法创建更新目录");
            return;
        }
        File apk = new File(dir, "yinxu-update.apk");
        if (apk.exists() && !apk.delete()) {
            emitError("无法清理旧更新包");
            return;
        }

        HttpURLConnection connection = null;
        try {
            connection = openWithRedirects(url, null, 20000, 60000);
            int status = connection.getResponseCode();
            if (status < 200 || status >= 300) {
                emitError("下载更新失败（HTTP " + status + "）");
                return;
            }

            int total = connection.getContentLength();
            long downloaded = 0;
            int lastPercent = -1;
            try (
                InputStream input = connection.getInputStream();
                FileOutputStream output = new FileOutputStream(apk)
            ) {
                byte[] buffer = new byte[64 * 1024];
                int read;
                while ((read = input.read(buffer)) != -1) {
                    output.write(buffer, 0, read);
                    downloaded += read;
                    if (total > 0) {
                        int percent = (int) Math.min(100, downloaded * 100 / total);
                        if (percent != lastPercent) {
                            lastPercent = percent;
                            emitProgress(percent);
                        }
                    }
                }
                output.flush();
            }

            if (!apk.exists() || apk.length() <= 0) {
                emitError("下载的更新包为空");
                return;
            }
            install(context, apk);
        } catch (Exception error) {
            emitError(error.getMessage() == null ? "下载更新失败" : error.getMessage());
            if (apk.exists() && apk.length() == 0) {
                //noinspection ResultOfMethodCallIgnored
                apk.delete();
            }
        } finally {
            if (connection != null) connection.disconnect();
        }
    }

    private void install(Context context, File apk) {
        Uri uri = FileProvider.getUriForFile(
            context,
            context.getPackageName() + ".fileprovider",
            apk
        );
        Intent intent = new Intent(Intent.ACTION_VIEW);
        intent.setDataAndType(uri, "application/vnd.android.package-archive");
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        context.startActivity(intent);

        JSObject event = new JSObject();
        event.put("message", "安装器已打开");
        notifyOnUiThread("installStarted", event);
    }

    private void emitProgress(int percent) {
        JSObject data = new JSObject();
        data.put("percent", percent);
        notifyOnUiThread("downloadProgress", data);
    }

    private void emitError(String message) {
        JSObject data = new JSObject();
        data.put("message", message == null ? "下载更新失败" : message);
        notifyOnUiThread("downloadError", data);
    }

    private void notifyOnUiThread(String event, JSObject data) {
        if (getActivity() == null) return;
        getActivity().runOnUiThread(() -> notifyListeners(event, data));
    }
}
