package com.orbit.rotationcontrol;

import android.app.Activity;
import android.os.Bundle;
import android.content.res.Configuration;
import android.view.inputmethod.BaseInputConnection;
import android.widget.EditText;
import android.util.Log;

public final class Control extends Activity {
    private EditText field;
    public void onCreate(Bundle b) {
        super.onCreate(b);
        field = new EditText(this);
        field.setText("Test1234");
        field.setSingleLine(true);
        setContentView(field);
    }
    @Override protected void onResume() {
        super.onResume();
        field.setOnClickListener(view -> {
            field.setSelection(3, 6);
            state("initial");
        });
    }
    public void onConfigurationChanged(Configuration c) {
        state("changing");
        super.onConfigurationChanged(c);
        field.postDelayed(() -> state("changed"), 700);
    }
    private void state(String label) {
        Log.i("OrbitControl",label+" focus="+field.hasFocus()+" selection="+field.getSelectionStart()+","+field.getSelectionEnd()+" composing="+BaseInputConnection.getComposingSpanStart(field.getText())+" length="+field.length());
    }
}
