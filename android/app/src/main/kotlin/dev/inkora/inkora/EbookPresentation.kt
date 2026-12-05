package dev.inkora.inkora

import android.os.Bundle
import android.graphics.PointF
import android.view.View
import android.webkit.WebView
import android.content.pm.ApplicationInfo
import androidx.core.view.doOnNextLayout
import androidx.fragment.app.Fragment
import androidx.fragment.app.FragmentManager
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.Lifecycle
import dk.nota.flutterreadium.ReadiumReader
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.Job
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import org.readium.r2.navigator.OverflowableNavigator
import org.readium.r2.navigator.epub.EpubNavigatorFragment
import org.readium.r2.navigator.preferences.ReadingProgression
import org.readium.r2.navigator.input.InputListener
import org.readium.r2.navigator.input.KeyEvent
import org.readium.r2.navigator.input.TapEvent
import org.readium.r2.navigator.util.DirectionalNavigationAdapter
import org.readium.r2.navigator.preferences.ColumnCount
import org.readium.r2.shared.publication.Layout
import org.json.JSONObject
import org.json.JSONTokener

/** UI-only extension of the pinned navigator, including its Android touch surface. */
class EbookPresentation(
    private val activity: FlutterFragmentActivity,
    messenger: BinaryMessenger,
    private val selectingText: () -> Boolean,
) {
    private val channel = MethodChannel(messenger, "inkora/ebook_presentation")
    private var animations = true
    private var separator = false
    private var paperTexture = false
    private var dividerColor = 0xff252320.toInt()
    private var tapToTurnPages = false
    private var pageNumbers = true
    private var imageEnhancement = 0
    private var pageInsets = listOf(0, 0, 0, 0)
    private val coveredNavigators = mutableSetOf<EpubNavigatorFragment>()
    private val navigators = mutableSetOf<EpubNavigatorFragment>()
    private val jobs = mutableMapOf<EpubNavigatorFragment, Job>()
    private val dividers = mutableMapOf<EpubNavigatorFragment, EbookSpreadDivider>()
    private val curlPreviews = mutableMapOf<EpubNavigatorFragment, EbookCurlPreview>()
    private val curls = mutableMapOf<EpubNavigatorFragment, EbookPageCurl>()
    private val pagination = mutableMapOf<EpubNavigatorFragment, EbookBookPagination>()

    private val callbacks = object : FragmentManager.FragmentLifecycleCallbacks() {
        override fun onFragmentCreated(manager: FragmentManager, fragment: Fragment, state: Bundle?) {
            if (fragment !is EpubNavigatorFragment || EbookBookPagination.isCounter(fragment)) return
            navigators.add(fragment)
            pagination[fragment] = EbookBookPagination(fragment)
            // Registered during fragment creation, before the plugin's default
            // navigation adapter. Selection and unhandled gestures still fall through.
            val animated = DirectionalNavigationAdapter(
                object : OverflowableNavigator by fragment {
                    override fun goForward(animated: Boolean) =
                        curlTurn(fragment, true) || fragment.goForward(animated)
                    override fun goBackward(animated: Boolean) =
                        curlTurn(fragment, false) || fragment.goBackward(animated)
                },
                animatedTransition = true,
            )
            val instant = DirectionalNavigationAdapter(fragment, animatedTransition = false)
            fragment.addInputListener(object : InputListener {
                // Consume unhandled taps before the plugin's default edge-tap
                // adapter. Readium still owns text selection and input that
                // falls outside the page-turn gesture.
                override fun onTap(event: TapEvent) =
                    !tapToTurnPages || (if (animations) animated else instant).onTap(event)
                override fun onKey(event: KeyEvent) = (if (animations) animated else instant).onKey(event)
            })
        }

        override fun onFragmentViewCreated(manager: FragmentManager, fragment: Fragment, view: View, state: Bundle?) {
            val navigator = fragment.parentFragment as? EpubNavigatorFragment
            val parentCurl = curls[navigator]
            if (navigator != null && parentCurl != null) {
                // The pinned reflowable page fragment owns its WebView's
                // native paginator, independent of the DOM input listener.
                val webView = view.findViewById<WebView>(org.readium.r2.navigator.R.id.webView)
                if (webView != null) listenForCurlDrags(navigator, parentCurl, webView)
            }
            if (fragment is EpubNavigatorFragment && !EbookBookPagination.isCounter(fragment)) {
                dividers.remove(fragment)?.close()
                curls.remove(fragment)?.close()
                // The immediate container belongs to the pinned Readium platform view.
                // Its padding lays out the text while its overlay covers the entire paper.
                val host = view.parent as? View ?: return
                val curl = EbookPageCurl(view, host) { visible ->
                    channel.invokeMethod("curlPaperVisible", visible)
                }
                curls[fragment] = curl
                applyPageInsets(fragment, curl)
                listenForCurlDrags(fragment, curl, host, marginContent = view)
                curlPreviews.remove(fragment)?.clear()
                val counter = pagination.getOrPut(fragment) { EbookBookPagination(fragment) }
                curlPreviews[fragment] = EbookCurlPreview(
                    fragment,
                    counter.auxiliarySlot,
                    curl::frame,
                    { paperTexture },
                    { applyPageStyles(it) },
                ) { curls[fragment]?.previewReady() }
                dividers[fragment] = EbookSpreadDivider(view) {
                    if (fragment.isAdded && fragment.isResumed) {
                        fragment.lifecycleScope.launch {
                            warmCurlPreview(fragment)
                            refreshDivider(fragment)
                            channel.invokeMethod("paginationChanged", null)
                        }
                        pagination[fragment]?.invalidate()
                    }
                }
            }
        }

        override fun onFragmentViewDestroyed(manager: FragmentManager, fragment: Fragment) {
            if (fragment.parentFragment in curls) {
                fragment.view?.findViewById<WebView>(org.readium.r2.navigator.R.id.webView)?.setOnTouchListener(null)
            }
            if (fragment is EpubNavigatorFragment) {
                dividers.remove(fragment)?.close()
                curls.remove(fragment)?.close()
                curlPreviews.remove(fragment)?.clear()
                coveredNavigators.remove(fragment)
            }
        }

        override fun onFragmentResumed(manager: FragmentManager, fragment: Fragment) {
            if (fragment is EpubNavigatorFragment) warmCurlPreview(fragment)
        }

        override fun onFragmentStarted(manager: FragmentManager, fragment: Fragment) {
            if (fragment !is EpubNavigatorFragment || EbookBookPagination.isCounter(fragment)) return
            jobs.remove(fragment)?.cancel()
            jobs[fragment] = fragment.lifecycleScope.launch {
                combine(
                    fragment.currentLocator
                        .onEach { warmCurlPreview(fragment) }
                        .map { it.href }.distinctUntilChanged(),
                    fragment.settings,
                ) { href, layout -> href to layout }.collect {
                    pagination[fragment]?.invalidate()
                    applyDivider(fragment)
                }
            }
        }

        override fun onFragmentStopped(manager: FragmentManager, fragment: Fragment) {
            if (fragment is EpubNavigatorFragment) {
                jobs.remove(fragment)?.cancel()
                dividers[fragment]?.show(false)
                curls[fragment]?.cancel()
                curlPreviews[fragment]?.clear()
                pagination[fragment]?.stop()
            }
        }

        override fun onFragmentDestroyed(manager: FragmentManager, fragment: Fragment) {
            if (fragment is EpubNavigatorFragment) {
                jobs.remove(fragment)?.cancel()
                dividers.remove(fragment)?.close()
                pagination.remove(fragment)?.clear()
                curls.remove(fragment)?.close()
                curlPreviews.remove(fragment)?.clear()
            }
            navigators.remove(fragment)
        }
    }

    init {
        activity.supportFragmentManager.registerFragmentLifecycleCallbacks(callbacks, true)
        channel.setMethodCallHandler { call, result ->
            val args = call.arguments as? Map<*, *>
            when (call.method) {
                "paperTile" -> activity.lifecycleScope.launch {
                    try { result.success(EbookPaperTexture.bytes(activity)) }
                    catch (error: CancellationException) { throw error }
                    catch (error: Exception) {
                        if (activity.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0) {
                            android.util.Log.w("InkoraPaper", "Paper texture preparation failed", error)
                        }
                        result.error("paper_texture", "Unable to prepare paper texture.", null)
                    }
                }
                "trimMemory" -> {
                    EbookPaperTexture.trimMemory()
                    pagination.values.forEach { it.clear() }
                    curls.values.forEach { it.cancel() }
                    curlPreviews.values.forEach { it.clear() }
                    result.success(null)
                }
                "cancelTurn" -> {
                    curls.values.forEach { it.cancel() }
                    curlPreviews.values.forEach { it.clear() }
                    result.success(null)
                }
                "readerActive" -> {
                    val active = call.arguments as? Boolean
                    if (active == null) {
                        result.error("invalid_argument", "Expected an activity boolean.", null)
                    } else {
                        for (navigator in navigators) {
                            if (active) {
                                coveredNavigators.remove(navigator)
                                warmCurlPreview(navigator)
                            } else {
                                coveredNavigators.add(navigator)
                                curls[navigator]?.cancel()
                                curlPreviews[navigator]?.clear()
                            }
                        }
                        result.success(null)
                    }
                }
                "pageInsets" -> {
                    val values = call.arguments as? List<*>
                    if (values?.size != 4 || values.any { it !is Int || it < 0 }) {
                        result.error("invalid_argument", "Expected four physical page insets.", null)
                    } else {
                        pageInsets = values.filterIsInstance<Int>()
                        curls.forEach { (navigator, curl) -> applyPageInsets(navigator, curl) }
                        result.success(null)
                    }
                }
                "configure" -> {
                    val animationValue = args?.get("animations") as? Boolean
                    val separatorValue = args?.get("separator") as? Boolean
                    val tapValue = args?.get("tapToTurnPages") as? Boolean ?: false
                    val imageValue = (args?.get("imageEnhancement") as? Number)?.toInt() ?: 0
                    if (animationValue == null || separatorValue == null || imageValue !in 0..3) {
                        result.error("invalid_argument", "Expected presentation booleans.", null)
                    } else {
                        animations = animationValue
                        if (!animations) {
                            curls.values.forEach { it.cancel() }
                            curlPreviews.values.forEach { it.clear() }
                        }
                        separator = separatorValue
                        paperTexture = args?.get("paperTexture") as? Boolean ?: false
                        pageNumbers = args?.get("pageNumbers") as? Boolean ?: true
                        if (!pageNumbers) pagination.values.forEach { it.clear() }
                        dividerColor = (args?.get("dividerColor") as? Number)?.toInt() ?: 0xff252320.toInt()
                        tapToTurnPages = tapValue
                        imageEnhancement = imageValue
                        // Reply once the state is recorded. Page styling runs
                        // JavaScript in each navigator and can wait on WebView
                        // work; Dart serializes engine calls behind this reply.
                        result.success(true)
                        activity.lifecycleScope.launch {
                            navigators.toList().forEach { applyDivider(it) }
                        }
                    }
                }
                "turn" -> {
                    val forward = args?.get("forward") as? Boolean
                    val animate = args?.get("animated") as? Boolean
                    if (forward == null || animate == null) {
                        result.error("invalid_argument", "Expected navigation booleans.", null)
                    } else {
                        val navigator = navigators.firstOrNull { it.isResumed }
                        if (animate && navigator != null && curlTurn(navigator, forward)) {
                            result.success(true)
                        } else activity.lifecycleScope.launch {
                            try {
                                navigate(forward, animate && animations)
                                result.success(true)
                            } catch (_: Exception) {
                                result.error("ebook_navigation", "Unable to turn the page.", null)
                            }
                        }
                    }
                }
                "pagination" -> activity.lifecycleScope.launch {
                    val navigator = navigators.firstOrNull { it.isResumed }
                    try { result.success(if (pageNumbers) pagination[navigator]?.snapshot()?.toString() else null) }
                    catch (_: CancellationException) { result.success(null) }
                    catch (_: Exception) { result.success(null) }
                }
                // Fixed scalar geometry for native debug verification; never
                // exposes document text or accepts an executable argument.
                "layout" -> {
                    if (activity.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE == 0) {
                        result.notImplemented()
                    } else activity.lifecycleScope.launch {
                        try {
                            val raw = ReadiumReader.epubEvaluateJavascript(
                                EbookLayoutProbe.SCRIPT
                            )
                            val decoded = JSONTokener(raw ?: "null").nextValue()
                            val probe = if (decoded is String) JSONObject(decoded) else decoded as JSONObject
                            EbookLayoutProbe.annotate(
                                probe,
                                pagination.entries.firstOrNull { it.key.isResumed }?.value,
                                curls.entries.firstOrNull { it.key.isResumed }?.value,
                                curlPreviews.entries.firstOrNull { it.key.isResumed }?.value,
                                dividers.entries.firstOrNull { it.key.isResumed }?.value,
                            )
                            result.success(probe.toString())
                        } catch (_: Exception) { result.success(null) }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun applyPageInsets(navigator: EpubNavigatorFragment, curl: EbookPageCurl) {
        val host = curl.host
        val (left, top, right, bottom) = pageInsets
        if (host.paddingLeft == left && host.paddingTop == top &&
            host.paddingRight == right && host.paddingBottom == bottom) return
        curl.cancel()
        host.setPadding(left, top, right, bottom)
        host.doOnNextLayout {
            host.post {
                if (curls[navigator] === curl && navigator.isResumed) warmCurlPreview(navigator)
            }
        }
    }

    private fun listenForCurlDrags(
        navigator: EpubNavigatorFragment,
        curl: EbookPageCurl,
        surface: View,
        marginContent: View? = null,
    ) {
        surface.setOnTouchListener(
            EbookCurlTouchListener(surface, curl, marginContent, { canCurl(navigator) }, selectingText) { grab, dx, dy ->
                beginCurlDrag(navigator, curl, grab, dx, dy)
            },
        )
    }

    private fun canCurl(navigator: EpubNavigatorFragment): Boolean =
        EbookPageCurl.supported && animations && navigator.isResumed && navigator !in coveredNavigators &&
            !navigator.settings.value.scroll && !navigator.settings.value.verticalText &&
            ReadiumReader.currentPublication?.metadata?.layout != Layout.FIXED

    private fun warmCurlPreview(navigator: EpubNavigatorFragment) {
        val preview = curlPreviews[navigator] ?: return
        if (canCurl(navigator)) {
            preview.styleChanged(listOf(paperTexture, imageEnhancement))
            preview.warm()
        } else {
            preview.clear()
        }
    }

    private fun curlTurn(navigator: EpubNavigatorFragment, forward: Boolean): Boolean {
        if (!canCurl(navigator)) return false
        val curl = curls[navigator] ?: return false
        if (curl.busy) return true
        val rtl = navigator.settings.value.readingProgression == ReadingProgression.RTL
        val side = if (forward != rtl) 1 else -1
        if (!startCurl(navigator, curl, side, null, forward)) return false
        curl.release(true)
        return true
    }

    private fun beginCurlDrag(navigator: EpubNavigatorFragment, curl: EbookPageCurl, grab: PointF, dx: Float, dy: Float): Boolean {
        if (curl.busy) return false
        val frame = curl.frame() ?: return false
        val edge = maxOf(frame.width * .28f, frame.left.toFloat(), (frame.width - frame.left - frame.contentWidth).toFloat())
        val side = if (dx < 0) 1 else -1
        val fromEdge = if (side > 0) grab.x >= frame.width - edge else grab.x <= edge
        if (!fromEdge) {
            curl.ignoredCenterDrags++
            return false
        }
        val rtl = navigator.settings.value.readingProgression == ReadingProgression.RTL
        if (!startCurl(navigator, curl, side, grab, (side > 0) != rtl)) return false
        curl.move(dx, dy)
        return true
    }

    private fun startCurl(
        navigator: EpubNavigatorFragment,
        curl: EbookPageCurl,
        side: Int,
        grab: PointF?,
        forward: Boolean,
    ): Boolean {
        val paper = navigator.settings.value.backgroundColor?.int ?: 0xfff3eee3.toInt()
        val preview = curlPreviews[navigator]
        if (preview?.boundary(forward) == true) return false
        preview?.warm(forward)
        return curl.start(side, grab, paper, paperTexture, { preview?.bitmap(forward) }, { preview?.currentBitmap() }) { finished ->
            navigator.lifecycleScope.launch {
                try {
                    if (!navigator.isResumed) return@launch
                    val origin = navigator.currentLocator.value
                    navigate(forward, animated = false)
                    if (finished != null) {
                        // Hold the already rendered destination while Readium lands on it.
                        withTimeoutOrNull(650) { navigator.currentLocator.first { it != origin } }
                    }
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (_: Exception) { /* Navigator may have closed during the turn. */ }
                finally {
                    finished?.invoke()
                }
            }
        }
    }

    private suspend fun navigate(forward: Boolean, animated: Boolean) {
        if (forward) ReadiumReader.epubGoForward(animated)
        else ReadiumReader.epubGoBackward(animated)
    }

    private suspend fun applyDivider(navigator: EpubNavigatorFragment) {
        try {
            if (!applyPageStyles(navigator)) return
            refreshDivider(navigator)
            warmCurlPreview(navigator)
            if (navigator.isResumed) channel.invokeMethod("paginationChanged", null)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) { /* A resource or navigator may be closing. */ }
    }

    private suspend fun applyPageStyles(navigator: EpubNavigatorFragment): Boolean {
        if (!navigator.isAdded) return false
        // Remove column rules at clipped pagination edges. The only line is
        // native page-attached geometry outside HTML pagination.
        val selectedPaper = paperTexture
        val paper = if (selectedPaper) EbookPaperTexture.url(activity) else null
        if (!navigator.isAdded || selectedPaper != paperTexture) return false
        navigator.evaluateJavascript(EbookPageStyles.script(paper, imageEnhancement))
        return true
    }

    private suspend fun refreshDivider(navigator: EpubNavigatorFragment) {
        val divider = dividers[navigator] ?: return
        divider.color = dividerColor
        val curl = curls[navigator]
        if (!navigator.isAdded || navigator.settings.value.scroll ||
            navigator.settings.value.columnCount == ColumnCount.ONE) {
            curl?.columns = 1
            if (navigator.settings.value.scroll) curl?.cancel()
            divider.show(false)
            return
        }
        if (!separator && !canCurl(navigator)) {
            divider.show(false)
            return
        }
        try {
            val columns = navigator.evaluateJavascript("getComputedStyle(document.documentElement).columnCount")
                ?.trim('"')?.toIntOrNull() ?: 1
            if (dividers[navigator] === divider) {
                curl?.columns = columns
                divider.show(columns > 1 && separator && navigator.isAdded &&
                    navigator.lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED) &&
                    !navigator.settings.value.scroll && navigator.settings.value.columnCount != ColumnCount.ONE)
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) { divider.show(false) }
    }

    fun close() {
        activity.supportFragmentManager.unregisterFragmentLifecycleCallbacks(callbacks)
        jobs.values.forEach { it.cancel() }
        jobs.clear()
        pagination.values.forEach { it.clear() }
        pagination.clear()
        navigators.clear()
        coveredNavigators.clear()
        dividers.values.forEach { it.close() }
        dividers.clear()
        curls.values.forEach { it.close() }
        curls.clear()
        curlPreviews.values.forEach { it.clear() }
        curlPreviews.clear()
        EbookPaperTexture.trimMemory()
    }
}
