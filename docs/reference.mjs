import { globSync, readFileSync } from 'node:fs'
import { decodeHTML, escapeUTF8 as escape } from 'entities'
import { slug } from 'github-slugger'
import { extractClasses } from './godot.mjs'
import { icon } from './template.mjs'

// Public extension points. Keep engine callbacks and implementation helpers private.
const hooks = new Set(`_card_ready _layout_ready _update_display _flip_in _flip_out _focus_in _focus_out
  _container_ready _handle_card_added _handle_card_removed _handle_container_empty _handle_container_full
  _clamp_max_cards _apply_card_state _restore_card_state _check_conditions _check_group_conditions
  _check_release_conditions _check_release_group_conditions _handle_card_reordered
  _connect_card_signals _disconnect_card_signals _compute_raw_cards _handle_clicked_card _handle_reordered_cards
  _get_drag_companions _get_companion_offsets _handle_shuffled_pile _on_card_clicked _handle_card_entered
  _handle_card_exited _handle_card_dropped_on _handle_slot_lock_changed _handle_slot_hovered
  _handle_slot_unhovered _handle_slot_swapped _handle_card_rejected _handle_card_abandoned
  _handle_dropped_group _handle_mat_hovered _handle_mat_unhovered _create_card`.split(/\s+/))

const parents = {
  Container: 'Control', BaseButton: 'Control', Panel: 'Control', Control: 'CanvasItem',
  CanvasItem: 'Node', MeshInstance3D: 'GeometryInstance3D', GeometryInstance3D: 'VisualInstance3D',
  VisualInstance3D: 'Node3D', Node3D: 'Node', Node: 'Object', Resource: 'RefCounted', RefCounted: 'Object',
}
const badges = {
  CardResource: 'Abstract', CardAnimationResource: 'Abstract', ContainerShape: 'Abstract',
  CardGlobal: 'Autoload', LayoutID: 'Generated', CardViewportLayout: 'Example project',
}

// Supplemental notes for members without a GDScript doc comment.
const notes = {
  set_card_size: 'Sizes the card and its minimum size to match the active layout.',
  get_layout: 'Returns the active face, or null before a layout has been created.',
  get_local_cursor_position: 'Returns the cursor position in the supplied Control’s local coordinates.',
  rng: 'Shared random number generator used by pile shuffles.',
  back_layout_name: 'ID of the layout to display on the back of a card.',
  anim_group_checked: 'Controls the animation resource group in the Inspector.',
  focus_in_animation: 'Animation played when the card gains focus.',
  focus_out_animation: 'Animation played when the card loses focus.',
  flip_in_animation: 'Animation played as this face appears.',
  flip_out_animation: 'Animation played as this face disappears.',
  can_accept_card: 'Returns false when the slot is locked, full, or the card fails the placement rule, without emitting card_rejected.',
  get_shader: 'Returns the shader for an effect selected by name or index.',
  get_shader_parameter: 'Reads a uniform from the selected effect on this card.',
  positions: 'Card centers in container-local pixels, in card order.',
  rotations: 'Card angles in radians, in the same order as positions.',
  fade_type: 'Choose whether the face fades in or out.',
  fade_duration: 'Duration of the fade in seconds.',
  scale_value: 'Target scale of the layout.',
  custom_z_index: 'Amount added to the card’s z-index when the animation starts.',
  duration: 'Length of the animation in seconds.',
}

function description(text) {
  return text.replace(/\[\/?(?:color[^\]]*|b)\]/g, '')
    .replace(/\[br\]/g, '\n').replace(/\[\/?code\]/g, '`')
    .replace(/\[(?:(?:member|method|param|signal|enum|constant) )?([\w.]+)\]/g, '`$1`')
    .trim()
}

function members(type) {
  const result = []
  function add(item, kind, name = item.name) {
    if (name.startsWith('_') && !hooks.has(name)) return
    const text = description(item.description || item['#text'] || notes[name] || '')
    result.push({ ...item, name, kind, text, owner: type.name, anchor: slug(name) })
  }
  for (const item of type.members?.member ?? []) add(item, 'Properties')
  for (const item of type.methods?.method ?? []) {
    if (item.name === '_init') {
      if (type.name !== 'CardGlobal') add(item, 'Constructors', 'new')
    } else add(item, item.name.startsWith('_') ? 'Virtual methods' : 'Methods')
  }
  for (const item of type.signals?.signal ?? []) add(item, 'Signals')
  for (const item of type.constants?.constant ?? []) {
    if (item.enum) add(item, 'Enumerations', item.enum + '.' + item.name)
    else if (type.name === 'LayoutID') add(item, 'Constants')
  }
  return result
}

export function classPages(api, pages) {
  const entries = []
  for (const section of api.content.querySelectorAll('section')) {
    const category = section.querySelector('h2').textContent
    for (const article of section.querySelectorAll('article')) {
      const title = article.querySelector('h3')
      const label = title.textContent
      const intro = article.querySelector('p')
      const examples = article.querySelectorAll('pre > code.language-gdscript')
      if (!/^[\w.]+$/.test(label) || !intro || examples.length !== 1) throw Error('Invalid class example for ' + label)
      title.remove()
      intro.remove()
      entries.push({
        label, category, intro: intro.innerHTML, summary: intro.textContent,
        example: article.innerHTML, exampleText: article.textContent, code: examples[0].textContent,
      })
    }
  }
  const snippets = entries.map(({ label, code }) => ({ name: label, code }))
  for (const page of pages) {
    for (const code of page.content.querySelectorAll('pre[data-check] > code.language-gdscript')) {
      snippets.push({ name: code.parentElement.getAttribute('data-check'), code: code.textContent })
    }
  }
  const definitions = extractClasses(snippets)
  const source = { CardGlobal: 'addons/simple_cards/card_global.gd' }
  for (const path of globSync(['addons/simple_cards/**/*.gd', 'examples/cards/viewport_layout/**/*.gd'], { cwd: '..' })) {
    const name = readFileSync('../' + path, 'utf8').match(/^class_name (\w+)/m)?.[1]
    if (name) source[name] = path
  }
  const classes = entries.map(({ label, intro, summary, example, exampleText, category }) => {
    const type = definitions[label]
    const script = source[label.split('.')[0]]
    if (!type || !script) throw Error('Missing class definition for ' + label)
    return {
      id: 'api-' + slug(label), label, intro, summary, example, exampleText, file: api.file,
      group: api.label, category, script, parent: type.inherits,
      badge: type.experimental ? 'Experimental' : badges[label], experimental: type.experimental,
      own: members(type),
    }
  })
  const byName = new Map(classes.map(page => [page.label, page]))
  if (!classes.length || byName.size !== classes.length) throw Error('Expected unique classes in ' + api.file)
  for (const page of classes) {
    page.children = classes.filter(type => type.parent === page.label)
    page.ancestors = []
    const all = new Map(page.own.map(member => [member.name, member]))
    for (let name = page.parent; name; name = byName.get(name)?.parent || parents[name]) {
      page.ancestors.push(name)
      for (const member of byName.get(name)?.own ?? []) {
        if (member.kind === 'Constructors') continue
        if (!all.has(member.name)) all.set(member.name, member)
        else if (!all.get(member.name).text) all.get(member.name).text = member.text
      }
    }
    page.members = [...all.values()]
  }
  return classes
}

// Link common entry points directly to working examples in the guides.
const recipes = {
  'CardMoveStyle.position_callable': ['movement.html#animate-a-curved-path', 'Animate a curved path'],
  'CardMoveStyle.arc_height': ['movement.html#animate-a-curved-path', 'Built-in flight arc'],
  'CardTransfer.wait': ['movement.html#wait-for-arrival', 'Wait for arrival'],
  'CardTransfer.wait_launched': ['movement.html#wait-for-arrival', 'Chain staggered deals'],
  'CardContainer.can_accept_group': ['movement.html#accept-a-whole-group', 'Check a whole group'],
  'Card.move_to': ['first-card.html#5-move-the-card-into-a-hand', 'Move a card into a hand'],
  'Card.card_clicked': ['dealing.html#follow-one-click', 'Handle a discard'],
  'Card.refresh_layout': ['layouts.html#change-a-standard-card', 'Change a standard card'],
  'CardLayout._update_display': ['first-card.html#2-build-the-face', 'Build a custom face'],
  'CardViewportLayout.set_shader_parameter': ['layouts.html#apply-a-shader-stack', 'Tween a uniform'],
  'CardContainer.shape': ['dealing.html#fan-out-the-cards', 'Switch to a fan'],
  'CardContainer.deal_to': ['dealing.html#set-up-the-scene', 'Deal five cards'],
  'CardContainer.move_all_to': ['dealing.html#recycle-the-discard-pile', 'Recycle a discard pile'],
  'CardContainer.move_group_to': ['examples.html#move-a-run', 'Move a run in Solitaire'],
  'CardDeckManager.setup': ['dealing.html#check-the-first-deal', 'Set up the deck'],
  'CardPile.peek_cards': ['examples.html#inspect-a-pile', 'Preview three cards'],
  'CardTable.get_snapshot': ['multiplayer.html#capture-a-view', 'Hide the draw pile'],
  'CardTable.apply_snapshot': ['multiplayer.html#restore-the-table', 'Restore a table'],
}

const filter = (label, placeholder, inherited = false) => `<div class="api-search" hidden>
  ${icon('search')}<input type="search" id="filter" aria-label="${label}" placeholder="${placeholder}" autocomplete="off">
  <output for="filter"></output>
  ${inherited ? '<label><input id="inherited" type="checkbox" checked>Inherited</label>' : ''}</div>`

function heading(page, title) {
  const anchor = slug(title)
  page.outline.push({ title, anchor })
  return `<h2 id="${anchor}">${title}<a class="permalink" href="#${anchor}" aria-label="Link to ${title}">#</a></h2>`
}

export function renderIndex(page, types) {
  page.html = `<p>Browse ${types.length} classes or search for a property, method, signal or constant.</p>
    ${filter('Search API', 'Search classes and members…')}
    <div id="api-results"></div><div id="catalog">`
  for (const [title, entries] of Object.entries(Object.groupBy(types, type => type.category))) {
    page.html += heading(page, title) + entries.map(type => `<div class="catalog-entry">
      <a href="${type.id}.html">${type.label} ${icon('arrow-up-right')}</a>
      <p>${type.intro}</p></div>`).join('')
  }
  page.html += '</div>'
}

export function renderClass(page, types, search) {
  const byName = name => types.find(type => type.label === name)
  const typeName = name => {
    if (name.endsWith('[]')) return 'Array[' + typeName(name.slice(0, -2)) + ']'
    const type = byName(name)
    if (type && type !== page) return `<a href="${type.id}.html">${name}</a>`
    const owner = byName(name.split('.')[0])
    if (!type && owner && name.includes('.') && owner.own.some(m => m.kind === 'Enumerations')) {
      return `<a href="${owner.id}.html#enumerations">${name}</a>`
    }
    return escape(name)
  }
  const value = item => {
    if (item.default == null) return ''
    const type = byName(item.enum?.split('.')[0])
    const match = type?.own.find(m => m.enum === item.enum.split('.')[1] && m.value === item.default)
    return ` = <span class="literal">${escape(match?.name ?? item.default)}</span>`
  }
  const dataType = item => `<span class="datatype">${typeName(item.enum || item.type)}</span>`
  function signature(m) {
    const name = `<a class="identifier" href="#${m.anchor}">${m.name}</a>`
    if (m.kind === 'Properties') return name + ': ' + dataType(m) + value(m)
    if (m.value != null) return name + ' = <span class="literal">' + escape(m.value) + '</span>'
    const params = (m.param ?? []).map(p => p.name + ': ' + dataType(p) + value(p))
    const result = m.kind === 'Constructors' ? { type: page.label } : m.return
    return (m.qualifiers ? `<small>${m.qualifiers}</small> ` : '') + name + '(' + params.join(', ') + ')' +
      (result ? ' → ' + dataType(result) : '')
  }
  const inherited = page.ancestors.map(typeName).join(' <span>‹</span> ')
  const children = page.children.map(type => typeName(type.label)).join(', ')
  let html = `<div class="lineage"><div><b>Inherits</b> ${inherited}</div>
    ${children ? `<div><b>Inherited by</b> ${children}</div>` : ''}</div>
    <p>${page.intro} ${escape(page.experimental || '')}</p>
    <details class="example" id="example"><summary>${icon('file-code')} GDScript example ${icon('chevron-down')}</summary>
      ${page.example}</details>
    <div class="member-tools">${filter('Filter members', 'Filter members…', page.members.length > page.own.length)}</div>
    <div id="members">`
  page.outline.push({ title: 'Example', anchor: 'example' })
  for (const kind of ['Constructors', 'Properties', 'Methods', 'Signals', 'Enumerations', 'Constants', 'Virtual methods']) {
    const group = page.members.filter(m => m.kind === kind)
    if (!group.length) continue
    html += `<section>${heading(page, kind)}`
    for (const m of group) {
      const owner = byName(m.owner)
      const inherited = owner !== page
      const recipe = recipes[m.owner + '.' + m.name]
      const code = signature(m)
      const href = page.id + '.html#' + m.anchor
      const text = decodeHTML(code.replace(/<[^>]*>/g, '')) + ' ' + m.text
      search.push({ title: page.label, section: m.name, href, text, kind, inherited: inherited || undefined })
      html += `<div class="member" id="${m.anchor}">
        <h3>${code}</h3>
        ${m.text ? `<p>${escape(m.text).replace(/`([^`]+)`/g, '<code>$1</code>').replaceAll('\n', '<br>')}</p>` : ''}
        <div class="links">${inherited ? `<a class="origin" href="${owner.id}.html#${m.anchor}">From ${owner.label} ${icon('arrow-up-right')}</a>` : ''}${recipe ? `<a href="${recipe[0]}">${recipe[1]}</a>` : ''}</div>
      </div>`
    }
    html += '</section>'
  }
  page.html = html + '</div>'
}
