-- Prólogo de bloodshell. Corre antes que la config y arma la API de Lua.
-- Blood no puede guardar funciones de Lua: acá cada una recibe un número y Blood llama a
-- __dispatch(número). También se anota acá qué dato leyó cada ventana y cada componente, para
-- volver a ejecutar solo lo afectado.

local setmetatable, rawget, rawset, type, pairs, ipairs, tostring, pcall, error =
  setmetatable, rawget, rawset, type, pairs, ipairs, tostring, pcall, error

-- Pedidos a Blood: se juntan durante una llamada y se entregan al final con __flush.
local effects = {}
local function effect(e) effects[#effects + 1] = e end

---------------------------------------------------------------- lecturas y dueños

-- Un dueño es algo que se vuelve a ejecutar: una ventana o un componente.
local owner = nil
local dirty, dirty_count = {}, 0
local handlers, next_handler = {}, 1
local services_used = {}

local function new_owner(run)
  return { run = run, cells = {}, ids = {}, used = 0, parts = {}, runs = 0 }
end

local function mark(o)
  if not dirty[o] and not o.dead then
    dirty[o], o.done = true, false
    dirty_count = dirty_count + 1
  end
end

local function read(cell)
  if owner and not cell.subs[owner] then
    cell.subs[owner] = true
    cell.count = cell.count + 1
    owner.cells[cell] = true
  end
end

local function forget(o)
  for cell in pairs(o.cells) do
    if cell.subs[o] then
      cell.subs[o] = nil
      cell.count = cell.count - 1
    end
  end
  o.cells = {}
end

local function changed(cell)
  for o in pairs(cell.subs) do mark(o) end
end

local dead_parts = {}
local function kill(o)
  forget(o)
  o.dead = true
  if dirty[o] then dirty[o] = nil; dirty_count = dirty_count - 1 end
  -- El número no vuelve a usarse: lo que se está yendo de la pantalla todavía puede nombrarlo.
  for i = 1, #o.ids do handlers[o.ids[i]] = nil end
  if o.up then dead_parts[#dead_parts + 1] = o.id end
  for _, p in pairs(o.parts) do kill(p) end
end

-- Los números de un dueño se reusan en orden, así volver a ejecutarlo no gasta números nuevos.
local function handler(f)
  if not f then return nil end
  local o = owner
  if not o then
    local id = next_handler
    next_handler = id + 1
    handlers[id] = f
    return id
  end
  o.used = o.used + 1
  local id = o.ids[o.used]
  if not id then
    id = next_handler
    next_handler = id + 1
    o.ids[o.used] = id
  end
  handlers[id] = f
  return id
end

local function execute(o, ...)
  forget(o)
  o.used = 0
  o.runs = o.runs + 1
  o.seen = {}
  o.order, o.at = 0, 0
  local before = owner
  owner = o
  local ok, out = pcall(o.run, ...)
  owner = before
  -- Con un error sigue en pantalla lo anterior, así que sus componentes tienen que seguir vivos.
  if not ok then error(out, 0) end
  for k, p in pairs(o.parts) do
    if not o.seen[k] then kill(p); o.parts[k] = nil end
  end
  return out
end

-- Un error en una vista no frena a las demás. Lo que leyó antes de fallar queda anotado, así que
-- vuelve a intentar cuando cambie.
local stuck
local function attempt(o, where, ...)
  local start = __clock()
  stuck = o
  local ok, out = pcall(execute, o, ...)
  stuck, o.done = nil, true
  o.ms = (o.ms or 0) + __clock() - start
  if ok then return out, true end
  effect { op = "error", message = tostring(out), window = where }
  return nil, false
end

-- watch(function() return audio.volume end, function(nuevo, anterior) ... end)
-- Corre la segunda función cuando cambia lo que devuelve la primera, no al arrancar.
local same
function watch(get, f)
  local last, first = nil, true
  local o = new_owner(function()
    local v = get()
    if first or not same(v, last) then
      local was, run = last, not first
      last, first = v, false
      if run then
        local me = owner
        owner = nil
        local ok, e = pcall(f, v, was)
        owner = me
        if not ok then error(e, 0) end
      end
    end
  end)
  o.watcher = true
  mark(o)
  return { stop = function() kill(o) end }
end

---------------------------------------------------------------- state y servicios

function same(a, b)
  if a == b then return true end
  if type(a) ~= "table" or type(b) ~= "table" then return false end
  for k, v in pairs(a) do if not same(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

local function store(service)
  local values, cells = {}, {}
  local function cell(k)
    local c = cells[k]
    if not c then
      c = { subs = {}, count = 0, service = service }
      cells[k] = c
    end
    return c
  end
  local function set(k, v)
    if type(v) == "table" and values[k] == v or not same(values[k], v) then
      values[k] = v
      if cells[k] then changed(cells[k]) end
    end
  end
  return values, cells, cell, set
end

function state(init)
  local values, _, cell, set = store(nil)
  for k, v in pairs(init or {}) do values[k] = v end
  return setmetatable({}, {
    __index = function(_, k) if owner then read(cell(k)) end; return values[k] end,
    __newindex = function(_, k, v) set(k, v) end,
  })
end

-- Un servicio vive en Blood. Leer un valor adentro de una vista o de un `watch` lo arranca; cuando
-- nadie más lo lee, se detiene. `methods` son los pedidos que acepta.
local services, methods_of = {}, {}
local function service(name, methods, defaults)
  local values, cells, cell, set = store(name)
  for k, v in pairs(defaults or {}) do values[k] = v end
  local known, events = {}, {}
  services[name] = { values = values, cells = cells, set = set, events = events }
  for _, m in ipairs(methods or {}) do
    -- Una función entre los argumentos recibe la respuesta, una sola vez.
    known[m] = function(...)
      local args = { ... }
      for i, a in pairs(args) do if type(a) == "function" then args[i] = __once(a) end end
      effect { op = "call", service = name, method = m, args = args }
    end
  end
  -- on("evento", f): mientras haya alguien escuchando el servicio no se detiene.
  function known.on(event, f)
    events[event] = events[event] or {}
    events[event][#events[event] + 1] = f
    services_used[name] = "always"
  end
  -- Para usarlo fuera de una vista sin que se apague.
  function known.keep() services_used[name] = "always" end
  methods_of[name] = known
  return setmetatable({}, {
    __index = function(_, k)
      local m = known[k]
      if m then return m end
      if owner then read(cell(k)) end
      return values[k]
    end,
    __newindex = function(_, k) error(name .. "." .. tostring(k) .. " es de solo lectura", 2) end,
  })
end
__effect, __service, __native = effect, service, true

---------------------------------------------------------------- nodos

local EVENTS = {
  on_click = true, on_right_click = true, on_middle_click = true, on_wheel = true, on_hover = true,
  on_expire = true, on_drag = true, on_move = true, on_change = true, on_submit = true, on_scroll = true,
}

-- El nodo es la misma tabla que escribió la config: copiarla costaba más que recorrerla. Blood
-- entiende los hijos tal como vienen, con huecos (condicion and nodo), listas anidadas y textos.
local function node(kind)
  return function(n)
    if type(n) ~= "table" then return { t = kind, n } end
    n.t = kind
    for k, v in pairs(n) do
      if type(v) == "function" and EVENTS[k] then n[k] = handler(v) end
    end
    return n
  end
end

row, col, stack, grid, scroll = node("row"), node("col"), node("stack"), node("grid"), node("scroll")
text, image, graph, input, canvas = node("text"), node("image"), node("graph"), node("input"), node("canvas")

function spacer(size)
  if type(size) == "number" then return { t = "row", w = size, h = size } end
  return { t = "row", grow = 1 }
end

function bar_layout(n)
  n.t = "bar"
  local empty = { t = "row" }
  n[1], n[2], n[3] = n.left or empty, n.center or empty, n.right or empty
  n.left, n.center, n.right = nil, nil, nil
  return n
end

-- Una caja con texto o hijos que atiende clics.
local plain_row = row
function button(n)
  n.cursor = n.cursor or "pointer"
  n.justify = n.justify or "center"
  if n.text ~= nil then
    n[#n + 1] = { t = "text", n.text, color = n.color, size = n.size, weight = n.weight, font = n.font }
    n.text = nil
  end
  return plain_row(n)
end

local function pick(n, k, default)
  local v = n[k]
  n[k] = nil
  if v == nil then return default end
  return v
end
local function unit(v) return v ~= v and 0 or v < 0 and 0 or v > 1 and 1 or v end

-- Un ícono de una fuente de símbolos, centrado en un cuadrado para que no mueva a los vecinos.
function icon(n)
  if type(n) ~= "table" then n = { n } end
  local size = n.size or 14
  n.text_align = n.text_align or "center"
  n.w = n.w or math.ceil(size * 1.3)
  n.size = size
  return text(n)
end

-- meter { value = 0..1, color, track, h, radius, vertical }: una barra de progreso.
function meter(n)
  local value, vertical = unit(pick(n, "value", 0)), pick(n, "vertical")
  local fill = { t = "row", bg = pick(n, "color", "#ffffff"), radius = n.radius, animate = n.animate }
  if vertical then fill.w_frac, fill.h_frac = 1, value else fill.w_frac = value end
  n.bg = pick(n, "track", n.bg)
  n.h = n.h or (not vertical and 6 or nil)
  n[#n + 1] = fill
  return stack(n)
end

-- slider { value = 0..1, on_change = f(valor), on_done = f(valor), step, color, track, h, knob }
-- Atiende arrastre y rueda. El contenido propio (ícono, texto) va encima del relleno.
function slider(n)
  local value, step = unit(pick(n, "value", 0)), pick(n, "step", 0.05)
  local change, done = pick(n, "on_change"), pick(n, "on_done")
  local knob, color = pick(n, "knob"), pick(n, "color", "#ffffff")
  local snap = pick(n, "snap")
  n.bg = pick(n, "track", n.bg)
  n.h = n.h or 20
  n.cursor = n.cursor or "pointer"
  local function round(v) if snap then v = math.floor(v / snap + 0.5) * snap end; return unit(v) end
  n.on_drag = n.on_drag or function(x, _, stage)
    if stage == "end" then if done then done(round(x)) end elseif change then change(round(x)) end
  end
  n.on_wheel = n.on_wheel or function(dy)
    local v = round(value - dy * step)
    if change then change(v) end
    if done then done(v) end
  end
  table.insert(n, 1, { t = "row", bg = color, w_frac = value, h_frac = 1, radius = n.radius, animate = pick(n, "fill_animate"),
    justify = "end", knob and { t = "row", w = knob, h = n.h, bg = pick(n, "knob_color", "#ffffff"), radius = n.radius } or nil })
  n.knob_color = nil
  return stack(n)
end

-- switch { on = true, on_toggle = f(nuevo), w, h, color, track, knob_color }
function switch(n)
  local on, toggle = pick(n, "on"), pick(n, "on_toggle")
  local w, h = n.w or 34, n.h or 18
  local color, track, dot = pick(n, "color", "#a9b665"), pick(n, "track", "#504945"), pick(n, "knob_color", "#ffffff")
  local ms, side = n.animate or 120, h - 6
  n.w, n.h, n.animate = w, h, ms
  n.bg = on and color or track
  n.radius = n.radius or h / 2
  n.pad_left = 3
  n.align = "center"
  n.cursor = n.cursor or "pointer"
  if toggle and not n.on_click then n.on_click = function() toggle(not on) end end
  n[#n + 1] = { t = "row", w = side, h = side, radius = n.radius - 3 > 0 and n.radius - 3 or 0, bg = dot, x = on and w - side - 6 or 0, animate = ms }
  return row(n)
end


-- defaults { font = "...", size = 14, color = "#ffffff" }: lo que vale para todo texto que no diga otra
-- cosa. Se llama una vez, al principio de la config.
local base
function defaults(t) base = t end

---------------------------------------------------------------- componentes

local parts, next_part = {}, 1
local changed_parts = {}

local function run_part(p)
  p.tree = execute(p, p.props) or {}
  changed_parts[p.id] = p
end

-- Envuelve una vista para que se vuelva a ejecutar sola cuando cambia algo que ella leyó.
function component(view)
  return function(props)
    if props == nil then props = {} end
    local up = owner
    if not up then error("un componente se usa dentro de la vista de una ventana", 2) end
    up.order = up.order + 1
    local key = type(props) == "table" and props.key
    local slot = tostring(view) .. ":" .. tostring(key or up.order)
    -- Dos con la misma clave en la misma vista no pueden compartir lugar.
    if up.seen[slot] then slot = slot .. ":" .. up.order end
    local p = up.parts[slot]
    if not p then
      p = new_owner(view)
      p.id = next_part
      next_part = next_part + 1
      p.up = up
      up.parts[slot] = p
      p.props = props
      run_part(p)
    elseif dirty[p] or not same(p.props, props) then
      if dirty[p] then dirty[p] = nil; dirty_count = dirty_count - 1 end
      p.props = props
      run_part(p)
    end
    up.seen[slot] = true
    return { t = "part", id = p.id, key = key or nil }
  end
end

-- Un valor propio de esta instancia, que sobrevive a que la vista se vuelva a ejecutar:
-- local open = remember(function() return state { on = false } end)
function remember(init)
  local o = owner
  if not o then error("remember se usa dentro de una vista", 2) end
  o.kept, o.at = o.kept or {}, o.at + 1
  local slot = o.kept[o.at]
  if not slot then
    slot = { init() }
    o.kept[o.at] = slot
  end
  return slot[1]
end

-- list { items = {...}, row = 32, h = 300, render = f(elemento, i), gap = 4, selected = i }
-- Virtualizada: arma solo las filas que se ven, así que cada una mide `row` de alto; puede ser una
-- función(elemento, i) si no son todas iguales. `selected` se mantiene a la vista.
list = component(function(p)
  local m = remember(function() return { first = 0, moved = state { n = 0 } } end)
  local _ = m.moved.n
  local n, gap, tall = #p.items, p.gap or 0, p.row
  -- top[i] es dónde empieza la fila i; top[n + 1], el final contando un espacio de más.
  local top, least = { 0 }, nil
  for i = 1, n do
    local h = type(tall) == "function" and tall(p.items[i], i) or tall
    top[i + 1] = top[i] + h + gap
    if not least or h < least then least = h end
  end
  local step = (least or 1) + gap
  local out = {
    h = math.min(p.h, math.max(top[n + 1] - gap, 0)), w = p.w, grow = p.grow, scroll_step = step,
    on_scroll = function(y) m.first = math.floor(y / step) * step; m.moved.n = m.moved.n + 1 end,
    reveal = p.selected and top[p.selected + 1] and { top[p.selected], top[p.selected + 1] - top[p.selected] - gap } or nil,
  }
  -- Mientras el desplazamiento no cruce un múltiplo de `step` no se vuelve a ejecutar: se arma una
  -- fila de más abajo.
  local from = m.first
  -- El motor se corre solo hasta la elegida cuando cambia: acá se hace la misma cuenta.
  local at = out.reveal and out.reveal[1]
  if at and at ~= m.at then from = math.min(math.max(from, at + out.reveal[2] - p.h), at) end
  from = math.max(math.min(from, top[n + 1] - gap - p.h), 0)
  m.at, m.first = at, math.floor(from / step) * step
  local first = 1
  while first < n and top[first + 1] <= from do first = first + 1 end
  out[1] = { t = "row", h = top[first] or 0 }
  local last = first
  for i = first, n do
    if top[i] > from + p.h + step then break end
    local item = p.items[i]
    out[#out + 1] = { t = "col", key = type(item) == "table" and (item.key or item.id) or i, h = top[i + 1] - top[i] - (i == n and gap or 0),
      pad_bottom = i < n and gap or 0, p.render(item, i) }
    last = i
  end
  if last < n then out[#out + 1] = { t = "row", h = top[n + 1] - gap - top[last + 1] } end
  return scroll(out)
end)

---------------------------------------------------------------- ventanas

local declared, monitors = {}, {}
local shown = {}

local function declare(kind, spec)
  spec.kind = kind
  spec.index = #declared + 1
  declared[#declared + 1] = spec
  return spec
end
function window(spec) return declare("window", spec) end
function popup(spec) return declare("popup", spec) end
function overlay(spec)
  spec.layer = spec.layer or "overlay"
  return declare("window", spec)
end

-- Ancho y alto de un archivo de imagen, o 0, 0 si no se puede leer.
local sizes = {}
function image_size(path)
  local s = sizes[path]
  if not s then
    local w, h = __image_size(path)
    s = { w, h }
    if w > 0 then sizes[path] = s end
  end
  return s[1], s[2]
end

-- toast_stack { name, each, anchor, margin, width, gap, ms, items = f(monitor), render = f(elemento, cerrar) }
-- Una pila de avisos. `items` da la lista a mostrar, cada uno con `id`. Los nuevos entran por el
-- costado, los que se van salen y los demás se acomodan. `visible` funciona como en `window`.
function toast_stack(spec)
  local ms, slide = spec.ms or 200, spec.slide or 24
  local items, render, visible = spec.items, spec.render, spec.visible
  -- Un elemento que ya no está en la lista sigue dibujado hasta que termina de salir.
  local live = {}
  spec.anchor, spec.items, spec.render = spec.anchor or { "top", "right" }, nil, nil
  local function sync(m)
    local on = not visible or visible(m)
    local s = live[m.name]
    if not s then s = { shown = {}, tick = state { n = 0 } }; live[m.name] = s end
    local n = s.tick.n
    local now, seen, out = on and items(m) or {}, {}, {}
    for _, item in ipairs(now) do seen[item.id] = true end
    -- Los que salen conservan el lugar que tenían.
    local at = 1
    for _, old in ipairs(s.shown) do
      if seen[old.item.id] then
        while now[at] and now[at].id ~= old.item.id do out[#out + 1] = { item = now[at] }; at = at + 1 end
        if now[at] then out[#out + 1] = { item = now[at] }; at = at + 1 end
      elseif not old.gone then
        if on then
          old.leaving = true
          out[#out + 1] = old
          if not old.timer then old.timer = timer(ms, function() old.gone = true; s.tick.n = s.tick.n + 1 end) end
        end
      end
    end
    while now[at] do out[#out + 1] = { item = now[at] }; at = at + 1 end
    s.shown = out
    return out, n
  end
  local card = component(function(p) return render(p.item, p.monitor) end)
  spec.visible = function(m) return #sync(m) > 0 end
  spec.view = function(m)
    local out = { gap = spec.gap or 6 }
    for _, e in ipairs(sync(m)) do
      out[#out + 1] = {
        t = "col", key = tostring(e.item.id), animate = ms, slide = ms, enter = { opacity = 0, x = slide },
        opacity = e.leaving and 0 or 1, x = e.leaving and slide + 8 or 0, ease = e.leaving and "in" or "out",
        card { key = e.item.id, item = e.item, monitor = m },
      }
    end
    return col(out)
  end
  return declare("window", spec)
end

local PLAIN = { string = true, number = true, boolean = true }

-- Una instancia por ventana y monitor. `visible` puede ser una función: también se sigue.
local function sync_windows()
  local want = {}
  for _, spec in ipairs(declared) do
    for i, m in ipairs(monitors) do
      if spec.each == "monitor" or spec.monitor == m.name or not spec.monitor and i == 1 then
        want[(spec.kind == "lock" and "!lock" or spec.index) .. "@" .. m.name] = { spec = spec, monitor = m }
      end
    end
  end
  for id, w in pairs(shown) do
    if not want[id] then
      kill(w.gate); kill(w.view)
      shown[id] = nil
      effect { op = "hide", window = id }
    end
  end
  for id, w in pairs(want) do
    local s = shown[id]
    if s then
      s.monitor = w.monitor
    else
      s = { id = id, spec = w.spec, monitor = w.monitor, open = false }
      s.gate = new_owner(function()
        local v = s.spec.visible
        if type(v) == "function" then v = v(s.monitor) end
        return v == nil or (v and true or false)
      end)
      s.view = new_owner(function() return s.spec.view(s.monitor) end)
      s.gate.window, s.view.window = s, s
      shown[id] = s
      mark(s.gate)
    end
  end
end

function __monitors(list)
  monitors = list
  sync_windows()
end

local function open_spec(s)
  local e = { op = "show", window = s.id, monitor = s.monitor.name }
  for k, v in pairs(s.spec) do
    if PLAIN[type(v)] then e[k] = v
    elseif (k == "width" or k == "height" or k == "anchor_to" or k == "keyboard") and type(v) == "function" then e[k] = v(s.monitor)
    elseif k == "anchor" or k == "margin" then e[k] = v
    elseif (k == "on_close" or k == "on_key") and v then
      s[k] = s[k] or handler(v)
      e[k] = s[k]
    end
  end
  return e
end

---------------------------------------------------------------- vueltas

local running = {}
-- Fuera de __flush, para no perder lo hecho si una vista se queda en un bucle infinito.
local trees, pending = {}, {}

-- Ejecuta lo que quedó sucio y entrega a Blood los árboles nuevos y los pedidos.
function __flush()
  local rounds = 0
  while dirty_count > 0 do
    rounds = rounds + 1
    if rounds > 50 then error("la config cambia su propio estado sin parar mientras dibuja", 0) end
    local batch = dirty
    dirty, dirty_count = {}, 0
    pending = batch
    for o in pairs(batch) do if o.watcher and not o.dead then attempt(o, "watch") end end
    -- Primero quién se ve; después las vistas; al final los componentes que ninguna vista tocó.
    for o in pairs(batch) do
      if o.window and o.window.gate == o and not o.dead then
        local s = o.window
        local open = attempt(o, s.id)
        if open and not s.open then
          s.open = true
          effect(open_spec(s))
          mark(s.view)
        elseif not open and s.open then
          s.open = false
          kill(s.view)
          s.view.dead = nil
          s.view.ids = {}
          s.view.parts = {}
          effect { op = "hide", window = s.id }
        end
      end
    end
    for o in pairs(batch) do
      if o.window and o.window.view == o and not o.dead and o.window.open then
        for p in pairs(batch) do if p.up then mark(p) end end
        local s = o.window
        local tree, ok = attempt(o, s.id)
        if ok then trees[s.id] = { t = "stack", tree } end
      end
    end
    for o in pairs(batch) do
      if o.up and not o.dead and not changed_parts[o.id] then
        if dirty[o] then dirty[o] = nil; dirty_count = dirty_count - 1 end
        local tree, ok = attempt(o, "component", o.props)
        if ok then
          o.tree = tree or {}
          changed_parts[o.id] = o
        end
      end
    end
  end

  -- `touched` son las ventanas que tienen que volver a armarse.
  pending = {}
  local out = { trees = trees, parts = {}, touched = {}, dead = dead_parts, base = base, effects = effects }
  for id, p in pairs(changed_parts) do
    if not p.dead then
      out.parts[id] = p.tree
      local root = p
      while root.up do root = root.up end
      if root.window then out.touched[root.window.id] = true end
    end
  end
  dead_parts, trees, base = {}, {}, nil
  changed_parts = {}
  effects = {}

  -- Un servicio vive mientras alguien lo lee.
  for name, s in pairs(services) do
    local used = services_used[name] == "always"
    if not used then
      for _, c in pairs(s.cells) do if c.count > 0 then used = true; break end end
    end
    if used ~= (running[name] or false) then
      running[name] = used or nil
      out.effects[#out.effects + 1] = { op = "service", name = name, on = used }
    end
  end
  return out
end

-- Llega acá cuando Blood cortó una vuelta. `stuck` es la vista que no terminaba.
function __recover(message)
  owner = nil
  local left = pending
  if not stuck then error(message, 0) end
  for o in pairs(left) do if not o.done and o ~= stuck then mark(o) end end
  effect { op = "error", message = message, window = stuck.window and stuck.window.id }
  stuck = nil
  return __flush()
end

function __dispatch(id, ...)
  local f = handlers[id]
  if f then f(...) end
end

function __event(name, event, ...)
  local s = services[name]
  for _, f in ipairs(s and s.events[event] or {}) do f(...) end
end

function __set_service(name, values)
  local s = services[name]
  for k, v in pairs(s and values or {}) do
    if v == false and s.optional == k then v = nil end
    s.set(k, v)
  end
end

-- Cuántas veces corrió cada ventana y cada componente, para `bloodshell stats`.
function __runs()
  local out = {}
  local function count(o)
    local n, k = 0, 0
    for _, p in pairs(o.parts) do
      local a, b = count(p)
      n, k = n + p.runs + a, k + 1 + b
      o.ms, p.ms = (o.ms or 0) + (p.ms or 0), 0
    end
    return n, k
  end
  for id, s in pairs(shown) do
    local n, k = count(s.view)
    out[id] = { view = s.view.runs, components = n, count = k, open = s.open, ms = s.view.ms or 0 }
  end
  return out
end

---------------------------------------------------------------- base

local modules, loading = {}, {}
__modules = modules
function require(name)
  local m = modules[name]
  if not m then error("no se encontró el módulo '" .. tostring(name) .. "' en la carpeta de la config", 2) end
  if m.done then return m.value end
  if loading[name] then error("los módulos '" .. name .. "' se piden entre sí", 2) end
  loading[name] = true
  local v = m.run()
  loading[name] = nil
  m.done, m.value = true, v == nil and true or v
  return m.value
end

-- timer(ms, f) una vez; timer { every = ms, run = f } se repite. Devuelve algo con :stop().
local Timer = {}
Timer.__index = Timer
function Timer:stop()
  if self.id then
    effect { op = "timer_stop", id = self.id }
    handlers[self.id] = nil
    self.id = nil
  end
end
function timer(a, f)
  local spec = type(a) == "table" and a or { after = a, run = f }
  local before = owner
  owner = nil
  local t = setmetatable({}, Timer)
  local again = spec.every ~= nil
  t.id = handler(function()
    if not again then handlers[t.id] = nil; t.id = nil end
    spec.run()
  end)
  owner = before
  effect { op = "timer", id = t.id, ms = spec.every or spec.after, again = again }
  return t
end

-- animate { from = 0, to = 1, ms = 200, ease = "out"|"in"|"linear", step = f(valor), done = f }
-- Llama a `step` una vez por cuadro. Para mover o desteñir un nodo alcanza con su propiedad
-- `animate`, que no pasa por Lua.
local Tween = {}
Tween.__index = Tween
function Tween:stop()
  if self.id then
    effect { op = "animate_stop", id = self.id }
    handlers[self.id] = nil
    self.id = nil
  end
end
function animate(spec)
  local from, to = spec.from or 0, spec.to or 1
  local before = owner
  owner = nil
  local t = setmetatable({}, Tween)
  t.id = handler(function(k, over)
    if over then handlers[t.id] = nil; t.id = nil end
    spec.step(from + (to - from) * k)
    if over and spec.done then spec.done() end
  end)
  owner = before
  effect { op = "animate", id = t.id, ms = spec.ms or 200, ease = spec.ease }
  return t
end

env = setmetatable({}, { __index = function(_, k) return __env[k] end })
__env = {}

local ipc_groups = {}
ipc = {}
function ipc.on(group, name, f)
  ipc_groups[group] = ipc_groups[group] or {}
  ipc_groups[group][name] = f
end
function __ipc(group, name, ...)
  local g = ipc_groups[group]
  if not g then return { false, "no hay un grupo '" .. tostring(group) .. "'" } end
  if not g[name] then return { false, "el grupo '" .. group .. "' no tiene '" .. tostring(name) .. "'" } end
  local v = g[name](...)
  return { true, v == nil and "" or tostring(v) }
end

---------------------------------------------------------------- procesos y archivos

local next_job = 1
local function outside(f)
  local before = owner
  owner = nil
  local id = f and handler(f) or 0
  owner = before
  return id
end

-- Una función que se usa hasta que `done` diga que no: después se libera su número.
local function release(...)
  for _, id in ipairs { ... } do if id ~= 0 then handlers[id] = nil end end
end

function __once(f)
  local id
  id = outside(function(...) release(id); f(...) end)
  return id
end

local Job = {}
Job.__index = Job
function Job:write(bytes) if self.running then effect { op = "job_write", id = self.id, bytes = bytes } end end
function Job:close() if self.running then effect { op = "job_write", id = self.id, bytes = "", done = true } end end
function Job:signal(n) if self.running then effect { op = "job_signal", id = self.id, signal = n or 15 } end end

-- spawn { cmd = { ... } o "línea de shell", on_line = f(línea), on_exit = f(salida, código, errores),
--         input = "texto", stdin = true }
function spawn(spec)
  local job = setmetatable({ id = next_job, running = true }, Job)
  next_job = next_job + 1
  local line, exit = outside(spec.on_line), nil
  if spec.on_exit or spec.on_line then
    exit = outside(function(out, code, err)
      job.running = false
      release(line, exit)
      if spec.on_exit then spec.on_exit(out, code, err) end
    end)
  end
  effect { op = "spawn", id = job.id, cmd = spec.cmd, input = spec.input, stdin = spec.stdin, on_line = line, on_exit = exit or 0 }
  return job
end

-- exec(cmd) lo larga y se olvida; exec(cmd, f(salida, código, errores)) espera el resultado.
function exec(cmd, f)
  if f then return spawn { cmd = cmd, on_exit = f } end
  effect { op = "spawn", id = next_job, cmd = cmd }
  next_job = next_job + 1
end

-- capture("eDP-1", "/ruta.ppm", f(ok)): guarda lo que se ve en ese monitor.
function capture(monitor, path, f) effect { op = "capture", monitor = monitor, path = path, id = __once(f) } end

-- Mientras esté en true la pantalla no se apaga ni se bloquea sola.
function idle_inhibit(on) effect { op = "idle_inhibit", on = on and true or false } end

file = {}
-- El texto del archivo, o nil si no se puede leer.
function file.read(path, f)
  local id
  id = outside(function(text) release(id); f(text) end)
  effect { op = "file_read", path = path, handler = id }
end

function file.write(path, text) effect { op = "file_write", path = path, text = text } end
-- Llama a f(texto) ahora y cada vez que cambia. Devuelve algo con :stop().
function file.watch(path, f)
  local id = outside(f)
  effect { op = "file_watch", path = path, handler = id }
  return { stop = function() release(id); effect { op = "file_unwatch", handler = id } end }
end

---------------------------------------------------------------- hora y datos

local minute, second = service("minute", nil, { at = __time() - __time() % 60 }), service("second", nil, { at = __time() })
time = {}
-- Hora local con las marcas de strftime. Adentro de una vista se actualiza sola: por segundo si el
-- formato los muestra, si no por minuto. Con `at` (segundos desde 1970) es una fecha fija.
function time.format(format, at)
  if not at then
    local tick = (format:find("%%[ST]") and second or minute).at
    at = owner and tick or __time()
  end
  return __date(at, format)
end
-- Tabla con year, month, day, hour, min, sec, weekday (1 es lunes) y yday.
function time.date(at)
  if not at then
    local tick = minute.at
    at = owner and tick or __time()
  end
  return __date(at)
end
function time.now() return __time() end
function time.epoch(year, month, day, hour, min) return __epoch(year, month, day or 1, hour or 0, min or 0) end

hypr = service("hypr", { "dispatch", "query" }, { available = false, monitors = {}, workspaces = {}, window = {}, urgent = {}, focused_monitor = "", active_workspace = 0 })

-- Lo que tienen en común Hyprland, Sway y niri.
wm = service("wm", { "focus_workspace" }, { kind = "", workspaces = {}, monitors = {}, window = { title = "", app = "" } })

json = { decode = function(text) return __json(text) end }

-- Varios servicios bajo un mismo nombre: cada campo arranca solo la parte que lo mide.
-- `parts` dice qué campos tiene cada una, con su valor inicial; Blood la conoce como "nombre.parte".
-- Los métodos y los campos de `defaults` son del servicio principal, "nombre".
local function group(name, parts, methods, defaults)
  local main, where = service(name, methods, defaults), {}
  for part, fields in pairs(parts) do
    local s = service(name .. "." .. part, nil, fields)
    for k in pairs(fields) do where[k] = s end
  end
  local out = {}
  -- keep("cpu") deja prendida esa parte aunque nadie la lea; keep() sola, el servicio principal.
  function out.keep(part) if part then services_used[name .. "." .. part] = "always" else main.keep() end end
  return setmetatable(out, {
    __index = function(_, k) return (where[k] or main)[k] end,
    __newindex = function(_, k) error(name .. "." .. tostring(k) .. " es de solo lectura", 2) end,
  })
end

system = group("system", {
  cpu = { cpu = 0, cores = {}, cpu_history = {} },
  load = { load = { 0, 0, 0 } },
  memory = { memory = { used = 0, total = 0, ratio = 0, swap_used = 0, swap_total = 0 } },
  uptime = { uptime = 0 },
  kernel = { kernel = "" },
  sensors = { sensors = {} },
  disk = { disk = { used = 0, total = 0 } },
  processes = { processes = {} },
}, { "top_memory" })

brightness = service("brightness", { "set" }, { available = false, percent = 0, error = "" })

audio = service("audio", { "set_volume", "set_muted", "set_mic_volume", "set_mic_muted", "set_node_volume", "set_node_muted", "set_default" },
  { available = false, volume = 0, muted = false, mic_volume = 0, mic_muted = false, nodes = {}, error = "" })

do
  local service = service("apps", { "launch" }, { list = {} })
  local values = services.apps.values
  local folders, icons, count, index, seen = nil, {}, 0, {}, nil
  local extra = {}
  apps = setmetatable({}, {
    __index = function(_, k) return extra[k] or service[k] end,
    __newindex = function(_, k) error("apps." .. tostring(k) .. " es de solo lectura", 2) end,
  })

  -- Si se instala o se borra un programa, lo que se sabía de íconos y nombres ya no vale.
  local function fresh()
    if values.list ~= seen then folders, icons, count, index, seen = nil, {}, 0, {}, values.list end
  end
  -- La ruta del ícono, o nil. Con una ruta completa responde la misma, si existe.
  function extra.icon(name)
    if not name or name == "" then return end
    fresh()
    local path = icons[name]
    if path == nil then
      local home = env.HOME or ""
      folders = folders or __icon_folders(home, env.XDG_CONFIG_HOME or home .. "/.config",
        (env.XDG_DATA_HOME or home .. "/.local/share") .. ":" .. (env.XDG_DATA_DIRS or "/usr/local/share:/usr/share"))
      path = __icon(folders, (name:gsub("^file://", "")))
      if count == 512 then icons, count = {}, 0 end
      icons[name], count = path, count + 1
    end
    return path ~= "" and path or nil
  end
  -- El programa de una ventana o de una notificación: por id, clase, nombre u orden, sin mirar mayúsculas (salvo con tilde).
  function extra.find(name)
    if not name or name == "" then return end
    local list = service.list
    fresh()
    if not next(index) then
      local function put(k, app) k = k:lower(); if k ~= "" and not index[k] then index[k] = app end end
      for _, app in ipairs(list) do put(app.id, app) end
      for _, app in ipairs(list) do put(app.class, app) end
      for _, app in ipairs(list) do put(app.name, app) end
      -- org.gnome.Nautilus también es "nautilus".
      for _, app in ipairs(list) do put(app.id:match("([^.]*)$"), app) end
      for _, app in ipairs(list) do put(app.exec:match("^\"?([^%s\"]*)"):match("([^/]*)$"), app) end
    end
    return index[name:lower()] or index[name:lower():gsub("%.desktop$", "")]
  end
end

---------------------------------------------------------------- servicios de D-Bus

battery = service("battery", nil, { available = false, percent = 0, state = "unknown", charging = false, plugged = false, full = false,
  to_full = 0, to_empty = 0, health = -1, rate = 0, energy = 0, capacity = 0, on_battery = false, devices = {} })
power = service("power", { "set_profile" }, { available = false, profile = "", profiles = {} })

media = service("media", { "play_pause", "next", "previous", "stop", "seek", "set_shuffle", "set_loop" }, { players = {} })
-- Por dónde va un reproductor, en segundos. En una vista avanza sola mientras suena.
function methods_of.media.position(p)
  local at = p.position
  if p.status == "Playing" then
    local tick = owner and second.at
    at = at + ((tick and math.max(tick, p.position_at) or __time()) - p.position_at) * p.rate
  end
  return p.length > 0 and math.min(at, p.length) or at
end

notifications = service("notifications", { "dismiss", "expire", "invoke" }, { available = false, list = {} })
bluetooth = service("bluetooth", { "set_enabled", "scan", "connect", "disconnect", "pair", "forget" },
  { available = false, enabled = false, discovering = false, devices = {} })
tray = service("tray", { "activate", "secondary", "context_menu", "scroll", "open_menu", "open_submenu", "menu_click", "close_menu" },
  { items = {}, menus = {} })

polkit = service("polkit", { "respond", "cancel" }, { available = false })
-- Sin pedidos `polkit.request` es nil. Blood manda `false`: un nil no viaja en una tabla.
services.polkit.optional = "request"

-- El tráfico se mide cada 2 segundos: es una parte aparte para que solo corra si alguien lo muestra.
network = group("network", { traffic = { down = 0, up = 0, down_history = {}, up_history = {}, gateway = "" } },
  { "set_enabled", "scan", "connect", "disconnect", "forget" },
  { available = false, enabled = false, wifi_connected = false, wired_connected = false, ssid = "", strength = 0, interface = "",
    address = "", networks = {}, busy = false, scanning = false, state = "" })
clipboard = service("clipboard", { "copy", "read" }, { text = "" })
-- Lo que usan los campos de texto.
function __paste() clipboard.read(function(text) if text ~= "" then effect { op = "insert", text = text } end end) end
function __copy(text) clipboard.copy(text) end

windows = service("windows", { "focus", "close" }, { available = false, list = {} })

---------------------------------------------------------------- bloqueo de pantalla

lock = service("lock", nil, { active = false, locked = false, checking = false, prompt = "", error = "", info = "" })
do
  local lock, ready = lock, false
  -- lock_screen { experimental = true, view = f(monitor) }: qué se ve con la sesión bloqueada. Abrir, cerrar
  -- y desbloquear es de Blood: acá no hay con qué.
  function lock_screen(spec)
    if spec.experimental ~= true then error("lock_screen es experimental: para usarlo hay que poner experimental = true", 2) end
    if type(spec.view) ~= "function" then error("a lock_screen le falta view", 2) end
    if ready then error("ya hay un lock_screen", 2) end
    ready = true
    declare("lock", { each = "monitor", view = spec.view, visible = function() return lock.active end })
  end
  function session_lock()
    if not ready then error("session_lock necesita un lock_screen", 2) end
    effect { op = "lock" }
  end
end
