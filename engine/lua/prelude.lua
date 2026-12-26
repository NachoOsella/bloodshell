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
local handlers, free_handlers, next_handler = {}, {}, 1
local services_used = {}

local function new_owner(run)
  return { run = run, cells = {}, ids = {}, used = 0, parts = {}, runs = 0 }
end

local function mark(o)
  if not dirty[o] and not o.dead then
    dirty[o] = true
    dirty_count = dirty_count + 1
  end
end

local function read(cell)
  if owner and not cell.subs[owner] then
    cell.subs[owner] = true
    cell.count = cell.count + 1
    owner.cells[cell] = true
  end
  if cell.service and owner then services_used[cell.service] = true end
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

local function kill(o)
  forget(o)
  o.dead = true
  if dirty[o] then dirty[o] = nil; dirty_count = dirty_count - 1 end
  for i = 1, #o.ids do
    handlers[o.ids[i]] = nil
    free_handlers[#free_handlers + 1] = o.ids[i]
  end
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
    id = table.remove(free_handlers)
    if not id then id = next_handler; next_handler = id + 1 end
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
  o.order = 0
  local before = owner
  owner = o
  local ok, out = pcall(o.run, ...)
  owner = before
  for k, p in pairs(o.parts) do
    if not o.seen[k] then kill(p); o.parts[k] = nil end
  end
  if not ok then error(out, 0) end
  return out
end

---------------------------------------------------------------- state y servicios

local function same(a, b)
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

local services = {}
local function service(name, methods, defaults)
  local values, cells, cell, set = store(name)
  for k, v in pairs(defaults or {}) do values[k] = v end
  services[name] = { values = values, cells = cells, set = set }
  return setmetatable({}, {
    __index = function(_, k)
      local m = methods and methods[k]
      if m then return m end
      if owner then read(cell(k)) else services_used[name] = true end
      return values[k]
    end,
    __newindex = function(_, k) error(name .. "." .. tostring(k) .. " es de solo lectura", 2) end,
  })
end
__effect, __service = effect, service

---------------------------------------------------------------- nodos

local EVENTS = {
  on_click = true, on_right_click = true, on_middle_click = true, on_wheel = true, on_hover = true,
  on_drag = true, on_key = true, on_change = true, on_submit = true,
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
text, image, graph, input = node("text"), node("image"), node("graph"), node("input")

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

---------------------------------------------------------------- ventanas

local windows, monitors = {}, {}
local shown = {}

local function declare(kind, spec)
  spec.kind = kind
  spec.index = #windows + 1
  windows[#windows + 1] = spec
  return spec
end
function window(spec) return declare("window", spec) end
function popup(spec) return declare("popup", spec) end
function overlay(spec)
  spec.layer = spec.layer or "overlay"
  return declare("window", spec)
end

local PLAIN = { string = true, number = true, boolean = true }

-- Una instancia por ventana y monitor. `visible` puede ser una función: también se sigue.
local function sync_windows()
  local want = {}
  for _, spec in ipairs(windows) do
    local on = spec.each == "monitor" and monitors or { spec.monitor or monitors[1] }
    for _, m in ipairs(on) do want[spec.index .. "@" .. m.name] = { spec = spec, monitor = m } end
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
    elseif k == "on_close" then
      s.on_close = s.on_close or handler(v)
      e.on_close = s.on_close
    end
  end
  return e
end

---------------------------------------------------------------- vueltas

local running = {}

-- Ejecuta lo que quedó sucio y entrega a Blood los árboles nuevos y los pedidos.
function __flush()
  local trees, rounds = {}, 0
  while dirty_count > 0 do
    rounds = rounds + 1
    if rounds > 50 then error("la config cambia su propio estado sin parar mientras dibuja", 0) end
    local batch = dirty
    dirty, dirty_count = {}, 0
    -- Primero quién se ve; después las vistas; al final los componentes que ninguna vista tocó.
    for o in pairs(batch) do
      if o.window and o.window.gate == o and not o.dead then
        local s = o.window
        local open = execute(o)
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
        trees[s.id] = { t = "stack", execute(o) }
      end
    end
    for o in pairs(batch) do
      if o.up and not o.dead and not changed_parts[o.id] then
        if dirty[o] then dirty[o] = nil; dirty_count = dirty_count - 1 end
        run_part(o)
      end
    end
  end

  local out = { trees = trees, parts = {}, effects = effects }
  for id, p in pairs(changed_parts) do if not p.dead then out.parts[id] = p.tree end end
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

function __dispatch(id, ...)
  local f = handlers[id]
  if f then f(...) end
end

function __set_service(name, values)
  local s = services[name]
  if s then for k, v in pairs(values) do s.set(k, v) end end
end

-- Cuántas veces corrió cada ventana y cada componente, para `bloodshell stats`.
function __runs()
  local out = {}
  local function count(o)
    local n, k = 0, 0
    for _, p in pairs(o.parts) do
      local a, b = count(p)
      n, k = n + p.runs + a, k + 1 + b
    end
    return n, k
  end
  for id, s in pairs(shown) do
    local n, k = count(s.view)
    out[id] = { view = s.view.runs, components = n, count = k, open = s.open }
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
  if not g then return false, "no hay un grupo '" .. tostring(group) .. "'" end
  if not g[name] then return false, "el grupo '" .. group .. "' no tiene '" .. tostring(name) .. "'" end
  local v = g[name](...)
  return true, v == nil and "" or tostring(v)
end
