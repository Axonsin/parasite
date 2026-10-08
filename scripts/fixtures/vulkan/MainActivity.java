package com.rdcparasite.fixture.vulkan;
import android.app.Activity;
import android.os.Bundle;
import android.view.Surface;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
public class MainActivity extends Activity implements SurfaceHolder.Callback {
 static { System.loadLibrary("fixture"); }
 static native void render(Surface surface);
 public void onCreate(Bundle state) { super.onCreate(state); SurfaceView view=new SurfaceView(this); view.getHolder().addCallback(this);setContentView(view); }
 public void surfaceCreated(SurfaceHolder holder) { final Surface surface=holder.getSurface();new Thread(() -> render(surface),"FixtureVulkan").start(); }
 public void surfaceChanged(SurfaceHolder holder,int format,int width,int height) {}
 public void surfaceDestroyed(SurfaceHolder holder) {}
}
