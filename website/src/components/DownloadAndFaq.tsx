import { useState } from "react";
import {
  APP_VERSION,
  DOWNLOAD_ITEMS,
  FAQ_ENTRIES,
  VIGEMBUS_URL,
} from "../data/release";
import { IconCheck, IconChevronDown, IconCopy, IconDownload, IconExternal } from "./Icons";

export function DownloadAndFaq() {
  const [copiedId, setCopiedId] = useState<string | null>(null);

  const copyHash = async (id: string, sha256: string) => {
    try {
      await navigator.clipboard.writeText(sha256);
      setCopiedId(id);
      window.setTimeout(() => setCopiedId((cur) => (cur === id ? null : cur)), 2000);
    } catch {
      setCopiedId(null);
    }
  };

  return (
    <section id="download" className="band band-surface">
      <div className="container">
        <h2 className="section-heading">Download Touch Deck {APP_VERSION}</h2>
        <p className="section-lead">
          Free and open-source under the MIT License (Blender extension under{" "}
          <span className="mono">GPL-3.0-or-later</span>). Verify any file using its SHA-256
          checksum below.
        </p>

        <div className="download-ledger">
          {DOWNLOAD_ITEMS.map((item) => (
            <div className="download-row" key={item.id}>
              <div>
                <h3 className="dl-platform">{item.platform}</h3>
                <p className="dl-meta">
                  {item.requirement} · <span className="mono">{item.fileName}</span> ·{" "}
                  <span className="mono">{item.size}</span> · {item.licenseNote}
                </p>
                <p className="dl-meta" style={{ marginTop: 6, maxWidth: "56ch" }}>
                  {item.note}
                </p>
              </div>

              <div className="dl-hash-box">
                <span style={{ fontSize: 12, fontWeight: 600, color: "var(--td-text)" }}>
                  SHA-256
                </span>
                <span className="dl-hash">{item.sha256}</span>
              </div>

              <div className="dl-actions">
                <a
                  className={`btn ${item.id === "windows" ? "btn-signal" : "btn-outline"}`}
                  href={item.url}
                  target="_blank"
                  rel="noreferrer"
                >
                  <IconDownload size={15} />
                  <span>{item.id === "windows" ? "Get on GitHub" : "Download"}</span>
                </a>
                <button
                  type="button"
                  className="btn btn-ghost btn-sm"
                  onClick={() => void copyHash(item.id, item.sha256)}
                >
                  {copiedId === item.id ? <IconCheck size={14} /> : <IconCopy size={14} />}
                  <span>{copiedId === item.id ? "Copied" : "Copy SHA-256"}</span>
                </button>
              </div>
            </div>
          ))}

          <div className="download-row">
            <div>
              <h3 className="dl-platform">ViGEmBus v1.22.0 (Optional external driver)</h3>
              <p className="dl-meta">
                Only required for the Xbox 360 Gamepad tab. Touch Deck never bundles or
                silently installs kernel drivers; download Microsoft-signed ViGEmBus directly
                from its upstream GitHub release if you want gamepad support.
              </p>
            </div>
            <div className="dl-hash-box">
              <span style={{ fontSize: 12, color: "var(--td-muted)" }}>
                Upstream note: archived project, still signed and functional on Windows 10/11.
              </span>
            </div>
            <div className="dl-actions">
              <a
                className="btn btn-outline"
                href={VIGEMBUS_URL}
                target="_blank"
                rel="noreferrer"
              >
                <span>Open ViGEmBus</span>
                <IconExternal size={14} />
              </a>
            </div>
          </div>
        </div>

        <div className="faq-wrap">
          <h2 className="section-heading" style={{ fontSize: "clamp(1.6rem, 2.8vw, 2.2rem)" }}>
            Honest limits &amp; common questions
          </h2>
          <div className="faq-list">
            {FAQ_ENTRIES.map((f) => (
              <details key={f.q} className="faq-item">
                <summary>
                  <span>{f.q}</span>
                  <IconChevronDown size={16} />
                </summary>
                <p>{f.a}</p>
              </details>
            ))}
          </div>
        </div>
      </div>
    </section>
  );
}
