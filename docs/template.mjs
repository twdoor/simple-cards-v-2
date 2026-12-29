import { spawnSync } from 'node:child_process'
import { icons as lucide } from '@iconify-json/lucide'
import { icons as brands } from '@iconify-json/simple-icons'
import { escapeUTF8 as escapeHtml } from 'entities'

const repo = 'https://github.com/twdoor/simple-cards-v-2'
export const brandIcon = 'assets/simple_cards_icon.svg'

// Local previews can link to files that haven't landed on main yet.
const upstream = spawnSync('git', ['rev-parse', '--abbrev-ref', '@{upstream}'], {
  cwd: import.meta.dirname, encoding: 'utf8',
}).stdout?.trim()
const branch = upstream?.startsWith('origin/') ? upstream.slice(7).split('/').map(encodeURIComponent).join('/') : 'main'

export function repoLink(action, path) {
  return `${repo}/${action}/${branch}/${path}`
}

export function icon(name) {
  const { body } = lucide.icons[name] ?? brands.icons[name]
  return `<svg class="icon ${name}" viewBox="0 0 24 24" aria-hidden="true">${body}</svg>`
}

const header = `
<header>
  <div class="topbar">
    <button id="menu" aria-label="Toggle navigation" aria-expanded="false" aria-controls="navigation">${icon('menu')}${icon('x')}</button>
    <a class="brand" href="index.html"><img src="${brandIcon}" width="36" height="36" alt="">Simple Cards</a>
    <span class="docs-label">Documentation</span>
    <button id="search" aria-keyshortcuts="Control+k Meta+k /">${icon('search')}<span>Search docs</span><kbd>Ctrl K</kbd></button>
    <a class="github-link" href="${repo}" aria-label="Simple Cards on GitHub">${icon('github')}<span>GitHub</span>${icon('arrow-up-right')}</a>
    <button id="theme" aria-label="Switch color theme" title="Switch color theme">${icon('sun')}${icon('moon')}</button>
  </div>
</header>
<dialog id="search-dialog" aria-label="Search documentation">
  <div class="search-bar">
    ${icon('search')}<input type="text" inputmode="search" aria-label="Search docs" placeholder="Search guides, classes and methods…" autocomplete="off" autofocus>
    <button aria-label="Close search">${icon('x')}</button>
  </div>
  <div id="results"></div>
  <div class="shortcuts"><kbd>↑</kbd><kbd>↓</kbd> Navigate <kbd>Enter</kbd> Open <kbd>Esc</kbd> Close</div>
</dialog>
<dialog id="viewer" aria-label="Full-size screenshot">
  <button aria-label="Close screenshot">${icon('x')}</button>
</dialog>`

function sidebar(page, pages, types) {
  const active = item => page === item ? ' aria-current="page"' : ''
  const link = item => {
    const symbol = item.image ? `<img src="${item.image}" width="16" height="16" alt="">` : icon(item.icon)
    return `<a href="${item.id}.html"${active(item)}>${symbol}${item.label}</a>`
  }
  const reference = page.id === 'api' || page.members
  const links = reference ? types : pages.filter(item => item.icon)
  const groups = Object.groupBy(links, item => item.category ?? item.group)
  return `<nav id="navigation" aria-label="Documentation"${reference ? ' class="reference-nav"' : ''}>
    ${reference ? `<section><a href="index.html">${icon('arrow-left')} Back to guides</a>
      ${link(pages.find(item => item.id === 'api'))}</section>` : ''}
    ${Object.entries(groups).map(([group, items]) => `<section><h2>${group}</h2>
      ${items.map(link).join('')}
    </section>`).join('')}
  </nav>`
}

const home = `
<section class="hero">
  <div>
    <div class="engine">${icon('godotengine')} Godot 4.7.2+</div>
    <h1>Simple Cards</h1>
    <p>Design a card face once. Use it in a draggable 2D hand or flip it on a 3D table in Godot.</p>
    <div class="actions">
      <a href="installation.html" class="primary">Get started ${icon('arrow-right')}</a>
      <a href="api.html">${icon('code-xml')} API reference</a>
    </div>
  </div>
  <img class="art" src="${brandIcon}" width="128" height="128" alt="">
</section>
<section class="explore">
  <h2>Explore the docs</h2>
  <div class="guides">
    <a href="first-card.html">
      ${icon('sparkles')}${icon('arrow-up-right')}
      <h3>Your first card</h3><p>Create a card, give it a face, and move it into a hand.</p>
    </a>
    <a href="dealing.html">
      ${icon('layers')}${icon('arrow-up-right')}
      <h3>Deal a hand</h3><p>Draw five cards, discard one, and refill the hand.</p>
    </a>
    <a href="cards-3d.html">
      ${icon('box')}${icon('arrow-up-right')}
      <h3>3D cards</h3><p>Flip a card, change its finish and drop it on a table.</p>
    </a>
    <a href="multiplayer.html">
      ${icon('users')}${icon('arrow-up-right')}
      <h3>Multiplayer</h3><p>Sync card state and keep each player's hand private.</p>
    </a>
  </div>
</section>`

function sourceLink(page) {
  const [href, symbol, label] = page.script
    ? [repoLink('blob', page.script), 'file-code', 'View source on GitHub']
    : [repoLink('edit', 'docs/' + page.file), 'pencil', 'Edit this page on GitHub']
  return `<a class="source" href="${href}">${icon(symbol)} ${label} ${icon('arrow-up-right')}</a>`
}

function article(page, pages) {
  const { title, group, outline, html } = page
  const i = pages.indexOf(page)
  const prev = pages[i - 1]
  const next = pages[i + 1]
  const parent = group === 'API reference' ? '<a href="api.html">API reference</a>' : group
  return `
    <div class="reader">
      <article>
        <div class="crumb"><a href="index.html">Docs</a>${icon('chevron-right')}${parent}</div>
        <h1>${escapeHtml(title)}${page.badge ? ` <span class="badge">${page.badge}</span>` : ''}</h1>
        <div class="prose">${html}</div>
        ${sourceLink(page)}
        <nav class="pager" aria-label="Adjacent pages">
          <a href="${prev.id}.html">${icon('arrow-left')} ${prev.label}</a>
          ${next ? `<a href="${next.id}.html">${next.label} ${icon('arrow-right')}</a>` : ''}
        </nav>
      </article>
      ${outline.length > 1 ? `<aside><h2>On this page</h2>
        ${outline.map(item => `<a href="#${item.anchor}">${escapeHtml(item.title)}</a>`).join('')}
      </aside>` : ''}
    </div>`
}

export function layout(page, pages, types) {
  const overview = page.id === 'index'
  const title = overview ? 'Simple Cards' : escapeHtml(page.title) + ' · Simple Cards'
  return `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>${title} Documentation</title>
  <meta name="description" content="${title}. Guides, examples and API documentation for building card games in Godot.">
  <link rel="icon" type="image/svg+xml" href="${brandIcon}">
  <script>try { document.documentElement.dataset.theme = localStorage.getItem('sc-theme') || 'dark' } catch {}</script>
  <link rel="stylesheet" href="style.css">
  <script defer src="search.js"></script>
  <script defer src="site.js"></script>
</head>
<body>
  <a class="skip" href="#content">Skip to content</a>
  ${header}
  <div class="frame">
    ${sidebar(page, pages, types)}
    <main id="content" tabindex="-1">
      ${overview ? home + `<section class="prose quick">${page.html}</section>` + sourceLink(page) : article(page, pages)}
    </main>
  </div>
</body>
</html>`
}
