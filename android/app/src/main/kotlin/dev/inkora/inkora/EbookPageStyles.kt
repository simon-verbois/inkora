package dev.inkora.inkora

import org.json.JSONObject

/**
 * Page DOM styling applied after Readium lays out a resource: optional paper
 * texture, removal of clipped column rules, and bounded image sharpening.
 * Text geometry belongs to the initial Readium preferences.
 */
internal object EbookPageStyles {
    /** [paper] is the texture data URL, or null for a plain background. */
    fun script(paper: String?, imageEnhancement: Int): String {
        val paperCSS = if (paper == null) "" else "html{background-image:url(\"$paper\")!important;background-repeat:repeat!important;background-size:calc(${EbookPaperTexture.tileWidth}px / var(--inkora-paper-dpr, 1)) calc(${EbookPaperTexture.tileHeight}px / var(--inkora-paper-dpr, 1))!important}body{background-color:transparent!important}"
        val amount = doubleArrayOf(0.0, 0.2, 0.45, 0.7)[imageEnhancement]
        val kernel = "0 ${-amount} 0 ${-amount} ${1 + 4 * amount} ${-amount} 0 ${-amount} 0"
        return """(() => {
      const root = document.documentElement;
      root.style.setProperty('--inkora-paper-dpr', String(devicePixelRatio));
      document.getElementById('inkora-paper-style')?.remove();
      if (${paper != null}) {
        const paper = document.createElement('style');
        paper.id = 'inkora-paper-style';
        paper.textContent = ${JSONObject.quote(paperCSS)};
        document.head.appendChild(paper);
      }
      root.style.setProperty('column-rule', 'none', 'important');
      // Text geometry belongs to initial Readium preferences.
      // Never add body padding after the resource becomes visible.
      window.__inkoraImageObserver?.disconnect();
      document.querySelectorAll('.inkora-enhanced-image').forEach(i => i.classList.remove('inkora-enhanced-image'));
      document.getElementById('inkora-enhancement-style')?.remove();
      document.getElementById('inkora-enhancement-svg')?.remove();
      if ($amount > 0 && document.querySelector('img,svg image')) {
        const ns = 'http://www.w3.org/2000/svg';
        const svg = document.createElementNS(ns,'svg');
        svg.id = 'inkora-enhancement-svg';
        svg.setAttribute('width','0'); svg.setAttribute('height','0');
        svg.style.position = 'absolute'; svg.style.pointerEvents = 'none';
        const filter = document.createElementNS(ns,'filter');
        filter.id = 'inkora-image-enhancement';
        filter.setAttribute('color-interpolation-filters','sRGB');
        const convolution = document.createElementNS(ns,'feConvolveMatrix');
        convolution.setAttribute('order','3');
        convolution.setAttribute('kernelMatrix','$kernel');
        convolution.setAttribute('divisor','1');
        convolution.setAttribute('edgeMode','duplicate');
        convolution.setAttribute('preserveAlpha','true');
        filter.appendChild(convolution); svg.appendChild(filter);
        document.documentElement.appendChild(svg);
        const style = document.createElement('style');
        style.id = 'inkora-enhancement-style';
        style.textContent = '.inkora-enhanced-image{filter:url(#inkora-image-enhancement) !important}';
        document.documentElement.appendChild(style);
        // Limit extra native filter surfaces to 2 Mi pixels/image.
        // ResizeObserver reacts to layout/reflow, never scroll pixels.
        const update = image => {
          const r = image.getBoundingClientRect(), d = window.devicePixelRatio || 1;
          image.classList.toggle('inkora-enhanced-image',r.width > 0 && r.height > 0 && r.width*d <= 4096 && r.height*d <= 4096 && r.width*r.height*d*d <= 2097152);
        };
        const observer = new ResizeObserver(entries => entries.forEach(e => update(e.target)));
        document.querySelectorAll('img,svg image').forEach(image => {update(image);observer.observe(image)});
        window.__inkoraImageObserver = observer;
      }
      return true;
    })()"""
    }
}
