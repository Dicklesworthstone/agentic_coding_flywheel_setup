/**
 * React listens on the document (and wherever it opens a portal) for every event
 * there is, used or not. As long as anything listens for `animationiteration`,
 * Chrome wakes the page for every round of every endless CSS animation and styles
 * it again, many times a second, though the compositor runs most of them alone.
 * Nothing here uses the event, so this inline script, which comes before React,
 * leaves it out. `onAnimationIteration` therefore never fires.
 */
export const LEAVE_LOOPS_TO_COMPOSITOR = `Node.prototype.addEventListener=function(type){if(type!=="animationiteration")return EventTarget.prototype.addEventListener.apply(this,arguments)};`;
