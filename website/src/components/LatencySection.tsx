import { MEASURED_METRICS } from "../data/release";

export function LatencySection() {
  return (
    <section id="speed" className="band band-surface">
      <div className="container latency-layout">
        <div>
          <h2 className="section-heading">Built to feel like a wire over local Wi-Fi.</h2>
          <p className="section-lead">
            Pointer movement, game sticks, and pen strokes travel as tiny running-total
            datagrams with zero heap allocation on the PC receive path. Even a large video
            transfer rides a separate low-priority lane so your cursor stays steady.
          </p>

          <div className="ledger-list">
            {MEASURED_METRICS.map((m) => (
              <div className="ledger-row" key={m.label}>
                <span className="ledger-label">{m.label}</span>
                <span className="ledger-value">{m.value}</span>
                <span className="ledger-context">
                  {m.context} · {m.source}
                </span>
              </div>
            ))}
          </div>
        </div>

        <div className="surface-panel lane-diagram-panel">
          <h3 className="lane-diagram-title">Three isolated QUIC lanes on one port</h3>
          <p className="lane-diagram-sub">
            Everything shares one encrypted TLS 1.3 connection on UDP port{" "}
            <span className="mono">47830</span>. No extra ports, no background cloud relay.
          </p>

          <svg
            viewBox="0 0 640 278"
            width="100%"
            role="img"
            aria-label="Diagram showing Touch Deck QUIC lanes: Hot Path UDP datagrams, Reliable Control streams A to C, and Low-Priority Stream D for files and clipboard"
          >
            {/* Left endpoint */}
            <rect x="6" y="18" width="118" height="242" rx="14" fill="var(--td-well)" stroke="var(--td-border-control)" strokeWidth="1.2" />
            <text x="65" y="132" textAnchor="middle" fill="var(--td-text)" fontSize="14" fontWeight="700" fontFamily="var(--td-font-display)">Android</text>
            <text x="65" y="152" textAnchor="middle" fill="var(--td-muted)" fontSize="11.5" fontFamily="var(--td-font-mono)">Rust FFI</text>

            {/* Right endpoint */}
            <rect x="516" y="18" width="118" height="242" rx="14" fill="var(--td-well)" stroke="var(--td-border-control)" strokeWidth="1.2" />
            <text x="575" y="128" textAnchor="middle" fill="var(--td-text)" fontSize="14" fontWeight="700" fontFamily="var(--td-font-display)">Windows PC</text>
            <text x="575" y="148" textAnchor="middle" fill="var(--td-muted)" fontSize="11" fontFamily="var(--td-font-mono)">SendInput</text>
            <text x="575" y="164" textAnchor="middle" fill="var(--td-muted)" fontSize="11" fontFamily="var(--td-font-mono)">PT_PEN · ViGEm</text>

            {/* Lane 1: UDP Hot Path */}
            <rect x="150" y="28" width="340" height="62" rx="10" fill="var(--td-bg)" stroke="var(--td-signal)" strokeWidth="1.6" />
            <line x1="124" y1="59" x2="150" y2="59" stroke="var(--td-signal)" strokeWidth="2" />
            <line x1="490" y1="59" x2="516" y2="59" stroke="var(--td-signal)" strokeWidth="2" />
            <text x="166" y="52" fill="var(--td-signal-text)" fontSize="13" fontWeight="700" fontFamily="var(--td-font-body)">UDP Datagrams (Hot Path)</text>
            <text x="166" y="72" fill="var(--td-muted)" fontSize="11.5" fontFamily="var(--td-font-mono)">18–29 B · Pointer · Sticks · Pen</text>
            <text x="474" y="52" textAnchor="end" fill="var(--td-ok)" fontSize="11" fontWeight="600" fontFamily="var(--td-font-mono)">Priority 0</text>

            {/* Lane 2: Reliable Control */}
            <rect x="150" y="108" width="340" height="62" rx="10" fill="var(--td-bg)" stroke="var(--td-border-control)" strokeWidth="1.2" />
            <line x1="124" y1="139" x2="150" y2="139" stroke="var(--td-border-control)" strokeWidth="1.6" />
            <line x1="490" y1="139" x2="516" y2="139" stroke="var(--td-border-control)" strokeWidth="1.6" />
            <text x="166" y="132" fill="var(--td-text)" fontSize="13" fontWeight="700" fontFamily="var(--td-font-body)">Streams A–C (Reliable)</text>
            <text x="166" y="152" fill="var(--td-muted)" fontSize="11.5" fontFamily="var(--td-font-mono)">Keys · Clicks · Lift · Heartbeat</text>
            <text x="474" y="132" textAnchor="end" fill="var(--td-text)" fontSize="11" fontWeight="600" fontFamily="var(--td-font-mono)">500 ms HB</text>

            {/* Lane 3: Stream D */}
            <rect x="150" y="188" width="340" height="62" rx="10" fill="var(--td-bg)" stroke="var(--td-hairline)" strokeWidth="1.2" strokeDasharray="5 4" />
            <line x1="124" y1="219" x2="150" y2="219" stroke="var(--td-muted)" strokeWidth="1.4" strokeDasharray="4 3" />
            <line x1="490" y1="219" x2="516" y2="219" stroke="var(--td-muted)" strokeWidth="1.4" strokeDasharray="4 3" />
            <text x="166" y="212" fill="var(--td-text)" fontSize="13" fontWeight="700" fontFamily="var(--td-font-body)">Stream D (Files &amp; Clip)</text>
            <text x="166" y="232" fill="var(--td-muted)" fontSize="11.5" fontFamily="var(--td-font-mono)">64 KiB chunks · SHA-256</text>
            <text x="474" y="212" textAnchor="end" fill="var(--td-muted)" fontSize="11" fontWeight="600" fontFamily="var(--td-font-mono)">Priority -10</text>
          </svg>
        </div>
      </div>
    </section>
  );
}
