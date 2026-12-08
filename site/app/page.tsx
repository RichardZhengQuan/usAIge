import type { CSSProperties, ReactNode } from "react";
import { NavBar } from "./nav-bar";
import { SectionLink } from "./section-link";

const basePath = "/project/usaige";
const assetUrl = (path: string) => `${basePath}/${path}`;
const releaseBaseUrl = "https://pmrichq.com/project/usaige";
const downloadUrl = `${releaseBaseUrl}/usAIge-0.2.39-alpha.dmg`;
const checksumUrl = `${releaseBaseUrl}/usAIge-0.2.39-alpha.dmg.sha256`;

// The App Store listings are not live yet. Until they are, both badges lead to
// the "Get usAIge" section; replace each value with its listing's URL. Apple's
// artwork license allows the download badges only once the apps are available.
const macAppStoreUrl = "#get";
const iosAppStoreUrl = "#get";

const toolGroups = [
  {
    title: "Apps and sign\u2011ins on this Mac",
    detail: "Read from the apps you already use. Nothing new to sign in to.",
    tools: ["ChatGPT · Codex", "Claude", "Cursor", "Grok Build"],
  },
  {
    title: "Quota your IDE already saves",
    detail: "Read from what JetBrains IDEs and Windsurf keep on this Mac.",
    tools: ["JetBrains AI", "Windsurf"],
  },
  {
    title: "Their own CLI or local server",
    detail: "Read through each tool’s own sign-in, once you turn it on.",
    tools: ["GitHub Copilot", "Antigravity", "Kiro", "Amp", "Muse Code", "Oh My Pi", "Command Code", "Cline", "OpenCode Go"],
  },
];

const statuses = [
  { key: "error", label: "Error", detail: "Something stopped. Always shown first.", arc: 0.78 },
  { key: "complete", label: "Finished", detail: "A fresh result is ready.", arc: 0.86 },
  { key: "input", label: "Needs you", detail: "A question or a plan awaits approval.", arc: 0.69 },
  { key: "running", label: "Running", detail: "An agent is at work.", arc: 0.74 },
];

const pages = [
  ["⌘1", "Overview"], ["⌘2", "Usage"], ["⌘3", "CPU"], ["⌘4", "Memory"], ["⌘5", "Storage"],
  ["⌘6", "Clean"], ["⌘7", "Branches"], ["⌘8", "Worktrees"], ["⌘9", "iPhone & Watch"],
];

const deviceFeatures = [
  ["Usage on iPhone and iPad", "Every limit your Mac collects, with how much is left and when it resets."],
  ["Home Screen widgets", "Small and medium widgets keep the tightest limits in view."],
  ["Alerts that find you", "Finished sessions, errors, and permission requests, on by default."],
  ["Apple Watch", "Every limit on your wrist, plus circular, rectangular, inline, and corner complications."],
];

const privacyPoints = [
  "Sign-ins stay on this Mac",
  "No browser cookies read",
  "No separate account login",
  "Task state is read locally",
  "Claude manages its own authorization",
  "Relay data is deleted when unlinked",
];

function Glyph({ name }: { name: "mac" | "phone" | "download" | "check" }) {
  const paths = {
    mac: <><rect x="3.75" y="4.75" width="16.5" height="11" rx="1.75" /><path d="M1.75 19.25h20.5" /></>,
    phone: <><rect x="6.75" y="2.25" width="10.5" height="19.5" rx="2.5" /><path d="M10.5 5.25h3" /></>,
    download: <><path d="M12 3.75v11" /><path d="m7.5 10.75 4.5 4.5 4.5-4.5" /><path d="M4.75 19.75h14.5" /></>,
    check: <path d="m5.5 12.5 4.25 4.25 8.75-9.5" />,
  };
  return (
    <svg className="glyph" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round">
      {paths[name]}
    </svg>
  );
}

const appStoreBadges = {
  mac: { file: "mac-app-store-badge.svg", label: "Download on the Mac App Store", width: 156.10054 },
  ios: { file: "app-store-badge.svg", label: "Download on the App Store", width: 119.66407 },
};

/**
 * Apple's official badge artwork, used unmodified (App Store Marketing Guidelines):
 * the preferred black badge, at least 40 px tall, one badge per layout.
 */
function AppStoreBadge({ store, href, height = 44 }: { store: keyof typeof appStoreBadges; href: string; height?: number }) {
  const badge = appStoreBadges[store];
  const image = <img src={assetUrl(badge.file)} alt={badge.label} width={Math.round((badge.width / 40) * height)} height={height} />;
  // Until the listing is live the badge points into this page; scroll there like the other in-page links.
  return href.startsWith("#")
    ? <SectionLink className="store-badge" targetId={href.slice(1)}>{image}</SectionLink>
    : <a className="store-badge" href={href}>{image}</a>;
}

/** A limit ring as the rail draws it: a tinted track and the remaining arc. */
function Ring({ fraction, radius, width, color }: { fraction: number; radius: number; width: number; color: string }) {
  const circumference = 2 * Math.PI * radius;
  return (
    <>
      <circle r={radius} cx="70" cy="70" fill="none" stroke={color} strokeOpacity="0.2" strokeWidth={width} />
      <circle
        r={radius} cx="70" cy="70" fill="none" stroke={color} strokeWidth={width} strokeLinecap="round"
        strokeDasharray={`${circumference * fraction} ${circumference}`} transform="rotate(-90 70 70)"
      />
    </>
  );
}

function Section({ id, tone, className = "", children }: { id: string; tone?: "alt" | "dark"; className?: string; children: ReactNode }) {
  return (
    <section id={id} className={`section ${tone ? `section--${tone}` : ""} ${className}`.trim()}>
      {children}
    </section>
  );
}

function SectionHead({ eyebrow, tint, title, children }: { eyebrow: string; tint: string; title: ReactNode; children?: ReactNode }) {
  return (
    <header className="section-head">
      <p className={`eyebrow eyebrow--${tint}`}>{eyebrow}</p>
      <h2>{title}</h2>
      {children ? <p className="lead">{children}</p> : null}
    </header>
  );
}

export default function Home() {
  return (
    <>
      <NavBar>
        <div className="nav__inner wrap">
          <SectionLink className="brand" targetId="top" aria-label="usAIge home">
            <img src={assetUrl("app-icon-256.png")} alt="" width="26" height="26" />
            <span>usAIge</span>
          </SectionLink>
          <div className="nav__links">
            <SectionLink targetId="ai-tools">AI tools</SectionLink>
            <SectionLink targetId="agent-status">Agent status</SectionLink>
            <SectionLink targetId="mac">Mac</SectionLink>
            <SectionLink targetId="devices">iPhone &amp; Watch</SectionLink>
            <SectionLink targetId="privacy">Privacy</SectionLink>
            <SectionLink className="nav__get" targetId="get">Get</SectionLink>
          </div>
        </div>
      </NavBar>

      <main>
        <section className="hero" id="top">
          <div className="wrap hero__copy">
            <img className="hero__icon" src={assetUrl("app-icon-256.png")} alt="" width="96" height="96" />
            <p className="hero__name">usAIge</p>
            <h1>Your AI work, still breathing.</h1>
            <p className="hero__lead">
              Live limits for <strong>15 AI tools</strong> and the status of <strong>every agent session</strong>, in one quiet rail on your Mac — and on your iPhone, iPad, and Apple Watch.
            </p>
            <div className="hero__ctas">
              <AppStoreBadge store="mac" href={macAppStoreUrl} height={52} />
            </div>
            <p className="hero__links">
              <SectionLink className="link" targetId="devices">usAIge for iPhone and iPad <span aria-hidden="true">›</span></SectionLink>
              <a className="link" href={downloadUrl} download>Download the public alpha for macOS <span aria-hidden="true">↓</span></a>
            </p>
            <p className="hero__meta">Public alpha v0.2.39 · macOS 11 or later · Apple silicon</p>
          </div>

          <div className="scene" role="img" aria-label="The usAIge Overview window beside the rail, docked at the right edge of a Mac screen">
            <img className="scene__window" src={assetUrl("product-mac-overview.png")} alt="" width="2000" height="1322" fetchPriority="high" />
            <img className="scene__rail" src={assetUrl("product-rail.png")} alt="" width="316" height="1600" />
          </div>
        </section>

        <Section id="ai-tools" tone="alt">
          <div className="wrap">
            <SectionHead eyebrow="AI tools" tint="blue" title="Every limit. One rail.">
              usAIge reads limits from the apps and sign-ins <strong>already on your Mac</strong>. Turn on the tools you use, hide the rest, and drag them into your own order.
            </SectionHead>
            <div className="tool-grid">
              {toolGroups.map((group) => (
                <article className="card tool-card" key={group.title}>
                  <h3>{group.title}</h3>
                  <p>{group.detail}</p>
                  <ul>
                    {group.tools.map((tool) => <li key={tool}>{tool}</li>)}
                  </ul>
                </article>
              ))}
            </div>
            <p className="footnote">Using a tool on another machine? Pair a compatible adapter with a one-time usAIge code, and its limits join the same rail.</p>
          </div>
        </Section>

        <Section id="agent-status">
          <div className="wrap">
            <SectionHead eyebrow="Agent status" tint="status" title="Know the moment an agent needs you.">
              Each ring breathes while that tool’s agents work. usAIge reads session state locally for <strong>Codex, Claude Code, Cursor, and Grok Build</strong>, and the most urgent state wins.
            </SectionHead>
            <p className="status-order">In priority order</p>
            <ol className="status-grid">
              {statuses.map((status, index) => (
                <li className="status" key={status.key} style={{ "--status": `var(--status-${status.key})`, "--delay": `${index * -0.4}s` } as CSSProperties}>
                  <div className="status__ring">
                    <span className="status__glow" aria-hidden="true" />
                    <svg viewBox="0 0 140 140" aria-hidden="true">
                      <Ring fraction={status.arc} radius={52} width={11} color="var(--quota-abundant)" />
                    </svg>
                  </div>
                  <h3>{status.label}</h3>
                  <p>{status.detail}</p>
                </li>
              ))}
            </ol>
            <p className="status-note">
              Click the ring to reopen the exact task creating that color. When there is no active task, click the tool icon to return to the AI tool. For Codex, usAIge follows up to 100 active tasks.
            </p>
          </div>
        </Section>

        <Section id="rail" tone="alt">
          <div className="wrap">
            <SectionHead eyebrow="The rail" tint="orange" title="Quiet at rest. Clear on demand.">
              One ring per AI tool, docked at the edge of your screen. It stays out of your way until you want the details.
            </SectionHead>
            <p className="whats-new"><strong>New in v0.2.39</strong> The floating Mac panel is narrower, leaving more room for your work while keeping quota labels and reset times in view.</p>

            <div className="bento">
              <article className="card tile">
                <div className="tile__visual">
                  <div className="dual">
                    <svg viewBox="0 0 140 140" aria-hidden="true">
                      <Ring fraction={0.81} radius={58} width={10} color="var(--quota-abundant)" />
                      <Ring fraction={0.62} radius={42} width={10} color="var(--quota-abundant)" />
                    </svg>
                    <dl>
                      <div><dt>7D</dt><dd>81%</dd></div>
                      <div><dt>5H</dt><dd>62%</dd></div>
                    </dl>
                  </div>
                </div>
                <h3>Two windows, one ring</h3>
                <p>The outer ring is the long window and the inner ring the short one, each showing what’s left.</p>
              </article>

              <article className="card tile">
                <div className="tile__visual">
                  <div className="reset">
                    <span className="reset__label">7D resets</span>
                    <span className="reset__time">Fri 17:35</span>
                    <span className="reset__credit">↺ 1 free reset</span>
                  </div>
                </div>
                <h3>Resets you can plan around</h3>
                <p>See each limit’s local reset time, plus the free resets and credits your tools offer.</p>
              </article>

              <article className="card tile">
                <div className="tile__visual">
                  <div className="notification" aria-hidden="true">
                    <img src={assetUrl("app-icon-256.png")} alt="" width="34" height="34" />
                    <div>
                      <p className="notification__head"><strong>ChatGPT Codex: 20% remaining</strong><span>now</span></p>
                      <p>7D usage reached 80%. Open usAIge to see the reset time.</p>
                    </div>
                  </div>
                </div>
                <h3>Alerts before you run out</h3>
                <p>Get a macOS notification each time a window crosses another 5, 10, 20, or 50% of use.</p>
              </article>

              <article className="card tile">
                <div className="tile__visual">
                  <div className="critical">
                    <span className="critical__glow" aria-hidden="true" />
                    <svg viewBox="0 0 140 140" aria-hidden="true">
                      <circle r="52" cx="70" cy="70" fill="none" stroke="var(--quota-critical)" strokeWidth="11" strokeLinecap="round" strokeDasharray={`${2 * Math.PI * 52 * 0.08} 400`} transform="rotate(-90 70 70)" />
                    </svg>
                    <span className="critical__value">8%<small>left</small></span>
                  </div>
                  <div className="bands" aria-hidden="true">
                    <div className="bands__bar">
                      <i style={{ "--band": "var(--quota-abundant)", "--size": 4 } as CSSProperties} />
                      <i style={{ "--band": "var(--quota-healthy)", "--size": 2 } as CSSProperties} />
                      <i style={{ "--band": "var(--quota-caution)", "--size": 2 } as CSSProperties} />
                      <i style={{ "--band": "var(--quota-low)", "--size": 1 } as CSSProperties} />
                      <i style={{ "--band": "var(--quota-critical)", "--size": 1 } as CSSProperties} />
                    </div>
                    <p><span>100% left</span><span>0%</span></p>
                  </div>
                </div>
                <h3>A clear critical signal</h3>
                <p>Five usage bands step from blue to a focused deep-red arc, while the unused track stays transparent.</p>
              </article>

              <article className="card tile">
                <div className="tile__visual">
                  <div className="hover-card" aria-hidden="true">
                    <p className="hover-card__title"><strong>ChatGPT</strong><span>Codex</span></p>
                    <p><span>5H</span><b>62%</b><em>Resets 19:35</em></p>
                    <p><span>7D</span><b>81%</b><em>Resets Fri 17:35</em></p>
                    <p className="hover-card__now"><i /> 2 tasks running</p>
                  </div>
                </div>
                <h3>Hover for the details</h3>
                <p>The rail returns to full opacity, refreshes stale data, and shows every reset. Move the pointer to the docked screen edge to reopen the floating panel.</p>
              </article>

              <article className="card tile">
                <div className="tile__visual">
                  <div className="sliders" aria-hidden="true">
                    <p><span>Opacity</span><span className="slider" style={{ "--value": "92%" } as CSSProperties} /><b>92%</b></p>
                    <p><span>Scale</span><span className="slider" style={{ "--value": "50%" } as CSSProperties} /><b>1.0×</b></p>
                  </div>
                </div>
                <h3>Make it yours</h3>
                <p>Set the resting opacity anywhere from 0–100% and scale the rail from 0.5× to 1.5×.</p>
              </article>
            </div>
          </div>
        </Section>

        <Section id="mac">
          <div className="wrap">
            <SectionHead eyebrow="The Mac app" tint="purple" title="Your whole AI desk, in one window.">
              Beyond the rail, a native window gives each part of your work its own page. Worktrees are grouped by project.
            </SectionHead>
          </div>
          <figure className="mac-window wrap wrap--wide">
            <img src={assetUrl("product-mac-overview.png")} alt="usAIge Overview page naming the limit closest to running out, above limits for ChatGPT, Claude, Cursor, and Grok Build and a CPU chart" width="2000" height="1322" loading="lazy" decoding="async" />
          </figure>
          <div className="wrap">
            <ul className="shortcuts" aria-label="Keyboard shortcuts for each page">
              {pages.map(([keys, page]) => <li key={keys}><kbd>{keys}</kbd>{page}</li>)}
            </ul>
            <p className="shortcuts__caption">Use ⌘1–⌘9 to switch pages.</p>

            <div className="mac-tiles">
              <article className="card card--alt media-tile">
                <div className="media-tile__copy">
                  <h3>Storage and Clean</h3>
                  <p>See what worktrees, build caches, and AI tools take up, then clear what finished work leaves behind. Tool history is shown, never cleared.</p>
                </div>
                <div className="media-tile__media">
                  <img className="media-tile__window" src={assetUrl("product-mac-storage.png")} alt="usAIge Storage page showing free space and what worktrees, build caches, and AI tools use" width="1400" height="925" loading="lazy" decoding="async" />
                </div>
              </article>
              <article className="card card--alt media-tile">
                <div className="media-tile__copy">
                  <h3>Native macOS Settings</h3>
                  <p>Choose tools, usage windows, scale, opacity, startup, and updates. Sign-ins stay on this Mac.</p>
                </div>
                <div className="media-tile__media">
                  <img className="media-tile__panel" src={assetUrl("product-settings-tools.png")} alt="usAIge Settings listing ChatGPT, Claude, Cursor, Grok Build, and GitHub Copilot" width="976" height="735" loading="lazy" decoding="async" />
                </div>
              </article>
            </div>
          </div>
        </Section>

        <Section id="devices" tone="dark">
          <div className="wrap wrap--wide devices">
            <div className="devices__copy">
              <p className="eyebrow eyebrow--pink">iPhone, iPad &amp; Apple Watch</p>
              <h2>Your limits, off the desk.</h2>
              <p className="lead">
                Pair an iPhone with a one-time code from your Mac. There is no account to create: your Mac stays the collector and relays only percentages and reset times.
              </p>
              <ul className="devices__features">
                {deviceFeatures.map(([title, copy]) => (
                  <li key={title}><h3>{title}</h3><p>{copy}</p></li>
                ))}
              </ul>
              <div className="devices__cta">
                <AppStoreBadge store="ios" href={iosAppStoreUrl} />
                <small>Includes the Apple Watch app. Pairs with usAIge on your Mac.</small>
              </div>
            </div>
            <div className="devices__art">
              <figure className="device device--phone">
                <img src={assetUrl("product-iphone-usage.png")} alt="usAIge for iPhone showing ChatGPT, Claude, Cursor, and Grok Build limits" width="660" height="1434" loading="lazy" decoding="async" />
              </figure>
              <figure className="device device--watch">
                <img src={assetUrl("product-watch.png")} alt="usAIge for Apple Watch showing ChatGPT and Claude limits" width="416" height="496" loading="lazy" decoding="async" />
              </figure>
            </div>
          </div>
        </Section>

        <Section id="privacy">
          <div className="wrap">
            <SectionHead eyebrow="Privacy" tint="green" title="Private by design.">
              usAIge reads limits from the apps and sign-ins already on your Mac, and reads task state locally. <strong>You choose every source.</strong>
            </SectionHead>
            <ul className="privacy-grid">
              {privacyPoints.map((point) => (
                <li key={point}><span className="privacy-grid__check"><Glyph name="check" /></span>{point}</li>
              ))}
            </ul>
            <p className="fine-print">
              Claude supplies usage through its own existing session. The optional collector follows Claude’s normal authorization and permission checks. Optional iPhone Sync sends normalized usage and status; session notifications can include task titles and workspace names. Provider credentials and conversation bodies are not sent to the relay.
            </p>
          </div>
        </Section>

        <Section id="get" tone="alt">
          <div className="wrap wrap--wide">
            <SectionHead eyebrow="Get usAIge" tint="blue" title="Ready when you are.">
              Download usAIge from the Mac App Store and the App Store for iPhone and iPad, or try the newest public alpha for macOS today.
            </SectionHead>
            <div className="get-grid">
              <article className="card get-card">
                <span className="get-card__icon"><Glyph name="mac" /></span>
                <h3>usAIge for Mac</h3>
                <p>The rail, agent status, and the main window, made for macOS.</p>
                <div className="get-card__action"><AppStoreBadge store="mac" href={macAppStoreUrl} /></div>
              </article>
              <article className="card get-card">
                <span className="get-card__icon"><Glyph name="phone" /></span>
                <h3>usAIge for iPhone &amp; iPad</h3>
                <p>Usage, widgets, and alerts away from your desk. Includes the Apple Watch app and pairs with usAIge on your Mac.</p>
                <div className="get-card__action"><AppStoreBadge store="ios" href={iosAppStoreUrl} /></div>
              </article>
              <article className="card get-card get-card--alpha" id="install">
                <div className="get-card__intro">
                  <span className="get-card__icon"><Glyph name="download" /></span>
                  <h3>Public alpha for Mac</h3>
                  <p>v0.2.39 · macOS 11 or later · Apple silicon</p>
                </div>
                <ol className="steps">
                  <li><strong>Download the disk image</strong> and its verified checksum.</li>
                  <li><strong>Drag into Applications</strong> from the disk image.</li>
                  <li><strong>Review the alpha before opening.</strong> This alpha is ad-hoc signed, without an Apple Developer ID signature or Apple notarization. Review the source and checksum before deciding whether to install.</li>
                </ol>
                <div className="get-card__action">
                  <a className="pill-button" href={downloadUrl} download><Glyph name="download" />Download usAIge</a>
                  <a className="link link--small" href={checksumUrl} download>SHA-256 checksum</a>
                </div>
              </article>
            </div>
          </div>
        </Section>
      </main>

      <footer className="footer">
        <div className="wrap wrap--wide">
          <div className="footer__top">
            <SectionLink className="brand brand--small" targetId="top"><img src={assetUrl("app-icon-256.png")} alt="" width="20" height="20" /><span>usAIge</span></SectionLink>
            <nav className="footer__links" aria-label="Project links">
              <a href="https://pmrichq.com/">Richard Q</a>
              <a href="https://github.com/RichardZhengQuan/usAIge">Source code</a>
              <a href="https://github.com/RichardZhengQuan/usAIge/releases">Releases</a>
              <a href="https://github.com/RichardZhengQuan/usAIge/issues">Support</a>
            </nav>
          </div>
          <p>Independent open-source software by Richard Q. Not affiliated with OpenAI, Anthropic, Cursor, xAI, or the makers of the other AI tools it supports. Apple, the Apple logo, iPhone, iPad, Mac, and Apple Watch are trademarks of Apple Inc., registered in the U.S. and other countries. App Store is a service mark of Apple Inc., registered in the U.S. and other countries. Mac App Store is a service mark of Apple Inc.</p>
          <p>v0.2.39 public alpha · 2026</p>
        </div>
      </footer>
    </>
  );
}
