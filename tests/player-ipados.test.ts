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

test("iPad can start a session when the WebView only offers getRandomValues", async (t) => {
  const requests: Record<string, unknown>[] = [];
  const setup = {
    crypto: { getRandomValues: crypto.getRandomValues.bind(crypto) },
    window: {
      __TAURI_INTERNALS__: {
        invoke: async (_command: string, args: { request: Record<string, unknown> }) => {
          requests.push(args.request);
        },
      },
    },
  };
  for (const [key, value] of Object.entries(setup)) {
    const before = Object.getOwnPropertyDescriptor(globalThis, key);
    Object.defineProperty(globalThis, key, { configurable: true, value });
    t.after(() => {
      if (before) Object.defineProperty(globalThis, key, before);
      else Reflect.deleteProperty(globalThis, key);
    });
  }
  const bridge = createAndroidMpvBridge({ ipad: true });
  await bridge.load({ url: "https://example.test/video.mkv", startAtSec: 42 });
  assert.match(
    String(requests[0].session),
    /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/,
  );
  assert.equal(requests[0].start, 42);
  bridge.seek(17);
  assert.deepEqual(requests.at(-1), { session: requests[0].session, action: "seek", value: 17 });
});
