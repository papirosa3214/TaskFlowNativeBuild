/* TaskFlow offline Mermaid display: trusted script, never evaluates user HTML. */
async function taskflowRenderMermaid(source, dark) {
  const root = document.getElementById('diagram');
  root.replaceChildren();
  if (typeof source !== 'string' || !source.trim() ||
      new TextEncoder().encode(source).length > 16000 ||
      source.split(/\r\n|\r|\n/).filter(Boolean).length > 400 ||
      /^\s*---/.test(source) || /%%\s*\{/.test(source)) {
    throw new Error('Rejected Mermaid source');
  }
  mermaid.initialize({
    startOnLoad: false, securityLevel: 'strict', suppressErrorRendering: true,
    maxTextSize: 16000, maxEdges: 150, theme: dark ? 'dark' : 'neutral',
    htmlLabels: false, flowchart: {htmlLabels: false},
    secure: ['secure', 'securityLevel', 'startOnLoad', 'maxTextSize', 'maxEdges',
             'suppressErrorRendering', 'htmlLabels', 'flowchart', 'theme']
  });
  // Mermaid temporarily adds a measurement DOM; CSP below blocks external resources.
  const {svg} = await mermaid.render('taskflow-diagram', source);
  if (typeof svg !== 'string' || svg.length > 512000) throw new Error('Large SVG');
  const parsed = new DOMParser().parseFromString(svg, 'image/svg+xml');
  const diagram = parsed.documentElement;
  if (diagram.localName !== 'svg' || diagram.namespaceURI !== 'http://www.w3.org/2000/svg' ||
      parsed.querySelector('parsererror')) throw new Error('Invalid SVG');
  // No interactivity or remote imagery. Keep legitimate fragment hrefs for
  // internal SVG definitions, but no external links, script or nested HTML.
  // Do not silently erase labels from a diagram that still needs foreign HTML.
  // The native fallback shows the complete source instead.
  if (diagram.querySelector('foreignObject,image')) throw new Error('Unsupported embedded content');
  for (const element of diagram.querySelectorAll('script,iframe,object,embed,animate,animateMotion,animateTransform,set')) element.remove();
  for (const element of [diagram, ...diagram.querySelectorAll('*')]) {
    for (const attr of Array.from(element.attributes)) {
      const name = attr.localName.toLowerCase();
      if (name.startsWith('on') || ((name === 'href' || name === 'src') && !attr.value.startsWith('#'))) {
        element.removeAttributeNode(attr);
      }
    }
  }
  const viewBox = diagram.getAttribute('viewBox')?.trim().split(/[\s,]+/).map(Number);
  if (!viewBox || viewBox.length !== 4 || !viewBox.every(Number.isFinite) ||
      viewBox[2] <= 0 || viewBox[3] <= 0 || viewBox[2] > 100000 || viewBox[3] > 100000) throw new Error('Invalid SVG geometry');
  diagram.removeAttribute('width'); diagram.removeAttribute('height');
  diagram.style.width = '100%'; diagram.style.height = '100%';
  diagram.style.maxWidth = '100%'; diagram.style.maxHeight = '100%';
  diagram.setAttribute('preserveAspectRatio', 'xMidYMid meet');
  root.appendChild(document.importNode(diagram, true));
  return viewBox[3] / viewBox[2];
}
