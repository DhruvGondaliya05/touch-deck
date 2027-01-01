export const RELEASES_URL = 'https://github.com/DhruvGondaliya05/touch-deck/releases/latest';
export const REPO_URL = 'https://github.com/DhruvGondaliya05/touch-deck';

export interface ControllerMode {
  id: string;
  index: string;
  name: string;
  shortName: string;
  summary: string;
  detail: string;
  spec: string;
  tag: string;
}

export const CONTROLLER_MODES: ControllerMode[] = [
  {
    id: 'trackpad',
    index: '01',
    name: 'Trackpad and Keyboard',
    shortName: 'Trackpad',
    summary: 'Cursor control, double-tap drag, two-finger scroll, pinch zoom, Unicode typing, and media keys.',
    detail: 'Works on Windows 10 and 11 through standard SendInput calls. Hold keys release automatically after 1.5 seconds of silence.',
    spec: '500 ms heartbeat',
    tag: 'Input',
  },
  {
    id: 'drawing',
    index: '02',
    name: 'Drawing Tablet',
    shortName: 'Ink Pen',
    summary: 'Landscape canvas with 16:9 guide, Express Keys rail, and four pressure modes using Windows Ink PT_PEN.',
    detail: 'Switch between Speed taper for fingers, Slider plus Heavy, Auto for active styluses with palm rejection, and Size mode. No driver needed.',
    spec: 'Zero driver',
    tag: 'Ink',
  },
  {
    id: 'blender',
    index: '03',
    name: 'Blender 5.2 LTS Bridge',
    shortName: 'Blender',
    summary: 'Direct viewport orbit, pan, zoom, axis-locked transforms, sculpt brush dials, and timeline wheel.',
    detail: 'Connects strictly on 127.0.0.1 with a random 256-bit local token. Each gesture creates one clean undo step inside Blender.',
    spec: 'GPL-3.0 add-on',
    tag: '3D',
  },
  {
    id: 'gamepad',
    index: '04',
    name: 'Virtual Xbox 360 Gamepad',
    shortName: 'Gamepad',
    summary: 'Multitouch sticks, analog triggers, D-pad, tilt steering, game rumble, and editable button layout.',
    detail: 'Uses the optional Microsoft-signed ViGEmBus v1.22.0 driver. Includes a built-in PC Gamepad Tester to verify axes and vibration.',
    spec: 'ViGEmBus v1.22.0',
    tag: 'Play',
  },
  {
    id: 'files',
    index: '05',
    name: 'Encrypted File and Clipboard',
    shortName: 'Transfer',
    summary: 'Send any file type over a low-priority QUIC stream with Accept or Decline prompts and SHA-256 verification.',
    detail: 'Transfers in 64 KiB chunks straight to Downloads/Touch Deck without slowing down trackpad latency. Includes one-tap clipboard text and links.',
    spec: '64 KiB chunks',
    tag: 'Share',
  },
  {
    id: 'presentation',
    index: '06',
    name: 'Presentation Remote',
    shortName: 'Slides',
    summary: 'Large blind-usable slide controls, start and exit slideshow, black or white screen, and session timer.',
    detail: 'Adds gentle haptic cues on timer intervals and a spotlight pointer pad so you can walk away from the desk during talks.',
    spec: 'Haptic timer',
    tag: 'Stage',
  },
];

export const SETUP_STEPS = [
  {
    step: '01',
    title: 'Install on Windows 10 or 11',
    detail: 'Run Touch Deck_2.0.0_x64-setup.exe. It adds one inbound Windows Firewall rule for UDP port 47830 scoped to your local subnet only.',
    file: 'Touch Deck_2.0.0_x64-setup.exe',
  },
  {
    step: '02',
    title: 'Install the Android APK',
    detail: 'Install app-release.apk on Android 10 or newer with ARM64. Connect the phone and PC to the same home Wi-Fi network, ideally 5 GHz.',
    file: 'app-release.apk',
  },
  {
    step: '03',
    title: 'Pair once with mTLS',
    detail: 'Open Show pairing QR code on the PC, scan it from the phone, confirm the matching 6-digit code, and click Allow device.',
    file: 'UDP 47830 · mTLS',
  },
];

export const PRIVACY_FACTS = [
  { label: 'Transport', value: 'Encrypted QUIC mTLS over local Wi-Fi (UDP 47830)' },
  { label: 'Key storage', value: 'Windows DPAPI on PC, AndroidKeyStore AES-256-GCM on phone' },
  { label: 'Safety release', value: 'Releases all held keys after 1.5 seconds of silence' },
  { label: 'Network scope', value: 'No cloud relay, no accounts, no analytics, no screen streaming' },
  { label: 'Themes', value: '6 curated themes across dark and light modes' },
  { label: 'License', value: 'MIT for core apps, GPL-3.0-or-later for Blender extension' },
];

export const DECK_PRESETS = [
  'OBS Studio',
  'DaVinci Resolve',
  'Premiere Pro',
  'VS Code',
  'Spotify / Media',
  'Figma',
];
