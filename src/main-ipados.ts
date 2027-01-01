import "./styles/ipados.css";
import { installAbortMethods } from "./lib/abort-methods";
import { listen } from "@tauri-apps/api/event";
import { ANDROID_MPV_STATE, type AndroidState } from "./lib/player/android-mpv";

installAbortMethods(AbortSignal, AbortController);

// Register once before the first load. Both mobile ports share session IDs and
// snapshot patches, including the guard against events from a previous file.
await listen<AndroidState>(ANDROID_MPV_STATE, ({ payload }) => {
  window.dispatchEvent(new CustomEvent(ANDROID_MPV_STATE, { detail: payload }));
});
await import("./main");
