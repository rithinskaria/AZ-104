import { useState } from 'react';
import { buildCommand, isSafeLabel, themes } from './command.js';

const stages = [
  {
    number: '01',
    name: 'Resolve',
    role: 'Node build stage',
    summary: 'Install the exact dependencies from the lockfile.',
    detail: 'The lockfile is copied before the source. Docker can reuse the npm ci layer when only React code changes.',
    snippet: 'COPY package.json package-lock.json ./\nRUN npm ci --no-audit --no-fund',
  },
  {
    number: '02',
    name: 'Compile',
    role: 'React + Vite',
    summary: 'Turn the React project into static assets.',
    detail: 'LAB_EDITION and LAB_THEME become public build-time values. Change them and rebuild to change the shipped page.',
    snippet: 'ARG LAB_EDITION=build-one\nARG LAB_THEME=violet\nRUN npm run build',
  },
  {
    number: '03',
    name: 'Serve',
    role: 'Unprivileged nginx',
    summary: 'Ship the compiled site without Node or source code.',
    detail: 'The runtime image listens on port 8080 as a non-root user and has its own /healthz endpoint.',
    snippet: 'FROM nginxinc/nginx-unprivileged:stable-alpine\nCOPY --from=build /app/dist/ /usr/share/nginx/html/\nUSER 101',
  },
  {
    number: '04',
    name: 'Publish',
    role: 'ACR Quick Task',
    summary: 'Tag and push the finished image from Azure.',
    detail: 'az acr build uploads the Docker context and executes both Dockerfile stages in Azure. This page does not query your registry.',
    snippet: 'az acr build --registry $acr --image az104/build-studio:v1 --platform linux/amd64 .',
  },
];

const themeLabels = {
  violet: 'Violet',
  cyan: 'Cyan',
  amber: 'Amber',
};

function App() {
  const builtEdition = import.meta.env.VITE_LAB_EDITION || 'local-preview';
  const builtTheme = import.meta.env.VITE_LAB_THEME || 'violet';
  const [theme, setTheme] = useState(builtTheme);
  const [activeStage, setActiveStage] = useState(0);
  const [platform, setPlatform] = useState('linux/amd64');
  const [tag, setTag] = useState('v2');
  const [edition, setEdition] = useState('build-two');
  const [copyMessage, setCopyMessage] = useState('');
  const tagValid = isSafeLabel(tag);
  const editionValid = isSafeLabel(edition);
  const command = tagValid && editionValid
    ? buildCommand({ tag, edition, platform, theme })
    : '';
  const selected = stages[activeStage];

  async function copyCommand() {
    try {
      await navigator.clipboard.writeText(command);
      setCopyMessage('Copied. Run it in the PowerShell session where $acr is set.');
    } catch {
      setCopyMessage('Clipboard unavailable. Select and copy the command manually.');
    }
  }

  return (
    <div className={`app-shell theme-${theme}`}>
      <div className="ambient ambient-one" aria-hidden="true" />
      <div className="ambient ambient-two" aria-hidden="true" />

      <header className="site-header page-width">
        <a className="brand" href="#top" aria-label="Build Studio home">
          <span className="brand-mark" aria-hidden="true"><span /><span /><span /></span>
          <span>build<span className="brand-accent">/</span>studio</span>
        </a>
        <nav className="main-nav" aria-label="Page sections">
          <a href="#pipeline">The pipeline</a>
          <a href="#command">Build command</a>
        </nav>
        <span className="course-pill">KodeKloud <span aria-hidden="true">/</span> AZ-104</span>
      </header>

      <main id="top" className="page-width">
        <section className="hero" aria-labelledby="hero-heading">
          <div className="hero-copy">
            <p className="eyebrow"><span className="eyebrow-line" /> ACR TASKS / INTERACTIVE LAB</p>
            <h1 id="hero-heading">From source to <span>shippable image.</span></h1>
            <p className="hero-description">
              Build a React site with Node, serve it with nginx, and publish the result
              with an Azure Container Registry Quick Task. Explore each layer before
              you run the real build.
            </p>
            <div className="hero-actions">
              <a className="primary-link" href="#pipeline">Explore the pipeline <span aria-hidden="true">↗</span></a>
              <a className="secondary-link" href="#command">Prepare a build command <span aria-hidden="true">→</span></a>
            </div>
            <div className="edition-strip">
              <span className="edition-dot" aria-hidden="true" />
              <span>BAKED INTO THIS IMAGE</span>
              <strong>{builtEdition}</strong>
              <span className="edition-divider" aria-hidden="true" />
              <span>{themeLabels[builtTheme]} theme</span>
            </div>
          </div>

          <div className="hero-visual" aria-label="Build pipeline overview">
            <div className="visual-topline"><span>BUILD RECIPE</span><span className="window-dots" aria-hidden="true">● ● ●</span></div>
            <div className="visual-stage">
              <div className="visual-icon source-icon" aria-hidden="true">{'{}'}</div>
              <div><small>SOURCE</small><strong>React + Vite</strong></div>
              <span className="visual-number">01</span>
            </div>
            <div className="visual-connector" aria-hidden="true"><span /></div>
            <div className="visual-stage">
              <div className="visual-icon image-icon" aria-hidden="true">▤</div>
              <div><small>RUNTIME</small><strong>nginx · non-root</strong></div>
              <span className="visual-number">02</span>
            </div>
            <div className="visual-connector" aria-hidden="true"><span /></div>
            <div className="visual-stage">
              <div className="visual-icon registry-icon" aria-hidden="true">◎</div>
              <div><small>DESTINATION</small><strong>Your Azure registry</strong></div>
              <span className="visual-number">03</span>
            </div>
            <div className="visual-footnote">Node stays in the build stage. The final image serves static files on port 8080.</div>
          </div>
        </section>

        <div className="fact-grid" aria-label="Image design facts">
          <div className="fact-card"><strong>02</strong><span>Dockerfile stages</span><small>Build + runtime</small></div>
          <div className="fact-card"><strong>8080</strong><span>Container port</span><small>Unprivileged nginx</small></div>
          <div className="fact-card"><strong>0</strong><span>Node processes at runtime</span><small>Only static assets ship</small></div>
        </div>

        <section id="pipeline" className="content-section" aria-labelledby="pipeline-heading">
          <div className="section-heading">
            <div>
              <p className="eyebrow">01 / WHAT ACTUALLY HAPPENS</p>
              <h2 id="pipeline-heading">Follow the image through.</h2>
            </div>
            <p>Click a stage to inspect the Dockerfile and see what the registry build will do.</p>
          </div>
          <div className="pipeline-layout">
            <div className="stage-list">
              {stages.map((stage, index) => (
                <button
                  type="button"
                  className={`stage-button ${activeStage === index ? 'is-active' : ''}`}
                  key={stage.number}
                  onClick={() => setActiveStage(index)}
                  aria-pressed={activeStage === index}
                >
                  <span className="stage-number">{stage.number}</span>
                  <span className="stage-label"><strong>{stage.name}</strong><small>{stage.summary}</small></span>
                  <span className="stage-arrow" aria-hidden="true">↗</span>
                </button>
              ))}
            </div>
            <article className="stage-detail" aria-live="polite">
              <span className="detail-eyebrow">{selected.role} / {selected.number}</span>
              <h3>{selected.name}</h3>
              <p>{selected.detail}</p>
              <div className="code-card">
                <div className="code-header"><span className="code-lights" aria-hidden="true">● ● ●</span><span>DOCKERFILE / TASK</span></div>
                <pre><code>{selected.snippet}</code></pre>
              </div>
            </article>
          </div>
        </section>

        <section id="command" className="content-section command-section" aria-labelledby="command-heading">
          <div className="section-heading">
            <div>
              <p className="eyebrow">02 / MAKE IT YOURS</p>
              <h2 id="command-heading">Prepare your next build.</h2>
            </div>
            <p>Choose an architecture and a build-time edition. Nothing is sent to Azure until you run the command.</p>
          </div>
          <div className="command-layout">
            <div className="controls-panel">
              <label htmlFor="image-tag">Image tag <span className="field-note">unique per demo take</span></label>
              <input
                id="image-tag"
                value={tag}
                onChange={(event) => { setTag(event.target.value); setCopyMessage(''); }}
                aria-invalid={!tagValid}
                aria-describedby={!tagValid ? 'tag-error' : undefined}
                spellCheck="false"
              />
              {!tagValid && <p className="field-error" id="tag-error">Use 1–41 lowercase letters, digits, dots, underscores or hyphens; start with a letter or digit.</p>}

              <label htmlFor="edition">Edition shown in the page</label>
              <input
                id="edition"
                value={edition}
                onChange={(event) => { setEdition(event.target.value); setCopyMessage(''); }}
                aria-invalid={!editionValid}
                aria-describedby={!editionValid ? 'edition-error' : undefined}
                spellCheck="false"
              />
              {!editionValid && <p className="field-error" id="edition-error">Use a short lowercase label without spaces or shell characters.</p>}

              <fieldset className="platform-field">
                <legend>Target architecture</legend>
                <div className="segmented">
                  {['linux/amd64', 'linux/arm64'].map((option) => (
                    <button
                      type="button"
                      key={option}
                      className={platform === option ? 'selected' : ''}
                      aria-pressed={platform === option}
                      onClick={() => { setPlatform(option); setCopyMessage(''); }}
                    >
                      {option}
                    </button>
                  ))}
                </div>
              </fieldset>

              <fieldset className="theme-field">
                <legend>Preview theme <span className="field-note">baked in by a rebuild</span></legend>
                <div className="theme-options">
                  {themes.map((option) => (
                    <button
                      type="button"
                      key={option}
                      onClick={() => { setTheme(option); setCopyMessage(''); }}
                      className={`theme-option ${option === theme ? 'selected' : ''}`}
                      aria-label={`${themeLabels[option]} theme`}
                      aria-pressed={option === theme}
                    >
                      <span className={`theme-swatch swatch-${option}`} aria-hidden="true" />
                      {themeLabels[option]}
                    </button>
                  ))}
                </div>
              </fieldset>
            </div>
            <div className="command-panel">
              <div className="panel-title"><span>YOUR ACR QUICK TASK</span><span className="panel-badge">PowerShell</span></div>
              <pre><code>{command || 'Enter a valid image tag and edition to preview a command.'}</code></pre>
              <div className="command-bottom">
                <p>Uses <code>$acr</code> from the README. ACR builds on the selected platform, regardless of your Mac or Windows CPU.</p>
                <button type="button" className="copy-button" onClick={copyCommand} disabled={!command}>Copy command</button>
              </div>
              <p className="copy-message" role="status">{copyMessage}</p>
            </div>
          </div>
        </section>
      </main>

      <footer className="site-footer page-width">
        <span>build/studio <span className="brand-accent">/</span> KodeKloud AZ-104</span>
        <span>Educational preview. No live ACR data is shown.</span>
      </footer>
    </div>
  );
}

export default App;
