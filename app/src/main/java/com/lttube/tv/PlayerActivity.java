package com.lttube.tv;

import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.content.Intent;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.text.TextUtils;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.fragment.app.FragmentActivity;
import androidx.media3.common.C;
import androidx.media3.common.Format;
import androidx.media3.common.MediaItem;
import androidx.media3.common.MimeTypes;
import androidx.media3.common.PlaybackException;
import androidx.media3.common.PlaybackParameters;
import androidx.media3.common.Player;
import androidx.media3.common.TrackSelectionParameters;
import androidx.media3.common.Tracks;
import androidx.media3.datasource.okhttp.OkHttpDataSource;
import androidx.media3.exoplayer.ExoPlayer;
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory;
import androidx.media3.exoplayer.source.MediaSource;
import androidx.media3.exoplayer.source.MergingMediaSource;
import androidx.media3.exoplayer.source.ProgressiveMediaSource;
import androidx.media3.exoplayer.trackselection.DefaultTrackSelector;
import androidx.media3.ui.AspectRatioFrameLayout;
import androidx.media3.ui.PlayerView;

import com.bumptech.glide.Glide;
import com.bumptech.glide.request.RequestOptions;
import com.bumptech.glide.request.target.CustomTarget;
import com.bumptech.glide.request.transition.Transition;

import org.json.JSONArray;
import org.json.JSONObject;
import org.schabi.newpipe.extractor.InfoItem;
import org.schabi.newpipe.extractor.ListExtractor;
import org.schabi.newpipe.extractor.MediaFormat;
import org.schabi.newpipe.extractor.Page;
import org.schabi.newpipe.extractor.comments.CommentsInfo;
import org.schabi.newpipe.extractor.comments.CommentsInfoItem;
import org.schabi.newpipe.extractor.localization.Localization;
import org.schabi.newpipe.extractor.services.youtube.YoutubeParsingHelper;
import org.schabi.newpipe.extractor.stream.AudioStream;
import org.schabi.newpipe.extractor.stream.AudioTrackType;
import org.schabi.newpipe.extractor.stream.DeliveryMethod;
import org.schabi.newpipe.extractor.stream.Frameset;
import org.schabi.newpipe.extractor.stream.StreamInfo;
import org.schabi.newpipe.extractor.stream.StreamSegment;
import org.schabi.newpipe.extractor.stream.SubtitlesStream;
import org.schabi.newpipe.extractor.stream.VideoStream;

import java.net.URLEncoder;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

import okhttp3.Request;
import okhttp3.Response;

/** The YouTube TV-style player. */
public class PlayerActivity extends FragmentActivity {
    public static final String ITEM = "item";

    private ExoPlayer player;
    private DefaultTrackSelector selector;
    private PlayerView video;
    private OkHttpDataSource.Factory http;
    private final Handler h = new Handler(Looper.getMainLooper());

    private FrameLayout root;
    private LinearLayout overlay, topInfo, controls, upNextRow, upNextCards;
    private HorizontalScrollView upNextScroll;
    /** Below Up next (scroll down): More from this channel, Related videos. */
    private ScrollView moreScroll;
    private LinearLayout bottom;
    private LinearLayout moreBox;
    private TextView titleView, channelView, metaView, timeView, chapterView, durView, upNextHint;
    private static final int PEEK = 64;
    private ImageView blurBg, ctrlAvatar, shortsAvatar, shortsLike;
    private View blurDim;
    private FrameLayout videoBox;
    private LinearLayout shortsSide;
    private TextView shortsTitle, shortsChannel, shortsSub, shortsHint;
    private boolean shortsMode;
    private View panelFrom;
    /** The Short's own picture, shown the moment it opens (until the video's first frame). */
    private ImageView poster;
    /** Video details fetched ahead of time for the next Short, so it starts right away. */
    private final java.util.Map<String, StreamInfo> prefetched = new java.util.HashMap<>();
    private LinearLayout timeRow;
    private final List<Item> upNextList = new ArrayList<>();
    private int sideMargin;
    private ImageView avatarView;
    private TimeBar bar;
    private ImageView btnPlay, btnLike, btnDislike, btnCC;
    private TextView btnSub;
    private FrameLayout previewBox;
    private ImageView previewImg;
    private TextView previewTime;
    private TextView status, skipNote, upNextPill;
    private ProgressBar spinner;
    private FrameLayout panel;
    private LinearLayout panelList;
    private ScrollView panelScroll;

    private Item item;
    private StreamInfo info;
    private boolean triedFallback, portraitChecked;
    private int loadSeq;
    private String originalLang;
    private String likeStatus = "INDIFFERENT";
    private final List<long[]> skips = new ArrayList<>();
    private final List<Boolean> skipped = new ArrayList<>();
    private final List<Item> prevShorts = new ArrayList<>();
    private Item nextItem;
    private int countdown;
    private long lastSave;
    private Frameset frames;
    private final Map<Integer, Bitmap> pages = new HashMap<>();
    private final Map<Integer, Boolean> pageLoading = new HashMap<>();
    private Page commentsNext;
    private String commentsUrl;
    private boolean commentsLoading;
    private float d;

    // ================================================================== setup
    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        d = getResources().getDisplayMetrics().density;
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        buildUi();

        String ua = YoutubeParsingHelper.getVisionOsUserAgent(new Localization("en", "US"));
        http = new OkHttpDataSource.Factory(NpDownloader.get().client).setUserAgent(ua);
        createPlayer();

        item = Item.fromJson(parse(getIntent().getStringExtra(ITEM)));
        load(item);
        tick();
    }

    private void buildUi() {
        int screenW = getResources().getDisplayMetrics().widthPixels;
        sideMargin = Math.max(dp(48), Math.round(screenW * 0.055f));
        root = new FrameLayout(this);
        root.setBackgroundColor(Color.BLACK);
        root.setFocusable(true);

        // blurred background for Shorts
        blurBg = new ImageView(this);
        blurBg.setScaleType(ImageView.ScaleType.CENTER_CROP);
        blurBg.setVisibility(View.GONE);
        root.addView(blurBg, match());
        blurDim = new View(this);
        blurDim.setBackgroundColor(0x5C101418); // lighter, like YouTube's Shorts backdrop
        blurDim.setVisibility(View.GONE);
        root.addView(blurDim, match());

        videoBox = new FrameLayout(this);
        video = new PlayerView(this);
        video.setUseController(false);
        video.setResizeMode(AspectRatioFrameLayout.RESIZE_MODE_FIT);
        video.setKeepScreenOn(true);
        video.setFocusable(false);
        video.setShutterBackgroundColor(Color.BLACK);
        videoBox.addView(video, match());
        poster = new ImageView(this);
        poster.setScaleType(ImageView.ScaleType.CENTER_CROP);
        poster.setVisibility(View.GONE);
        videoBox.addView(poster, match());
        root.addView(videoBox, match());

        spinner = new ProgressBar(this);
        root.addView(spinner, new FrameLayout.LayoutParams(dp(56), dp(56), Gravity.CENTER));

        status = text(20, Color.WHITE, false);
        status.setGravity(Gravity.CENTER);
        status.setPadding(dp(80), 0, dp(80), 0);
        status.setVisibility(View.GONE);
        root.addView(status, new FrameLayout.LayoutParams(-1, -2, Gravity.CENTER));

        // ---- regular player overlay
        overlay = new LinearLayout(this);
        overlay.setOrientation(LinearLayout.VERTICAL);
        root.addView(overlay, match());

        topInfo = new LinearLayout(this);
        topInfo.setOrientation(LinearLayout.VERTICAL);
        topInfo.setPadding(sideMargin, dp(30), sideMargin, dp(56));
        topInfo.setBackground(new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM, new int[]{0xCC000000, 0x00000000}));
        titleView = text(24, Color.WHITE, true);
        titleView.setMaxLines(2);
        titleView.setEllipsize(TextUtils.TruncateAt.END);
        channelView = text(16, 0xFFE6E6E6, false);
        channelView.setPadding(0, dp(4), 0, 0);
        topInfo.addView(titleView);
        topInfo.addView(channelView);
        overlay.addView(topInfo, new LinearLayout.LayoutParams(-1, -2));
        avatarView = new ImageView(this);
        metaView = text(15, 0xFFBDBDBD, false);

        overlay.addView(new View(this), new LinearLayout.LayoutParams(-1, 0, 1f));

        bottom = new LinearLayout(this);
        bottom.setOrientation(LinearLayout.VERTICAL);
        bottom.setPadding(sideMargin, dp(64), sideMargin, 0);
        bottom.setBackground(new GradientDrawable(GradientDrawable.Orientation.BOTTOM_TOP, new int[]{0xF0000000, 0xA6000000, 0x00000000}));
        overlay.addView(bottom, new LinearLayout.LayoutParams(-1, -2));

        timeRow = new LinearLayout(this);
        timeRow.setGravity(Gravity.CENTER_VERTICAL);
        timeView = text(15, Color.WHITE, true);
        chapterView = text(15, Color.WHITE, true);
        chapterView.setSingleLine(true);
        chapterView.setEllipsize(TextUtils.TruncateAt.END);
        durView = text(15, Color.WHITE, true);
        timeRow.addView(timeView);
        timeRow.addView(chapterView, new LinearLayout.LayoutParams(0, -2, 1f));
        timeRow.addView(durView);
        bottom.addView(timeRow);

        bar = new TimeBar(this);
        bar.setId(View.generateViewId());
        bottom.addView(bar, new LinearLayout.LayoutParams(-1, dp(26)));

        // control row: [avatar] [Description] [Subscribe]   [prev] (play) [next]   [like dislike comments save] [CC settings]
        controls = new LinearLayout(this);
        controls.setOrientation(LinearLayout.HORIZONTAL);
        controls.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams crl = new LinearLayout.LayoutParams(-1, dp(62));
        crl.topMargin = dp(4);
        bottom.addView(controls, crl);

        LinearLayout leftGroup = group(false);
        ctrlAvatar = cbtn(leftGroup, 0, "Go to channel", 40, v -> { if (!item.channelUrl.isEmpty()) Nav.channel(this, item.channelUrl, item.channel); });
        ctrlAvatar.setPadding(dp(2), dp(2), dp(2), dp(2));
        pillBtn(leftGroup, "Description", v -> openDescription());
        btnSub = pillBtn(leftGroup, "Subscribe", v -> toggleSub());
        controls.addView(leftGroup);
        controls.addView(new View(this), new LinearLayout.LayoutParams(0, 1, 1f));

        LinearLayout mid = group(false);
        cbtn(mid, R.drawable.ic_prev, "Restart", 40, v -> { player.seekTo(0); player.play(); });
        btnPlay = cbtn(mid, R.drawable.ic_pause, "Pause", 54, v -> togglePlay());
        btnPlay.setBackground(circle(Color.WHITE));
        btnPlay.setColorFilter(0xFF0F0F0F);
        cbtn(mid, R.drawable.ic_next, "Next video", 40, v -> { Item n = findNext(); if (n != null) playNext(n); });
        controls.addView(mid);
        controls.addView(new View(this), new LinearLayout.LayoutParams(0, 1, 1f));

        LinearLayout acts = group(true);
        btnLike = cbtn(acts, R.drawable.ic_like_o, "Like", 38, v -> rate(true));
        btnDislike = cbtn(acts, R.drawable.ic_dislike_o, "Dislike", 38, v -> rate(false));
        cbtn(acts, R.drawable.ic_comment, "Comments", 38, v -> openComments());
        cbtn(acts, R.drawable.ic_save, "Save to Watch later", 38, v -> saveWatchLater());
        controls.addView(acts);
        LinearLayout.LayoutParams gl = new LinearLayout.LayoutParams(dp(10), 1);
        controls.addView(new View(this), gl);
        LinearLayout tail = group(true);
        btnCC = cbtn(tail, R.drawable.ic_cc, "Subtitles", 38, v -> toggleCaptions());
        cbtn(tail, R.drawable.ic_settings, "Settings", 38, v -> settingsMenu());
        controls.addView(tail);

        // up next: peeks at the bottom; press down to bring it up
        upNextRow = new LinearLayout(this);
        upNextRow.setOrientation(LinearLayout.VERTICAL);
        upNextHint = text(18, Color.WHITE, true);
        upNextHint.setText("Up next");
        upNextHint.setPadding(0, dp(10), 0, dp(8));
        // One scrolling sheet: Up next, then More from this channel and Related videos under it.
        // It peeks at the bottom; Down opens it over the lower part of the screen and moves through the rows.
        LinearLayout sheet = new LinearLayout(this);
        sheet.setOrientation(LinearLayout.VERTICAL);
        sheet.setClipChildren(false);
        sheet.addView(upNextHint);
        upNextScroll = new HorizontalScrollView(this);
        upNextScroll.setHorizontalScrollBarEnabled(false);
        upNextScroll.setClipToPadding(false);
        upNextScroll.setClipChildren(false);
        upNextCards = new LinearLayout(this);
        upNextCards.setOrientation(LinearLayout.HORIZONTAL);
        upNextCards.setClipChildren(false);
        upNextScroll.addView(upNextCards);
        sheet.addView(upNextScroll);
        moreBox = new LinearLayout(this);
        moreBox.setOrientation(LinearLayout.VERTICAL);
        moreBox.setClipChildren(false);
        sheet.addView(moreBox);
        moreScroll = new ScrollView(this);
        moreScroll.setVerticalScrollBarEnabled(false);
        moreScroll.setClipToPadding(false);
        moreScroll.setFocusable(false);
        moreScroll.setPadding(0, 0, 0, dp(40));
        moreScroll.addView(sheet);
        upNextRow.addView(moreScroll, new LinearLayout.LayoutParams(-1, -1));
        upNextRow.setClipChildren(false);
        bottom.addView(upNextRow, new LinearLayout.LayoutParams(-1, dp(PEEK)));

        // scrub preview
        previewBox = new FrameLayout(this);
        previewBox.setVisibility(View.GONE);
        GradientDrawable pb = new GradientDrawable();
        pb.setColor(0xFF000000);
        pb.setStroke(dp(2), Color.WHITE);
        pb.setCornerRadius(dp(8));
        previewBox.setBackground(pb);
        previewBox.setPadding(dp(2), dp(2), dp(2), dp(2));
        previewImg = new ImageView(this);
        previewImg.setScaleType(ImageView.ScaleType.CENTER_CROP);
        previewBox.addView(previewImg, new FrameLayout.LayoutParams(dp(208), dp(117)));
        previewTime = text(15, Color.WHITE, true);
        previewTime.setBackgroundColor(0xB3000000);
        previewTime.setGravity(Gravity.CENTER);
        previewBox.addView(previewTime, new FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM));
        root.addView(previewBox, new FrameLayout.LayoutParams(dp(212), dp(121)));

        // ---- Shorts side panel
        shortsSide = new LinearLayout(this);
        shortsSide.setOrientation(LinearLayout.VERTICAL);
        shortsSide.setGravity(Gravity.CENTER_VERTICAL);
        shortsSide.setVisibility(View.GONE);
        shortsTitle = text(22, Color.WHITE, true);
        shortsTitle.setMaxLines(3);
        shortsTitle.setEllipsize(TextUtils.TruncateAt.END);
        shortsSide.addView(shortsTitle);
        LinearLayout chRow = new LinearLayout(this);
        chRow.setGravity(Gravity.CENTER_VERTICAL);
        chRow.setPadding(0, dp(18), 0, dp(10));
        shortsAvatar = new ImageView(this);
        chRow.addView(shortsAvatar, new LinearLayout.LayoutParams(dp(32), dp(32)));
        shortsChannel = text(17, Color.WHITE, true);
        shortsChannel.setPadding(dp(12), 0, 0, 0);
        chRow.addView(shortsChannel);
        shortsSide.addView(chRow);
        shortsSub = pillBtn(shortsSide, "+  Subscribe", v -> toggleSub());
        LinearLayout sActs = new LinearLayout(this);
        sActs.setPadding(0, dp(14), 0, 0);
        shortsLike = cbtn(sActs, R.drawable.ic_like_o, "Like", 44, v -> rate(true));
        cbtn(sActs, R.drawable.ic_dislike_o, "Dislike", 44, v -> rate(false));
        cbtn(sActs, R.drawable.ic_comment, "Comments", 44, v -> openComments());
        cbtn(sActs, R.drawable.ic_more, "More", 44, v -> settingsMenu());
        shortsSide.addView(sActs);
        root.addView(shortsSide, new FrameLayout.LayoutParams(dp(380), -2, Gravity.BOTTOM | Gravity.START));

        shortsHint = text(16, Color.WHITE, true);
        shortsHint.setText("⌄   Press down for next video");
        shortsHint.setBackground(Ui.glass(this, 14, 0x40FFFFFF, 0x1FFFFFFF, 0x4DFFFFFF));
        shortsHint.setPadding(dp(18), dp(10), dp(18), dp(10));
        shortsHint.setVisibility(View.GONE);
        FrameLayout.LayoutParams hl = new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.END);
        hl.setMargins(0, dp(32), dp(40), 0);
        root.addView(shortsHint, hl);

        // ---- side panel (comments / description)
        panel = new FrameLayout(this);
        panel.setVisibility(View.GONE);
        // Solid (with a soft edge toward the video): it used to be see-through, so the player's controls and the
        // Up next videos showed through under the comments.
        panel.setBackground(new GradientDrawable(GradientDrawable.Orientation.LEFT_RIGHT, new int[]{0xF2202228, 0xFA1A1B20, 0xFF16171B}));
        panel.setClickable(true);
        panelScroll = new ScrollView(this);
        panelScroll.setFillViewport(true);
        panelList = new LinearLayout(this);
        panelList.setOrientation(LinearLayout.VERTICAL);
        panelList.setPadding(dp(28), dp(28), dp(28), dp(28));
        panelScroll.addView(panelList);
        panel.addView(panelScroll, match());
        root.addView(panel, new FrameLayout.LayoutParams(dp(460), -1, Gravity.END));

        skipNote = pill();
        root.addView(skipNote, corner());
        upNextPill = pill();
        upNextPill.setMaxWidth(dp(520));
        root.addView(upNextPill, corner());

        setContentView(root);

        bar.setOnKeyListener((v, code, ev) -> {
            if (ev.getAction() != KeyEvent.ACTION_DOWN) return false;
            if (code == KeyEvent.KEYCODE_DPAD_LEFT || code == KeyEvent.KEYCODE_DPAD_RIGHT) {
                scrubStep(code == KeyEvent.KEYCODE_DPAD_RIGHT ? 1 : -1, ev.getRepeatCount());
                return true;
            }
            if (code == KeyEvent.KEYCODE_DPAD_CENTER || code == KeyEvent.KEYCODE_ENTER) {
                if (bar.scrub >= 0) commitScrub(); else togglePlay();
                return true;
            }
            if (code == KeyEvent.KEYCODE_DPAD_DOWN) { btnPlay.requestFocus(); return true; }
            if (code == KeyEvent.KEYCODE_DPAD_UP) return true;
            return false;
        });
        wireControlKeys(controls);
        controls.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> fitControls());
    }

    /** Never let the control row run off the screen: scale it down if it's too wide. */
    private void fitControls() {
        int avail = controls.getWidth();
        if (avail <= 0) return;
        int need = 0;
        for (int i = 0; i < controls.getChildCount(); i++) {
            View c = controls.getChildAt(i);
            ViewGroup.LayoutParams lp = c.getLayoutParams();
            if (lp instanceof LinearLayout.LayoutParams && ((LinearLayout.LayoutParams) lp).weight > 0) continue;
            c.measure(View.MeasureSpec.UNSPECIFIED, View.MeasureSpec.UNSPECIFIED);
            need += c.getMeasuredWidth();
            if (lp instanceof ViewGroup.MarginLayoutParams) need += ((ViewGroup.MarginLayoutParams) lp).leftMargin + ((ViewGroup.MarginLayoutParams) lp).rightMargin;
        }
        float scale = need > avail ? avail / (float) need : 1f;
        if (Math.abs(controls.getScaleX() - scale) > 0.01f) {
            controls.setPivotX(0);
            controls.setPivotY(controls.getHeight() / 2f);
            controls.setScaleX(scale);
            controls.setScaleY(scale);
        }
    }

    private void wireControlKeys(ViewGroup g) {
        for (int i = 0; i < g.getChildCount(); i++) {
            View c = g.getChildAt(i);
            if (c instanceof LinearLayout && !c.isFocusable()) { wireControlKeys((ViewGroup) c); continue; }
            if (!c.isFocusable()) continue;
            c.setOnKeyListener((v, code, ev) -> {
                if (ev.getAction() != KeyEvent.ACTION_DOWN) return false;
                if (code == KeyEvent.KEYCODE_DPAD_UP) { bar.requestFocus(); return true; }
                if (code == KeyEvent.KEYCODE_DPAD_DOWN) { showUpNextRow(); return true; }
                return false;
            });
        }
    }

    private LinearLayout group(boolean pillBg) {
        LinearLayout g = new LinearLayout(this);
        g.setOrientation(LinearLayout.HORIZONTAL);
        g.setGravity(Gravity.CENTER_VERTICAL);
        if (pillBg) {
            g.setBackground(Ui.glass(this, 30, 0x29FFFFFF, 0x10FFFFFF, 0x40FFFFFF));
            g.setPadding(dp(4), dp(3), dp(4), dp(3));
        }
        return g;
    }

    /** A round icon button like YouTube TV's. icon 0 = channel picture. */
    private ImageView cbtn(LinearLayout parent, int icon, String label, int size, View.OnClickListener click) {
        final ImageView b = new ImageView(this);
        b.setId(View.generateViewId());
        if (icon != 0) b.setImageResource(icon);
        b.setContentDescription(label);
        int pad = Math.round(size * 0.24f);
        b.setPadding(dp(pad), dp(pad), dp(pad), dp(pad));
        b.setFocusable(true);
        final boolean isAvatar = icon == 0;
        if (!isAvatar) b.setColorFilter(Color.WHITE);
        b.setBackground(isAvatar ? null : glassCircle());
        b.setOnFocusChangeListener((v, has) -> {
            if (b == btnPlay) {
                b.setBackground(has ? circleStroke(0xFFCFD1D6, dp(3), 0x99FFFFFF) : circle(0xFFCFD1D6));
                return;
            }
            if (isAvatar) { b.setBackground(has ? circleStroke(Color.TRANSPARENT, dp(3), Color.WHITE) : null); return; }
            b.setBackground(has ? circle(0xFFCFD1D6) : glassCircle());
            b.setColorFilter(has ? 0xFF0F0F0F : Color.WHITE);
        });
        b.setOnClickListener(click);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(dp(size), dp(size));
        lp.setMargins(dp(3), 0, dp(3), 0);
        parent.addView(b, lp);
        return b;
    }

    private TextView pillBtn(LinearLayout parent, String label, View.OnClickListener click) {
        final TextView t = text(14, Color.WHITE, true);
        t.setShadowLayer(0, 0, 0, 0);
        t.setSingleLine(true);
        t.setText(label);
        t.setFocusable(true);
        t.setGravity(Gravity.CENTER);
        t.setPadding(dp(18), dp(8), dp(18), dp(8));
        t.setBackground(rounded2(0x40FFFFFF, 24));
        t.setOnFocusChangeListener((v, has) -> {
            if (t == btnSub || t == shortsSub) { styleSub(); return; }
            t.setBackground(rounded2(has ? Color.WHITE : 0x40FFFFFF, 24));
            t.setTextColor(has ? 0xFF0F0F0F : Color.WHITE);
        });
        t.setOnClickListener(click);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, -2);
        lp.setMargins(dp(6), 0, dp(6), 0);
        if (parent.getOrientation() == LinearLayout.VERTICAL) lp.gravity = Gravity.START;
        parent.addView(t, lp);
        return t;
    }

    /** Switches between the normal player and the vertical Shorts player. */
    private void applyMode(boolean shorts) {
        shortsMode = shorts;
        FrameLayout.LayoutParams vl = (FrameLayout.LayoutParams) videoBox.getLayoutParams();
        int H = root.getHeight() > 0 ? root.getHeight() : getResources().getDisplayMetrics().heightPixels;
        int W = root.getWidth() > 0 ? root.getWidth() : getResources().getDisplayMetrics().widthPixels;
        if (shorts) {
            // Like YouTube on TV: the Short a little left of centre with its details beside it.
            int vh = Math.round(H * 0.88f);
            int vw = vh * 9 / 16;
            vl.width = vw;
            vl.height = vh;
            vl.gravity = Gravity.CENTER_VERTICAL | Gravity.START;
            vl.leftMargin = Math.round(W * 0.38f) - vw / 2;
            videoBox.setFocusable(true);
            videoBox.setClipToOutline(true);
            videoBox.setOutlineProvider(new android.view.ViewOutlineProvider() {
                @Override public void getOutline(View v, android.graphics.Outline o) { o.setRoundRect(0, 0, v.getWidth(), v.getHeight(), dp(16)); }
            });
            GradientDrawable ring = new GradientDrawable();
            ring.setColor(Color.TRANSPARENT);
            ring.setCornerRadius(dp(16));
            ring.setStroke(dp(3), Color.WHITE);
            videoBox.setForeground(ring);
            video.setResizeMode(AspectRatioFrameLayout.RESIZE_MODE_ZOOM);
            FrameLayout.LayoutParams sl = (FrameLayout.LayoutParams) shortsSide.getLayoutParams();
            sl.leftMargin = vl.leftMargin + vw + dp(44);
            sl.bottomMargin = 0;
            sl.gravity = Gravity.CENTER_VERTICAL | Gravity.START;
            sl.width = Math.min(dp(440), W - sl.leftMargin - dp(40));
            shortsSide.setLayoutParams(sl);
        } else {
            vl.width = -1;
            vl.height = -1;
            vl.leftMargin = 0;
            vl.gravity = Gravity.NO_GRAVITY;
            videoBox.setFocusable(false);
            videoBox.setClipToOutline(false);
            videoBox.setForeground(null);
            video.setResizeMode(AspectRatioFrameLayout.RESIZE_MODE_FIT);
        }
        videoBox.setLayoutParams(vl);
        blurBg.setVisibility(shorts ? View.VISIBLE : View.GONE);
        blurDim.setVisibility(shorts ? View.VISIBLE : View.GONE);
        shortsSide.setVisibility(shorts ? View.VISIBLE : View.GONE);
        shortsHint.setVisibility(shorts ? View.VISIBLE : View.GONE);
        root.setBackgroundColor(shorts ? 0xFF1A1E26 : Color.BLACK);
        if (shorts) {
            overlay.setVisibility(View.GONE);
            Glide.with(this).load("https://i.ytimg.com/vi/" + item.videoId() + "/default.jpg").override(24, 32).centerCrop().into(blurBg);
            videoBox.requestFocus();
        }
    }

    private void createPlayer() {
        selector = new DefaultTrackSelector(this);
        player = new ExoPlayer.Builder(this)
                .setMediaSourceFactory(new DefaultMediaSourceFactory(http))
                .setTrackSelector(selector)
                .setSeekBackIncrementMs(10_000)
                .setSeekForwardIncrementMs(10_000)
                .build();
        video.setPlayer(player);
        player.setPlaybackParameters(new PlaybackParameters(Store.speed()));
        player.addListener(new Player.Listener() {
            @Override
            public void onRenderedFirstFrame() { poster.setVisibility(View.GONE); }

            @Override
            public void onPlaybackStateChanged(int s) {
                spinner.setVisibility(s == Player.STATE_BUFFERING ? View.VISIBLE : View.GONE);
                if (s == Player.STATE_READY) status.setVisibility(View.GONE);
                if (s == Player.STATE_ENDED) ended();
            }

            @Override
            public void onIsPlayingChanged(boolean playing) {
                btnPlay.setImageResource(playing ? R.drawable.ic_pause : R.drawable.ic_play);
                btnPlay.setTag(playing ? "Pause" : "Play");
                if (playing) pokeOverlay();
            }

            @Override
            public void onPlayerError(@NonNull PlaybackException e) {
                if (!triedFallback && info != null && playProgressive(player.getCurrentPosition())) return;
                showError("Couldn't play this video (" + e.getErrorCodeName() + ").");
            }

            @Override
            public void onTracksChanged(@NonNull Tracks tracks) {
                fixPortraitLimit(tracks);
            }
        });
    }

    // ================================================================== loading a video
    private void load(final Item it) {
        saveProgress();
        item = it;
        info = null;
        frames = null;
        pages.clear();
        pageLoading.clear();
        triedFallback = false;
        portraitChecked = false;
        originalLang = null;
        nextItem = null;
        likeStatus = "INDIFFERENT";
        skips.clear();
        skipped.clear();
        upNextPill.setVisibility(View.GONE);
        status.setVisibility(View.GONE);
        spinner.setVisibility(View.VISIBLE);
        closePanel();
        hideUpNextRow();
        upNextCards.removeAllViews();
        upNextList.clear();
        if (moreBox != null) moreBox.removeAllViews();
        sheetItems.clear();
        sheetSeen.clear();
        sheetEnd = null;
        bar.chapters = new long[0];
        bar.scrub = -1;
        player.stop();
        player.clearMediaItems();
        player.setRepeatMode(Player.REPEAT_MODE_OFF);
        titleView.setText(it.title);
        channelView.setText(it.sub);
        metaView.setText(it.sub);
        avatarView.setImageDrawable(null);
        ctrlAvatar.setImageDrawable(null);
        shortsTitle.setText(it.title);
        shortsChannel.setText(it.channel);
        shortsAvatar.setImageDrawable(null);
        applyMode(it.isShort);
        styleRating();
        styleSub();
        if (!shortsMode) showOverlay(btnPlay);
        final int seq = ++loadSeq;
        if (it.isShort && it.videoId() != null) {
            poster.setVisibility(View.VISIBLE);
            Glide.with(this).load("https://i.ytimg.com/vi/" + it.videoId() + "/oardefault.jpg")
                    .error(Glide.with(this).load(it.thumb)).centerCrop().into(poster);
        } else poster.setVisibility(View.GONE);

        final StreamInfo ready = it.videoId() == null ? null : prefetched.remove(it.videoId());
        Bg.run(() -> ready != null ? ready : StreamInfo.getInfo(Feeds.yt(), it.url), (si, err) -> {
            if (seq != loadSeq || isFinishing()) return;
            if (si == null) { showError(Bg.message(err)); return; }
            info = si;
            fillFromInfo(si);
            start(si);
            loadSponsorBlock(it.videoId(), seq);
            loadUpNext(it.videoId(), seq);
            loadMoreRows(seq);
            if (Account.signedIn()) loadAccountState(it.videoId(), seq);
            if (it.isShort) prefetchNextShort(seq);
        });
    }

    /** Shorts: get the next one's details in the background so Down starts it at once. */
    private void prefetchNextShort(final int seq) {
        h.postDelayed(() -> {
            if (seq != loadSeq || isFinishing()) return;
            final Item n = findNext();
            if (n == null || n.videoId() == null || prefetched.containsKey(n.videoId())) return;
            final String id = n.videoId();
            Bg.run(() -> StreamInfo.getInfo(Feeds.yt(), n.url), (si, err) -> {
                if (si == null) return;
                if (prefetched.size() > 4) prefetched.clear();
                prefetched.put(id, si);
                // and its picture
                Glide.with(this).load("https://i.ytimg.com/vi/" + id + "/oardefault.jpg").preload();
            });
        }, 1500);
    }

    private void fillFromInfo(StreamInfo si) {
        item.title = si.getName();
        if (si.getUploaderName() != null) item.channel = si.getUploaderName();
        if (si.getUploaderUrl() != null) item.channelUrl = si.getUploaderUrl();
        item.duration = si.getDuration();
        String thumb = Item.bestImage(si.getThumbnails(), 360);
        if (!thumb.isEmpty()) item.thumb = thumb;

        titleView.setText(item.title);
        List<String> bits = new ArrayList<>();
        if (si.getViewCount() >= 0) bits.add(Item.count(si.getViewCount()) + " views");
        String when = whenText(si);
        if (!when.isEmpty()) bits.add(when);
        if (si.getLikeCount() >= 0) bits.add(Item.count(si.getLikeCount()) + " likes");
        metaView.setText(TextUtils.join("  •  ", bits));
        List<String> line = new ArrayList<>();
        line.add(item.channel);
        if (si.getViewCount() >= 0) line.add(Item.count(si.getViewCount()) + " views");
        if (!when.isEmpty()) line.add(when);
        channelView.setText(TextUtils.join(" • ", line));
        item.sub = item.channel + " • " + TextUtils.join(" • ", bits);
        String av = Item.bestImage(si.getUploaderAvatars(), 88);
        if (!av.isEmpty()) {
            Glide.with(this).load(av).apply(RequestOptions.circleCropTransform()).into(ctrlAvatar);
            Glide.with(this).load(av).apply(RequestOptions.circleCropTransform()).into(shortsAvatar);
        }
        shortsTitle.setText(item.title);
        String handle = "";
        try { handle = si.getUploaderUrl() != null && si.getUploaderUrl().contains("/@") ? si.getUploaderUrl().substring(si.getUploaderUrl().indexOf("/@") + 1) : ""; } catch (Exception ignored) { }
        shortsChannel.setText(handle.isEmpty() ? item.channel : handle);

        List<StreamSegment> segs = si.getStreamSegments();
        long[] ch = new long[segs == null ? 0 : segs.size()];
        for (int i = 0; i < ch.length; i++) ch[i] = segs.get(i).getStartTimeSeconds() * 1000L;
        bar.chapters = ch;

        frames = null;
        try {
            for (Frameset f : si.getPreviewFrames()) {
                if (frames == null || (f.getFrameWidth() > frames.getFrameWidth() && f.getFrameWidth() <= 320)) frames = f;
            }
        } catch (Exception ignored) { }

        buildUpNext();
        styleSub();
        Store.watched(item, 0, 0);
    }

    private void start(StreamInfo si) {
        for (AudioStream a : si.getAudioStreams()) {
            if (a.getAudioTrackType() == AudioTrackType.ORIGINAL && a.getAudioLocale() != null) {
                originalLang = a.getAudioLocale().getLanguage();
                break;
            }
        }
        applyTrackPrefs(Store.maxHeight());

        long resume = item.isShort ? 0 : Store.resumeAt(item.videoId());
        long startAt = resume > 10_000 ? resume : 0;
        String hls = si.getHlsUrl();
        if (hls != null && !hls.isEmpty()) {
            MediaItem mi = new MediaItem.Builder()
                    .setUri(hls)
                    .setMimeType(MimeTypes.APPLICATION_M3U8)
                    .setSubtitleConfigurations(subtitles(si))
                    .build();
            player.setMediaItem(mi, startAt);
            player.prepare();
            player.play();
        } else if (!playProgressive(startAt)) {
            showError("YouTube didn't give a playable stream for this video.");
        }
    }

    private List<MediaItem.SubtitleConfiguration> subtitles(StreamInfo si) {
        List<MediaItem.SubtitleConfiguration> out = new ArrayList<>();
        String want = Locale.getDefault().getLanguage();
        try {
            for (SubtitlesStream s : si.getSubtitles()) {
                if (!s.isUrl()) continue;
                String lang = s.getLanguageTag();
                boolean useful = !s.isAutoGenerated() || (lang != null && (lang.startsWith(want)
                        || (originalLang != null && lang.startsWith(originalLang))));
                if (!useful || out.size() >= 8) continue;
                String mime = s.getFormat() == MediaFormat.VTT ? MimeTypes.TEXT_VTT
                        : s.getFormat() == MediaFormat.SRT ? MimeTypes.APPLICATION_SUBRIP
                        : MimeTypes.APPLICATION_TTML;
                out.add(new MediaItem.SubtitleConfiguration.Builder(Uri.parse(s.getContent()))
                        .setMimeType(mime)
                        .setLanguage(lang)
                        .setLabel(s.getDisplayLanguageName() + (s.isAutoGenerated() ? " (auto)" : ""))
                        .build());
            }
        } catch (Exception ignored) { }
        return out;
    }

    private boolean playProgressive(long startAt) {
        triedFallback = true;
        if (info == null) return false;
        int max = Store.maxHeight();
        VideoStream best = null;
        for (VideoStream v : info.getVideoOnlyStreams()) {
            if (!v.isUrl() || v.getDeliveryMethod() != DeliveryMethod.PROGRESSIVE_HTTP) continue;
            if (Math.min(v.getHeight(), v.getWidth() > 0 ? v.getWidth() : v.getHeight()) > max) continue;
            boolean avc = v.getCodec() != null && v.getCodec().startsWith("avc");
            if (best == null) { best = v; continue; }
            boolean bestAvc = best.getCodec() != null && best.getCodec().startsWith("avc");
            if (v.getHeight() > best.getHeight() || (v.getHeight() == best.getHeight() && avc && !bestAvc)) best = v;
        }
        AudioStream audio = null;
        for (AudioStream a : info.getAudioStreams()) {
            if (!a.isUrl() || a.getDeliveryMethod() != DeliveryMethod.PROGRESSIVE_HTTP) continue;
            boolean orig = a.getAudioTrackType() == null || a.getAudioTrackType() == AudioTrackType.ORIGINAL;
            if (audio == null) { audio = a; continue; }
            boolean audioOrig = audio.getAudioTrackType() == null || audio.getAudioTrackType() == AudioTrackType.ORIGINAL;
            if ((orig && !audioOrig) || (orig == audioOrig && a.getAverageBitrate() > audio.getAverageBitrate())) audio = a;
        }
        MediaSource src;
        ProgressiveMediaSource.Factory f = new ProgressiveMediaSource.Factory(http);
        if (best != null && audio != null) {
            src = new MergingMediaSource(
                    f.createMediaSource(MediaItem.fromUri(best.getContent())),
                    f.createMediaSource(MediaItem.fromUri(audio.getContent())));
        } else {
            VideoStream muxed = null;
            for (VideoStream v : info.getVideoStreams()) if (v.isUrl() && (muxed == null || v.getHeight() > muxed.getHeight())) muxed = v;
            if (muxed == null) return false;
            src = f.createMediaSource(MediaItem.fromUri(muxed.getContent()));
        }
        player.setMediaSource(src, startAt);
        player.prepare();
        player.play();
        return true;
    }

    private void applyTrackPrefs(int maxHeight) {
        TrackSelectionParameters.Builder b = selector.buildUponParameters()
                .setMaxVideoSize(maxHeight * 16 / 9 + 8, maxHeight + 8);
        if (originalLang != null) b.setPreferredAudioLanguage(originalLang);
        boolean cc = Store.captions();
        b.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, !cc);
        if (cc) b.setPreferredTextLanguage(Locale.getDefault().getLanguage()).setSelectUndeterminedTextLanguage(true);
        selector.setParameters(b.build());
        btnCC.setAlpha(cc ? 1f : 0.55f);
    }

    private void fixPortraitLimit(Tracks tracks) {
        if (portraitChecked) return;
        for (Tracks.Group g : tracks.getGroups()) {
            if (g.getType() != C.TRACK_TYPE_VIDEO || g.length == 0) continue;
            portraitChecked = true;
            Format fmt = g.getTrackFormat(0);
            if (fmt.height > fmt.width && fmt.width > 0) {
                int mh = Store.maxHeight();
                selector.setParameters(selector.buildUponParameters().setMaxVideoSize(mh + 8, mh * 16 / 9 + 8).build());
            }
            return;
        }
    }

    // ================================================================== overlay
    private final Runnable hideOverlay = () -> {
        if (player != null && player.isPlaying() && panel.getVisibility() != View.VISIBLE) setOverlay(false);
    };

    private void showOverlay(@Nullable View focus) {
        if (shortsMode) { videoBox.requestFocus(); return; }
        // Comments / Description / Settings open: the controls and Up next row stay away (they used to come up
        // under the panel, and the comments ran over the videos).
        if (panel != null && panel.getVisibility() == View.VISIBLE) return;
        setOverlay(true);
        if (focus != null) focus.requestFocus();
        else if (getCurrentFocus() == null || !isInOverlay(getCurrentFocus())) btnPlay.requestFocus();
        pokeOverlay();
    }

    private void pokeOverlay() {
        h.removeCallbacks(hideOverlay);
        h.postDelayed(hideOverlay, upNextOpen() ? 9000 : 5000);
    }

    private void setOverlay(boolean on) {
        overlay.setVisibility(on ? View.VISIBLE : View.GONE);
        if (!on) {
            hideUpNextRow();
            previewBox.setVisibility(View.GONE);
            if (bar.scrub >= 0) commitScrub();
            root.requestFocus();
        }
    }

    private boolean overlayShown() { return overlay.getVisibility() == View.VISIBLE; }

    private boolean isInOverlay(View v) {
        for (View p = v; p != null; p = p.getParent() instanceof View ? (View) p.getParent() : null) if (p == overlay) return true;
        return false;
    }

    private void togglePlay() {
        if (player.getPlaybackState() == Player.STATE_ENDED) { player.seekTo(0); player.play(); return; }
        if (player.isPlaying()) player.pause(); else player.play();
    }

    // ---- scrubbing with preview thumbnails
    private final Runnable commitScrubLater = this::commitScrub;

    private void scrubStep(int dir, int repeat) {
        long dur = player.getDuration();
        if (dur == C.TIME_UNSET || dur <= 0) return;
        long base = bar.scrub >= 0 ? bar.scrub : player.getCurrentPosition();
        long step = Math.max(5_000, dur / 120);
        step = step * (1 + Math.min(repeat, 30) / 4);
        bar.scrub = Math.max(0, Math.min(dur - 1000, base + dir * step));
        bar.duration = dur;
        bar.invalidate();
        updateTime();
        showPreview(bar.scrub);
        h.removeCallbacks(commitScrubLater);
        h.postDelayed(commitScrubLater, 1100);
        pokeOverlay();
    }

    private void commitScrub() {
        h.removeCallbacks(commitScrubLater);
        if (bar.scrub >= 0) {
            player.seekTo(bar.scrub);
            bar.scrub = -1;
        }
        previewBox.setVisibility(View.GONE);
        bar.invalidate();
    }

    private void showPreview(long pos) {
        previewTime.setText(fmt(pos));
        int[] rl = new int[2], bl = new int[2];
        root.getLocationOnScreen(rl);
        bar.getLocationOnScreen(bl);
        float frac = bar.duration > 0 ? pos / (float) bar.duration : 0;
        float x = bl[0] - rl[0] + frac * bar.getWidth() - dp(106);
        x = Math.max(dp(16), Math.min(root.getWidth() - dp(228), x));
        previewBox.setX(x);
        previewBox.setY(bl[1] - rl[1] - dp(130));
        previewBox.setVisibility(View.VISIBLE);
        if (frames == null || frames.getUrls().isEmpty() || frames.getFramesPerPageX() <= 0) { previewImg.setImageBitmap(null); return; }
        int per = Math.max(1, frames.getFramesPerPageX() * frames.getFramesPerPageY());
        int n = (int) Math.min(frames.getTotalCount() - 1, pos / Math.max(1, frames.getDurationPerFrame()));
        n = Math.max(0, n);
        final int page = Math.min(frames.getUrls().size() - 1, n / per);
        int rel = n % per;
        final int cx = (rel % frames.getFramesPerPageX()) * frames.getFrameWidth();
        final int cy = (rel / frames.getFramesPerPageX()) * frames.getFrameHeight();
        Bitmap bm = pages.get(page);
        if (bm != null) {
            cropInto(bm, cx, cy);
        } else if (!Boolean.TRUE.equals(pageLoading.get(page))) {
            pageLoading.put(page, true);
            final Frameset fs = frames;
            Glide.with(this).asBitmap().load(frames.getUrls().get(page)).into(new CustomTarget<Bitmap>() {
                @Override public void onResourceReady(@NonNull Bitmap res, @Nullable Transition<? super Bitmap> t) {
                    if (fs != frames) return;
                    pages.put(page, res);
                    if (bar.scrub >= 0) showPreview(bar.scrub);
                }
                @Override public void onLoadCleared(@Nullable Drawable placeholder) { }
            });
        }
    }

    private void cropInto(Bitmap page, int x, int y) {
        int w = frames.getFrameWidth(), hh = frames.getFrameHeight();
        if (x + w > page.getWidth() || y + hh > page.getHeight()) return;
        previewImg.setImageBitmap(Bitmap.createBitmap(page, x, y, w, hh));
    }

    private void updateTime() {
        long dur = player.getDuration();
        if (dur == C.TIME_UNSET) dur = item.duration * 1000;
        bar.duration = Math.max(0, dur);
        bar.position = player.getCurrentPosition();
        bar.buffered = player.getBufferedPosition();
        long shown = bar.shown();
        timeView.setText(item.live ? "LIVE" : fmt(shown));
        durView.setText(item.live ? "" : fmt(dur));
        String chap = "";
        if (info != null && info.getStreamSegments() != null) {
            for (StreamSegment s : info.getStreamSegments()) if (s.getStartTimeSeconds() * 1000L <= shown) chap = s.getTitle();
        }
        chapterView.setText(chap.isEmpty() ? "" : " • " + chap);
        bar.invalidate();
    }

    // ---- up next row (YouTube's own list and order)
    private void loadUpNext(final String id, final int seq) {
        Bg.run(() -> Yti.upNext(id), (list, err) -> {
            if (seq != loadSeq || list == null || list.isEmpty()) return;
            upNextList.clear();
            upNextList.addAll(list);
            buildUpNext();
        });
    }

    private void buildUpNext() {
        // Your queue first, then YouTube's Up next (or the video's related list if that didn't come).
        List<Item> list = new ArrayList<>(Nav.queue);
        List<Item> source = new ArrayList<>(upNextList);
        if (source.isEmpty() && info != null) for (InfoItem ii : info.getRelatedItems()) source.add(Item.from(ii));
        list.addAll(source);
        sheetItems.clear();
        sheetSeen.clear();
        sheetSeen.add(item.videoId());
        addToSheet(list, true);
    }

    // ---- the list under the player, like YouTube on TV: one grid of videos, three to a row, going down
    private final List<Item> sheetItems = new ArrayList<>();
    private final java.util.Set<String> sheetSeen = new java.util.HashSet<>();
    private LinearLayout sheetEnd;

    /** Adds videos to the grid under the player (no repeats). Up next ones go first. */
    private void addToSheet(List<Item> list, boolean first) {
        List<Item> fresh = new ArrayList<>();
        for (Item it : list) if (Item.VIDEO.equals(it.type) && !(it.isShort && Store.hideShorts()) && it.videoId() != null && sheetSeen.add(it.videoId())) fresh.add(it);
        if (fresh.isEmpty() && !first) return;
        if (first) sheetItems.addAll(0, fresh); else sheetItems.addAll(fresh);
        if (sheetItems.size() > 90) sheetItems.subList(90, sheetItems.size()).clear();
        if (!upNextOpen() || first) rebuildSheet();
        else appendSheet(sheetItems.size() - fresh.size());
    }

    private int sheetCardDp() {
        int screenW = getResources().getDisplayMetrics().widthPixels;
        float density = getResources().getDisplayMetrics().density;
        return (int) (((screenW - 2 * sideMargin) / density - 2 * 6) / 3f);
    }

    private YtCard sheetCard(final Item it) {
        YtCard card = new YtCard(this);
        card.fixedWidthDp = sheetCardDp();
        card.bind(it);
        card.setOnClickListener(v -> {
            if (!Nav.queue.contains(it)) Nav.queue.clear();
            else while (!Nav.queue.isEmpty() && Nav.queue.get(0) != it) Nav.queue.remove(0);
            playNext(it);
        });
        card.setOnKeyListener((v, code, ev) -> sheetKey(v, code, ev));
        return card;
    }

    private void rebuildSheet() {
        upNextCards.removeAllViews();
        moreBox.removeAllViews();
        for (int i = 0; i < Math.min(3, sheetItems.size()); i++) {
            YtCard c = sheetCard(sheetItems.get(i));
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(c.getLayoutParams().width, -2);
            lp.rightMargin = dp(6);
            upNextCards.addView(c, lp);
        }
        appendSheet(3);
        upNextRow.setVisibility(sheetItems.isEmpty() ? View.INVISIBLE : View.VISIBLE);
    }

    /** Adds rows of three from this index on, then the buttons at the end. */
    private void appendSheet(int from) {
        if (sheetEnd != null) moreBox.removeView(sheetEnd);
        for (int i = Math.max(3, from); i < sheetItems.size(); i += 3)
            addMoreRow("", sheetItems.subList(i, Math.min(sheetItems.size(), i + 3)), -1);
        sheetEnd = endButtons();
        moreBox.addView(sheetEnd);
    }

    /** At the bottom, like YouTube: Back to top · Description · Search · Home. */
    private LinearLayout endButtons() {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setPadding(0, dp(18), 0, dp(30));
        pillBtn(row, "↑  Back to top", v -> { moreScroll.smoothScrollTo(0, 0); if (upNextCards.getChildCount() > 0) upNextCards.getChildAt(0).requestFocus(); });
        pillBtn(row, "Description", v -> { hideUpNextRow(); openDescription(); });
        pillBtn(row, "Search", v -> startActivity(new Intent(this, SearchActivity.class)));
        pillBtn(row, "Home", v -> { Intent i = new Intent(this, MainActivity.class); i.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP); startActivity(i); finish(); });
        for (int i = 0; i < row.getChildCount(); i++) {
            row.getChildAt(i).setOnKeyListener((v, code, ev) -> {
                if (code != KeyEvent.KEYCODE_DPAD_UP && code != KeyEvent.KEYCODE_DPAD_DOWN) return false;
                if (ev.getAction() == KeyEvent.ACTION_DOWN && code == KeyEvent.KEYCODE_DPAD_UP) {
                    List<ViewGroup> rows = sheetRows();
                    if (!rows.isEmpty()) { ViewGroup last = rows.get(rows.size() - 1); last.getChildAt(0).requestFocus(); scrollSheetTo(last); }
                }
                return true;
            });
        }
        return row;
    }

    private void showUpNextRow() {
        if (upNextCards.getChildCount() == 0) return;
        ViewGroup.LayoutParams lp = upNextRow.getLayoutParams();
        // The sheet takes the lower two thirds of the screen; the rows scroll inside it.
        // Like YouTube: the rows take the whole screen over the dimmed video, the next row peeking below.
        lp.height = getResources().getDisplayMetrics().heightPixels - dp(90);
        upNextRow.setLayoutParams(lp);
        // The video keeps playing behind, only lightly darkened (like YouTube), darker toward the bottom.
        bottom.setBackground(new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM, new int[]{0x00000000, 0x80000000, 0xCC000000}));
        upNextRow.setPadding(0, 0, 0, 0);
        topInfo.setVisibility(View.GONE);
        timeRow.setVisibility(View.GONE);
        bar.setVisibility(View.GONE);
        controls.setVisibility(View.GONE);
        // Like YouTube: the list glides up and fades in instead of jumping into place.
        upNextRow.setAlpha(0.35f);
        upNextRow.setTranslationY(dp(160));
        upNextRow.animate().alpha(1f).translationY(0).setDuration(320).setInterpolator(new android.view.animation.DecelerateInterpolator(1.6f)).start();
        bottom.setAlpha(0.6f);
        bottom.animate().alpha(1f).setDuration(320).start();
        upNextScroll.scrollTo(0, 0);
        moreScroll.scrollTo(0, 0);
        upNextCards.getChildAt(0).requestFocus();
        pokeOverlay();
    }

    // ---- more rows under Up next: More from this channel, Related videos
    private void loadMoreRows(final int seq) {
        final String chUrl = item.channelUrl == null ? "" : item.channelUrl;
        final String chName = item.channel == null ? "" : item.channel;
        java.util.regex.Matcher m = java.util.regex.Pattern.compile("/channel/(UC[\\w-]+)").matcher(chUrl);
        final String chId = m.find() ? m.group(1) : "";
        // Related videos straight from the video's page.
        List<Item> related = new ArrayList<>();
        if (info != null) for (InfoItem ii : info.getRelatedItems()) {
            Item r = Item.from(ii);
            if (Item.VIDEO.equals(r.type) && !r.videoId().equals(item.videoId())) related.add(r);
        }
        // Related videos from the video's page join the grid, then this channel's most viewed.
        addToSheet(related, false);
        if (!chId.isEmpty()) {
            Bg.run(() -> Yti.channelPopular(chId), (list, err) -> {
                if (seq != loadSeq || isFinishing() || list == null) return;
                addToSheet(list, false);
            });
        }
    }

    /** The sheet's rows of cards, top to bottom: Up next, then the rows under it. */
    private List<ViewGroup> sheetRows() {
        List<ViewGroup> out = new ArrayList<>();
        if (upNextCards.getChildCount() > 0) out.add(upNextCards);
        for (int i = 0; i < moreBox.getChildCount(); i++) {
            View row = moreBox.getChildAt(i);
            if (row instanceof LinearLayout && ((LinearLayout) row).getChildCount() > 1) {
                View hs = ((LinearLayout) row).getChildAt(1);
                if (hs instanceof HorizontalScrollView) {
                    ViewGroup cards = (ViewGroup) ((HorizontalScrollView) hs).getChildAt(0);
                    if (cards.getChildCount() > 0) out.add(cards);
                }
            }
        }
        return out;
    }

    /** Up / Down on a card in the sheet: to the card nearest it in the row above / below, scrolling the sheet. */
    private boolean sheetKey(View card, int code, KeyEvent ev) {
        if (code != KeyEvent.KEYCODE_DPAD_UP && code != KeyEvent.KEYCODE_DPAD_DOWN) return false;
        if (ev.getAction() != KeyEvent.ACTION_DOWN) return true;
        pokeOverlay();
        List<ViewGroup> rows = sheetRows();
        int r = rows.indexOf((ViewGroup) card.getParent());
        int t = r + (code == KeyEvent.KEYCODE_DPAD_DOWN ? 1 : -1);
        if (t < 0) { hideUpNextRow(); btnPlay.requestFocus(); return true; }
        if (t >= rows.size()) {
            // Past the last row: the buttons at the end.
            if (sheetEnd != null && sheetEnd.getChildCount() > 0) {
                sheetEnd.getChildAt(0).requestFocus();
                moreScroll.post(() -> moreScroll.smoothScrollTo(0, moreBox.getTop() + sheetEnd.getBottom()));
            }
            return true;
        }
        ViewGroup target = rows.get(t);
        int[] at = new int[2];
        card.getLocationOnScreen(at);
        int x = at[0] + card.getWidth() / 2;
        View best = target.getChildAt(0);
        int bestD = Integer.MAX_VALUE;
        for (int i = 0; i < target.getChildCount(); i++) {
            View c = target.getChildAt(i);
            c.getLocationOnScreen(at);
            int dd = Math.abs(at[0] + c.getWidth() / 2 - x);
            if (dd < bestD) { bestD = dd; best = c; }
        }
        best.requestFocus();
        scrollSheetTo(target);
        return true;
    }

    /**
     * Like YouTube: each move scrolls one row; the row you're on sits a little above the middle with the row
     * before it still showing above and the next one peeking in below.
     */
    private void scrollSheetTo(ViewGroup cardsRow) {
        View row = cardsRow == upNextCards ? null : (View) cardsRow.getParent().getParent();
        int top = row == null ? 0 : moreBox.getTop() + row.getTop();
        final int y = Math.max(0, top - Math.round(moreScroll.getHeight() * 0.36f));
        moreScroll.post(() -> moreScroll.smoothScrollTo(0, y));
        // The row you left fades back; the one you're on and those below are bright (like YouTube's cross-fade).
        List<ViewGroup> all = sheetRows();
        int at = all.indexOf(cardsRow);
        for (int i = 0; i < all.size(); i++) {
            ViewGroup cr = all.get(i);
            View holder = cr == upNextCards ? upNextScroll : (View) cr.getParent().getParent();
            // Only rows two or more above you fade; the one just above stays clear.
            holder.animate().alpha(i < at - 1 ? 0.28f : 1f).setDuration(260).start();
        }
    }

    private View firstCard(LinearLayout box) {
        for (int i = 0; i < box.getChildCount(); i++) {
            View row = box.getChildAt(i);
            if (row instanceof LinearLayout && ((LinearLayout) row).getChildCount() > 1) {
                View hs = ((LinearLayout) row).getChildAt(1);
                if (hs instanceof HorizontalScrollView) {
                    ViewGroup cards = (ViewGroup) ((HorizontalScrollView) hs).getChildAt(0);
                    if (cards.getChildCount() > 0) return cards.getChildAt(0);
                }
            }
        }
        return null;
    }

    private void addMoreRow(String title, List<Item> list, int at) {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.VERTICAL);
        TextView t = text(18, Color.WHITE, true);
        t.setText(title);
        t.setPadding(0, title.isEmpty() ? 0 : dp(16), 0, title.isEmpty() ? 0 : dp(6));
        if (title.isEmpty()) t.setVisibility(View.GONE);
        row.addView(t);
        HorizontalScrollView hs = new HorizontalScrollView(this);
        hs.setHorizontalScrollBarEnabled(false);
        hs.setClipToPadding(false);
        LinearLayout cards = new LinearLayout(this);
        cards.setOrientation(LinearLayout.HORIZONTAL);
        cards.setClipChildren(false);
        hs.setClipChildren(false);
        row.setClipChildren(false);
        hs.addView(cards);
        row.addView(hs);
        int screenW = getResources().getDisplayMetrics().widthPixels;
        float density = getResources().getDisplayMetrics().density;
        int cardDp = (int) (((screenW - 2 * sideMargin) / density - 2 * 6) / 3f);
        for (final Item it : list) {
            YtCard card = new YtCard(this);
            card.fixedWidthDp = cardDp;
            card.bind(it);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(card.getLayoutParams().width, -2);
            lp.rightMargin = dp(6);
            card.setOnClickListener(v -> { Nav.queue.clear(); playNext(it); });
            card.setOnKeyListener((v, code, ev) -> sheetKey(v, code, ev));
            cards.addView(card, lp);
        }
        if (at >= 0 && at <= moreBox.getChildCount()) moreBox.addView(row, at); else moreBox.addView(row);
    }

    private void hideUpNextRow() {
        if (upNextRow == null) return;
        ViewGroup.LayoutParams lp = upNextRow.getLayoutParams();
        lp.height = dp(PEEK);
        upNextRow.setLayoutParams(lp);
        upNextRow.setPadding(0, 0, 0, 0);
        bottom.setBackground(new GradientDrawable(GradientDrawable.Orientation.BOTTOM_TOP, new int[]{0xF0000000, 0xA6000000, 0x00000000}));
        if (moreScroll != null) moreScroll.scrollTo(0, 0);
        if (upNextScroll != null) upNextScroll.scrollTo(0, 0);
        controls.setVisibility(View.VISIBLE);
        topInfo.setVisibility(View.VISIBLE);
        // Back up: the controls fade back in.
        for (View fv : new View[]{controls, topInfo}) { fv.setAlpha(0f); fv.animate().alpha(1f).setDuration(240).start(); }
        upNextRow.setTranslationY(dp(60));
        upNextRow.animate().translationY(0).setDuration(240).start();
        if (moreBox != null) for (int i = 0; i < moreBox.getChildCount(); i++) moreBox.getChildAt(i).setAlpha(1f);
        if (upNextScroll != null) upNextScroll.setAlpha(1f);
        if (timeRow != null) timeRow.setVisibility(View.VISIBLE);
        bar.setVisibility(View.VISIBLE);
    }

    private boolean upNextOpen() {
        return upNextRow.getLayoutParams().height != dp(PEEK);
    }

    // ================================================================== side panels
    private void openPanel(String title) {
        panelList.removeAllViews();
        if (title != null && !title.isEmpty()) {
            TextView t = text(22, Color.WHITE, true);
            t.setText(title);
            t.setPadding(dp(4), 0, 0, dp(16));
            panelList.addView(t);
        }
        if (panel.getVisibility() != View.VISIBLE) panelFrom = getCurrentFocus();
        panel.setVisibility(View.VISIBLE);
        panel.bringToFront(); // above the Skip / Up next notices too
        skipNote.setVisibility(View.GONE);
        upNextPill.setVisibility(View.GONE);
        previewBox.setVisibility(View.GONE);
        panelScroll.scrollTo(0, 0);
        // Shorts: the Short's title and buttons step aside so the panel never covers them or the Short.
        if (shortsMode) { shortsSide.setVisibility(View.GONE); shortsHint.setVisibility(View.GONE); }
        setOverlay(false);
        h.removeCallbacks(hideOverlay);
        shrinkVideo(true);
    }

    /**
     * Like YouTube on TV: while a side panel is open (Settings, Description, Comments) the video keeps playing as
     * a rounded card on the left instead of being covered.
     */
    private void shrinkVideo(boolean on) {
        final View v = videoBox;
        int W = root.getWidth(), H = root.getHeight();
        if (W == 0 || H == 0 || v.getWidth() == 0) return;
        if (!on) {
            v.animate().scaleX(1f).scaleY(1f).translationX(0).translationY(0).setDuration(200).start();
            v.setClipToOutline(false);
            root.setBackgroundColor(shortsMode ? 0xFF1A1E26 : Color.BLACK);
            return;
        }
        root.setBackground(new GradientDrawable(GradientDrawable.Orientation.TL_BR, new int[]{0xFF4B4E58, 0xFF3A3C44, 0xFF2E3037}));
        int panelW = panel.getLayoutParams().width > 0 ? panel.getLayoutParams().width : dp(460);
        int room = W - panelW - dp(70);
        float sc;
        float tx, ty;
        if (shortsMode) {
            // A Short just moves left to make room.
            sc = Math.min(1f, (H - dp(60)) / (float) v.getHeight());
            float right = v.getLeft() + v.getWidth() * sc;
            tx = Math.min(0, room - right);
            ty = (H - v.getHeight() * sc) / 2f - v.getTop();
        } else {
            sc = room / (float) v.getWidth();
            tx = dp(56);
            ty = (H - v.getHeight() * sc) / 2f;
        }
        v.setPivotX(0);
        v.setPivotY(0);
        final float radius = dp(18) / sc;
        v.setOutlineProvider(new android.view.ViewOutlineProvider() {
            @Override public void getOutline(View view, android.graphics.Outline o) { o.setRoundRect(0, 0, view.getWidth(), view.getHeight(), radius); }
        });
        v.setClipToOutline(true);
        v.animate().scaleX(sc).scaleY(sc).translationX(tx).translationY(ty).setDuration(220).start();
    }

    private void closePanel() {
        if (panel == null) return;
        boolean was = panel.getVisibility() == View.VISIBLE;
        if (was) shrinkVideo(false);
        panel.setVisibility(View.GONE);
        panelList.removeAllViews();
        commentsUrl = null;
        if (was && shortsMode) {
            shortsSide.setVisibility(View.VISIBLE);
            shortsHint.setVisibility(View.VISIBLE);
            View back = panelFrom != null && panelFrom.isShown() ? panelFrom : videoBox;
            back.requestFocus();
        }
        panelFrom = null;
    }

    private TextView panelText(CharSequence s, int sp, int color, boolean focusable) {
        final TextView t = text(sp, color, false);
        t.setText(s);
        t.setLineSpacing(0, 1.15f);
        t.setPadding(dp(12), dp(10), dp(12), dp(10));
        if (focusable) {
            t.setFocusable(true);
            t.setOnFocusChangeListener((v, has) -> t.setBackground(has ? rounded(0x33FFFFFF) : null));
        }
        panelList.addView(t);
        return t;
    }

    /** A rounded card in the side panel; when you're on it, it turns white with dark text (like YouTube). */
    private LinearLayout card(boolean focusable) {
        final LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        c.setPadding(dp(18), dp(14), dp(18), dp(14));
        c.setBackground(rounded(0x29FFFFFF));
        if (focusable) {
            c.setFocusable(true);
            c.setOnFocusChangeListener((v, has) -> paintCard(c, has));
        }
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.bottomMargin = dp(10);
        c.setLayoutParams(lp);
        return c;
    }

    private void paintCard(ViewGroup c, boolean on) {
        c.setBackground(rounded(on ? 0xFFF1F1F1 : 0x29FFFFFF));
        tint(c, on);
    }

    private void tint(ViewGroup g, boolean on) {
        for (int i = 0; i < g.getChildCount(); i++) {
            View v = g.getChildAt(i);
            if (v instanceof TextView) {
                TextView t = (TextView) v;
                if (t.getTag(R.id.tag_color) == null) t.setTag(R.id.tag_color, t.getCurrentTextColor());
                int base = (Integer) t.getTag(R.id.tag_color);
                t.setTextColor(on ? (base == Color.WHITE ? 0xFF0F0F0F : 0xFF50525A) : base);
            } else if (v instanceof ImageView && Boolean.TRUE.equals(v.getTag(R.id.tag_tint))) {
                ((ImageView) v).setColorFilter(on ? 0xFF0F0F0F : Color.WHITE);
            } else if (v instanceof ViewGroup) tint((ViewGroup) v, on);
        }
    }

    private void openDescription() {
        if (info == null) return;
        openPanel("");
        // Title
        TextView title = text(22, Color.WHITE, true);
        title.setText(item.title);
        title.setMaxLines(4);
        title.setEllipsize(TextUtils.TruncateAt.END);
        title.setPadding(dp(4), 0, 0, dp(16));
        panelList.addView(title);
        // Likes · Views · Date, big numbers like YouTube
        LinearLayout stats = new LinearLayout(this);
        stats.setOrientation(LinearLayout.HORIZONTAL);
        stats.setPadding(0, 0, 0, dp(16));
        long likes = info.getLikeCount(), views = info.getViewCount();
        String[] top = new String[3], bottom = new String[3];
        top[0] = likes >= 0 ? java.text.NumberFormat.getIntegerInstance().format(likes) : "—"; bottom[0] = "Likes";
        top[1] = views >= 0 ? java.text.NumberFormat.getIntegerInstance().format(views) : "—"; bottom[1] = "Views";
        top[2] = ""; bottom[2] = "";
        try {
            if (info.getUploadDate() != null) {
                java.util.Date d = new java.util.Date(info.getUploadDate().getInstant().toEpochMilli());
                top[2] = new java.text.SimpleDateFormat("MMM d", Locale.US).format(d);
                bottom[2] = new java.text.SimpleDateFormat("yyyy", Locale.US).format(d);
            }
        } catch (Throwable ignored) { }
        for (int i = 0; i < 3; i++) {
            if (top[i].isEmpty()) continue;
            LinearLayout col = new LinearLayout(this);
            col.setOrientation(LinearLayout.VERTICAL);
            col.setGravity(Gravity.CENTER_HORIZONTAL);
            TextView a = text(20, Color.WHITE, true);
            a.setText(top[i]);
            TextView b = text(14, 0xFFC4C6CC, false);
            b.setText(bottom[i]);
            col.addView(a);
            col.addView(b);
            stats.addView(col, new LinearLayout.LayoutParams(0, -2, 1f));
        }
        panelList.addView(stats);
        // Channel
        LinearLayout ch = card(true);
        ch.setOrientation(LinearLayout.HORIZONTAL);
        ch.setGravity(Gravity.CENTER_VERTICAL);
        ImageView av = new ImageView(this);
        String avUrl = Item.bestImage(info.getUploaderAvatars(), 88);
        if (!avUrl.isEmpty()) Glide.with(this).load(avUrl).apply(RequestOptions.circleCropTransform()).into(av);
        ch.addView(av, new LinearLayout.LayoutParams(dp(36), dp(36)));
        TextView chName = text(17, Color.WHITE, false);
        chName.setText(item.channel);
        chName.setPadding(dp(14), 0, 0, 0);
        ch.addView(chName, new LinearLayout.LayoutParams(0, -2, 1f));
        TextView chev = text(22, Color.WHITE, false);
        chev.setText("›");
        ch.addView(chev);
        ch.setOnClickListener(v -> { if (!item.channelUrl.isEmpty()) Nav.channel(this, item.channelUrl, item.channel); });
        panelList.addView(ch);
        // Description (opens fully when chosen)
        String desc = info.getDescription() == null ? "" : info.getDescription().content();
        desc = desc.replaceAll("(?i)<br\\s*/?>", "\n").replaceAll("<[^>]+>", "").replace("&amp;", "&")
                .replace("&quot;", "\"").replace("&#39;", "'").replace("&lt;", "<").replace("&gt;", ">").trim();
        if (!desc.isEmpty()) {
            final LinearLayout dc = card(true);
            TextView h1 = text(17, Color.WHITE, true);
            h1.setText("Description");
            dc.addView(h1);
            final TextView body = text(16, Color.WHITE, false);
            body.setText(desc);
            body.setMaxLines(4);
            body.setEllipsize(TextUtils.TruncateAt.END);
            body.setLineSpacing(0, 1.15f);
            body.setPadding(0, dp(6), 0, 0);
            dc.addView(body);
            dc.setOnClickListener(v -> body.setMaxLines(body.getMaxLines() == 4 ? Integer.MAX_VALUE : 4));
            panelList.addView(dc);
        }
        // Chapters
        List<StreamSegment> segs = info.getStreamSegments();
        if (segs != null && !segs.isEmpty()) {
            TextView hc = text(17, Color.WHITE, true);
            hc.setText("Chapters");
            hc.setPadding(dp(4), dp(6), 0, dp(8));
            panelList.addView(hc);
            for (final StreamSegment sg : segs) {
                LinearLayout c = card(true);
                TextView t = text(16, Color.WHITE, false);
                t.setText(fmt(sg.getStartTimeSeconds() * 1000L) + "   " + sg.getTitle());
                c.addView(t);
                c.setOnClickListener(v -> { player.seekTo(sg.getStartTimeSeconds() * 1000L); player.play(); closePanel(); });
                panelList.addView(c);
            }
        }
        // Comments
        LinearLayout cc = card(true);
        cc.setOrientation(LinearLayout.HORIZONTAL);
        cc.setGravity(Gravity.CENTER_VERTICAL);
        TextView ct = text(17, Color.WHITE, true);
        ct.setText("Comments");
        cc.addView(ct, new LinearLayout.LayoutParams(0, -2, 1f));
        TextView cchev = text(22, Color.WHITE, false);
        cchev.setText("›");
        cc.addView(cchev);
        cc.setOnClickListener(v -> openComments());
        panelList.addView(cc);
        ch.post(ch::requestFocus);
    }

    private void openComments() {
        if (info == null) return;
        openPanel("");
        final TextView head = text(22, Color.WHITE, true);
        head.setText("Comments");
        head.setPadding(dp(4), 0, 0, dp(14));
        panelList.addView(head);
        // "Comment as @you" — choose it to write and post a comment
        LinearLayout box = card(true);
        box.setOrientation(LinearLayout.HORIZONTAL);
        box.setGravity(Gravity.CENTER_VERTICAL);
        ImageView me = new ImageView(this);
        if (!Account.photo().isEmpty()) Glide.with(this).load(Account.photo()).apply(RequestOptions.circleCropTransform()).into(me);
        box.addView(me, new LinearLayout.LayoutParams(dp(32), dp(32)));
        TextView as = text(16, 0xFFC4C6CC, false);
        String who = !Account.handle().isEmpty() ? Account.handle() : Account.name();
        as.setText(Account.signedIn() ? "Comment as " + who : "Sign in to comment");
        as.setSingleLine(true);
        as.setEllipsize(TextUtils.TruncateAt.END);
        as.setPadding(dp(14), 0, dp(8), 0);
        box.addView(as, new LinearLayout.LayoutParams(0, -2, 1f));
        ImageView icon = new ImageView(this);
        icon.setImageResource(R.drawable.ic_comment);
        icon.setColorFilter(Color.WHITE);
        icon.setTag(R.id.tag_tint, Boolean.TRUE);
        box.addView(icon, new LinearLayout.LayoutParams(dp(24), dp(24)));
        box.setOnClickListener(v -> writeComment());
        panelList.addView(box);
        box.post(box::requestFocus);
        final TextView loading = panelText("Loading comments…", 15, 0xFFBDBDBD, false);
        commentsUrl = item.url;
        final String url = item.url;
        commentsLoading = true;
        Bg.run(() -> CommentsInfo.getInfo(Feeds.yt(), url), (ci, err) -> {
            commentsLoading = false;
            if (!url.equals(commentsUrl)) return;
            panelList.removeView(loading);
            if (ci == null) { panelText("Comments couldn't be loaded: " + Bg.message(err), 15, 0xFFFF8A80, false); return; }
            if (ci.getCommentsCount() > 0) {
                android.text.SpannableString sp = new android.text.SpannableString("Comments  " + Item.count(ci.getCommentsCount()));
                sp.setSpan(new android.text.style.ForegroundColorSpan(0xFFC4C6CC), 10, sp.length(), 0);
                head.setText(sp);
            }
            commentsNext = ci.getNextPage();
            addComments(ci.getRelatedItems(), false);
            if (ci.getRelatedItems().isEmpty()) panelText("Comments are turned off or there aren't any yet.", 15, 0xFFBDBDBD, false);
        });
    }

    private void addComments(List<CommentsInfoItem> list, boolean focusFirst) {
        View first = null;
        for (CommentsInfoItem c : list) {
            final LinearLayout row = commentCard(c, false);
            panelList.addView(row);
            if (first == null) first = row;
        }
        if (focusFirst && first != null) first.requestFocus();
    }

    /** One comment as a card. A comment with replies opens them right under it (OK), and closes them again. */
    private LinearLayout commentCard(CommentsInfoItem c, boolean reply) {
        final LinearLayout row = card(true);
        if (reply) {
            LinearLayout.LayoutParams lp = (LinearLayout.LayoutParams) row.getLayoutParams();
            lp.leftMargin = dp(34);
            row.setLayoutParams(lp);
        }
        row.setOnFocusChangeListener((v, has) -> {
            paintCard(row, has);
            if (!reply && has && panelList.indexOfChild(row) >= panelList.getChildCount() - 3) moreComments();
        });
        LinearLayout headRow = new LinearLayout(this);
        headRow.setOrientation(LinearLayout.HORIZONTAL);
        headRow.setGravity(Gravity.CENTER_VERTICAL);
        ImageView av = new ImageView(this);
        String a = Item.bestImage(c.getUploaderAvatars(), 48);
        if (!a.isEmpty()) Glide.with(this).load(a).apply(RequestOptions.circleCropTransform()).into(av);
        int avs = reply ? 24 : 30;
        headRow.addView(av, new LinearLayout.LayoutParams(dp(avs), dp(avs)));
        TextView who = text(reply ? 14 : 15, Color.WHITE, true);
        String cw = Item.niceDate(c.getTextualUploadDate(), 0);
        who.setText((c.isPinned() ? "📌 " : "") + c.getUploaderName() + (cw.isEmpty() ? "" : "  •  " + cw));
        who.setSingleLine(true);
        who.setEllipsize(TextUtils.TruncateAt.END);
        who.setPadding(dp(12), 0, 0, 0);
        headRow.addView(who, new LinearLayout.LayoutParams(0, -2, 1f));
        row.addView(headRow);
        TextView body = text(reply ? 15 : 16, Color.WHITE, false);
        String txt = c.getCommentText() == null ? "" : c.getCommentText().content();
        body.setText(txt.replaceAll("(?i)<br\\s*/?>", "\n").replaceAll("<[^>]+>", "").replace("&amp;", "&").replace("&quot;", "\"").replace("&#39;", "'"));
        body.setLineSpacing(0, 1.12f);
        body.setPadding(0, dp(8), 0, 0);
        row.addView(body);
        List<String> bits = new ArrayList<>();
        if (c.getLikeCount() > 0) bits.add("👍 " + Item.count(c.getLikeCount()));
        if (c.isHeartedByUploader()) bits.add("❤ by creator");
        final Page replies = reply ? null : c.getReplies();
        final int n = c.getReplyCount();
        final TextView meta = text(14, 0xFFC4C6CC, false);
        meta.setPadding(0, dp(8), 0, 0);
        final String base = TextUtils.join("    ", bits);
        if (replies != null && n > 0) {
            final String open = "▾ " + n + (n == 1 ? " reply" : " replies");
            meta.setText(base.isEmpty() ? open : base + "    " + open);
            meta.setTextColor(0xFF7CC4FF);
            row.setOnClickListener(v -> toggleReplies(row, meta, base, open, replies));
            row.addView(meta);
        } else if (!bits.isEmpty()) {
            meta.setText(base);
            row.addView(meta);
        }
        return row;
    }

    /** Opens a comment's replies under it, or closes them. Replies come a page at a time ("Show more replies"). */
    private void toggleReplies(LinearLayout row, TextView meta, String base, String open, Page first) {
        @SuppressWarnings("unchecked")
        List<View> shown = (List<View>) row.getTag(R.id.tag_replies);
        if (shown != null) {
            for (View v : shown) panelList.removeView(v);
            row.setTag(R.id.tag_replies, null);
            meta.setText(base.isEmpty() ? open : base + "    " + open);
            return;
        }
        final List<View> added = new ArrayList<>();
        row.setTag(R.id.tag_replies, added);
        meta.setText((base.isEmpty() ? "" : base + "    ") + "▴ Hide replies");
        loadReplies(row, added, first, panelList.indexOfChild(row) + 1);
    }

    private void loadReplies(LinearLayout row, List<View> added, Page page, int at) {
        final String url = commentsUrl;
        if (url == null) return;
        final TextView loading = text(14, 0xFFBDBDBD, false);
        loading.setText("Loading replies…");
        loading.setPadding(dp(46), dp(6), 0, dp(10));
        panelList.addView(loading, at);
        added.add(loading);
        Bg.run(() -> CommentsInfo.getMoreItems(Feeds.yt(), url, page), (pg, err) -> {
            panelList.removeView(loading);
            added.remove(loading);
            if (!url.equals(commentsUrl) || row.getTag(R.id.tag_replies) != added) return; // closed meanwhile
            if (pg == null) {
                TextView e = text(14, 0xFFFF8A80, false);
                e.setText("Replies couldn't be loaded: " + Bg.message(err));
                e.setPadding(dp(46), dp(6), 0, dp(10));
                panelList.addView(e, at);
                added.add(e);
                return;
            }
            int i = at;
            View firstReply = null;
            for (CommentsInfoItem r : castComments(pg)) {
                LinearLayout card = commentCard(r, true);
                panelList.addView(card, i++);
                added.add(card);
                if (firstReply == null) firstReply = card;
            }
            final Page next = pg.getNextPage();
            if (next != null && Page.isValid(next)) {
                final LinearLayout more = card(true);
                LinearLayout.LayoutParams lp = (LinearLayout.LayoutParams) more.getLayoutParams();
                lp.leftMargin = dp(34);
                more.setLayoutParams(lp);
                TextView mt = text(14, 0xFF7CC4FF, true);
                mt.setText("Show more replies");
                more.addView(mt);
                final int moreAt = i;
                more.setOnClickListener(v -> {
                    panelList.removeView(more);
                    added.remove(more);
                    loadReplies(row, added, next, moreAt);
                });
                panelList.addView(more, i);
                added.add(more);
            }
            if (firstReply != null && row.hasFocus()) firstReply.requestFocus();
        });
    }

    /** Write a comment (on-screen typing) and post it to YouTube as your channel. */
    private void writeComment() {
        if (!Account.signedIn()) { Toast.makeText(this, "Sign in (Settings) to comment", Toast.LENGTH_SHORT).show(); return; }
        final android.widget.EditText in = new android.widget.EditText(this);
        in.setHint("Add a comment…");
        in.setTextColor(Color.WHITE);
        in.setHintTextColor(0xFF9A9CA4);
        in.setMinLines(2);
        in.setBackground(rounded(0x29FFFFFF));
        in.setPadding(dp(16), dp(12), dp(16), dp(12));
        final String vid = item.videoId();
        new LtDialog.Builder(this)
                .setTitle("Comment as " + (!Account.handle().isEmpty() ? Account.handle() : Account.name()))
                .setView(in)
                .setPositiveButton("Comment", (d, w) -> {
                    final String text = in.getText().toString().trim();
                    if (text.isEmpty()) return;
                    Bg.run(() -> { Yti.postComment(vid, text); return true; }, (r, e) -> {
                        if (r == null) { Toast.makeText(this, "Couldn't post: " + Bg.message(e), Toast.LENGTH_LONG).show(); return; }
                        Toast.makeText(this, "Comment posted", Toast.LENGTH_SHORT).show();
                        // Show it at the top right away.
                        if (panel.getVisibility() == View.VISIBLE && panelList.getChildCount() > 2) {
                            LinearLayout mine = card(true);
                            TextView h = text(15, Color.WHITE, true);
                            h.setText((!Account.handle().isEmpty() ? Account.handle() : Account.name()) + "  •  Just now");
                            TextView b = text(16, Color.WHITE, false);
                            b.setText(text);
                            b.setPadding(0, dp(8), 0, 0);
                            mine.addView(h);
                            mine.addView(b);
                            panelList.addView(mine, 2);
                        }
                    });
                })
                .setNegativeButton("Cancel", null)
                .show();
        in.post(in::requestFocus);
    }

    private void moreComments() {
        if (commentsLoading || commentsNext == null || commentsUrl == null) return;
        commentsLoading = true;
        final String url = commentsUrl;
        final Page page = commentsNext;
        Bg.run(() -> CommentsInfo.getMoreItems(Feeds.yt(), url, page), (pg, err) -> {
            commentsLoading = false;
            if (!url.equals(commentsUrl) || pg == null) return;
            commentsNext = pg.getNextPage();
            addComments(castComments(pg), false);
        });
    }

    @SuppressWarnings("unchecked")
    private static List<CommentsInfoItem> castComments(ListExtractor.InfoItemsPage<?> pg) {
        return (List<CommentsInfoItem>) pg.getItems();
    }

    // ================================================================== account actions
    private void loadAccountState(final String id, final int seq) {
        Bg.run(() -> { Yti.markWatched(id); return Yti.videoState(id); }, (st, e) -> {
            if (seq != loadSeq || st == null) return;
            likeStatus = st[0];
            styleRating();
            if ("true".equals(st[1]) && !item.channelUrl.isEmpty() && !Store.isSubscribed(item.channelUrl))
                Store.subscribe(item.channelUrl, item.channel, info != null ? Item.bestImage(info.getUploaderAvatars(), 176) : "");
            if ("false".equals(st[1]) && Store.isSubscribed(item.channelUrl)) Store.unsubscribe(item.channelUrl);
            styleSub();
        });
    }

    private boolean needAccount() {
        if (Account.signedIn()) return false;
        Toast.makeText(this, "Sign in to YouTube first (Settings on the home screen)", Toast.LENGTH_LONG).show();
        return true;
    }

    private void rate(boolean like) {
        if (needAccount()) return;
        final String kind;
        final String next;
        if (like) { kind = "LIKE".equals(likeStatus) ? "removelike" : "like"; next = "LIKE".equals(likeStatus) ? "INDIFFERENT" : "LIKE"; }
        else { kind = "DISLIKE".equals(likeStatus) ? "removelike" : "dislike"; next = "DISLIKE".equals(likeStatus) ? "INDIFFERENT" : "DISLIKE"; }
        final String before = likeStatus;
        likeStatus = next;
        styleRating();
        final String id = item.videoId();
        Bg.run(() -> { Yti.like(id, kind); return true; }, (r, e) -> {
            if (r == null) {
                likeStatus = before;
                styleRating();
                Toast.makeText(this, "YouTube didn't save that: " + Bg.message(e), Toast.LENGTH_LONG).show();
            } else {
                Toast.makeText(this, "LIKE".equals(next) ? "Added to Liked videos" : "DISLIKE".equals(next) ? "You disliked this video" : "Rating removed", Toast.LENGTH_SHORT).show();
            }
        });
    }

    private void styleRating() {
        if (btnLike == null) return;
        boolean l = "LIKE".equals(likeStatus), dl = "DISLIKE".equals(likeStatus);
        btnLike.setImageResource(l ? R.drawable.ic_like : R.drawable.ic_like_o);
        btnLike.setTag(l ? "Liked" : "Like");
        btnDislike.setImageResource(dl ? R.drawable.ic_dislike : R.drawable.ic_dislike_o);
        btnDislike.setTag(dl ? "Disliked" : "Dislike");
        if (shortsLike != null) shortsLike.setImageResource(l ? R.drawable.ic_like : R.drawable.ic_like_o);
    }

    private void toggleSub() {
        if (item.channelUrl.isEmpty()) return;
        final boolean on = !Store.isSubscribed(item.channelUrl);
        if (on) Store.subscribe(item.channelUrl, item.channel, info != null ? Item.bestImage(info.getUploaderAvatars(), 176) : "");
        else Store.unsubscribe(item.channelUrl);
        styleSub();
        if (Account.signedIn()) {
            final String cid = Store.channelId(item.channelUrl);
            Bg.run(() -> { Yti.subscribe(cid, on); return true; }, (r, e) -> Toast.makeText(this,
                    r == null ? "YouTube didn't save that: " + Bg.message(e) : on ? "Subscribed" : "Unsubscribed", Toast.LENGTH_SHORT).show());
        } else {
            Toast.makeText(this, on ? "Subscribed (on this TV)" : "Unsubscribed", Toast.LENGTH_SHORT).show();
        }
    }

    private void styleSub() {
        if (btnSub == null || item == null) return;
        boolean subbed = Store.isSubscribed(item.channelUrl);
        for (TextView b : new TextView[]{btnSub, shortsSub}) {
            if (b == null) continue;
            boolean f = b.isFocused();
            b.setText(subbed ? "Subscribed" : b == shortsSub ? "+  Subscribe" : "Subscribe");
            b.setBackground(rounded2(f ? Color.WHITE : subbed ? 0x40FFFFFF : 0xFFF1F1F1, 24));
            b.setTextColor(f || !subbed ? 0xFF0F0F0F : Color.WHITE);
            b.setVisibility(item.channelUrl.isEmpty() ? View.GONE : View.VISIBLE);
        }
    }

    private void saveWatchLater() {
        if (needAccount()) return;
        final String id = item.videoId();
        Bg.run(() -> { Yti.watchLater(id, true); return true; }, (r, e) -> Toast.makeText(this,
                r == null ? "YouTube didn't save that: " + Bg.message(e) : "Saved to Watch later", Toast.LENGTH_SHORT).show());
    }

    private void toggleCaptions() {
        Store.setCaptions(!Store.captions());
        applyTrackPrefs(Store.maxHeight());
        Toast.makeText(this, Store.captions() ? "Subtitles on" : "Subtitles off", Toast.LENGTH_SHORT).show();
    }

    // ================================================================== settings (gear / ≡)
    private void settingsMenu() {
        final List<String> labels = new ArrayList<>();
        final List<Runnable> actions = new ArrayList<>();
        int top = maxAvailableHeight();
        int cap = Store.maxHeight();
        String q = top > 0 && cap >= top ? "Auto (" + heightName(top) + ")" : heightName(Math.min(cap, top > 0 ? top : cap)) + " max";
        labels.add("Quality|" + q);
        actions.add(this::qualityMenu);
        labels.add("Captions|" + (Store.captions() ? "On" : "Off"));
        actions.add(() -> { toggleCaptions(); settingsMenu(); });
        labels.add("Audio track|" + currentAudioName());
        actions.add(this::audioMenu);
        labels.add("Speed|" + speedName(Store.speed()));
        actions.add(this::speedMenu);
        labels.add("Autoplay|" + (Store.autoplay() ? "On" : "Off"));
        actions.add(() -> { Store.setAutoplay(!Store.autoplay()); settingsMenu(); });
        labels.add("Skip sponsors|" + (Store.sponsorBlock() ? "On" : "Off"));
        actions.add(() -> { Store.setSponsorBlock(!Store.sponsorBlock()); settingsMenu(); });
        labels.add("Repeat|" + (player.getRepeatMode() == Player.REPEAT_MODE_ONE ? "On" : "Off"));
        actions.add(() -> { player.setRepeatMode(player.getRepeatMode() == Player.REPEAT_MODE_ONE ? Player.REPEAT_MODE_OFF : Player.REPEAT_MODE_ONE); settingsMenu(); });
        menuPanel("Settings", labels, -1, w -> actions.get(w).run());
    }

    /** The tallest picture this video has (so Quality only offers what it really comes in). */
    private int maxAvailableHeight() {
        int best = 0;
        try {
            for (Tracks.Group g : player.getCurrentTracks().getGroups()) {
                if (g.getType() != C.TRACK_TYPE_VIDEO) continue;
                for (int i = 0; i < g.length; i++) {
                    Format f = g.getTrackFormat(i);
                    best = Math.max(best, Math.min(f.height, f.width) > 0 ? Math.min(f.height, f.width) : f.height);
                }
            }
        } catch (Exception ignored) { }
        return best;
    }

    private static String heightName(int h) {
        return h >= 2160 ? "4K (2160p)" : h >= 1440 ? "1440p" : h >= 1080 ? "1080p" : h >= 720 ? "720p" : h >= 480 ? "480p" : h >= 360 ? "360p" : h > 0 ? h + "p" : "Auto";
    }

    private String currentAudioName() {
        try {
            for (Tracks.Group g : player.getCurrentTracks().getGroups()) {
                if (g.getType() != C.TRACK_TYPE_AUDIO) continue;
                for (int i = 0; i < g.length; i++) if (g.isTrackSelected(i)) {
                    Format f = g.getTrackFormat(i);
                    String n = f.label != null ? f.label : f.language == null ? "Default" : new Locale(f.language).getDisplayLanguage();
                    if (originalLang != null && f.language != null && f.language.startsWith(originalLang)) n += " original";
                    return n;
                }
            }
        } catch (Exception ignored) { }
        return "Default";
    }

    public interface Pick { void pick(int which); }

    /**
     * A settings list in the player's own side panel (like YouTube), not Fire TV's popup: rounded rows, the one
     * in use ticked, Back closes it.
     */
    private void menuPanel(String title, List<String> labels, int checked, Pick onPick) {
        openPanel(title);
        View first = null;
        for (int i = 0; i < labels.size(); i++) {
            final int w = i;
            // Each choice is a rounded card like YouTube's: name, its current value under it, and › or ✓.
            String[] parts = labels.get(i).split("\\|", 2);
            final LinearLayout row = new LinearLayout(this);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setFocusable(true);
            row.setPadding(dp(20), dp(12), dp(18), dp(12));
            row.setBackground(rounded(0x1FFFFFFF));
            LinearLayout texts = new LinearLayout(this);
            texts.setOrientation(LinearLayout.VERTICAL);
            final TextView t = text(18, Color.WHITE, true);
            t.setText(parts[0]);
            texts.addView(t);
            final TextView sub = text(14, 0xFFB8BAC2, false);
            if (parts.length > 1) { sub.setText(parts[1]); texts.addView(sub); }
            row.addView(texts, new LinearLayout.LayoutParams(0, -2, 1f));
            final TextView mark = text(20, Color.WHITE, true);
            mark.setText(i == checked ? "✓" : parts.length > 1 || checked < 0 ? "›" : "");
            row.addView(mark);
            row.setOnFocusChangeListener((v, has) -> {
                row.setBackground(rounded(has ? 0xFFF1F1F1 : 0x1FFFFFFF));
                int c = has ? 0xFF0F0F0F : Color.WHITE;
                t.setTextColor(c);
                mark.setTextColor(c);
                sub.setTextColor(has ? 0xFF4A4C55 : 0xFFB8BAC2);
            });
            row.setOnClickListener(v -> { closePanel(); onPick.pick(w); });
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
            lp.bottomMargin = dp(8);
            panelList.addView(row, lp);
            if (first == null || i == checked) first = row;
        }
        if (first != null) { final View f = first; f.post(f::requestFocus); }
    }

    private static List<String> listOf(String... a) { return new ArrayList<>(java.util.Arrays.asList(a)); }

    private void qualityMenu() {
        int top = maxAvailableHeight();
        final List<Integer> hl = new ArrayList<>();
        final List<String> nl = new ArrayList<>();
        // "Auto" = the best this video has; then each size it really comes in, no higher.
        hl.add(9999);
        nl.add("Auto" + (top > 0 ? " (" + heightName(top) + ")" : ""));
        for (int hh : new int[]{2160, 1440, 1080, 720, 480, 360}) if (top == 0 || hh <= top) { hl.add(hh); nl.add(heightName(hh)); }
        final int[] hs = new int[hl.size()];
        for (int i = 0; i < hs.length; i++) hs[i] = hl.get(i);
        String[] names = nl.toArray(new String[0]);
        int cur = 0;
        for (int i = 1; i < hs.length; i++) if (hs[i] == Store.maxHeight() && (top == 0 || Store.maxHeight() < top)) cur = i;
        menuPanel("Quality", listOf(names), cur, w -> {
            Store.setMaxHeight(hs[w]);
            portraitChecked = false;
            applyTrackPrefs(hs[w]);
            fixPortraitLimit(player.getCurrentTracks());
            settingsMenu();
        });
    }

    private void speedMenu() {
        final float[] ss = {0.25f, 0.5f, 0.75f, 1f, 1.25f, 1.5f, 1.75f, 2f};
        String[] names = new String[ss.length];
        int cur = 3;
        for (int i = 0; i < ss.length; i++) { names[i] = speedName(ss[i]); if (ss[i] == Store.speed()) cur = i; }
        menuPanel("Playback speed", listOf(names), cur, w -> {
            Store.setSpeed(ss[w]);
            player.setPlaybackParameters(new PlaybackParameters(ss[w]));
            settingsMenu();
        });
    }

    private void audioMenu() {
        final List<String> langs = new ArrayList<>();
        final List<String> names = new ArrayList<>();
        for (Tracks.Group g : player.getCurrentTracks().getGroups()) {
            if (g.getType() != C.TRACK_TYPE_AUDIO) continue;
            for (int i = 0; i < g.length; i++) {
                Format f = g.getTrackFormat(i);
                String l = f.language == null ? "und" : f.language;
                if (langs.contains(l)) continue;
                langs.add(l);
                String n = f.label != null ? f.label : new Locale(l).getDisplayLanguage();
                if (originalLang != null && l.startsWith(originalLang)) n += " (original)";
                names.add(n);
            }
        }
        if (langs.size() < 2) { Toast.makeText(this, "This video has one audio language", Toast.LENGTH_SHORT).show(); return; }
        menuPanel("Audio language", names, -1, w -> selector.setParameters(
                selector.buildUponParameters().setPreferredAudioLanguage(langs.get(w)).build()));
    }

    /** "3 hours ago" — YouTube sometimes sends the date as raw text like 2026-11-18T14:00:12-08:00. */
    private static String whenText(StreamInfo si) {
        long ms = 0;
        try { if (si.getUploadDate() != null) ms = si.getUploadDate().getInstant().toEpochMilli(); } catch (Throwable ignored) { }
        String t = si.getTextualUploadDate();
        if (ms > 0 && (t == null || t.matches("\\d{4}-\\d{2}-\\d{2}T.*"))) return Item.niceDate(null, ms);
        return Item.niceDate(t, ms);
    }

    static String ago(long ms) {
        long s = Math.max(0, (System.currentTimeMillis() - ms) / 1000);
        if (s < 60) return "Just now";
        long[] u = {31536000, 2592000, 604800, 86400, 3600, 60};
        String[] n = {"year", "month", "week", "day", "hour", "minute"};
        for (int i = 0; i < u.length; i++) if (s >= u[i]) { long v = s / u[i]; return v + " " + n[i] + (v == 1 ? "" : "s") + " ago"; }
        return "Just now";
    }

    private static String speedName(float s) {
        return s == 1f ? "Normal" : (s == (int) s ? String.valueOf((int) s) : String.valueOf(s)) + "x";
    }

    // ================================================================== SponsorBlock + progress
    private void loadSponsorBlock(final String id, final int seq) {
        if (!Store.sponsorBlock()) return;
        Bg.run(() -> {
            String cats = URLEncoder.encode("[\"sponsor\",\"selfpromo\",\"interaction\",\"intro\",\"outro\",\"music_offtopic\"]", "UTF-8");
            Request r = new Request.Builder().url("https://sponsor.ajay.app/api/skipSegments?videoID=" + id + "&categories=" + cats).build();
            try (Response res = NpDownloader.get().client.newCall(r).execute()) {
                if (!res.isSuccessful() || res.body() == null) return null;
                return new JSONArray(res.body().string());
            }
        }, (arr, err) -> {
            if (seq != loadSeq || arr == null) return;
            for (int i = 0; i < arr.length(); i++) {
                JSONObject o = arr.optJSONObject(i);
                if (o == null || !"skip".equals(o.optString("actionType", "skip"))) continue;
                JSONArray seg = o.optJSONArray("segment");
                if (seg == null) continue;
                String cat = o.optString("category");
                long kind = cat.equals("sponsor") ? 0 : cat.equals("selfpromo") ? 1 : cat.equals("interaction") ? 2
                        : cat.equals("intro") ? 3 : cat.equals("outro") ? 4 : 5;
                skips.add(new long[]{(long) (seg.optDouble(0) * 1000), (long) (seg.optDouble(1) * 1000), kind});
                skipped.add(false);
            }
        });
    }

    private static final String[] SKIP_NAMES = {"sponsor", "self-promotion", "subscribe reminder", "intro", "outro", "non-music part"};

    private void tick() {
        h.postDelayed(this::tick, 250);
        if (player == null) return;
        if (overlayShown()) updateTime();
        long pos = player.getCurrentPosition();
        if (player.isPlaying()) {
            for (int i = 0; i < skips.size(); i++) {
                long[] s = skips.get(i);
                if (!skipped.get(i) && pos >= s[0] && pos < s[1] - 500) {
                    skipped.set(i, true);
                    player.seekTo(s[1]);
                    skipNote.setText("Skipped " + SKIP_NAMES[(int) s[2]]);
                    skipNote.setVisibility(View.VISIBLE);
                    h.postDelayed(() -> skipNote.setVisibility(View.GONE), 2500);
                }
            }
            if (System.currentTimeMillis() - lastSave > 10_000) {
                lastSave = System.currentTimeMillis();
                saveProgress();
            }
        }
    }

    private void saveProgress() {
        if (player == null || info == null || item == null || item.isShort) return;
        long pos = player.getCurrentPosition(), dur = player.getDuration();
        if (dur == C.TIME_UNSET) dur = item.duration * 1000;
        if (pos > 5000) Store.watched(item, pos, dur);
    }

    // ================================================================== what plays next
    private Item findNext() {
        if (!Nav.queue.isEmpty()) return Nav.queue.get(0);
        for (Item it : upNextList) {
            if (!it.live && !it.url.equals(item.url) && it.isShort == item.isShort) return it;
        }
        if (!item.isShort && !upNextList.isEmpty()) return upNextList.get(0);
        if (info == null) return null;
        for (InfoItem ii : info.getRelatedItems()) {
            Item it = Item.from(ii);
            if (Item.VIDEO.equals(it.type) && !it.live && !it.url.equals(item.url) && (it.isShort == item.isShort)) return it;
        }
        for (InfoItem ii : info.getRelatedItems()) {
            Item it = Item.from(ii);
            if (Item.VIDEO.equals(it.type) && !it.live && !it.url.equals(item.url)) return it;
        }
        return null;
    }

    private void playNext(Item it) {
        if (!Nav.queue.isEmpty() && Nav.queue.get(0) == it) Nav.queue.remove(0);
        countdown = 0;
        load(it);
    }

    private void ended() {
        saveProgress();
        // Shorts: like YouTube, the next Short starts on its own as soon as this one ends.
        if (shortsMode || item.isShort) { nextShort(1); return; }
        if (!Store.autoplay() && Nav.queue.isEmpty()) { showOverlay(btnPlay); return; }
        nextItem = findNext();
        if (nextItem == null) { showOverlay(btnPlay); return; }
        countdown = 6;
        countdownStep();
    }

    private void countdownStep() {
        if (countdown <= 0 || nextItem == null) { upNextPill.setVisibility(View.GONE); return; }
        countdown--;
        upNextPill.setText("Up next in " + (countdown + 1) + "s:  " + nextItem.title + "\nSelect: play now     Back: cancel");
        upNextPill.setVisibility(View.VISIBLE);
        if (countdown == 0) { playNext(nextItem); return; }
        h.postDelayed(this::countdownStep, 1000);
    }

    // Shorts: up/down moves between them like the YouTube app
    private void nextShort(int dir) {
        if (dir > 0) {
            Item n = findNext();
            if (n == null) return;
            prevShorts.add(item);
            n.isShort = true;
            playNext(n);
        } else if (!prevShorts.isEmpty()) {
            Item p = prevShorts.remove(prevShorts.size() - 1);
            Nav.queue.add(0, item);
            load(p);
        }
    }

    // ================================================================== remote
    @Override
    public boolean dispatchKeyEvent(KeyEvent e) {
        int k = e.getKeyCode();
        boolean down = e.getAction() == KeyEvent.ACTION_DOWN;

        if (upNextPill.getVisibility() == View.VISIBLE && nextItem != null) {
            if (k == KeyEvent.KEYCODE_DPAD_CENTER || k == KeyEvent.KEYCODE_ENTER) { if (down) playNext(nextItem); return true; }
            if (k == KeyEvent.KEYCODE_BACK) { if (!down) { countdown = 0; nextItem = null; upNextPill.setVisibility(View.GONE); showOverlay(btnPlay); } return true; }
        }

        switch (k) {
            case KeyEvent.KEYCODE_MENU:
                if (down && e.getRepeatCount() == 0) settingsMenu();
                return true;
            case KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE:
            case KeyEvent.KEYCODE_MEDIA_PLAY:
            case KeyEvent.KEYCODE_MEDIA_PAUSE:
                if (down && e.getRepeatCount() == 0) { togglePlay(); showOverlay(null); }
                return true;
            case KeyEvent.KEYCODE_MEDIA_FAST_FORWARD:
            case KeyEvent.KEYCODE_MEDIA_REWIND:
                if (down) { showOverlay(bar); scrubStep(k == KeyEvent.KEYCODE_MEDIA_FAST_FORWARD ? 1 : -1, e.getRepeatCount()); }
                return true;
            case KeyEvent.KEYCODE_MEDIA_NEXT:
                if (down) { Item n = findNext(); if (n != null) playNext(n); }
                return true;
            default:
                break;
        }

        if (status.getVisibility() == View.VISIBLE && player.getPlaybackState() == Player.STATE_IDLE
                && (k == KeyEvent.KEYCODE_DPAD_CENTER || k == KeyEvent.KEYCODE_ENTER)) {
            if (down) load(item);
            return true;
        }

        if (panel.getVisibility() == View.VISIBLE) {
            if (k == KeyEvent.KEYCODE_BACK) { if (!down) { closePanel(); showOverlay(btnPlay); } return true; }
            return super.dispatchKeyEvent(e);
        }

        if (shortsMode && !overlayShown()) {
            if (k == KeyEvent.KEYCODE_DPAD_UP || k == KeyEvent.KEYCODE_DPAD_DOWN) {
                if (down && e.getRepeatCount() == 0) nextShort(k == KeyEvent.KEYCODE_DPAD_DOWN ? 1 : -1);
                return true;
            }
            View f = getCurrentFocus();
            if ((k == KeyEvent.KEYCODE_DPAD_CENTER || k == KeyEvent.KEYCODE_ENTER) && (f == null || f == videoBox || f == root)) {
                if (down) togglePlay();
                return true;
            }
            if ((k == KeyEvent.KEYCODE_DPAD_LEFT) && f == videoBox) {
                if (down) { player.seekBack(); }
                return true;
            }
            if (k == KeyEvent.KEYCODE_DPAD_RIGHT && f == videoBox) {
                if (down && e.getRepeatCount() == 0) shortsLike.requestFocus();
                return true;
            }
            if (k == KeyEvent.KEYCODE_BACK && f != null && f != videoBox && f != root) {
                if (!down) videoBox.requestFocus();
                return true;
            }
            return super.dispatchKeyEvent(e);
        }

        if (!overlayShown()) {
            if (k == KeyEvent.KEYCODE_BACK) return super.dispatchKeyEvent(e);
            if (!down) return true;
            switch (k) {
                case KeyEvent.KEYCODE_DPAD_CENTER:
                case KeyEvent.KEYCODE_ENTER:
                    togglePlay();
                    showOverlay(btnPlay);
                    return true;
                case KeyEvent.KEYCODE_DPAD_LEFT:
                case KeyEvent.KEYCODE_DPAD_RIGHT:
                    showOverlay(bar);
                    scrubStep(k == KeyEvent.KEYCODE_DPAD_RIGHT ? 1 : -1, e.getRepeatCount());
                    return true;
                case KeyEvent.KEYCODE_DPAD_UP:
                case KeyEvent.KEYCODE_DPAD_DOWN:
                    if (item.isShort) { if (e.getRepeatCount() == 0) nextShort(k == KeyEvent.KEYCODE_DPAD_DOWN ? 1 : -1); return true; }
                    showOverlay(btnPlay);
                    return true;
                default:
                    return super.dispatchKeyEvent(e);
            }
        }

        pokeOverlay();
        if (k == KeyEvent.KEYCODE_BACK) {
            if (!down) {
                if (upNextOpen()) { hideUpNextRow(); btnPlay.requestFocus(); }
                else if (bar.scrub >= 0) { bar.scrub = -1; previewBox.setVisibility(View.GONE); bar.invalidate(); }
                else setOverlay(false);
            }
            return true;
        }
        return super.dispatchKeyEvent(e);
    }

    // ================================================================== helpers
    private void showError(String msg) {
        spinner.setVisibility(View.GONE);
        status.setText(msg + "\n\nSelect: try again     Back: go back");
        status.setVisibility(View.VISIBLE);
    }

    private static String fmt(long ms) {
        long s = Math.max(0, ms / 1000);
        long hh = s / 3600, m = (s % 3600) / 60, sec = s % 60;
        return hh > 0 ? String.format(Locale.US, "%d:%02d:%02d", hh, m, sec) : String.format(Locale.US, "%d:%02d", m, sec);
    }

    private TextView text(int sp, int color, boolean bold) {
        TextView t = new TextView(this);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTextColor(color);
        if (bold) t.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        t.setShadowLayer(3, 0, 1, 0x99000000);
        return t;
    }

    private TextView pill() {
        TextView t = text(17, Color.WHITE, false);
        t.setBackground(rounded(0xE6202020));
        t.setPadding(dp(18), dp(10), dp(18), dp(10));
        t.setVisibility(View.GONE);
        return t;
    }

    private GradientDrawable circle(int color) {
        GradientDrawable g = new GradientDrawable();
        g.setShape(GradientDrawable.OVAL);
        g.setColor(color);
        return g;
    }

    private GradientDrawable rounded(int color) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(color);
        g.setCornerRadius(dp(10));
        return g;
    }

    private GradientDrawable glassCircle() {
        GradientDrawable g = new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM, new int[]{0x2EFFFFFF, 0x0DFFFFFF});
        g.setShape(GradientDrawable.OVAL);
        g.setStroke(Math.max(1, dp(1)), 0x40FFFFFF);
        return g;
    }

    private GradientDrawable rounded2(int color, int radiusDp) {
        if (color == 0x40FFFFFF) return Ui.glass(this, radiusDp, 0x38FFFFFF, 0x18FFFFFF, 0x4DFFFFFF);
        GradientDrawable g = new GradientDrawable();
        g.setColor(color);
        g.setCornerRadius(dp(radiusDp));
        return g;
    }

    private GradientDrawable circleStroke(int color, int stroke, int strokeColor) {
        GradientDrawable g = new GradientDrawable();
        g.setShape(GradientDrawable.OVAL);
        g.setColor(color);
        g.setStroke(stroke, strokeColor);
        return g;
    }

    private GradientDrawable roundedStroke(int color) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(color);
        g.setCornerRadius(dp(20));
        return g;
    }

    private FrameLayout.LayoutParams corner() {
        FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.END);
        lp.setMargins(dp(48), dp(40), dp(48), dp(48));
        return lp;
    }

    private static FrameLayout.LayoutParams match() {
        return new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT);
    }

    private static JSONObject parse(String s) {
        try { return new JSONObject(s == null ? "{}" : s); } catch (Exception e) { return new JSONObject(); }
    }

    private int dp(int v) { return Math.round(v * d); }

    @Override
    protected void onPause() {
        super.onPause();
        saveProgress();
        if (player != null) player.pause();
    }

    @Override
    protected void onDestroy() {
        h.removeCallbacksAndMessages(null);
        if (player != null) player.release();
        player = null;
        super.onDestroy();
    }
}
