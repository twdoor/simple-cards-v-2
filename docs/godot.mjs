import { execFileSync, spawnSync } from 'node:child_process'
import { cpSync, globSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { XMLParser } from 'fast-xml-parser'

function executable() {
  if (process.env.GODOT) return process.env.GODOT
  const versions = spawnSync('godothub', ['versions', '--no-color'], { encoding: 'utf8' })
  return versions.stdout?.match(/^\s*4\.7\.2-stable\t(.+)$/m)?.[1].trim() || 'godot'
}

// Compile the snippets in a regular scene so the CardGlobal autoload is available.
// The scripts are loaded, never attached to nodes or played.
function checkExamples(project, run, snippets) {
  const files = new Set()
  const paths = snippets.map(({ name, code }) => {
    const file = 'example_' + name.replaceAll('.', '_') + '.gd'
    if (!/^[\w.]+$/.test(name) || files.has(file)) throw Error('Invalid or duplicate example name ' + name)
    files.add(file)
    writeFileSync(join(project, file), (code.startsWith('func ') ? 'extends Node\n' : '') + code)
    return 'res://' + file
  })
  writeFileSync(join(project, 'check.gd'), `extends Node

func _ready() -> void:
    var failures := 0
    for path in ${JSON.stringify(paths)}:
        var script := load(path) as GDScript
        if not script or not script.can_instantiate():
            push_error("Could not compile " + path)
            failures += 1
    get_tree().quit(1 if failures else 0)
`)
  writeFileSync(join(project, 'check.tscn'), `[gd_scene format=3]
[ext_resource type="Script" path="res://check.gd" id="1"]
[node name="Check" type="Node"]
script = ExtResource("1")
`)
  run('res://check.tscn')
}

// Import in isolation. Godot can update editor caches and regenerate LayoutID on import.
export function extractClasses(snippets) {
  const godot = executable()
  const temp = mkdtempSync(join(tmpdir(), 'simple-cards-docs-'))
  const project = join(temp, 'project')
  const output = join(temp, 'xml')
  const run = (...args) => {
    const log = execFileSync(godot, ['--headless', '--path', project, ...args],
      { cwd: project, encoding: 'utf8', timeout: 90000 })
    if (log.includes('SCRIPT ERROR:')) throw Error(log)
  }
  try {
    mkdirSync(output)
    for (const path of ['project.godot', 'addons/simple_cards', 'examples', 'github/assets/simple_card_v2.png']) {
      cpSync('../' + path, join(project, path), { recursive: true })
    }
    run('--editor', '--import', '--quit')
    for (const dir of ['addons/simple_cards', 'examples/cards/viewport_layout']) {
      run('--doctool', output, '--gdscript-docs', 'res://' + dir)
    }
    checkExamples(project, run, snippets)
    const parser = new XMLParser({
      ignoreAttributes: false, attributeNamePrefix: '', parseTagValue: false,
      isArray: tag => ['method', 'member', 'signal', 'constant', 'param'].includes(tag),
    })
    return Object.fromEntries(globSync('*.xml', { cwd: output }).map(file => {
      const type = parser.parse(readFileSync(join(output, file), 'utf8')).class
      return [type.name, type]
    }))
  } finally {
    rmSync(temp, { recursive: true, force: true })
  }
}
