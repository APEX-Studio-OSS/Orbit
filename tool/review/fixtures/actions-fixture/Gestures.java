package com.orbit.sessionqa;

import android.app.Activity;
import android.app.Instrumentation;
import android.app.UiAutomation;
import android.os.Bundle;
import android.os.SystemClock;
import android.view.InputDevice;
import android.view.MotionEvent;
import android.view.accessibility.AccessibilityNodeInfo;

public final class Gestures extends Instrumentation {
    private String command;
    private UiAutomation ui;
    private long down;

    @Override public void onCreate(Bundle extras) {
        command = extras.getString("command");
        start();
    }

    private AccessibilityNodeInfo orbit() {
        AccessibilityNodeInfo node = ui.getRootInActiveWindow();
        if (node == null || !"com.orbit.apex".contentEquals(node.getPackageName())) {
            throw new IllegalStateException("No Orbit window");
        }
        return node;
    }

    private void motion(int action, int count, int distance) {
        MotionEvent.PointerProperties[] p = new MotionEvent.PointerProperties[count];
        MotionEvent.PointerCoords[] c = new MotionEvent.PointerCoords[count];
        for (int i=0; i<count; i++) {
            p[i] = new MotionEvent.PointerProperties();
            p[i].id=i;
            p[i].toolType=MotionEvent.TOOL_TYPE_FINGER;
            c[i] = new MotionEvent.PointerCoords();
            c[i].x=540+(i==0?-distance:distance);
            c[i].y=1860;
            c[i].pressure=1;
            c[i].size=.1f;
        }
        MotionEvent event = MotionEvent.obtain(down,SystemClock.uptimeMillis(),action,count,p,c,
            0,0,1,1,0,0,InputDevice.SOURCE_TOUCHSCREEN,0);
        try {
            if (!ui.injectInputEvent(event,true)) throw new IllegalStateException("Rejected gesture");
        } finally { event.recycle(); }
    }

    private void pinch() {
        down=SystemClock.uptimeMillis();
        motion(MotionEvent.ACTION_DOWN,1,120);
        motion(MotionEvent.ACTION_POINTER_DOWN|256,2,120);
        for(int i=1;i<=12;i++){
            SystemClock.sleep(16);
            motion(MotionEvent.ACTION_MOVE,2,120+4*i);
        }
        motion(MotionEvent.ACTION_POINTER_UP|256,2,168);
        motion(MotionEvent.ACTION_UP,1,168);
    }

    private int click(AccessibilityNodeInfo node) {
        if(node==null) return 0;
        if(("Move right".equals(String.valueOf(node.getContentDescription())) ||
           "Move right".equals(String.valueOf(node.getText()))) && node.isClickable()){
            if(!node.performAction(AccessibilityNodeInfo.ACTION_CLICK)) throw new IllegalStateException("No click");
            return 1;
        }
        int n=0;
        for(int i=0;i<node.getChildCount();i++) n+=click(node.getChild(i));
        return n;
    }

    @Override public void onStart() {
        Bundle result=new Bundle();
        try{
            ui=getUiAutomation();
            ui.waitForIdle(250,5000);
            AccessibilityNodeInfo node=orbit();
            if("pinch".equals(command)) pinch();
            else if("right".equals(command)) {
                if(click(node)!=1) throw new IllegalStateException("Accessibility count");
            } else if("unicode".equals(command)) {
                AccessibilityNodeInfo field=node.findFocus(AccessibilityNodeInfo.FOCUS_INPUT);
                if(field==null || !field.isEditable() || !"com.orbit.apex".contentEquals(field.getPackageName()))
                    throw new IllegalStateException("No SQL editor");
                Bundle text=new Bundle();
                text.putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE,
                    "SELECT 'মীরা' AS Student;");
                if(!field.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT,text))
                    throw new IllegalStateException("Rejected Unicode");
            } else throw new IllegalArgumentException("Unknown request");
            SystemClock.sleep(550);
            orbit();
            result.putString("OrbitAction",command+" completed");
            finish(Activity.RESULT_OK,result);
        }catch(Exception err){
            result.putString("OrbitAction","failed "+err.getClass().getSimpleName());
            finish(Activity.RESULT_CANCELED,result);
        }
    }
}
