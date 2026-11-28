package dev.inkora.inkora

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import androidx.fragment.app.Fragment
import androidx.fragment.app.FragmentManager
import dk.nota.flutterreadium.ReaderFontStyle
import dk.nota.flutterreadium.models.EpubReaderViewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.withContext
import org.readium.r2.navigator.epub.EpubNavigatorFragment
import org.readium.r2.navigator.epub.css.FontStyle
import org.readium.r2.navigator.epub.css.FontWeight
import org.readium.r2.navigator.preferences.FontFamily
import org.readium.r2.shared.ExperimentalReadiumApi

@OptIn(ExperimentalReadiumApi::class)
internal object EbookAuxiliaryNavigator {
    const val TAG = "inkora-auxiliary-navigator"

    fun mark(fragment: EpubNavigatorFragment) {
        fragment.arguments = Bundle().apply { putBoolean(TAG, true) }
    }

    fun owns(fragment: Fragment) = fragment.arguments?.getBoolean(TAG) == true

    suspend fun detach(
        manager: FragmentManager,
        fragment: EpubNavigatorFragment,
        root: ViewGroup,
        container: View,
    ) = withContext(NonCancellable + Dispatchers.Main) {
        // Readium launches view-lifecycle work on Main.immediate at attachment.
        // Let queued initialization finish before removing a cancelled preview.
        if (fragment.isAdded && !manager.isDestroyed) {
            manager.beginTransaction().remove(fragment).commitNowAllowingStateLoss()
        }
        root.removeView(container)
    }

    fun configuration(model: EpubReaderViewModel) = EpubNavigatorFragment.Configuration(
        shouldApplyInsetsPadding = false,
        servedAssets = listOf("flutter_assets/packages/flutter_readium/assets/.*") +
            model.fontFamilyDeclarations.flatMap { family -> family.faces.map { it.asset } },
    ).apply {
        model.fontFamilyDeclarations.forEach { family ->
            addFontFamilyDeclaration(FontFamily(family.name), family.fallbacks.map(::FontFamily)) {
                family.faces.forEach { face ->
                    addFontFace {
                        addSource(face.asset)
                        setFontStyle(if (face.style == ReaderFontStyle.ITALIC) FontStyle.ITALIC else FontStyle.NORMAL)
                        FontWeight.entries.firstOrNull { it.value == face.weight }?.let(::setFontWeight)
                            ?: setFontWeight(face.weight..face.weight)
                    }
                }
            }
        }
    }
}
