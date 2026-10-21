local minidir = vim.fs.joinpath(vim.fn.stdpath("config"), "plugins", "mini.nvim")

return {
  dir = minidir,
  config = function()
    local hipatterns = require("mini.hipatterns")

    local function parse_color_float(s)
      if not s then
        return nil
      end
      -- Must look like a float literal: has '.' or 'f' suffix.
      -- Filters out vec3(0, 0, 0), vec3(1, 2, 3) indices, etc.
      if not (s:find("%.") or s:find("[fF]$")) then
        return nil
      end
      local n = tonumber((s:gsub("[fF]$", "")))
      if not n then
        return nil
      end
      -- Must be in [0, 1] — filters out positions, normals, HDR-ish stuff.
      if n < 0 or n > 1 then
        return nil
      end
      return n
    end

    local function to_byte(f)
      return math.max(0, math.min(255, math.floor(f * 255 + 0.5)))
    end

    local function vec_color_group(_, match)
      local parts = {}
      for p in match:gmatch("[^,]+") do
        parts[#parts + 1] = vim.trim(p)
      end

      local r, g, b
      if #parts == 1 then
        local v = parse_color_float(parts[1])
        if not v then
          return nil
        end
        r, g, b = v, v, v
      elseif #parts >= 3 then
        r, g, b = parse_color_float(parts[1]), parse_color_float(parts[2]), parse_color_float(parts[3])
      end
      if not (r and g and b) then
        return nil
      end

      local hex = string.format("#%02x%02x%02x", to_byte(r), to_byte(g), to_byte(b))
      return hipatterns.compute_hex_color_group(hex, "bg")
    end
    hipatterns.setup({
      highlighters = {
        hex_color = hipatterns.gen_highlighter.hex_color(),
        glsl = {
          pattern = "vec[34]%(()[^)]*()%)",
          group = vec_color_group,
        },
      },
    })
  end,
}
