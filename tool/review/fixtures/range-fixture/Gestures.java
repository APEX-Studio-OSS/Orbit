package com.orbit.rangeqa;

import android.app.Activity;
import android.app.Instrumentation;
import android.app.UiAutomation;
import android.os.Bundle;
import android.os.SystemClock;
import android.view.InputDevice;
import android.view.KeyCharacterMap;
import android.view.KeyEvent;
import android.view.accessibility.AccessibilityNodeInfo;

public final class Gestures extends Instrumentation {
    private UiAutomation ui;

    @Override public void onCreate(Bundle args) {
        start();
    }

    private void key(long down,int action,int key,int meta) {
        KeyEvent event=new KeyEvent(down,SystemClock.uptimeMillis(),action,key,0,meta,
            KeyCharacterMap.VIRTUAL_KEYBOARD,0,KeyEvent.FLAG_FROM_SYSTEM,InputDevice.SOURCE_KEYBOARD);
        if(!ui.injectInputEvent(event,true)) throw new IllegalStateException("Input not accepted");
        SystemClock.sleep(145);
    }

    @Override public void onStart() {
        Bundle out=new Bundle();
        try {
            ui=getUiAutomation();
            ui.waitForIdle(200,5000);
            AccessibilityNodeInfo n=ui.getRootInActiveWindow().findFocus(AccessibilityNodeInfo.FOCUS_INPUT);
            if(n==null || !n.isEditable() || !"com.orbit.apex".contentEquals(n.getPackageName()) ||
               !"303".equals(String.valueOf(n.getText()))) throw new IllegalStateException("No synthetic row");
            long t=SystemClock.uptimeMillis();
            int mask=KeyEvent.META_SHIFT_LEFT_ON|KeyEvent.META_SHIFT_ON;
            key(t,0,KeyEvent.KEYCODE_SHIFT_LEFT,mask);
            try {
                long d=SystemClock.uptimeMillis();
                key(d,0,KeyEvent.KEYCODE_DPAD_LEFT,mask);
                key(d,1,KeyEvent.KEYCODE_DPAD_LEFT,mask);
            }finally{ key(t,1,KeyEvent.KEYCODE_SHIFT_LEFT,0); }
            SystemClock.sleep(600);
            n.refresh();
            out.putString("range",n.getTextSelectionStart()+","+n.getTextSelectionEnd());
            finish(Activity.RESULT_OK,out);
        }catch(Exception e){
            out.putString("status","failed "+e.getClass().getSimpleName());
            finish(Activity.RESULT_CANCELED,out);
        }
    }
}
