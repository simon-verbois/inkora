package dev.inkora.inkora

import android.os.Bundle
import android.view.View
import android.content.pm.ApplicationInfo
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
import kotlinx.coroutines.launch
import org.readium.r2.navigator.epub.EpubNavigatorFragment
import org.readium.r2.navigator.input.InputListener
import org.readium.r2.navigator.input.KeyEvent
import org.readium.r2.navigator.input.TapEvent
import org.readium.r2.navigator.util.DirectionalNavigationAdapter
import org.readium.r2.navigator.preferences.ColumnCount
import org.json.JSONObject
import org.json.JSONTokener

/** UI-only extension of the pinned navigator: page insets, divider, page styles and counters. */
class EbookPresentation(
    private val activity: FlutterFragmentActivity,
    messenger: BinaryMessenger,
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
    private val navigators = mutableSetOf<EpubNavigatorFragment>()
    private val jobs = mutableMapOf<EpubNavigatorFragment, Job>()
    private val dividers = mutableMapOf<EpubNavigatorFragment, EbookSpreadDivider>()
    private val hosts = mutableMapOf<EpubNavigatorFragment, View>()
    private val pagination = mutableMapOf<EpubNavigatorFragment, EbookBookPagination>()

    private val callbacks = object : FragmentManager.FragmentLifecycleCallbacks() {
        override fun onFragmentCreated(manager: FragmentManager, fragment: Fragment, state: Bundle?) {
            if (fragment !is EpubNavigatorFragment || EbookBookPagination.isCounter(fragment)) return
            navigators.add(fragment)
            pagination[fragment] = EbookBookPagination(fragment)
            // Registered during fragment creation, before the plugin's default
            // navigation adapter. Selection and unhandled gestures still fall through.
            val animated = DirectionalNavigationAdapter(fragment, animatedTransition = true)
            val instant = DirectionalNavigationAdapter(fragment, animatedTransition = false)
            fragment.addInputListener(object : InputListener {
                // With tap-to-turn off, the plugin's own edge-tap adapter must not
                // turn the page, so this listener consumes the tap and asks Dart to
                // toggle the reading controls itself. With it on, a tap that is not
                // a page turn falls through and the plugin toggles the controls.
                // Readium still owns text selection and links.
                override fun onTap(event: TapEvent): Boolean {
                    if (!tapToTurnPages) {
                        channel.invokeMethod("tap", null)
                        return true
                    }
                    return (if (animations) animated else instant).onTap(event)
                }
                override fun onKey(event: KeyEvent) = (if (animations) animated else instant).onKey(event)
            })
        }

        override fun onFragmentViewCreated(manager: FragmentManager, fragment: Fragment, view: View, state: Bundle?) {
            if (fragment is EpubNavigatorFragment && !EbookBookPagination.isCounter(fragment)) {
                dividers.remove(fragment)?.close()
                hosts.remove(fragment)
                // The immediate container belongs to the pinned Readium platform view.
                // Its padding lays out the text inside the page margins.
                (view.parent as? View)?.let { host ->
                    hosts[fragment] = host
                    applyPageInsets(host)
                }
                dividers[fragment] = EbookSpreadDivider(view) {
                    if (fragment.isAdded && fragment.isResumed) {
                        fragment.lifecycleScope.launch {
                            refreshDivider(fragment)
                            channel.invokeMethod("paginationChanged", null)
                        }
                        pagination[fragment]?.invalidate()
                    }
                }
            }
        }

        override fun onFragmentViewDestroyed(manager: FragmentManager, fragment: Fragment) {
            if (fragment is EpubNavigatorFragment) {
                dividers.remove(fragment)?.close()
                hosts.remove(fragment)
            }
        }

        override fun onFragmentStarted(manager: FragmentManager, fragment: Fragment) {
            if (fragment !is EpubNavigatorFragment || EbookBookPagination.isCounter(fragment)) return
            jobs.remove(fragment)?.cancel()
            jobs[fragment] = fragment.lifecycleScope.launch {
                combine(
                    fragment.currentLocator.map { it.href }.distinctUntilChanged(),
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
                pagination[fragment]?.stop()
            }
        }

        override fun onFragmentDestroyed(manager: FragmentManager, fragment: Fragment) {
            if (fragment is EpubNavigatorFragment) {
                jobs.remove(fragment)?.cancel()
                dividers.remove(fragment)?.close()
                pagination.remove(fragment)?.clear()
                hosts.remove(fragment)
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
                    result.success(null)
                }
                "pageInsets" -> {
                    val values = call.arguments as? List<*>
                    if (values?.size != 4 || values.any { it !is Int || it < 0 }) {
                        result.error("invalid_argument", "Expected four physical page insets.", null)
                    } else {
                        pageInsets = values.filterIsInstance<Int>()
                        hosts.values.forEach { applyPageInsets(it) }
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
                        activity.lifecycleScope.launch {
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
                            val resumed = navigators.firstOrNull { it.isResumed }
                            EbookLayoutProbe.annotate(
                                probe,
                                pagination[resumed],
                                dividers[resumed],
                                hosts[resumed],
                                resumed?.view,
                            )
                            result.success(probe.toString())
                        } catch (_: Exception) { result.success(null) }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun applyPageInsets(host: View) {
        val (left, top, right, bottom) = pageInsets
        if (host.paddingLeft == left && host.paddingTop == top &&
            host.paddingRight == right && host.paddingBottom == bottom) return
        host.setPadding(left, top, right, bottom)
    }

    private suspend fun navigate(forward: Boolean, animated: Boolean) {
        if (forward) ReadiumReader.epubGoForward(animated)
        else ReadiumReader.epubGoBackward(animated)
    }

    private suspend fun applyDivider(navigator: EpubNavigatorFragment) {
        try {
            if (!applyPageStyles(navigator)) return
            refreshDivider(navigator)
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
        if (!navigator.isAdded || navigator.settings.value.scroll ||
            navigator.settings.value.columnCount == ColumnCount.ONE || !separator) {
            divider.show(false)
            return
        }
        try {
            val columns = navigator.evaluateJavascript("getComputedStyle(document.documentElement).columnCount")
                ?.trim('"')?.toIntOrNull() ?: 1
            if (dividers[navigator] === divider) {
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
        dividers.values.forEach { it.close() }
        dividers.clear()
        hosts.clear()
        EbookPaperTexture.trimMemory()
    }
}
