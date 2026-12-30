package ui.vela;

import android.app.Activity;
import android.os.Bundle;
import android.widget.Toast;
import java.io.*;
import java.net.*;
import java.util.concurrent.*;
import org.json.JSONObject;

/** Development launcher. Supply the ui web URL in the session intent extra. */
public final class VelaActivity extends Activity implements VelaSurface.Events {
    private final ExecutorService queue = Executors.newSingleThreadExecutor();
    private VelaSurface surface;
    private URL endpoint;
    private volatile boolean stopped;
    private volatile int generation;
    private int version = -1;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        try {
            URL session = new URL(getIntent().getStringExtra("session"));
            if (!session.getProtocol().equals("http") || !session.getHost().equals("127.0.0.1") ||
                session.getPort() < 1 || session.getUserInfo() != null || session.getPath().length() < 2)
                throw new MalformedURLException();
            endpoint = new URL(session, session.getPath().replaceFirst("/?$","/") + "state");
        } catch (Exception e) {
            Toast.makeText(this, "Expected a local Vela session", Toast.LENGTH_LONG).show();
            finish();
            return;
        }
        surface = new VelaSurface(this, this);
        setContentView(surface);
        queue.execute(() -> exchange(null, 0));
    }

    @Override public void event(int action, String key, String value, int width, int height) {
        if (stopped) return;
        int stamp = generation;
        queue.execute(() -> {
            try {
                JSONObject event = new JSONObject().put("action",action).put("key",key).put("value",value)
                    .put("width",width).put("height",height).put("reduced",false);
                exchange(event, stamp);
            } catch (Exception e) { fail(); }
        });
    }

    private void fail() {
        runOnUiThread(() -> {
            if (stopped) return;
            Toast.makeText(this, "Vela session unavailable", Toast.LENGTH_LONG).show();
            finish();
        });
    }

    private void exchange(JSONObject event, int stamp) {
        if (stopped || stamp != generation) return;
        HttpURLConnection conn = null;
        try {
            conn = (HttpURLConnection)endpoint.openConnection();
            conn.setInstanceFollowRedirects(false);
            conn.setConnectTimeout(5000);
            conn.setReadTimeout(8000);
            if (event != null) {
                byte[] body = event.put("version",version).toString().getBytes("UTF-8");
                conn.setRequestMethod("POST");
                conn.setDoOutput(true);
                conn.setRequestProperty("Content-Type","application/json");
                conn.setRequestProperty("Origin","http://127.0.0.1:" + endpoint.getPort());
                conn.setFixedLengthStreamingMode(body.length);
                try (OutputStream out = conn.getOutputStream()) { out.write(body); }
            }
            int code = conn.getResponseCode();
            if (code != 200 && code != 409) throw new IOException();
            if (code == 409) generation++;
            ByteArrayOutputStream data = new ByteArrayOutputStream();
            try (InputStream in = code == 409 ? conn.getErrorStream() : conn.getInputStream()) {
                byte[] chunk = new byte[16384];
                for (int n; (n=in.read(chunk))!=-1;) data.write(chunk,0,n);
            }
            JSONObject frame = new JSONObject(data.toString("UTF-8"));
            version = frame.getInt("version");
            runOnUiThread(() -> {
                if (stopped) return;
                try { surface.present(frame); } catch (Exception e) { fail(); }
            });
        } catch (Exception e) { fail(); }
        finally { if (conn != null) conn.disconnect(); }
    }

    @Override protected void onDestroy() {
        stopped = true;
        queue.shutdownNow();
        super.onDestroy();
    }
}
