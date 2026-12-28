-- The web, with `http`: the weather of WEATHER="latitude,longitude", from open-meteo.com, which needs no key.
local latitude, longitude = (env.WEATHER or "40.42,-3.70"):match("([^,]+),([^,]+)")
local SKY = { [0] = "Clear", "Mostly clear", "Some clouds", "Cloudy", [45] = "Fog", [51] = "Drizzle", [61] = "Rain", [63] = "Rain", [65] = "Heavy rain", [71] = "Snow", [80] = "Showers", [95] = "Storm" }

local weather = service {
  name = "weather", every = "15m",
  defaults = { available = false, error = "", temp = 0, sky = "", hours = {} },
  run = function(self)
    http.get("https://api.open-meteo.com/v1/forecast", { query = {
      latitude = latitude, longitude = longitude, current = "temperature_2m,weather_code", hourly = "temperature_2m", forecast_hours = 24, timezone = "auto",
    } }, function(r)
      self.available, self.error = r.ok, r.error or ""
      if not r.ok then return end
      self.temp, self.sky, self.hours = r.json.current.temperature_2m, SKY[r.json.current.weather_code] or "", r.json.hourly.temperature_2m
    end)
  end,
}

return function()
  if not weather.available then return card { title = "Weather", text { weather.error ~= "" and weather.error or "Asking…", color = "muted", lines = 2 } } end
  local low, high, line = math.huge, -math.huge, {}
  for _, t in ipairs(weather.hours) do low, high = math.min(low, t), math.max(high, t) end
  for i, t in ipairs(weather.hours) do line[i] = 0.1 + 0.8 * (t - low) / math.max(high - low, 1) end
  return card { title = "Weather",
    row { gap = "gap", text { math.floor(weather.temp + 0.5) .. "°", size = 34, weight = 300 },
      col { text { weather.sky, weight = 600 }, text { string.format("%d° to %d° in 24 hours", low, high), size = "size_s", color = "muted" } } },
    graph { points = line, h = 44, color = "accent", fill = { "accent/40", "accent/0" } } }
end
