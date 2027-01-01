/** A leading-edge swipe follows the same back stack as the navigation button. */
export function isBackSwipe(
  start: { x: number; y: number },
  end: { x: number; y: number },
  width: number,
  rtl: boolean,
): boolean {
  const inset = rtl ? width - start.x : start.x;
  const forward = (end.x - start.x) * (rtl ? -1 : 1);
  return inset >= 0 && inset <= 24 && forward >= 72 && forward > 2 * Math.abs(end.y - start.y);
}

export function listenForBackSwipe(back: () => void) {
  let start: { x: number; y: number; id: number } | undefined;
  const cancel = () => {
    start = undefined;
  };
  const begin = (event: TouchEvent) => {
    cancel();
    if (
      event.touches.length !== 1 ||
      event.defaultPrevented ||
      !(event.target instanceof Element) ||
      event.target.closest("input,textarea,button,a,[role=slider],[contenteditable=true],canvas")
    )
      return;
    const touch = event.touches[0];
    start = { x: touch.clientX, y: touch.clientY, id: touch.identifier };
  };
  const finish = (event: TouchEvent) => {
    const touch = event.changedTouches[0];
    const point = start;
    cancel();
    if (!point || !touch || point.id !== touch.identifier || event.defaultPrevented) return;
    if (
      isBackSwipe(point, { x: touch.clientX, y: touch.clientY }, innerWidth, document.dir === "rtl")
    )
      back();
  };
  document.addEventListener("touchstart", begin, { passive: true });
  document.addEventListener("touchend", finish, { passive: true });
  document.addEventListener("touchcancel", cancel);
  return () => {
    document.removeEventListener("touchstart", begin);
    document.removeEventListener("touchend", finish);
    document.removeEventListener("touchcancel", cancel);
  };
}
