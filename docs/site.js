const root = document.documentElement
const menu = document.querySelector('#menu')
const sidebar = document.querySelector('#navigation')
const dialog = document.querySelector('#search-dialog')
const viewer = document.querySelector('#viewer')
const input = dialog.querySelector('input')
const results = document.querySelector('#results')
const search = document.querySelector('#search')

document.querySelector('#theme').onclick = () => {
  root.dataset.theme = root.dataset.theme === 'light' ? 'dark' : 'light'
  try { localStorage.setItem('sc-theme', root.dataset.theme) } catch {}
}

function revealCurrentPage() {
  const active = sidebar.querySelector('[aria-current]')
  if (active.offsetTop + active.offsetHeight > sidebar.clientHeight) {
    sidebar.scrollTop = active.offsetTop - sidebar.clientHeight / 2
  }
}
revealCurrentPage()
menu.onclick = () => {
  menu.ariaExpanded = menu.ariaExpanded !== 'true'
  if (menu.ariaExpanded === 'true') revealCurrentPage()
}
document.addEventListener('click', event => {
  if (!event.target.closest('#navigation, #menu')) menu.ariaExpanded = 'false'
})
document.addEventListener('keydown', event => {
  if (event.key === 'Escape' && menu.ariaExpanded === 'true') {
    menu.ariaExpanded = 'false'
    menu.focus()
  }
  if (viewer.open || dialog.open) return
  if ((event.key === 'k' && (event.ctrlKey || event.metaKey)) || (event.key === '/' && !event.target.matches('input'))) {
    event.preventDefault()
    search.click()
  }
})

const version = document.querySelector('#version')
if (version) {
  version.closest('label').hidden = false
  version.onchange = () => {
    if (version.value) location.hash = version.value
    version.value = ''
  }
}

const outline = [...document.querySelectorAll('aside a')]
if (outline.length) {
  const headings = outline.map(a => document.getElementById(a.hash.slice(1)))
  const limit = document.querySelector('.member-tools') ? 166 : 114
  function markSection() {
    const current = headings.findLastIndex(h => h.offsetHeight && h.getBoundingClientRect().top <= limit)
    outline.forEach((a, i) => { a.ariaCurrent = i === current ? 'location' : null })
  }
  addEventListener('scroll', markSection, { passive: true })
  markSection()
}

for (const button of document.querySelectorAll('button.copy')) {
  button.onclick = async () => {
    const code = button.closest('.snippet').querySelector('code')
    try {
      await navigator.clipboard.writeText(code.textContent)
      button.classList.add('copied')
      button.ariaLabel = 'Copied'
    } catch {
      const selection = window.getSelection()
      selection.selectAllChildren(code)
      button.ariaLabel = 'Code selected. Copy with Ctrl+C or Command+C.'
    }
    button.title = button.ariaLabel
    setTimeout(() => {
      button.classList.remove('copied')
      button.title = button.ariaLabel = 'Copy code'
    }, 2000)
  }
}

// Indexes are plain local scripts so search also works when opening index.html from disk.
function rank(item, query, words) {
  const title = item.title.toLowerCase()
  const heading = item.section.toLowerCase()
  const text = item.text.toLowerCase()
  if (item.inherited && !query.includes(title)) return 0
  if (title === 'changelog' && /^v?\d+(?:\.\d+)+$/.test(query)) {
    return heading === 'version ' + query.replace(/^v/, '') ? 100 : 0
  }
  const haystack = title + ' ' + heading + ' ' + (item.kind ?? '').toLowerCase() + ' ' + text
  if (!words.every(word => haystack.includes(word))) return 0
  if ((title === query && !heading) || title + '.' + heading === query) return 100
  if (heading === query || (query.startsWith(title + ' ') && heading === words.at(-1))) return 90
  if (item.kind && heading.includes(query)) return 88
  if (item.href.startsWith('api-') && text.includes('func ' + words.at(-1) + '(')) return 85
  if (title.includes(query) && !heading) return 80
  if (heading.includes(query)) return 70
  if (title === 'changelog') return 1
  return 10
}

function findResults(query, apiOnly = false) {
  const words = query.split(/[.\s()]+/).filter(Boolean)
  const entries = apiOnly ? searchIndex.filter(item => item.href.startsWith('api-')) : searchIndex
  return entries.map(item => ({ item, score: rank(item, query, words) }))
    .filter(match => match.score).sort((a, b) => b.score - a.score).map(match => match.item)
}

function showResults() {
  const query = input.value.toLowerCase().trim().replace(/\(\)$/, '')
  const words = query.split(/[.\s()]+/).filter(Boolean)
  const matches = words.length ? findResults(query)
    : searchIndex.filter(item => !item.section && !item.href.startsWith('api-'))
  results.replaceChildren()
  results.scrollTop = 0
  for (const item of matches.slice(0, 20)) {
    const link = document.createElement('a')
    link.href = item.href
    link.textContent = [item.title, item.section].filter(Boolean).join(' › ')
    if (query && item.text) {
      const text = item.text.replaceAll('`', '').replace(/\s+/g, ' ')
      const start = Math.max(0, text.toLowerCase().indexOf(words.at(-1)) - 24)
      const snippet = document.createElement('small')
      const preview = text.slice(start, start + 140)
      snippet.textContent = start ? '…' + preview.slice(preview.indexOf(' ') + 1) : preview
      link.append(snippet)
    }
    link.onclick = () => dialog.close()
    results.append(link)
  }
  if (matches.length) results.firstElementChild.className = 'selected'
  else results.innerHTML = '<p>No matches. Try a class name or method.</p>'
}

if (/Mac|iPhone|iPad/.test(navigator.platform)) search.querySelector('kbd').textContent = '⌘ K'
search.onclick = () => {
  input.value = ''
  showResults()
  dialog.showModal()
  input.focus()
}
dialog.querySelector('button').onclick = () => dialog.close()
dialog.onclick = event => { if (event.target === dialog) dialog.close() }
input.oninput = showResults
input.onkeydown = event => {
  const active = results.querySelector('.selected')
  if (!active) return
  if (event.key === 'Enter') active.click()
  if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
    event.preventDefault()
    const next = event.key === 'ArrowDown'
      ? active.nextElementSibling || results.firstElementChild
      : active.previousElementSibling || results.lastElementChild
    active.classList.remove('selected')
    next.classList.add('selected')
    next.scrollIntoView({ block: 'nearest' })
  }
}

const fullSize = new Image()
fullSize.alt = ''
for (const img of document.querySelectorAll('.prose p > img:only-child')) {
  const link = document.createElement('a')
  link.className = 'screenshot'
  link.href = img.src
  link.title = 'Enlarge screenshot'
  img.replaceWith(link)
  link.append(img)
  link.onclick = event => {
    if (event.ctrlKey || event.metaKey || event.shiftKey) return
    event.preventDefault()
    viewer.append(fullSize)
    fullSize.src = img.src
    fullSize.alt = img.alt
    viewer.showModal()
  }
}
viewer.onclick = () => viewer.close()

const filter = document.querySelector('#filter')
if (filter) {
  const field = filter.closest('.api-search')
  const count = field.querySelector('output')
  const catalog = document.querySelector('#catalog')
  const list = document.querySelector('#api-results')
  const example = document.querySelector('#example')
  const inherited = document.querySelector('#inherited')
  const members = [...document.querySelectorAll('.member')].map(node => ({
    node, inherited: !!node.querySelector('.origin'), text: (node.id + ' ' + node.textContent).toLowerCase(),
  }))
  const name = document.querySelector('h1').firstChild.textContent.trim().toLowerCase()
  field.hidden = false

  function update() {
    const query = filter.value.trim().toLowerCase().replace(/\(\)$/, '')
    if (catalog) {
      catalog.hidden = !!query
      list.replaceChildren()
      const matches = query ? findResults(query, true) : []
      count.textContent = query ? String(matches.length) : ''
      for (const item of matches) {
        const link = document.createElement('a')
        link.href = item.href
        link.textContent = [item.title, item.section].filter(Boolean).join('.')
        const kind = document.createElement('small')
        kind.textContent = item.kind ?? 'Class'
        link.append(kind)
        list.append(link)
      }
      if (query && !matches.length) list.textContent = 'No matches. Try a class name or member.'
    } else {
      const term = query.startsWith(name + '.') ? query.slice(name.length + 1) : query
      const words = term.split(/[.\s()]+/).filter(Boolean)
      for (const item of members) {
        item.node.hidden = (item.inherited && !inherited.checked) || !words.every(word => item.text.includes(word))
      }
      const visible = members.filter(({ node }) => !node.hidden).length
      count.textContent = term ? visible + ' of ' + members.length : visible + ' members'
      for (const section of document.querySelectorAll('#members section')) {
        section.hidden = !section.querySelector('.member:not([hidden])')
      }
    }
    for (const a of outline) a.hidden = !document.getElementById(a.hash.slice(1)).offsetHeight
  }
  filter.oninput = update
  if (inherited) inherited.onchange = update
  filter.onkeydown = event => {
    if (event.key === 'Enter') {
      const target = catalog ? list.querySelector('a') :
        document.querySelector('.member:not([hidden]) .identifier')
      target?.click()
    }
  }
  function revealAnchor() {
    const target = document.getElementById(location.hash.slice(1))
    if (example && target === example) example.open = true
    if (target && !target.offsetHeight) {
      filter.value = ''
      if (inherited) inherited.checked = true
      update()
      target.scrollIntoView()
    }
  }
  window.addEventListener('hashchange', revealAnchor)
  update()
  revealAnchor()
}
