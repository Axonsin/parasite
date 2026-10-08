package com.rdcparasite.fixture.multiwindow;
import android.app.Activity;
import android.os.Bundle;
import android.opengl.GLSurfaceView;
import android.opengl.GLES20;
import android.widget.LinearLayout;
import javax.microedition.khronos.opengles.GL10;
import javax.microedition.khronos.egl.EGLConfig;
public class MainActivity extends Activity {
 private GLSurfaceView[] views = new GLSurfaceView[2];
 public void onCreate(Bundle state) {
  super.onCreate(state);
  LinearLayout root=new LinearLayout(this); root.setOrientation(LinearLayout.VERTICAL);
  for(int i=0;i<2;i++) {
   final boolean red=i==0;
   GLSurfaceView view=new GLSurfaceView(this);view.setEGLContextClientVersion(2);
   view.setRenderer(new GLSurfaceView.Renderer() {
    public void onSurfaceCreated(GL10 gl,EGLConfig cfg) { GLES20.glClearColor(red?1f:0f,red?0f:1f,0f,1f); }
    public void onSurfaceChanged(GL10 gl,int w,int h) { GLES20.glViewport(0,0,w,h); }
    public void onDrawFrame(GL10 gl) { GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT); }
   });
   views[i]=view;root.addView(view,new LinearLayout.LayoutParams(-1,0,1));
  }
  setContentView(root);
 }
 protected void onPause() {super.onPause();for(GLSurfaceView v:views)v.onPause();}
 protected void onResume() {super.onResume();for(GLSurfaceView v:views)if(v!=null)v.onResume();}
}
