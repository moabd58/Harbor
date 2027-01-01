import assert from "node:assert/strict";
import test from "node:test";
import { isBackSwipe } from "../src/lib/ipad-navigation.ts";
import { createAndroidMpvBridge } from "../src/lib/player/android-mpv.ts";

test("iPad uses embedded mpv and does not advertise unverified capabilities", async () => {
  const player = createAndroidMpvBridge({ ipad: true });
  assert.deepEqual(player.capabilities(), {
    engine: "mpv",
    pictureInPicture: false,
    airplay: false,
    chromecast: false,
    hdrPassthrough: false,
    hardwareDecode: false,
  });
  // The iPad stage already fills the window. No DOM fullscreen API is required.
  await player.requestFullscreen?.();
});

test("iPad back swipe follows the leading edge of the current window", () => {
  const left = { x: 10, y: 100 };
  const right = { x: 680, y: 105 };
  assert.ok(isBackSwipe(left, right, 690, false));
  assert.ok(isBackSwipe(right, left, 690, true));
  assert.ok(!isBackSwipe(right, left, 1024, true));
  assert.ok(!isBackSwipe(right, left, 690, false));
  assert.ok(!isBackSwipe(left, { x: 50, y: 100 }, 690, false));
  assert.ok(!isBackSwipe(left, { x: 100, y: 200 }, 690, false));
});
