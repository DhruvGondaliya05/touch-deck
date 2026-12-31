import { IconCheck, IconShield } from "./Icons";

export function SecurityAndSetup() {
  return (
    <section className="band">
      <div className="container split-editorial">
        <div>
          <h2 className="section-heading">Safe by design, with nothing stuck down.</h2>
          <p className="section-lead">
            Unknown devices cannot reach your desktop, and no wire message can run an
            arbitrary command on your PC.
          </p>

          <ul className="plain-list">
            <li>
              <IconShield size={18} />
              <div>
                <strong>Single-use QR pairing &amp; TLS 1.3 pinning</strong>
                <br />
                <span>Tokens expire after 2 minutes, and you verify a matching 6-digit code before clicking Allow.</span>
              </div>
            </li>
            <li>
              <IconShield size={18} />
              <div>
                <strong>Hardware-backed private keys</strong>
                <br />
                <span>Protected by Windows DPAPI on PC and AndroidKeyStore AES-256-GCM on your phone.</span>
              </div>
            </li>
            <li>
              <IconCheck size={18} />
              <div>
                <strong>Automatic release on disconnect</strong>
                <br />
                <span>After 1.5 s of silence, Pause (<span className="mono">Ctrl+Alt+Shift+P</span>), or revoke, every held key, mouse button, pen contact, and stick resets immediately.</span>
              </div>
            </li>
            <li>
              <IconCheck size={18} />
              <div>
                <strong>Zero logging of typed text or clipboard</strong>
                <br />
                <span>No accounts, no cloud relay, no telemetry, and no ad trackers.</span>
              </div>
            </li>
          </ul>
        </div>

        <div>
          <h2 className="section-heading">Paired in under five minutes.</h2>
          <p className="section-lead">
            Put both devices on the same home Wi-Fi network (5 GHz recommended) and pair once.
          </p>

          <ol className="setup-steps">
            <li>
              <span className="step-badge">1</span>
              <div>
                <h3>Install Touch Deck on Windows</h3>
                <p>
                  Run the installer below. It creates one local-subnet firewall rule on UDP{" "}
                  <span className="mono">47830</span> and removes it cleanly if you uninstall.
                </p>
              </div>
            </li>
            <li>
              <span className="step-badge">2</span>
              <div>
                <h3>Install the signed Android APK</h3>
                <p>
                  Copy <span className="mono">app-release.apk</span> onto any Android 10+ ARM64
                  phone and open it to install.
                </p>
              </div>
            </li>
            <li>
              <span className="step-badge">3</span>
              <div>
                <h3>Scan the QR code once</h3>
                <p>
                  Click <strong>Show pairing QR code</strong> on Windows, scan from your phone,
                  confirm the 6-digit code matches, and click <strong>Allow device</strong>.
                  Future reconnects happen automatically.
                </p>
              </div>
            </li>
          </ol>
        </div>
      </div>
    </section>
  );
}
