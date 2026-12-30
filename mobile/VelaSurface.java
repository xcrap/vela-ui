package ui.vela;

import android.content.Context;
import android.graphics.*;
import android.graphics.drawable.GradientDrawable;
import android.text.*;
import android.view.*;
import android.view.inputmethod.BaseInputConnection;
import android.widget.*;
import org.json.*;
import java.util.HashMap;
import java.util.HashSet;

/** Render ui pipe frames on the UI thread. The embedder supplies transport. */
public final class VelaSurface extends FrameLayout {
    public interface Events { void event(int action, String key, String value, int width, int height); }
    private final Events events;
    private final float scale;
    private boolean painting;
    private final HashMap<String, View> views = new HashMap<>();
    private final HashMap<String, String> roles = new HashMap<>();
    private final HashMap<String, Runnable> timers = new HashMap<>();

    public VelaSurface(Context context, Events events) {
        super(context);
        this.events = events;
        this.scale = getResources().getDisplayMetrics().density;
    }

    private int px(int n) { return Math.round(n * scale); }
    private void send(int action, String key, String value) {
        if (!painting) events.event(action, key, value, Math.round(getWidth()/scale), Math.round(getHeight()/scale));
    }
    @Override protected void onSizeChanged(int w, int h, int oldW, int oldH) {
        if (w > 0 && h > 0) post(() -> send(4, "", ""));
    }
    private static int color(String raw, int fallback) {
        if (!raw.matches("[0-9a-fA-F]{6}([0-9a-fA-F]{2})?")) return fallback;
        return Color.parseColor("#" + raw.substring(6) + raw.substring(0,6));
    }

    private static class Art extends View {
        String picture = "";
        Art(Context context) { super(context); }
        @Override protected void onDraw(Canvas canvas) {
            Paint brush = new Paint(Paint.ANTI_ALIAS_FLAG);
            canvas.scale(getWidth()/1000f,getHeight()/1000f);
            for (String line : picture.split("\n")) {
                String[] fields = line.split(" ");
                if (fields.length < 6) continue;
                float[] a = new float[fields.length-2];
                try {
                    for (int i=0; i<a.length; i++) a[i]=Float.parseFloat(fields[i+2]);
                } catch (NumberFormatException e) { continue; }
                brush.setColor(color(fields[1],0));
                brush.setStyle(Paint.Style.FILL);
                RectF rect = new RectF(a[0],a[1],a[0]+a[2],a[1]+a[3]);
                if (fields[0].equals("E")) canvas.drawOval(rect,brush);
                else if (fields[0].equals("R")) canvas.drawRect(rect,brush);
                else {
                    Path path = new Path();
                    path.moveTo(a[0],a[1]);
                    for (int i=2;i<a.length-1;i+=2) path.lineTo(a[i],a[i+1]);
                    if (fields[0].equals("L")) {
                        brush.setStyle(Paint.Style.STROKE);
                        brush.setStrokeWidth(1500f/getWidth());
                    }
                    canvas.drawPath(path,brush);
                }
            }
        }
    }

    private View create(String kind, String key) {
        Context c = getContext();
        switch (kind) {
            case "field": case "search": case "password": case "editor":
                EditText text = new EditText(c);
                text.setSingleLine(!kind.equals("editor"));
                if (kind.equals("password")) text.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
                text.addTextChangedListener(new TextWatcher() {
                    public void afterTextChanged(Editable s) {
                        if (BaseInputConnection.getComposingSpanStart(s)<0) send(1,key,s.toString());
                    }
                    public void beforeTextChanged(CharSequence s,int start,int count,int after) {}
                    public void onTextChanged(CharSequence s,int start,int before,int count) {}
                });
                text.setOnEditorActionListener((v,id,e) -> { send(2,key,v.getText().toString()); return true; });
                return text;
            case "checkbox": case "toggle": case "radio":
                CompoundButton box = kind.equals("toggle") ? new Switch(c) :
                                     kind.equals("radio") ? new RadioButton(c) : new CheckBox(c);
                box.setOnClickListener(v -> send(1,key,box.isChecked() ? "1" : "0"));
                return box;
            case "choice": case "select": case "segments": case "menu":
            case "button": case "primary": case "action":
                Button button = new Button(c);
                button.setAllCaps(false);
                button.setOnClickListener(v -> send(0,key,""));
                return button;
            case "caption": case "label": case "type": case "title": case "icon": return new TextView(c);
            case "canvas": return new Art(c);
            case "scroll":
                ScrollView scroll = new ScrollView(c);
                scroll.addView(new FrameLayout(c));
                return scroll;
            case "slider":
                SeekBar slider = new SeekBar(c);
                slider.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
                    public void onProgressChanged(SeekBar s, int progress, boolean user) {
                        if (user) send(1,key,Integer.toString(progress));
                    }
                    public void onStartTrackingTouch(SeekBar s) {}
                    public void onStopTrackingTouch(SeekBar s) {}
                });
                return slider;
            case "progress": case "meter": return new ProgressBar(c,null,android.R.attr.progressBarStyleHorizontal);
            case "spinner": return new ProgressBar(c);
            default: return new FrameLayout(c);
        }
    }

    private void choices(Button button, String key, String title, String value, boolean menu) {
        String[] items = (menu ? value : title).split("\n",-1);
        button.setText(menu ? title : items[Integer.parseInt(value)]);
        button.setOnClickListener(v -> {
            PopupMenu popup = new PopupMenu(getContext(),button);
            for (int i=0;i<items.length;i++) popup.getMenu().add(0,i,i,items[i]);
            popup.setOnMenuItemClickListener(item -> {
                send(menu ? 8 : 1,key,Integer.toString(item.getItemId()));
                return true;
            });
            popup.show();
        });
    }

    public void present(JSONObject frame) throws JSONException {
        painting = true;
        try {
            JSONArray nodes = frame.getJSONArray("nodes");
            HashSet<String> live = new HashSet<>();
            int foreground = frame.optInt("theme") == 2 ? Color.WHITE : Color.BLACK;
            for (int i=0;i<nodes.length();i++) {
                JSONObject n = nodes.getJSONObject(i), style = n.getJSONObject("style");
                String key = n.getString("key"), kind = n.getString("kind");
                String title = n.getString("title"), value = n.getString("value");
                live.add(key);
                ViewGroup parent = n.getString("parent").isEmpty() ? this : (ViewGroup)views.get(n.getString("parent"));
                if (parent instanceof ScrollView) parent = (ViewGroup)parent.getChildAt(0);
                View view = views.get(key);
                if (!kind.equals(roles.get(key))) {
                    if (view!=null) ((ViewGroup)view.getParent()).removeView(view);
                    view = create(kind,key);
                    roles.put(key,kind);
                    views.put(key,view);
                }
                if (view.getParent()!=parent) {
                    if (view.getParent()!=null) ((ViewGroup)view.getParent()).removeView(view);
                    parent.addView(view);
                }
                view.bringToFront();
                LayoutParams params = new LayoutParams(px(n.getInt("w")),px(n.getInt("h")));
                params.leftMargin=px(n.getInt("x"));
                params.topMargin=px(n.getInt("y"));
                view.setLayoutParams(params);
                view.setEnabled(n.getString("disabled").isEmpty());
                view.setContentDescription(style.optString("label",title));
                if (style.has("click")) view.setOnClickListener(v -> send(0,key,""));
                if (style.has("modal")) view.setOnClickListener(v -> send(7,key,"backdrop"));
                if (key.endsWith(".panel")) view.setClickable(true);
                if (!(view instanceof CompoundButton || view instanceof ProgressBar)) {
                    GradientDrawable bg = new GradientDrawable();
                    bg.setColor(color(n.optString("fill"),0));
                    bg.setCornerRadius(px(style.optInt("radius",0)));
                    if (style.has("border") || view instanceof EditText)
                        bg.setStroke(px(1),color(style.optString("border"),0xffb5c3cc));
                    view.setBackground(bg);
                }
                if (view instanceof ScrollView) {
                    ((ScrollView)view).getChildAt(0).setLayoutParams(new LayoutParams(params.width,px(n.getInt("extent"))));
                } else if (view instanceof Art) {
                    ((Art)view).picture=value;
                    view.invalidate();
                } else if (view instanceof ProgressBar) {
                    ((ProgressBar)view).setProgress(n.optInt("value",0));
                } else if (view instanceof TextView) {
                    TextView text = (TextView)view;
                    text.setTextColor(color(n.optString("tint"),foreground));
                    text.setTextSize(style.optInt("points",14));
                    text.setTypeface(Typeface.DEFAULT,"bold".equals(style.optString("face"))?Typeface.BOLD:Typeface.NORMAL);
                    boolean centered = "center".equals(style.optString("text")) ||
                        (text instanceof Button && !"left".equals(style.optString("text")));
                    text.setGravity(Gravity.CENTER_VERTICAL | (centered ? Gravity.CENTER_HORIZONTAL : Gravity.START));
                    text.setPadding(text instanceof EditText ? px(8) : 0,0,0,0);
                    if (text instanceof EditText) {
                        EditText input = (EditText)text;
                        input.setHint(title);
                        if (!kind.equals("password") && !input.getText().toString().equals(value) &&
                            BaseInputConnection.getComposingSpanStart(input.getText())<0) input.setText(value);
                    } else {
                        text.setSingleLine(true);
                        text.setEllipsize(TextUtils.TruncateAt.END);
                        text.setText(title);
                        if (text instanceof CompoundButton) ((CompoundButton)text).setChecked(value.equals("1"));
                        if (kind.equals("menu") || kind.equals("choice") || kind.equals("select") || kind.equals("segments"))
                            choices((Button)view,key,title,value,kind.equals("menu"));
                    }
                }
            }
            for (String key : new HashSet<>(views.keySet())) if (!live.contains(key)) {
                View old=views.remove(key);
                ((ViewGroup)old.getParent()).removeView(old);
                roles.remove(key);
            }
            JSONArray effects = frame.getJSONArray("effects");
            for (int i=0;i<effects.length();i++) {
                JSONArray effect=effects.getJSONArray(i);
                String op=effect.getString(0), key=effect.getString(1);
                if (op.equals("focus") && views.containsKey(key)) views.get(key).requestFocus();
                if (op.equals("scroll") && views.get(key) instanceof ScrollView)
                    views.get(key).scrollTo(0,px(effect.optInt(2)));
                if (op.equals("axFocus") && views.containsKey(key))
                    views.get(key).sendAccessibilityEvent(android.view.accessibility.AccessibilityEvent.TYPE_VIEW_FOCUSED);
                if (op.equals("announce")) announceForAccessibility(effect.getString(2));
                if (op.equals("cancel") || op.equals("after")) {
                    if (timers.containsKey(key)) removeCallbacks(timers.remove(key));
                    if (op.equals("after")) {
                        Runnable timer=() -> send(3,key,"");
                        timers.put(key,timer);
                        postDelayed(timer,effect.getLong(2));
                    }
                }
            }
        } finally { painting=false; }
    }
}
