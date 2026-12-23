/**
 * The words in <Spectrum> are cut out of a moving gradient by a mask, and the
 * mask would cut a selection's highlight to the shape of the letters as well.
 * So they're marked while they're selected, and home.module.css then paints
 * them another way, from the same moment on.
 */
export function showSelectedSpectrum() {
  const onSelect = () => {
    const selection = document.getSelection();
    for (const words of document.querySelectorAll("[data-spectrum]")) {
      const isSelected = !!selection && !selection.isCollapsed && selection.containsNode(words, true);
      if (isSelected === words.hasAttribute("data-selected")) continue;
      const time = words.getAnimations({ subtree: true })[0]?.currentTime;
      words.toggleAttribute("data-selected", isSelected);
      const [pan] = words.getAnimations({ subtree: true });
      if (pan && time !== undefined) pan.currentTime = time;
    }
  };
  document.addEventListener("selectionchange", onSelect);
  return () => document.removeEventListener("selectionchange", onSelect);
}
