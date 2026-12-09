package org.telegram.ui;

import android.content.Context;
import android.view.View;
import android.widget.FrameLayout;

import org.telegram.messenger.R;
import org.telegram.messenger.LiteMode;
import org.telegram.ui.ActionBar.ActionBar;
import org.telegram.ui.ActionBar.AlertDialog;
import org.telegram.ui.ActionBar.BaseFragment;
import org.telegram.ui.Dictation.GigaTranscriptionSettingsActivity;
import org.telegram.ui.Components.LayoutHelper;
import org.telegram.ui.Components.RecyclerListView;
import org.telegram.ui.Components.UItem;
import org.telegram.ui.Components.UniversalAdapter;
import org.telegram.ui.Components.UniversalRecyclerView;
import org.telegram.utils.recorder.round.RoundVideoSession.CameraFacing;
import org.telegram.utils.settings.BooleanSetting;
import org.telegram.utils.settings.SharedSettings;

import java.util.ArrayList;

import static org.telegram.messenger.LocaleController.getString;

public class GigaSettingsActivity extends BaseFragment {
    private static final int CAMERA_MENU = 1;
    private static final int ZOOM_CONTROLS = 2;
    private static final int REMEMBER_ZOOM = 3;
    private static final int NEXT_CAMERA = 4;
    private static final int RECORDING_QUALITY = 5;
    private static final int TRANSCRIPTION = 6;
    private static final int REDUCE_EFFECTS = 7;

    private UniversalRecyclerView listView;

    @Override
    protected boolean useSimpleActionBar() {
        return true;
    }

    @Override
    public View createView(Context context) {
        setHasOwnBackground(true);
        simpleActionBar.setBackButtonImage(R.drawable.ic_ab_back);
        simpleActionBar.setTitle(getString(R.string.GigaSettings));
        simpleActionBar.setActionBarMenuOnItemClick(new ActionBar.ActionBarMenuOnItemClick() {
            @Override
            public void onItemClick(int id) {
                if (id == -1) finishFragment();
            }
        });

        listView = new UniversalRecyclerView(this, this::fillItems, this::onItemClick, null);
        listView.setSections();
        listView.setSectionsDrawBackground(true);
        FrameLayout container = new FrameLayout(context);
        container.addView(listView, LayoutHelper.createFrame(LayoutHelper.MATCH_PARENT, LayoutHelper.MATCH_PARENT));
        return fragmentView = container;
    }

    @Override
    public boolean isSupportEdgeToEdge() {
        return true;
    }

    @Override
    protected RecyclerListView getListViewForSimpleGlass() {
        return listView;
    }

    private void fillItems(ArrayList<UItem> items, UniversalAdapter adapter) {
        items.add(UItem.asHeader(getString(R.string.GigaRoundVideos)));
        items.add(UItem.asCheck(CAMERA_MENU, getString(R.string.GigaCameraMenu))
                .setChecked(SharedSettings.gigaRoundCameraMenu.get()));
        items.add(UItem.asCheck(ZOOM_CONTROLS, getString(R.string.GigaZoomControls))
                .setChecked(SharedSettings.gigaRoundZoomControls.get()));
        items.add(UItem.asCheck(REMEMBER_ZOOM, getString(R.string.GigaRememberZoom))
                .setChecked(SharedSettings.gigaRoundRememberZoom.get()));
        items.add(UItem.asShadow(SharedSettings.gigaRoundCameraMenu.get()
                ? getString(R.string.GigaCameraMenuHint) : null));
        int facingLabel = SharedSettings.roundVideoLastCamera.get() == CameraFacing.FRONT
                ? R.string.GigaCameraFront : R.string.GigaCameraRear;
        items.add(UItem.asButton(NEXT_CAMERA, getString(R.string.GigaNextCamera), getString(facingLabel)));
        items.add(UItem.asButton(RECORDING_QUALITY, getString(R.string.GigaRecordingQuality)));
        items.add(UItem.asShadow(null));
        items.add(UItem.asButton(TRANSCRIPTION, getString(R.string.GigaTranscription)));
        items.add(UItem.asShadow(null));
        items.add(UItem.asCheck(REDUCE_EFFECTS, getString(R.string.GigaReduceEffects))
                .setChecked(SharedSettings.gigaReduceEffects.get()));
        items.add(UItem.asShadow(getString(R.string.GigaReduceEffectsInfo)));
    }

    private void onItemClick(UItem item, View view, int position, float x, float y) {
        if (item.id == TRANSCRIPTION) {
            presentFragment(new GigaTranscriptionSettingsActivity());
            return;
        }
        if (item.id == REDUCE_EFFECTS) {
            LiteMode.setGigaReduceEffects(!SharedSettings.gigaReduceEffects.get());
            listView.adapter.update(true);
            return;
        }
        if (item.id == RECORDING_QUALITY) {
            presentFragment(new RoundVideoSettingsActivity());
            return;
        }
        if (item.id == NEXT_CAMERA && getParentActivity() != null) {
            showDialog(new AlertDialog.Builder(getParentActivity(), getResourceProvider())
                    .setTitle(getString(R.string.GigaNextCamera))
                    .setItems(new CharSequence[] {getString(R.string.GigaCameraFront), getString(R.string.GigaCameraRear)},
                            (dialog, index) -> {
                                SharedSettings.roundVideoLastCamera.set(index == 0 ? CameraFacing.FRONT : CameraFacing.BACK);
                                listView.adapter.update(true);
                            })
                    .create());
            return;
        }
        final BooleanSetting setting;
        switch (item.id) {
            case CAMERA_MENU: setting = SharedSettings.gigaRoundCameraMenu; break;
            case ZOOM_CONTROLS: setting = SharedSettings.gigaRoundZoomControls; break;
            case REMEMBER_ZOOM: setting = SharedSettings.gigaRoundRememberZoom; break;
            default: return;
        }
        setting.set(!setting.get());
        listView.adapter.update(true);
    }
}
