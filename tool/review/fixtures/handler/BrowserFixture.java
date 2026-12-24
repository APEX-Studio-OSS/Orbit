package com.orbit.reviewfixture;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;
import android.util.Log;

/** Disposable offline receiver. Never visits a page or records arbitrary data. */
public class BrowserFixture extends Activity {
    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        Intent i = getIntent();
        String url = i.getDataString();
        boolean allowed = java.util.Arrays.asList(
            "https://apexstudiooss.com/",
            "https://apexstudiooss.com/store/orbit/privacy/",
            "https://apexstudiooss.com/store/orbit/support/",
            "https://apexstudiooss.com/store/orbit/terms/"
        ).contains(url);
        if (allowed && Intent.ACTION_VIEW.equals(i.getAction())
                && i.hasCategory(Intent.CATEGORY_BROWSABLE) && i.getClipData() == null
                && (i.getExtras() == null || i.getExtras().isEmpty())) {
            Log.i("OrbitLinkAudit", "VIEW BROWSABLE " + url);
        } else {
            Log.e("OrbitLinkAudit", "Unexpected intent");
        }
        finish();
    }
}
