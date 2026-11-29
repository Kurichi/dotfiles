local wezterm = require("wezterm")

local config = wezterm.config_builder()
config.automatically_reload_config = true

-- fonts
config.font_size = 14
config.font = wezterm.font_with_fallback({
  { family = "IntoneMono Nerd Font" },
  { family = "Hiragino Kaku Gothic Pro" },
})
config.use_ime = true

-- visual
config.color_scheme = "Catppuccin Mocha"
config.window_decorations = "RESIZE"        -- ヘッダー非表示
config.audible_bell = "Disabled"            -- toast通知と二重にならないようシステムビープを無効化
config.hide_tab_bar_if_only_one_tab = false -- タブが1つの時も表示
config.window_frame = {
  inactive_titlebar_bg = "none",
  active_titlebar_bg = "none",
}
config.show_new_tab_button_in_tab_bar = false
config.show_close_tab_button_in_tabs = false
-- ANSI の白が前景色より暗い (#bac2de / #a6adc8) ため、ANSI テーマの Claude Code 等が
-- 暗く見える。組み込みスキームの白だけ明るくして使う
local mocha = wezterm.color.get_builtin_schemes()["Catppuccin Mocha"]
mocha.ansi[8] = "#cdd6f4"
mocha.brights[8] = "#ffffff"

config.colors = {
  ansi = mocha.ansi,
  brights = mocha.brights,
  background = "#1e1e2e", -- ペインの背景色（inactive_pane_hsb が効くようにする）
  tab_bar = {
    inactive_tab_edge = "none",
  },
  split = "#b4befe", -- ペイン境界線を目立たせる
}

-- 非アクティブペインを暗くしてアクティブペインを目立たせる
config.inactive_pane_hsb = {
  hue = 0.9,        -- 色相をずらしてグレー調に
  saturation = 0.5, -- 彩度を大幅に下げる
  brightness = 0.5, -- 暗くする
}
wezterm.on("format-tab-title", function(tab, tabs, panes, config, hover, max_width)
  local background = "#45475a"
  local foreground = "#cdd6f4"

  if tab.is_active then
    background = "#b4befe"
    foreground = "#11111b"
  end

  local title = "   " .. wezterm.truncate_right(tab.active_pane.title, max_width - 1) .. "   "

  return {
    { Background = { Color = background } },
    { Foreground = { Color = foreground } },
    { Text = title },
  }
end)

-- Claude Code は pane タイトルに状態記号 + セッションの話題 (例: "✳ WezTerm 通知の設定") をセットする。
-- Lua のパターンはバイト単位で、[✳◐] のような文字クラスは日本語の一部まで削りうるため、前置一致で比較する
local claude_title_prefixes = { "✳", "◐", "◓", "◑", "◒" }

local function claude_session_title(pane)
  local title = pane:get_title() or ""
  for _, prefix in ipairs(claude_title_prefixes) do
    if title:sub(1, #prefix) == prefix then
      title = title:sub(#prefix + 1)
      break
    end
  end
  title = title:gsub("^%s+", ""):gsub("%s+$", "")
  if title == "" then
    return "Claude Code"
  end
  return title
end

-- Claude Code の hook (config/claude/hooks/notify.sh) が OSC 1337 SetUserVar で送るメッセージを toast 通知にする
wezterm.on("user-var-changed", function(window, pane, name, value)
  if name ~= "CLAUDE_CODE_NOTIFY" then
    return
  end
  -- hook 側で前置した "<nonce>\t" を取り除く
  local message = value:match("^[^\t]*\t(.*)$") or value
  window:toast_notification(claude_session_title(pane), message, nil, 4000)
end)

-- position & size
local mux = wezterm.mux
wezterm.on("gui-startup", function(cmd)
  local _, _, window = mux.spawn_window(cmd or {})
  window:gui_window():maximize()
end)

config.leader = { key = "b", mods = "CTRL", timeout_milliseconds = 1000 }
config.keys = require("keybinds").keys
config.key_tables = require("keybinds").key_tables
config.disable_default_key_bindings = true

return config
