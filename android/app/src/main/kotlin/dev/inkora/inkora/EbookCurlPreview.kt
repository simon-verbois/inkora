package dev.inkora.inkora

import android.graphics.Bitmap
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.lifecycle.lifecycleScope
import dk.nota.flutterreadium.FlutterEpubPreferences
import dk.nota.flutterreadium.ReadiumReader
import dk.nota.flutterreadium.fragments.EpubReaderFragment
import dk.nota.flutterreadium.models.EpubReaderViewModel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import org.json.JSONObject
import org.json.JSONTokener
import org.readium.r2.navigator.epub.EpubNavigatorFragment
import org.readium.r2.shared.ExperimentalReadiumApi
import org.readium.r2.shared.publication.Layout
import org.readium.r2.shared.publication.Locator

/** Adjacent spreads rendered by a detached-from-progress Readium navigator. */
@OptIn(ExperimentalReadiumApi::class)
internal class EbookCurlPreview(
    private val visible: EpubNavigatorFragment,
    private val auxiliarySlot: Mutex,
    private val frame: () -> EbookPaperFrame?,
    private val textured: () -> Boolean,
    private val prepareAppearance: suspend (EpubNavigatorFragment) -> Unit,
    private val changed: () -> Unit,
) {
    private data class Key(
        val locator: Locator,
        val frame: EbookPaperFrame,
        val preferences: FlutterEpubPreferences,
        val style: List<Any>,
    )
    private data class Page(val url: String, val x: Int)
    private data class Neighbor(val bitmap: Bitmap?, val boundary: Boolean = false)
    private var key: Key? = null
    private var style: List<Any> = emptyList()
    private var job: Job? = null
    private var first = true
    private val neighbors = mutableMapOf<Boolean, Neighbor>()

    /** The settled live sheet, captured while idle so a turn can reuse it. */
    private var currentSheet: Bitmap? = null
    var rendered = 0
        private set

    private fun model() = (visible.parentFragment as? EpubReaderFragment)?.vm as? EpubReaderViewModel

    private fun current(): Key? {
        val preferences = model()?.preferences ?: return null
        if (!visible.isResumed) return null
        return Key(visible.currentLocator.value, frame() ?: return null, preferences, style)
    }

    fun styleChanged(value: List<Any>) {
        if (style == value) return
        style = value
        clear()
    }

    fun bitmap(forward: Boolean): Bitmap? = if (key == current()) neighbors[forward]?.bitmap else null
    fun boundary(forward: Boolean): Boolean = key == current() && neighbors[forward]?.boundary == true

    /** A warmed capture of the page that is currently on screen, if still valid. */
    fun currentBitmap(): Bitmap? = if (key == current()) currentSheet else null

    fun warm(forward: Boolean = true) {
        val requested = current() ?: return
        if (key != requested) {
            clear()
            key = requested
        }
        if (neighbors.containsKey(forward) && neighbors.containsKey(!forward)) return
        if (job?.isActive == true && (first == forward || neighbors.containsKey(forward))) return
        job?.cancel()
        first = forward
        job = visible.lifecycleScope.launch {
            // A covered or rapidly turning page should not start speculative layout.
            delay(85)
            if (key != requested || current() != requested) return@launch
            try {
                auxiliarySlot.withLock {
                    if (key == requested && current() == requested) prepare(requested, forward)
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                // A closing, unready or unsupported publication keeps native navigation.
            }
        }
    }

    private suspend fun prepare(requested: Key, priority: Boolean) {
        val root = visible.view as? ViewGroup ?: return
        val model = model() ?: return
        val publication = ReadiumReader.currentPublication ?: return
        // Fixed-layout spreads can use multiple WebViews with different viewport origins.
        if (publication.metadata.layout == Layout.FIXED) return
        val factory = model.navigatorFactory ?: return
        val livePage = withTimeoutOrNull(800) { page(visible) } ?: return
        // Capture the settled live sheet while idle so a programmatic turn can
        // reuse it instead of drawing the whole page at turn start.
        if (currentSheet == null) {
            val live = visible.view
            if (live != null) {
                val paper = visible.settings.value.backgroundColor?.int ?: 0xfff3eee3.toInt()
                currentSheet = requested.frame.capture(live, paper, textured())
            }
        }
        val css = JSONObject(requested.preferences.toCustomCssVariables()).toString()
        val container = FrameLayout(root.context).apply {
            id = View.generateViewId()
            tag = EbookAuxiliaryNavigator.TAG
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
            descendantFocusability = ViewGroup.FOCUS_BLOCK_DESCENDANTS
            translationX = -2f * requested.frame.contentWidth
        }
        val navigator = factory.createFragmentFactory(
            initialLocator = requested.locator,
            initialPreferences = requested.preferences.toEpubPreferences(),
            configuration = EbookAuxiliaryNavigator.configuration(model),
        ).instantiate(root.context.classLoader, EpubNavigatorFragment::class.java.name) as EpubNavigatorFragment
        EbookAuxiliaryNavigator.mark(navigator)
        val manager = visible.childFragmentManager
        root.addView(container, ViewGroup.LayoutParams(requested.frame.contentWidth, requested.frame.contentHeight))
        try {
            manager.beginTransaction().add(container.id, navigator).commitNow()
            for (forward in listOf(priority, !priority)) {
                if (key != requested || current() != requested) break
                if (neighbors.containsKey(forward)) continue
                val neighbor = withTimeoutOrNull(2800) {
                    if (navigator.currentLocator.value.href != requested.locator.href) {
                        if (!navigator.go(requested.locator, animated = false)) return@withTimeoutOrNull null
                    }
                    waitFor(navigator) { it.url == livePage.url }
                    navigator.evaluateJavascript("readium.setCSSProperties($css); window.scrollTo(${livePage.x}, 0);")
                    val start = waitFor(navigator) { it == livePage }
                    val moved = if (forward) navigator.goForward(animated = false) else navigator.goBackward(animated = false)
                    if (!moved) return@withTimeoutOrNull Neighbor(null, boundary = true)
                    val destination = waitFor(navigator) { it != start }
                    if (destination.url != start.url) {
                        navigator.evaluateJavascript("readium.setCSSProperties($css);")
                    }
                    prepareAppearance(navigator)
                    // Give the auxiliary view a completed layout/draw after its final scroll.
                    delay(45)
                    if (page(navigator) == start) return@withTimeoutOrNull null
                    val view = navigator.view ?: return@withTimeoutOrNull null
                    if (view.width != requested.frame.contentWidth || view.height != requested.frame.contentHeight) return@withTimeoutOrNull null
                    val paper = navigator.settings.value.backgroundColor?.int ?: 0xfff3eee3.toInt()
                    Neighbor(requested.frame.capture(view, paper, textured()))
                } ?: continue
                if (key != requested || current() != requested) break
                neighbors[forward] = neighbor
                if (neighbor.bitmap != null) rendered++
                changed()
            }
        } finally {
            EbookAuxiliaryNavigator.detach(manager, navigator, root, container)
        }
    }

    private suspend fun waitFor(navigator: EpubNavigatorFragment, predicate: (Page) -> Boolean): Page {
        while (true) {
            val page = page(navigator)
            if (page != null && predicate(page)) return page
            delay(35)
        }
    }

    private suspend fun page(navigator: EpubNavigatorFragment): Page? {
        val raw = navigator.evaluateJavascript(
            """(() => {
                if (typeof readium === 'undefined' || document.readyState !== 'complete' ||
                    document.fonts.status !== 'loaded' || innerWidth === 0) return null;
                return JSON.stringify({url:location.pathname,x:Math.round(window.scrollX)});
            })()""",
        ) ?: return null
        val value = JSONTokener(raw).nextValue() as? String ?: return null
        val json = JSONObject(value)
        return Page(json.getString("url"), json.getInt("x"))
    }

    fun clear() {
        job?.cancel()
        job = null
        key = null
        // An in-flight curl may still be drawing the same immutable bitmaps.
        neighbors.clear()
        currentSheet = null
    }
}
