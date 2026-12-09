package org.telegram.ui.Dictation;

import android.content.Context;
import android.view.View;

import org.telegram.messenger.R;
import org.telegram.ui.Components.RecyclerListView;
import org.telegram.ui.Components.UItem;
import org.telegram.ui.Components.UniversalAdapter;
import org.telegram.ui.Components.UniversalFragment;
import org.telegram.utils.settings.SharedSettings;

import java.util.ArrayList;

import static org.telegram.messenger.LocaleController.getString;

public final class GigaTranscriptionSettingsActivity extends UniversalFragment {
    private static final int TELEGRAM = 1;
    private static final int GIGAAM = 2;
    private static final int MODEL = 3;
    private static final int TELEGRAM_SETTINGS = 4;
    private final Runnable onModelChanged = () -> listView.adapter.update(true);

    @Override
    protected boolean useSimpleActionBar() {
        return true;
    }

    @Override
    public boolean isSupportEdgeToEdge() {
        return true;
    }

    @Override
    protected RecyclerListView getListViewForSimpleGlass() {
        return listView;
    }

    @Override
    protected CharSequence getTitle() {
        return getString(R.string.GigaTranscription);
    }

    @Override
    public View createView(Context context) {
        setHasOwnBackground(true);
        View view = super.createView(context);
        listView.setSections();
        listView.setSectionsDrawBackground(true);
        GigaAm.addListener(onModelChanged);
        return view;
    }

    @Override
    public void onFragmentDestroy() {
        GigaAm.removeListener(onModelChanged);
        super.onFragmentDestroy();
    }

    @Override
    protected void fillItems(ArrayList<UItem> items, UniversalAdapter adapter) {
        boolean giga = GigaAm.selected();
        items.add(UItem.asHeader(getString(R.string.GigaTranscriptionEngine)));
        items.add(UItem.asRadio(TELEGRAM, "Telegram").setChecked(!giga));
        items.add(UItem.asRadio(GIGAAM, "GigaAM").setChecked(giga));
        items.add(UItem.asShadow(getString(giga ? R.string.GigaTranscriptionOffline : R.string.GigaTranscriptionTelegram)));
        if (giga) {
            int state = GigaAm.isReady() ? R.string.GigaModelReady :
                    GigaAm.isDownloading() ? R.string.GigaModelDownloading :
                    GigaAm.didDownloadFail() ? R.string.GigaModelRetry : R.string.GigaModelDownload;
            items.add(UItem.asButton(MODEL, getString(state)));
        } else {
            items.add(UItem.asButton(TELEGRAM_SETTINGS, getString(R.string.SpeechToTextPageTitle)));
        }
    }

    @Override
    protected void onClick(UItem item, View view, int position, float x, float y) {
        switch (item.id) {
            case GIGAAM:
            case TELEGRAM:
                SharedSettings.gigaTranscriptionEngine.set(item.id == GIGAAM ? GigaAm.Engine.GIGAAM : GigaAm.Engine.TELEGRAM);
                listView.adapter.update(true);
                break;
            case MODEL:
                GigaAm.download();
                break;
            case TELEGRAM_SETTINGS:
                presentFragment(new SpeechSettingsActivity());
                break;
        }
    }

    @Override
    protected boolean onLongClick(UItem item, View view, int position, float x, float y) {
        return false;
    }
}
