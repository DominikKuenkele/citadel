package de.dominikkuenkele.citadel

import android.content.ActivityNotFoundException
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import android.view.View
import android.webkit.JavascriptInterface
import android.webkit.WebView
import android.widget.Toast
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import androidx.core.content.FileProvider
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import java.io.File
import org.json.JSONObject

class MainActivity : TauriActivity() {
  private var page: WebView? = null

  override fun onCreate(savedInstanceState: Bundle?) {
    val bars = SystemBarStyle.dark(Color.TRANSPARENT)
    enableEdgeToEdge(bars, bars)
    super.onCreate(savedInstanceState)

    // Apps are drawn behind the system bars and the keyboard, so the page is kept clear of them.
    val content = findViewById<View>(android.R.id.content)
    content.setBackgroundColor(Color.parseColor("#0f172a"))
    ViewCompat.setOnApplyWindowInsetsListener(content) { view, insets ->
      val taken = insets.getInsets(
        WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout() or WindowInsetsCompat.Type.ime()
      )
      view.setPadding(taken.left, taken.top, taken.right, taken.bottom)
      WindowInsetsCompat.CONSUMED
    }
  }

  override fun onWebViewCreate(webView: WebView) {
    super.onWebViewCreate(webView)
    page = webView
    webView.addJavascriptInterface(this, "citadelAndroid")
  }

  // A viewer app can't read this app's files, only be lent one through the provider. Any page in the
  // webview can call this, so a path the provider doesn't lend is ignored.
  @JavascriptInterface
  fun openPdf(path: String) {
    val uri = try {
      FileProvider.getUriForFile(this, "$packageName.fileprovider", File(path))
    } catch (_: IllegalArgumentException) {
      return
    }
    val view = Intent(Intent.ACTION_VIEW)
      .setDataAndType(uri, "application/pdf")
      .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    try {
      startActivity(view)
    } catch (_: ActivityNotFoundException) {
      runOnUiThread { Toast.makeText(this, "No app here can show PDFs.", Toast.LENGTH_LONG).show() }
    }
  }

  // The browser returns from a sign-in with the login's code, which the page is waiting for.
  override fun onNewIntent(intent: Intent) {
    super.onNewIntent(intent)
    val code = intent.data?.getQueryParameter("code") ?: return
    page?.evaluateJavascript(
      "dispatchEvent(new CustomEvent('login-code', { detail: ${JSONObject.quote(code)} }))",
      null
    )
  }
}
