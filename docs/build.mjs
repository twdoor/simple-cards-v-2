import { copyFileSync, mkdirSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from 'node:fs'
import { basename, join } from 'node:path/posix'
import { escapeUTF8 as escapeHtml } from 'entities'
import GithubSlugger from 'github-slugger'
import { parseHTML } from 'linkedom'
import { createHighlighter } from 'shiki'
import { classPages, renderClass, renderIndex } from './reference.mjs'
import { brandIcon, icon, layout, repoLink } from './template.mjs'

process.chdir(import.meta.dirname)
const read = path => readFileSync(path, 'utf8')
const write = (path, data) => writeFileSync('dist/' + path, data)
const copy = (path, target = basename(path)) => copyFileSync(path, 'dist/' + target)
const fragment = html => parseHTML(`<!doctype html><html><body>${html}</body></html>`).document.body
const themes = { dark: 'github-dark-default', light: 'github-light-high-contrast' }
const highlighter = await createHighlighter({ langs: ['gdscript', 'sh', 'html'], themes: Object.values(themes) })

const navigation = {
  'Getting started': [
    ['index', 'Overview', 'house'],
    ['installation', 'Installation', 'download'],
    ['first-card', 'Your first card', 'sparkles'],
  ],
  'Guides': [
    ['dealing', 'Deal a hand', 'layers'],
    ['movement', 'Moving cards', 'move-right'],
    ['layouts', 'Card layouts', 'panels-top-left'],
    ['cards-3d', '3D cards', 'box'],
    ['multiplayer', 'Multiplayer', 'users'],
    ['examples', 'Examples', 'gamepad-2'],
  ],
  'Reference': [
    ['api', 'API reference', 'braces'],
    ['changelog', 'Changelog', 'git-branch'],
  ],
  'Contributing': [
    ['architecture', 'Find the code', 'blocks'],
    ['validation', 'Run tests', 'circle-check'],
    ['writing-docs', 'Edit the docs', 'book-open'],
    ['releasing', 'Release checklist', 'package'],
  ],
}

const pages = Object.entries(navigation).flatMap(([group, entries]) =>
  entries.map(([id, label, icon]) => {
    const file = `pages/${id}.html`
    return { id, label, icon, group, file, content: fragment(read(file)) }
  })
)
for (const file of readdirSync('pages')) {
  if (file.endsWith('.html') && !pages.some(page => page.file === 'pages/' + file)) {
    throw Error('Missing navigation entry for ' + file)
  }
}
const api = pages.find(page => page.id === 'api')
const types = classPages(api, pages)
pages.splice(pages.indexOf(api) + 1, 0, ...types)

rmSync('dist', { recursive: true, force: true })
mkdirSync('dist/assets', { recursive: true })
for (const file of ['style.css', 'site.js', 'lucide-license.txt']) copy(file)
function asset(path) {
  if (!/^assets\/(?:media\/)?[\w.-]+\.(png|svg|gif|webp)$/.test(path)) throw Error('Invalid image path ' + path)
  if (path.startsWith('assets/media/')) mkdirSync('dist/assets/media', { recursive: true })
  copy('../github/' + path, path)
  return path
}
asset(brandIcon)

// The same pixel icons used by the addon in the Godot editor.
const classIcons = {
  Card: 'card', CardMoveStyle: 'card_animation', CardTransfer: 'card_container',
  CardMesh3D: 'card_mesh_3d', CardAtlasBaker: 'card_mesh_3d',
  CardResource: 'card_resource', CardLayout: 'card_layout',
  CardContainer: 'card_container', CardHand: 'card_hand', CardPile: 'card_pile',
  CardSlot: 'card_slot', CardMat: 'card_mat', CardDeck: 'card_deck', CardDeckManager: 'card_deck',
  CardTable: 'card_container', CardGlobal: 'card', LayoutID: 'card_layout',
  ContainerShape: 'card_hand_shape', CardAnimationResource: 'card_animation',
}
for (const type of types) {
  const family = [type.label.split('.')[0], ...type.ancestors].find(name => classIcons[name])
  if (family) type.image = asset('assets/icon_' + classIcons[family] + '.png')
}

for (const font of ['geist', 'jetbrains-mono']) {
  const pkg = 'node_modules/@fontsource-variable/' + font
  copy(`${pkg}/files/${font}-latin-wght-normal.woff2`, font + '.woff2')
  copy(pkg + '/LICENSE', font + '-license.txt')
}

function codeLink(name, page) {
  const type = types.find(item => item.label === name)
  if (type && type !== page) return type.id + '.html'
  const owner = types.findLast(item => name.startsWith(item.label + '.')) ?? page
  const member = owner.members?.find(item => item.name === name || owner.label + '.' + item.name === name)
  if (member) return owner.id + '.html#' + member.anchor
}

function snippet(block) {
  const lang = block.className.replace(/^language-/, '') || 'text'
  const label = { gdscript: 'GDScript', sh: 'Shell', text: 'Text', html: 'HTML' }[lang] ?? lang
  const code = highlighter.codeToHtml(block.textContent.trimEnd(), { lang, themes, defaultColor: false })
  return `<div class="snippet"><div class="code-bar">
    ${icon(lang === 'sh' ? 'square-terminal' : 'file-code')}${escapeHtml(label)}
    <button class="copy" aria-label="Copy code" title="Copy code">${icon('copy')}${icon('check')}</button>
    </div>${code}</div>`
}

function format(content, page) {
  for (const link of content.querySelectorAll('a[href^="../../"]')) {
    const path = link.getAttribute('href').slice(6)
    const kind = statSync(join('..', path)).isDirectory() ? 'tree' : 'blob'
    link.setAttribute('href', repoLink(kind, path))
  }
  for (const image of content.querySelectorAll('img')) {
    asset(image.getAttribute('src'))
    image.setAttribute('loading', 'lazy')
  }
  for (const block of content.querySelectorAll('code')) {
    if (block.parentElement.localName === 'pre') {
      block.parentElement.outerHTML = snippet(block)
    } else if (!block.closest('a')) {
      const href = codeLink(block.textContent.replace(/\(\)$/, ''), page)
      if (href) block.outerHTML = `<a href="${href}">${block.outerHTML}</a>`
    }
  }
  for (const table of content.querySelectorAll('table')) {
    const columns = [...table.querySelectorAll('th')].map(th => th.textContent)
    for (const row of table.querySelectorAll('tbody tr')) {
      row.querySelectorAll('td').forEach((td, i) => td.setAttribute('data-label', columns[i]))
    }
    table.outerHTML = `<div class="table-wrap">${table.outerHTML}</div>`
  }
  return content.innerHTML
}

const search = []
function render(page) {
  const { id, label, content } = page
  const heading = content?.querySelector('h1')
  page.title = heading?.textContent ?? label
  heading?.remove()
  page.outline = []
  let entry = { title: label, section: '', href: id + '.html', text: '' }
  search.push(entry)

  if (page === api) {
    renderIndex(page, types)
  } else if (page.members) {
    entry.text = page.summary + ' ' + page.exampleText
    renderClass(page, types, search)
  } else {
    const slugger = new GithubSlugger()
    for (const element of content.children) {
      if (element.matches('h2, h3, h4')) {
        const title = element.textContent
        const anchor = element.id || slugger.slug(title)
        element.id = anchor
        if (element.matches('h2')) page.outline.push({ title, anchor })
        const section = element.matches('h3') && page.outline.length ? page.outline.at(-1).title + ' › ' + title : title
        entry = { title: label, section, href: id + '.html#' + anchor, text: '' }
        search.push(entry)
        element.insertAdjacentHTML('beforeend', `<a class="permalink" href="#${anchor}" aria-label="Link to this section">#</a>`)
      }
      entry.text += element.textContent + ' '
    }
  }
  if (id === 'changelog') {
    const version = read('../addons/simple_cards/plugin.cfg').match(/^version="([\d.]+)"/m)?.[1]
    const current = page.outline.find(item => item.title === 'Version ' + version)
    const options = page.outline.map(item =>
      `<option value="${item.anchor}">${escapeHtml(item.title)}</option>`).join('')
    content.querySelector('h2').insertAdjacentHTML('beforebegin', `<div class="versions">
      ${current ? `<a href="#${current.anchor}">Plugin version ${version}</a>` : ''}
      <label hidden>Jump to version <select id="version"><option value="">Select…</option>${options}</select></label>
    </div>`)
  }
  page.html = format(page.html ? fragment(page.html) : content, page)
}

for (const page of pages) render(page)
for (const page of pages) write(page.id + '.html', layout(page, pages, types))
write('search.js', 'const searchIndex = ' + JSON.stringify(search) + '\n')

// Read actual attributes so example code can show markup without producing links.
const targets = new Set(search.map(entry => entry.href))
const anchors = new Map()
for (const page of pages) {
  const file = page.id + '.html'
  const { document } = parseHTML(read('dist/' + file))
  const ids = new Set()
  for (const element of document.querySelectorAll('[id]')) {
    if (ids.has(element.id)) throw Error(`Duplicate anchor in ${file}: ${element.id}`)
    ids.add(element.id)
  }
  anchors.set(file, ids)
  for (const element of document.querySelectorAll('[href], [src]')) {
    const href = element.getAttribute('href') ?? element.getAttribute('src')
    if (!/^https?:/.test(href)) targets.add(href.startsWith('#') ? file + href : href)
  }
}
for (const href of targets) {
  const [file, hash] = href.split('#')
  if (file.includes('..') || !statSync('dist/' + file, { throwIfNoEntry: false })?.isFile() ||
      (hash && !anchors.get(file)?.has(hash))) throw Error('Broken documentation link: ' + href)
}
console.log(`Built and checked ${pages.length} pages with ${search.length} searchable sections in docs/dist`)
