import { useEffect, useState } from "react";
import { invoke } from "@tauri-apps/api/core";

interface GamepadLive {
  buttons: number;
  leftTrigger: number;
  rightTrigger: number;
  leftX: number;
  leftY: number;
  rightX: number;
  rightY: number;
  tiltActive: boolean;
  seq: number;
}

const EMPTY_LIVE: GamepadLive = {
  buttons: 0,
  leftTrigger: 0,
  rightTrigger: 0,
  leftX: 0,
  leftY: 0,
  rightX: 0,
  rightY: 0,
  tiltActive: false,
  seq: 0,
};

const BTN = {
  DPAD_UP: 0x0001,
  DPAD_DOWN: 0x0002,
  DPAD_LEFT: 0x0004,
  DPAD_RIGHT: 0x0008,
  START: 0x0010,
  BACK: 0x0020,
  LS: 0x0040,
  RS: 0x0080,
  LB: 0x0100,
  RB: 0x0200,
  GUIDE: 0x0400,
  A: 0x1000,
  B: 0x2000,
  X: 0x4000,
  Y: 0x8000,
} as const;

const CHECK_ITEMS: { id: string; label: string }[] = [
  { id: "lt", label: "LT" },
  { id: "lb", label: "LB" },
  { id: "rb", label: "RB" },
  { id: "rt", label: "RT" },
  { id: "ls", label: "LS" },
  { id: "l3", label: "L3" },
  { id: "rs", label: "RS" },
  { id: "r3", label: "R3" },
  { id: "du", label: "↑" },
  { id: "dd", label: "↓" },
  { id: "dl", label: "←" },
  { id: "dr", label: "→" },
  { id: "a", label: "A" },
  { id: "b", label: "B" },
  { id: "x", label: "X" },
  { id: "y", label: "Y" },
  { id: "view", label: "View" },
  { id: "menu", label: "Menu" },
];

function fmtAxis(v: number): string {
  const n = v / 32767;
  return `${n >= 0 ? "+" : ""}${n.toFixed(2)}`;
}

export function GamepadTester({
  driverName,
  driverStatus,
  gamepadActive,
  clientConnected,
  onRefreshDriver,
  onResetGamepad,
  onError,
}: {
  driverName: string;
  driverStatus: string;
  gamepadActive: boolean;
  clientConnected: boolean;
  onRefreshDriver: () => void;
  onResetGamepad: () => void;
  onError: (msg: string) => void;
}) {
  const [live, setLive] = useState<GamepadLive>(EMPTY_LIVE);
  const [checked, setChecked] = useState<Record<string, boolean>>({});
  const [pulsing, setPulsing] = useState(false);

  useEffect(() => {
    let active = true;
    const tick = () => {
      invoke<GamepadLive>("get_gamepad_live")
        .then((s) => {
          if (!active) return;
          setLive(s);
          const hit: string[] = [];
          if (s.leftTrigger > 30) hit.push("lt");
          if (s.rightTrigger > 30) hit.push("rt");
          if (s.buttons & BTN.LB) hit.push("lb");
          if (s.buttons & BTN.RB) hit.push("rb");
          if (Math.hypot(s.leftX, s.leftY) > 7000) hit.push("ls");
          if (s.buttons & BTN.LS) hit.push("l3");
          if (Math.hypot(s.rightX, s.rightY) > 7000) hit.push("rs");
          if (s.buttons & BTN.RS) hit.push("r3");
          if (s.buttons & BTN.DPAD_UP) hit.push("du");
          if (s.buttons & BTN.DPAD_DOWN) hit.push("dd");
          if (s.buttons & BTN.DPAD_LEFT) hit.push("dl");
          if (s.buttons & BTN.DPAD_RIGHT) hit.push("dr");
          if (s.buttons & BTN.A) hit.push("a");
          if (s.buttons & BTN.B) hit.push("b");
          if (s.buttons & BTN.X) hit.push("x");
          if (s.buttons & BTN.Y) hit.push("y");
          if (s.buttons & BTN.BACK) hit.push("view");
          if (s.buttons & BTN.START) hit.push("menu");
          if (hit.length > 0) {
            setChecked((prev) => {
              let changed = false;
              const next = { ...prev };
              for (const k of hit) {
                if (!next[k]) {
                  next[k] = true;
                  changed = true;
                }
              }
              return changed ? next : prev;
            });
          }
        })
        .catch(() => {});
    };
    tick();
    const id = window.setInterval(tick, 40);
    return () => {
      active = false;
      window.clearInterval(id);
    };
  }, []);

  async function onTestRumble() {
    setPulsing(true);
    try {
      await invoke("test_gamepad_rumble");
    } catch (e) {
      onError(String(e));
    }
    window.setTimeout(() => setPulsing(false), 650);
  }

  const has = (bit: number) => (live.buttons & bit) !== 0;
  const ltPct = Math.round((live.leftTrigger / 255) * 100);
  const rtPct = Math.round((live.rightTrigger / 255) * 100);
  const lsDx = (live.leftX / 32767) * 26;
  const lsDy = -(live.leftY / 32767) * 26;
  const rsDx = (live.rightX / 32767) * 26;
  const rsDy = -(live.rightY / 32767) * 26;
  const checkedCount = Object.values(checked).filter(Boolean).length;

  return (
    <div className="stack" style={{ maxWidth: 920 }}>
      <section className="panel">
        <div className="gp-tester-head">
          <div>
            <h2 className="section-title" style={{ fontSize: 18 }}>
              Controller Tester (Xbox 360)
            </h2>
            <p className="section-sub">
              {clientConnected
                ? "Open the Gamepad tab on your phone and press any button — every press lights up here live."
                : "Connect your phone first, then open its Gamepad tab to test every stick, trigger, and button."}
            </p>
          </div>
          <div style={{ display: "flex", gap: 8, alignItems: "center", flexWrap: "wrap" }}>
            {live.tiltActive && (
              <span className="pill">
                <span className="dot dot-ok" />
                <span>Tilt steering ON</span>
              </span>
            )}
            <span className="pill">
              <span
                className={`dot ${
                  driverStatus === "ready" || driverStatus === "standby"
                    ? "dot-ok"
                    : driverStatus === "missing"
                    ? "dot-warn"
                    : "dot-danger"
                }`}
              />
              <span className="mono">
                {driverStatus === "ready"
                  ? "Virtual pad active"
                  : driverStatus === "standby"
                  ? "Driver ready"
                  : driverStatus === "missing"
                  ? "Driver missing"
                  : driverName}
              </span>
            </span>
          </div>
        </div>

        <div className="gp-tester-actions">
          <button
            className="btn btn-signal btn-sm"
            type="button"
            onClick={() => void onTestRumble()}
            disabled={!clientConnected || pulsing}
          >
            {pulsing ? "Vibrating phone…" : "Test phone vibration"}
          </button>
          <button className="btn btn-outline btn-sm" type="button" onClick={onRefreshDriver}>
            Check driver
          </button>
          <button
            className="btn btn-outline btn-sm"
            type="button"
            onClick={onResetGamepad}
            disabled={!gamepadActive}
          >
            Reset controller
          </button>
          <button className="btn btn-outline btn-sm" type="button" onClick={() => setChecked({})}>
            Clear check ({checkedCount}/{CHECK_ITEMS.length})
          </button>
        </div>

        {driverStatus === "missing" && (
          <div className="alert-banner" style={{ borderColor: "var(--td-warn)", color: "var(--td-text)" }}>
            <strong>Driver needed for games:</strong> Install the Microsoft-signed{" "}
            <strong>ViGEmBus v1.22.0</strong> driver from{" "}
            <span className="mono">github.com/nefarius/ViGEmBus/releases/tag/v1.22.0</span>, then
            click <strong>Check driver</strong>. Live phone input preview still works here right now.
          </div>
        )}

        <div className="gp-visual-well">
          {/* Top Analog Triggers + Bumpers */}
          <div className="gp-triggers-row">
            <div className="gp-trig-col">
              <div className="gp-trig-meta">
                <span>LT (Aim / Brake)</span>
                <span className="mono">{ltPct}%</span>
              </div>
              <div className="gp-trig-track">
                <div className="gp-trig-fill" style={{ width: `${ltPct}%` }} />
              </div>
              <div className={`gp-bumper ${has(BTN.LB) ? "active" : ""}`}>LB</div>
            </div>

            <div className="gp-trig-col">
              <div className="gp-trig-meta">
                <span className="mono">{rtPct}%</span>
                <span>RT (Shoot / Gas)</span>
              </div>
              <div className="gp-trig-track">
                <div className="gp-trig-fill" style={{ width: `${rtPct}%`, marginLeft: "auto" }} />
              </div>
              <div className={`gp-bumper ${has(BTN.RB) ? "active" : ""}`}>RB</div>
            </div>
          </div>

          {/* Asymmetric Xbox 360 Controller SVG */}
          <svg
            viewBox="0 0 640 310"
            className="gp-svg"
            role="img"
            aria-label="Live Xbox 360 controller visualizer"
          >
            {/* Outer contoured body */}
            <path
              d="M170 42 C240 24, 400 24, 470 42 C535 58, 575 118, 594 215 C605 270, 566 298, 526 286 C492 276, 466 232, 434 214 C394 192, 246 192, 206 214 C174 232, 148 276, 114 286 C74 298, 35 270, 46 215 C65 118, 105 58, 170 42 Z"
              className="gp-svg-body"
            />

            {/* LEFT STICK (upper-outer Xbox position) */}
            <g transform="translate(158, 118)">
              <circle r="44" className="gp-svg-well" />
              <circle r="34" className="gp-svg-ring" />
              <line x1="-30" y1="0" x2="30" y2="0" className="gp-svg-axis" />
              <line x1="0" y1="-30" x2="0" y2="30" className="gp-svg-axis" />
              <circle
                cx={lsDx}
                cy={lsDy}
                r="20"
                className={`gp-svg-stick ${
                  Math.hypot(live.leftX, live.leftY) > 4000 || has(BTN.LS) ? "active" : ""
                }`}
              />
              <text
                x={lsDx}
                y={lsDy + 4}
                textAnchor="middle"
                className={`gp-svg-stick-lbl ${has(BTN.LS) ? "active" : ""}`}
              >
                {has(BTN.LS) ? "L3" : "LS"}
              </text>
              <text x="0" y="61" textAnchor="middle" className="gp-svg-coord">
                {fmtAxis(live.leftX)}, {fmtAxis(live.leftY)}
              </text>
            </g>

            {/* D-PAD (lower-inner Xbox position) */}
            <g transform="translate(244, 174)">
              <circle r="38" className="gp-svg-well" />
              <rect x="-11" y="-31" width="22" height="24" rx="4" className={`gp-svg-btn ${has(BTN.DPAD_UP) ? "active" : ""}`} />
              <rect x="-11" y="7" width="22" height="24" rx="4" className={`gp-svg-btn ${has(BTN.DPAD_DOWN) ? "active" : ""}`} />
              <rect x="-31" y="-11" width="24" height="22" rx="4" className={`gp-svg-btn ${has(BTN.DPAD_LEFT) ? "active" : ""}`} />
              <rect x="7" y="-11" width="24" height="22" rx="4" className={`gp-svg-btn ${has(BTN.DPAD_RIGHT) ? "active" : ""}`} />
              <circle r="7" className="gp-svg-axis-dot" />
            </g>

            {/* CENTER View / Guide / Menu */}
            <g transform="translate(320, 102)">
              <circle cx="0" cy="-6" r="22" className={`gp-svg-btn ${has(BTN.GUIDE) ? "active" : ""}`} />
              <text x="0" y="-2" textAnchor="middle" className={`gp-svg-lbl-sm ${has(BTN.GUIDE) ? "active" : ""}`}>
                X
              </text>
              <rect x="-72" y="14" width="44" height="22" rx="11" className={`gp-svg-btn ${has(BTN.BACK) ? "active" : ""}`} />
              <text x="-50" y="29" textAnchor="middle" className={`gp-svg-lbl-sm ${has(BTN.BACK) ? "active" : ""}`}>
                View
              </text>
              <rect x="28" y="14" width="44" height="22" rx="11" className={`gp-svg-btn ${has(BTN.START) ? "active" : ""}`} />
              <text x="50" y="29" textAnchor="middle" className={`gp-svg-lbl-sm ${has(BTN.START) ? "active" : ""}`}>
                Menu
              </text>
            </g>

            {/* ABXY (upper-outer Xbox position) */}
            <g transform="translate(482, 118)">
              <circle r="46" className="gp-svg-well" />
              {[
                { label: "Y", x: 0, y: -26, bit: BTN.Y },
                { label: "X", x: -26, y: 0, bit: BTN.X },
                { label: "B", x: 26, y: 0, bit: BTN.B },
                { label: "A", x: 0, y: 26, bit: BTN.A },
              ].map((b) => (
                <g key={b.label} transform={`translate(${b.x}, ${b.y})`}>
                  <circle r="16" className={`gp-svg-btn ${has(b.bit) ? "active" : ""}`} />
                  <text
                    x="0"
                    y="5"
                    textAnchor="middle"
                    className={`gp-svg-face-lbl ${has(b.bit) ? "active" : ""}`}
                  >
                    {b.label}
                  </text>
                </g>
              ))}
            </g>

            {/* RIGHT STICK (lower-inner Xbox position) */}
            <g transform="translate(396, 174)">
              <circle r="40" className="gp-svg-well" />
              <circle r="30" className="gp-svg-ring" />
              <line x1="-26" y1="0" x2="26" y2="0" className="gp-svg-axis" />
              <line x1="0" y1="-26" x2="0" y2="26" className="gp-svg-axis" />
              <circle
                cx={rsDx * 0.85}
                cy={rsDy * 0.85}
                r="18"
                className={`gp-svg-stick ${
                  Math.hypot(live.rightX, live.rightY) > 4000 || has(BTN.RS) ? "active" : ""
                }`}
              />
              <text
                x={rsDx * 0.85}
                y={rsDy * 0.85 + 4}
                textAnchor="middle"
                className={`gp-svg-stick-lbl ${has(BTN.RS) ? "active" : ""}`}
              >
                {has(BTN.RS) ? "R3" : "RS"}
              </text>
              <text x="0" y="56" textAnchor="middle" className="gp-svg-coord">
                {fmtAxis(live.rightX)}, {fmtAxis(live.rightY)}
              </text>
            </g>
          </svg>
        </div>

        {/* Checklist chips */}
        <div>
          <div style={{ fontSize: 12.5, fontWeight: 600, marginBottom: 8 }}>
            Quick test checklist — press each control on your phone ({checkedCount} of{" "}
            {CHECK_ITEMS.length} tested)
          </div>
          <div className="gp-check-grid">
            {CHECK_ITEMS.map((item) => (
              <span
                key={item.id}
                className={`gp-check-chip ${checked[item.id] ? "ok" : ""}`}
              >
                <span className={`dot ${checked[item.id] ? "dot-ok" : "dot-muted"}`} />
                {item.label}
              </span>
            ))}
          </div>
        </div>
      </section>

      <section className="panel">
        <h3 className="section-title" style={{ fontSize: 16 }}>
          New to controllers? What each button usually does
        </h3>
        <div className="gp-legend-grid">
          <div><strong>LS (Left Stick):</strong> Walk / drive steering</div>
          <div><strong>RS (Right Stick):</strong> Look around / camera aim</div>
          <div><strong>RT / LT:</strong> Shoot or Gas (RT) · Aim or Brake (LT)</div>
          <div><strong>A / B / X / Y:</strong> Jump/Confirm (A) · Back/Crouch (B) · Reload/Use (X) · Switch (Y)</div>
          <div><strong>LB / RB:</strong> Quick gear, gadgets, or weapon swap</div>
          <div><strong>L3 / R3:</strong> Click stick (Sprint / Melee or Focus)</div>
        </div>
      </section>
    </div>
  );
}
