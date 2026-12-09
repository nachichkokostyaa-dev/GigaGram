package org.telegram.ui.Components;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.os.Bundle;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;
import android.view.accessibility.AccessibilityNodeInfo;
import java.util.ArrayList;
import java.util.Locale;
import java.util.TreeSet;

/** GigaGram round-video zoom: fixed presets and a logarithmic precision wheel. */
final class GigaRoundZoomView extends View {
    private static final int SCALE_CENTER_INSET_DP = 28;
    private static final int VALUE_BADGE_TOP_OFFSET_DP = 61;
    static final int CONTENT_TOP_INSET_DP = SCALE_CENTER_INSET_DP + VALUE_BADGE_TOP_OFFSET_DP;
    interface Listener { void onZoom(float ratio); }
    private final Listener listener;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF rect = new RectF();
    private final ArrayList<Float> presets = new ArrayList<>();
    private final TreeSet<Float> marks = new TreeSet<>();
    private final float density;
    private final int slop;
    private float min=1f, max=1f, ratio=1f, downX, startRatio;
    private boolean expanded, dragging, held;
    private int surface=Color.WHITE, accent=0xff14b87d, foreground=Color.BLACK;
    private final Runnable collapse=()->{expanded=false;invalidate();};
    private final Runnable expand=()->{held=true;expanded=true;invalidate();};
    GigaRoundZoomView(Context c, Listener listener) {
        super(c);
        this.listener=listener;
        density=getResources().getDisplayMetrics().density;
        slop=ViewConfiguration.get(c).getScaledTouchSlop();
        setClickable(true);
        setFocusable(true);
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_YES);
    }
    private float dp(float n){return n*density;}
    private String format(float value){
        return Math.abs(value-Math.round(value))<.035f
                ? Integer.toString(Math.round(value))
                : String.format(Locale.getDefault(),"%.1f",value);
    }
    void setPalette(int surface,int accent,int foreground){
        this.surface=surface;this.accent=accent;this.foreground=foreground;invalidate();
    }
    void bind(float minimum,float maximum,float stored){
        removeCallbacks(expand);removeCallbacks(collapse);
        expanded=dragging=held=false;
        min=Math.max(.1f,Math.min(1f,minimum));max=Math.max(1f,maximum);
        presets.clear();marks.clear();
        if(min<.99f)presets.add(min);
        presets.add(1f);
        if(max>=2f)presets.add(2f);
        if(max>=5f)presets.add(5f);
        if(max>1f&&max<2f)presets.add(max);
        for(float mark:new float[]{min,1f,2f,5f,10f,max})
            if(mark>=min&&mark<=max)marks.add(mark);
        setEnabled(max>min);setRatio(stored);
    }
    float getRatio(){return ratio;}
    void setRatio(float value){
        ratio=Math.max(min,Math.min(max,value));
        setContentDescription("Zoom "+format(ratio)+"×");
        invalidate();
    }
    private void select(float value){
        setRatio(value);
        listener.onZoom(ratio);
    }
    private void pill(Canvas c,float l,float t,float r,float b,int color){
        paint.setColor(color);paint.setStyle(Paint.Style.FILL);
        rect.set(l,t,r,b);c.drawRoundRect(rect,dp(20),dp(20),paint);
    }
    private void text(Canvas c,String s,float x,float y,float sp,int color,boolean bold){
        paint.setColor(color);paint.setStyle(Paint.Style.FILL);
        paint.setTextAlign(Paint.Align.CENTER);
        paint.setTypeface(Typeface.create("sans-serif",bold?Typeface.BOLD:Typeface.NORMAL));
        paint.setTextSize(sp*getResources().getDisplayMetrics().scaledDensity);
        c.drawText(s,x,y-(paint.ascent()+paint.descent())/2f,paint);
    }
    private float presetWidth(){return Math.min(getWidth()-dp(8),dp(47)*Math.max(1,presets.size()));}
    private float wheelWidth(){return Math.min(getWidth()-dp(8),dp(254));}
    @Override protected void onDraw(Canvas c){
        super.onDraw(c);
        if(presets.isEmpty())return;
        float cx=getWidth()/2f,cy=getHeight()-dp(SCALE_CENTER_INSET_DP);
        if(!expanded){
            float w=presetWidth(),left=cx-w/2f,step=w/presets.size();
            pill(c,left,cy-dp(24),left+w,cy+dp(24),surface);
            int selected=0;
            for(int i=1;i<presets.size();i++)
                if(Math.abs(Math.log(presets.get(i)/ratio))<Math.abs(Math.log(presets.get(selected)/ratio)))selected=i;
            for(int i=0;i<presets.size();i++){
                float x=left+step*(i+.5f);boolean active=i==selected;
                if(active){
                    float half = Math.min(dp(19), step / 2f - dp(2));
                    pill(c, x - half, cy - dp(18), x + half, cy + dp(18), accent);
                }
                String label=active?format(ratio)+"×":format(presets.get(i));
                if(!active&&label.startsWith("0")&&label.length()>1)label=label.substring(1);
                text(c,label,x,cy,14,active?Color.WHITE:foreground,active);
            }
        }else{
            float w=wheelWidth(),left=cx-w/2f;
            pill(c,left,cy-dp(24),left+w,cy+dp(24),surface);
            float labelHalf=Math.max(dp(25),dp(7)*(format(ratio).length()+1));
            pill(c,cx-labelHalf,cy-dp(VALUE_BADGE_TOP_OFFSET_DP),cx+labelHalf,cy-dp(35),accent);
            text(c,format(ratio)+"×",cx,cy-dp(48),14,Color.WHITE,true);
            float low=(float)Math.log(min),span=Math.max(.001f,(float)Math.log(max)-low);
            float scale=(w-dp(28))/span,current=(float)Math.log(ratio);
            c.save();c.clipRect(left+dp(10),cy-dp(18),left+w-dp(10),cy+dp(22));
            paint.setStrokeCap(Paint.Cap.ROUND);
            for(int i=0;i<=40;i++){
                float x=cx+(low+span*i/40f-current)*scale;
                paint.setColor(foreground);paint.setStrokeWidth(dp(i%5==0?1.5f:1f));
                c.drawLine(x,cy-dp(i%5==0?9:4),x,cy+dp(3),paint);
            }
            for(float mark:marks){
                float x=cx+((float)Math.log(mark)-current)*scale;
                paint.setColor(accent);paint.setStrokeWidth(dp(1.7f));
                c.drawLine(x,cy-dp(12),x,cy+dp(3),paint);
                text(c,format(mark),x,cy+dp(15),10,accent,false);
            }
            paint.setColor(accent);paint.setStrokeWidth(dp(4));
            c.drawLine(cx,cy-dp(12),cx,cy+dp(5),paint);c.restore();
        }
    }
    @Override public boolean onTouchEvent(MotionEvent event){
        if(!isEnabled()||presets.isEmpty())return false;
        float x=event.getX();
        switch(event.getActionMasked()){
            case MotionEvent.ACTION_DOWN:
                float w=expanded?wheelWidth():presetWidth();
                if(event.getY()<getHeight()-dp(55)||Math.abs(x-getWidth()/2f)>w/2f)return false;
                removeCallbacks(collapse);removeCallbacks(expand);
                downX=x;startRatio=ratio;dragging=false;held=expanded;
                if(getParent()!=null)getParent().requestDisallowInterceptTouchEvent(true);
                if(!expanded)postDelayed(expand,ViewConfiguration.getLongPressTimeout());
                return true;
            case MotionEvent.ACTION_MOVE:
                if(Math.abs(x-downX)>slop||held||dragging){
                    removeCallbacks(expand);expanded=true;dragging=true;
                    select((float)(startRatio*Math.exp((downX-x)*Math.log(max/min)/Math.max(dp(80),wheelWidth()-dp(28)))));
                }
                return true;
            case MotionEvent.ACTION_UP:
                removeCallbacks(expand);
                if(!dragging&&!held&&!expanded){
                    float pw=presetWidth(),left=(getWidth()-pw)/2;
                    int i=(int)((x-left)/(pw/presets.size()));
                    if(x>=left&&x<=left+pw&&i>=0&&i<presets.size()){
                        float chosen=presets.get(i);
                        if (Math.abs(chosen-ratio)<.05f) expanded=true;
                        else select(chosen);
                    }
                    performClick();
                }
                finish();return true;
            case MotionEvent.ACTION_CANCEL:
                finish();return true;
            default:return true;
        }
    }
    private void finish(){
        dragging=held=false;removeCallbacks(expand);
        if(getParent()!=null)getParent().requestDisallowInterceptTouchEvent(false);
        if(expanded){removeCallbacks(collapse);postDelayed(collapse,1800);}
        invalidate();
    }
    @Override public boolean performClick(){super.performClick();return true;}
    @Override public void onInitializeAccessibilityNodeInfo(AccessibilityNodeInfo info){
        super.onInitializeAccessibilityNodeInfo(info);
        info.setClassName("android.widget.SeekBar");
        info.setRangeInfo(AccessibilityNodeInfo.RangeInfo.obtain(AccessibilityNodeInfo.RangeInfo.RANGE_TYPE_FLOAT,min,max,ratio));
        if(isEnabled()){info.addAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD);info.addAction(AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD);}
    }
    @Override public boolean performAccessibilityAction(int action,Bundle args){
        if(isEnabled()&&(action==AccessibilityNodeInfo.ACTION_SCROLL_FORWARD||action==AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD)){
            select(ratio+(action==AccessibilityNodeInfo.ACTION_SCROLL_FORWARD?.1f:-.1f));return true;
        }
        return super.performAccessibilityAction(action,args);
    }
    @Override protected void onDetachedFromWindow(){removeCallbacks(expand);removeCallbacks(collapse);super.onDetachedFromWindow();}
}
