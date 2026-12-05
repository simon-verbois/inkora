package dev.inkora.inkora

import org.json.JSONObject

/**
 * Debug-only layout probe: fixed scalar geometry for native verification.
 * Never exposes document text or accepts an executable argument.
 */
internal object EbookLayoutProbe {
    val SCRIPT = """(() => {
          const root = document.documentElement, style = getComputedStyle(root);
          const body = getComputedStyle(document.body);
          const middle = innerWidth / 2;
          const nodes = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
          let node, scanned = 0, crossingLines = 0, firstText = null;
          while (scanned++ < 300 && (node = nodes.nextNode())) {
            if (!node.textContent.trim()) continue;
            const range = document.createRange(); range.selectNodeContents(node);
            for (const rect of range.getClientRects()) {
              if (!firstText && rect.width > 0 && rect.height > 0) firstText = [rect.x,rect.y,rect.width,rect.height];
              if (rect.width > 0 && rect.left < middle - 1 && rect.right > middle + 1) crossingLines++;
            }
          }
          return JSON.stringify({backgroundColor:style.backgroundColor,textColor:body.color,paperBackgroundSize:style.backgroundSize,paperTexture:!!document.getElementById('inkora-paper-style'),paperImage:getComputedStyle(root).backgroundImage.includes('data:image/png'),devicePixelRatio,visualScale:visualViewport?.scale ?? 1,rootTransform:style.transform,bodyTransform:body.transform,textRendering:body.textRendering,rootZoom:style.zoom,firstText,fontsLoaded:document.fonts.status === 'loaded',fontFamily:body.fontFamily,fontSize:parseFloat(body.fontSize),loadedFontFamilies:Array.from(document.fonts).filter(face => face.status === 'loaded').slice(0,32).map(face => face.family),lateLayoutStyle:!!document.getElementById('inkora-spread-style'),columns:style.columnCount,rule:style.columnRuleStyle,width:style.columnRuleWidth,paddingLeft:body.paddingLeft,paddingRight:body.paddingRight,crossingLines,scrollX,hasTextSelection:!!window.getSelection()?.toString(),viewportWidth:innerWidth,viewportHeight:innerHeight,enhancedImages:document.querySelectorAll('.inkora-enhanced-image').length});
        })()"""

    /** Adds native curl, pagination, divider and paper metrics to [probe]. */
    fun annotate(
        probe: JSONObject,
        counter: EbookBookPagination?,
        curl: EbookPageCurl?,
        preview: EbookCurlPreview?,
        divider: EbookSpreadDivider?,
    ) {
        curl?.frame()?.let { frame ->
            probe.put("paperSize", org.json.JSONArray(listOf(frame.width, frame.height)))
            probe.put("paperContent", org.json.JSONArray(listOf(frame.left, frame.top, frame.contentWidth, frame.contentHeight)))
        }
        probe.put("curlCaptures", curl?.captures ?: 0)
        probe.put("curlPreviewReady", preview?.bitmap(true) != null)
        probe.put("curlCurrentReady", preview?.currentBitmap() != null)
        probe.put("curlPreviewsRendered", preview?.rendered ?: 0)
        probe.put("curlUnderlayFrames", curl?.underlayFrames ?: 0)
        probe.put("curlVersoFrames", curl?.versoFrames ?: 0)
        probe.put("curlRenderedFrames", curl?.renderedFrames ?: 0)
        probe.put("curlDiagonalFrames", curl?.diagonalFrames ?: 0)
        probe.put("curlIgnoredCenterDrags", curl?.ignoredCenterDrags ?: 0)
        probe.put("curlReleaseProgress", curl?.lastDragReleaseProgress ?: 0f)
        probe.put("curlReleaseVerticalTangent", curl?.lastDragVerticalTangent ?: 0f)
        probe.put("curlActive", curl?.busy == true)
        probe.put("paginationCalculations", counter?.calculations ?: 0)
        probe.put("paginationResourcesMeasured", counter?.resourcesMeasured ?: 0)
        probe.put("paginationActiveResources", counter?.activeResources ?: 0)
        val visible = divider != null && divider.alpha > 0 && divider.segments.isNotEmpty()
        val scale = if (divider == null || divider.view.width == 0) 0.0
            else probe.optDouble("viewportWidth") / divider.view.width
        probe.put("dividerCount", if (visible) divider!!.segments.size else 0)
        probe.put("dividerAlpha", divider?.alpha ?: 0)
        probe.put("dividerGradientBuilds", divider?.gradientBuilds ?: 0)
        probe.put("paperTileWidth", EbookPaperTexture.tileWidth)
        probe.put("paperTileHeight", EbookPaperTexture.tileHeight)
        probe.put("paperEncodedLength", EbookPaperTexture.encodedLength)
        probe.put("paperDecodeCount", EbookPaperTexture.decodeCount)
        probe.put("dividerColor", divider?.color?.toLong()?.and(0xffffffffL) ?: 0)
        probe.put("dividerSegments", org.json.JSONArray(divider?.segments?.map { listOf(it.left * scale, it.top * scale, it.width() * scale, it.height() * scale) } ?: emptyList<List<Double>>()))
        probe.put("dividerVisible", visible)
        probe.put("dividerLeft", (divider?.segments?.firstOrNull()?.left ?: 0) * scale)
        probe.put("dividerWidth", (divider?.segments?.firstOrNull()?.width() ?: 0) * scale)
        probe.put("dividerHeight", (divider?.segments?.firstOrNull()?.height() ?: 0) * scale)
    }
}
