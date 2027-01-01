export const REPO_URL = 'https://github.com/DhruvGondaliya05/touch-deck';
export const RELEASES_LATEST_URL = `${REPO_URL}/releases/latest`;
export const COMMUNITY_DECKS_URL = `${REPO_URL}/tree/main/community-decks`;
export const LICENSE_URL = `${REPO_URL}/blob/main/LICENSE`;
export const VIGEMBUS_URL = 'https://github.com/nefarius/ViGEmBus/releases/tag/v1.22.0';
export const APP_VERSION = 'v2.0.0';

export interface DownloadItem {
  id: string;
  platform: string;
  requirement: string;
  fileName: string;
  size: string;
  licenseNote: string;
  sha256: string;
  url: string;
  note: string;
}

export const DOWNLOAD_ITEMS: DownloadItem[] = [
  {
    id: 'windows',
    platform: 'Windows Installer',
    requirement: 'Windows 10 / 11 (x64)',
    fileName: 'Touch Deck_2.0.0_x64-setup.exe',
    size: '2.91 MiB',
    licenseNote: 'MIT',
    sha256: 'BEF0D3E1FFE127155EEECB02A5136C0A01CCAA1321EFBAF7FBB66BF3FD54AB33',
    url: RELEASES_LATEST_URL,
    note: 'Adds one local-subnet UDP 47830 firewall rule and removes it cleanly on uninstall. Unsigned installer: click More info then Run anyway if SmartScreen warns.',
  },
  {
    id: 'android',
    platform: 'Android APK (Signed)',
    requirement: 'Android 10+ (ARM64)',
    fileName: 'app-release.apk',
    size: '38.0 MB',
    licenseNote: 'MIT',
    sha256: 'A3CA6ADCCE86EA6718A8CCD99D1B67D92323B58F35EA40F74F1D71AB783BF34A',
    url: RELEASES_LATEST_URL,
    note: 'Signed with APK Signature Scheme v2. Bundles Flutter engine plus the native Rust QUIC networking library.',
  },
  {
    id: 'blender',
    platform: 'Blender 5.2 Extension',
    requirement: 'Optional · Blender 5.2 LTS',
    fileName: 'touch_deck_blender-0.3.0.zip',
    size: '10.6 KiB',
    licenseNote: 'GPL-3.0-or-later',
    sha256: '39CC3D7FBBA90148E1719ABF77FAA0359C0B6942F8E8034D713CCCF6A8905FDB',
    url: RELEASES_LATEST_URL,
    note: 'Also bundled inside the PC installer. Connects strictly on 127.0.0.1 using a random local token.',
  },
];

export const MEASURED_METRICS = [
  {
    label: '5 GHz Wi-Fi round-trip (median)',
    value: '8.1 ms',
    numeric: 8.1,
    unit: 'ms',
    context: '12.8 ms at p95, measured phone-to-PC in the same room',
    source: 'Milestone 1 real-device test',
  },
  {
    label: 'RTT during 50 MiB file transfer',
    value: '1.46 ms',
    numeric: 1.46,
    unit: 'ms',
    context: 'Loopback median with Stream D capped at priority -10 (1 MiB buffer)',
    source: 'Milestone 11 loopback test',
  },
  {
    label: 'Windows Ink PT_PEN inject time',
    value: '134 µs',
    numeric: 134,
    unit: 'µs',
    context: '0.13 ms average per frame across 61 synthetic pen frames, zero driver',
    source: 'Milestone 12a PC test',
  },
  {
    label: 'Phone touch sampling rate',
    value: '113 Hz',
    numeric: 113,
    unit: 'Hz',
    context: '8.8 ms average sample interval measured on owner Android phone',
    source: 'Milestone 12a phone probe',
  },
];

export interface DeckPreset {
  id: string;
  name: string;
  category: string;
  match: string;
  summary: string;
  keys: Array<{ label: string; hint: string; accent?: boolean }>;
}

export const DECK_PRESETS_DETAILED: DeckPreset[] = [
  {
    id: 'obs',
    name: 'OBS Studio',
    category: 'Streaming',
    match: 'obs64.exe',
    summary: 'Switch scenes, toggle stream recording, mute mic, and trigger replay buffer saves.',
    keys: [
      { label: 'Stream', hint: 'Ctrl+Shift+S', accent: true },
      { label: 'Record', hint: 'Ctrl+Shift+R' },
      { label: 'Mic Mute', hint: 'Ctrl+M' },
      { label: 'Scene 1', hint: 'F13' },
      { label: 'Scene 2', hint: 'F14' },
      { label: 'Replay', hint: 'Ctrl+Alt+B', accent: true },
    ],
  },
  {
    id: 'davinci',
    name: 'DaVinci Resolve',
    category: 'Video',
    match: 'Resolve.exe',
    summary: 'Cut timeline clips, toggle ripple delete, play forward or reverse, and jump markers.',
    keys: [
      { label: 'Split', hint: 'Ctrl+B', accent: true },
      { label: 'Ripple Del', hint: 'Shift+Bksp' },
      { label: 'Prev Frame', hint: 'Left' },
      { label: 'Next Frame', hint: 'Right' },
      { label: 'Marker', hint: 'M' },
      { label: 'Render', hint: 'Shift+R', accent: true },
    ],
  },
  {
    id: 'premiere',
    name: 'Premiere Pro',
    category: 'Video',
    match: 'Adobe Premiere Pro.exe',
    summary: 'Razor edits, selection tool, audio gain adjust, and timeline zoom from your phone.',
    keys: [
      { label: 'Razor', hint: 'C', accent: true },
      { label: 'Select', hint: 'V' },
      { label: 'Add Edit', hint: 'Ctrl+K' },
      { label: 'Audio Gain', hint: 'G' },
      { label: 'Fit Seq', hint: '\\' },
      { label: 'Export', hint: 'Ctrl+M', accent: true },
    ],
  },
  {
    id: 'vscode',
    name: 'VS Code',
    category: 'Code',
    match: 'Code.exe',
    summary: 'Open command palette, toggle terminal, run build tasks, and step through debugger.',
    keys: [
      { label: 'Palette', hint: 'Ctrl+Shift+P', accent: true },
      { label: 'Terminal', hint: 'Ctrl+`' },
      { label: 'Quick Open', hint: 'Ctrl+P' },
      { label: 'Sidebar', hint: 'Ctrl+B' },
      { label: 'Format', hint: 'Shift+Alt+F' },
      { label: 'Run Debug', hint: 'F5', accent: true },
    ],
  },
  {
    id: 'spotify',
    name: 'Spotify / Media',
    category: 'Audio',
    match: 'Spotify.exe',
    summary: 'Blind-usable playback controls with system volume, mute, and track skip keys.',
    keys: [
      { label: 'Play/Pause', hint: 'MediaPlay', accent: true },
      { label: 'Prev', hint: 'MediaPrev' },
      { label: 'Next', hint: 'MediaNext' },
      { label: 'Vol Down', hint: 'Vol-' },
      { label: 'Vol Up', hint: 'Vol+' },
      { label: 'Mute', hint: 'AudioMute', accent: true },
    ],
  },
  {
    id: 'figma',
    name: 'Figma',
    category: 'Design',
    match: 'Figma.exe',
    summary: 'Auto layout, frame wrapping, component detach, zoom to fit, and comment pin.',
    keys: [
      { label: 'Frame', hint: 'F', accent: true },
      { label: 'Auto Layout', hint: 'Shift+A' },
      { label: 'Component', hint: 'Ctrl+Alt+K' },
      { label: 'Fit View', hint: 'Shift+1' },
      { label: 'Comment', hint: 'C' },
      { label: 'Export', hint: 'Ctrl+Shift+E', accent: true },
    ],
  },
];

export const FAQ_ENTRIES = [
  {
    q: 'Why does Windows SmartScreen warn when I run the installer?',
    a: 'Touch Deck is a free, open-source project and does not pay for a commercial Extended Validation code-signing certificate yet. Every release lists its exact SHA-256 checksum above so you can verify the file matches what was built from source, then choose More info then Run anyway.',
  },
  {
    q: 'Do I need a driver for the Drawing Tablet or Trackpad?',
    a: 'No. Trackpad, keyboard, decks, presentation remote, Blender bridge, file sharing, and Drawing Tablet (Windows Ink PT_PEN) all run with zero kernel drivers. Only the optional Xbox 360 Gamepad needs Microsoft-signed ViGEmBus v1.22.0, installed separately by you.',
  },
  {
    q: 'Does finger pressure work on any phone?',
    a: 'Most Android screens report a fixed pressure of 1.000 for bare fingers. Drawing Tablet defaults to Speed mode so slow strokes draw thick and fast flicks taper thin, plus Slider mode with a Heavy hold button. Active styluses switch to hardware pressure in Auto / Pen mode.',
  },
  {
    q: 'Does Touch Deck silently read my phone clipboard?',
    a: 'No. Android 10+ blocks background apps from reading the clipboard, and Touch Deck respects that boundary. Clipboard sharing uses explicit one-tap Send and Pull actions inside the foreground Share tab.',
  },
  {
    q: 'Why will it not control Task Manager, UAC prompts, or anti-cheat games?',
    a: 'Touch Deck runs with normal user permissions on purpose. Windows blocks normal apps from typing into administrator windows, UAC prompts, or the lock screen. Competitive anti-cheat games may also reject virtual controllers.',
  },
  {
    q: 'What if my phone cannot connect on college, hotel, or guest Wi-Fi?',
    a: 'Public networks often enable client isolation so devices cannot reach each other. Turn on a mobile hotspot and connect your PC to it as a fallback. Touch Deck also includes a built-in Connection Doctor on both PC and phone.',
  },
  {
    q: 'Why is the Android APK 38.0 MB?',
    a: 'The signed ARM64 release APK bundles the Flutter UI engine, nine self-hosted offline theme fonts, and the compiled Rust QUIC/mTLS networking library (2.6 MB). Zero cloud SDKs or ad trackers are inside.',
  },
];
