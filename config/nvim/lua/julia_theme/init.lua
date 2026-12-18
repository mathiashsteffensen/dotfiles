local palettes = require("julia_theme.palettes")

local M = {}

local active_name = palettes.default
local watcher_initialized = false
local poll_handles = {}
local poll_interval_ms = 250

local function env_dir(var, fallback_suffix)
  local value = vim.env[var]
  if value and value ~= "" then
    return value .. "/julia"
  end
  local home = vim.env.HOME
  if home and home ~= "" then
    return home .. fallback_suffix
  end
end

local function read_file(path)
  local file = io.open(path, "r")
  if not file then
    return nil
  end
  local content = file:read("*a")
  file:close()
  return content
end

local function read_json_theme(path, case_insensitive)
  local content = read_file(path)
  if not content then
    return nil, false
  end
  local ok, data = pcall(vim.json.decode, content)
  if not ok or type(data) ~= "table" then
    return nil, false
  end

  if type(data.theme) == "string" then
    return data.theme, true
  end

  if case_insensitive then
    for key, value in pairs(data) do
      if type(key) == "string" and key:lower() == "theme" and type(value) == "string" then
        return value, true
      end
    end
  end

  return nil, false
end

local function read_toml_theme(path)
  local content = read_file(path)
  if not content then
    return nil, false
  end

  for line in content:gmatch("[^\r\n]+") do
    local trimmed = line:match("^%s*(.-)%s*$")
    if trimmed ~= "" and not trimmed:match("^#") then
      -- Stop at the first table header; JULIA's theme setting is always top-level.
      if trimmed:match("^%[.+%]%s*$") or trimmed:match("^%[.+%]%s*#") then
        break
      end

      local key, value = trimmed:match("^([A-Za-z0-9_-]+)%s*=%s*(.+)$")
      if key and key:lower() == "theme" then
        local parsed = value:match('^"([^"\r\n]*)"') or value:match("^'([^'\r\n]*)'")
        if parsed ~= nil then
          return parsed, true
        end
      end
    end
  end

  return nil, false
end

-- Mirrors julia-cli's FilePath: prefer .toml whenever it exists, otherwise .json.
local function read_config_layer_theme(dir, base)
  local toml_path = dir .. "/" .. base .. ".toml"
  if vim.uv.fs_lstat(toml_path) then
    return read_toml_theme(toml_path)
  end

  local json_path = dir .. "/" .. base .. ".json"
  if vim.uv.fs_lstat(json_path) then
    return read_json_theme(json_path, true)
  end

  return nil, false
end

-- Precedence matches julia-cli: config.{toml,json} > config.shared.{toml,json} > preferences.json > amber.
function M.detect()
  local config_dir = env_dir("XDG_CONFIG_HOME", "/.config/julia")
  if config_dir then
    local theme, found = read_config_layer_theme(config_dir, "config")
    if not found then
      theme, found = read_config_layer_theme(config_dir, "config.shared")
    end
    if found and theme and palettes.themes[theme] then
      return theme
    end
  end

  local state_dir = env_dir("XDG_STATE_HOME", "/.local/state/julia")
  if state_dir then
    local theme, found = read_json_theme(state_dir .. "/preferences.json", false)
    if found and theme and palettes.themes[theme] then
      return theme
    end
  end

  return palettes.default
end

function M.current()
  return active_name
end

function M.palette(name)
  return palettes.themes[name or active_name] or palettes.themes[palettes.default]
end

local function parse_hex(hex)
  return tonumber(hex:sub(2, 3), 16), tonumber(hex:sub(4, 5), 16), tonumber(hex:sub(6, 7), 16)
end

-- Blends color toward surface using the same linear mix as julia-cli's tui.Sink.
local function sink(color, surface, keep)
  local sr, sg, sb = parse_hex(surface)
  local cr, cg, cb = parse_hex(color)
  local function mix(from, to)
    return math.floor(from + (to - from) * keep + 0.5)
  end
  return string.format("#%02X%02X%02X", mix(sr, cr), mix(sg, cg), mix(sb, cb))
end

local lsp_kinds = {
  Array = "@punctuation.bracket",
  Boolean = "@boolean",
  Class = "@type",
  Color = "Special",
  Constant = "@constant",
  Constructor = "@constructor",
  Enum = "@lsp.type.enum",
  EnumMember = "@lsp.type.enumMember",
  Event = "Special",
  Field = "@variable.member",
  File = "Normal",
  Folder = "Directory",
  Function = "@function",
  Interface = "@lsp.type.interface",
  Key = "@variable.member",
  Keyword = "@lsp.type.keyword",
  Method = "@function.method",
  Module = "@module",
  Namespace = "@module",
  Null = "@constant.builtin",
  Number = "@number",
  Object = "@constant",
  Operator = "@operator",
  Package = "@module",
  Property = "@property",
  Reference = "@markup.link",
  Snippet = "Conceal",
  String = "@string",
  Struct = "@lsp.type.struct",
  Text = "@markup",
  TypeParameter = "@lsp.type.typeParameter",
  Unit = "@lsp.type.struct",
  Value = "@string",
  Variable = "@variable",
}

local function build_highlights(c)
  local diag_error_bg = sink(c.failure, c.canvas, 0.12)
  local diag_warn_bg = sink(c.caution, c.canvas, 0.12)
  local diag_info_bg = sink(c.link, c.canvas, 0.12)
  local diag_hint_bg = sink(c.success, c.canvas, 0.12)

  local groups = {
    -- Core UI
    Normal = { fg = c.text, bg = c.canvas },
    NormalNC = { fg = c.text, bg = c.canvas },
    NormalSB = { fg = c.muted, bg = c.inset },
    NormalFloat = { fg = c.text, bg = c.surface },
    FloatBorder = { fg = c.border, bg = c.surface },
    FloatTitle = { fg = c.heading, bg = c.surface, bold = true },
    ColorColumn = { bg = c.surface },
    Conceal = { fg = c.subtle },
    Cursor = { fg = c.inverse_text, bg = c.text },
    lCursor = { fg = c.inverse_text, bg = c.text },
    CursorIM = { fg = c.inverse_text, bg = c.text },
    CursorColumn = { bg = c.surface },
    CursorLine = { bg = c.surface },
    CursorLineNr = { fg = c.focus, bg = c.surface, bold = true },
    LineNr = { fg = c.faint },
    LineNrAbove = { fg = c.faint },
    LineNrBelow = { fg = c.faint },
    SignColumn = { fg = c.faint, bg = c.canvas },
    SignColumnSB = { fg = c.faint, bg = c.inset },
    FoldColumn = { fg = c.subtle, bg = c.canvas },
    Folded = { fg = c.muted, bg = c.badge },
    EndOfBuffer = { fg = c.canvas },
    NonText = { fg = c.faint },
    SpecialKey = { fg = c.faint },
    Whitespace = { fg = c.badge_muted },
    WinSeparator = { fg = c.border, bg = c.canvas },
    VertSplit = "WinSeparator",

    Directory = { fg = c.heading },
    Title = { fg = c.heading, bold = true },
    Question = { fg = c.success },
    MoreMsg = { fg = c.accent },
    ModeMsg = { fg = c.muted, bold = true },
    MsgArea = { fg = c.muted },
    WarningMsg = { fg = c.caution },
    ErrorMsg = { fg = c.failure },

    MatchParen = { fg = c.focus, bg = c.selected, bold = true },
    Visual = { bg = c.selection },
    VisualNOS = { bg = c.selection },
    Search = { fg = c.key_hint, bg = c.chip },
    IncSearch = { fg = c.inverse_text, bg = c.focus, bold = true },
    CurSearch = "IncSearch",
    Substitute = { fg = c.inverse_text, bg = c.failure, bold = true },
    QuickFixLine = { bg = c.selected, bold = true },

    Pmenu = { fg = c.text, bg = c.surface },
    PmenuSel = { fg = c.text, bg = c.selected, bold = true },
    PmenuMatch = { fg = c.focus, bg = c.surface, bold = true },
    PmenuMatchSel = { fg = c.focus, bg = c.selected, bold = true },
    PmenuExtra = { fg = c.subtle, bg = c.surface },
    PmenuExtraSel = { fg = c.muted, bg = c.selected },
    PmenuSbar = { bg = c.surface },
    PmenuThumb = { bg = c.track },
    WildMenu = { fg = c.inverse_text, bg = c.focus },

    StatusLine = { fg = c.muted, bg = c.surface },
    StatusLineNC = { fg = c.subtle, bg = c.inset },
    WinBar = "StatusLine",
    WinBarNC = "StatusLineNC",
    TabLine = { fg = c.subtle, bg = c.inset },
    TabLineFill = { bg = c.inset },
    TabLineSel = { fg = c.inverse_text, bg = c.focus, bold = true },

    SpellBad = { sp = c.failure, undercurl = true },
    SpellCap = { sp = c.caution, undercurl = true },
    SpellLocal = { sp = c.link, undercurl = true },
    SpellRare = { sp = c.accent, undercurl = true },

    -- Diffs
    Added = { fg = c.added },
    Removed = { fg = c.removed },
    Changed = { fg = c.caution },
    DiffAdd = { bg = c.added_bg },
    DiffDelete = { bg = c.removed_bg },
    DiffChange = { bg = c.callout },
    DiffText = { bg = c.selection },
    diffAdded = { fg = c.added, bg = c.added_bg },
    diffRemoved = { fg = c.removed, bg = c.removed_bg },
    diffChanged = { fg = c.caution, bg = c.callout },
    diffOldFile = { fg = c.removed },
    diffNewFile = { fg = c.added },
    diffFile = { fg = c.heading },
    diffLine = { fg = c.subtle },
    diffIndexLine = { fg = c.accent },

    -- Standard syntax
    Comment = { fg = c.syntax_comment, italic = true },
    Constant = { fg = c.syntax_constant },
    String = { fg = c.syntax_string },
    Character = { fg = c.syntax_string },
    Number = { fg = c.syntax_constant },
    Boolean = { fg = c.syntax_constant },
    Float = { fg = c.syntax_constant },
    Identifier = { fg = c.syntax_variable },
    Function = { fg = c.syntax_function },
    Statement = { fg = c.syntax_keyword },
    Conditional = { fg = c.syntax_keyword },
    Repeat = { fg = c.syntax_keyword },
    Label = { fg = c.syntax_keyword },
    Operator = { fg = c.syntax_operator },
    Keyword = { fg = c.syntax_keyword },
    Exception = { fg = c.failure },
    PreProc = { fg = c.accent },
    Include = { fg = c.syntax_keyword },
    Define = { fg = c.syntax_keyword },
    Macro = { fg = c.accent },
    Type = { fg = c.syntax_type },
    StorageClass = { fg = c.syntax_keyword },
    Structure = { fg = c.syntax_type },
    Typedef = { fg = c.syntax_type },
    Special = { fg = c.accent },
    SpecialChar = { fg = c.syntax_constant },
    Delimiter = { fg = c.syntax_operator },
    Debug = { fg = c.syntax_constant },
    Underlined = { fg = c.link, underline = true },
    Bold = { fg = c.text, bold = true },
    Italic = { fg = c.text, italic = true },
    Error = { fg = c.failure },
    Todo = { fg = c.inverse_text, bg = c.caution, bold = true },
    qfFileName = { fg = c.heading },
    qfLineNr = { fg = c.subtle },
    qfError = { fg = c.failure },

    -- Treesitter
    ["@annotation"] = "PreProc",
    ["@attribute"] = "PreProc",
    ["@boolean"] = "Boolean",
    ["@character"] = "Character",
    ["@character.printf"] = "SpecialChar",
    ["@character.special"] = "SpecialChar",
    ["@comment"] = "Comment",
    ["@comment.error"] = { fg = c.failure },
    ["@comment.warning"] = { fg = c.caution },
    ["@comment.info"] = { fg = c.link },
    ["@comment.hint"] = { fg = c.success },
    ["@comment.note"] = { fg = c.success },
    ["@comment.todo"] = { fg = c.focus },
    ["@constant"] = "Constant",
    ["@constant.builtin"] = "Constant",
    ["@constant.macro"] = "Define",
    ["@constructor"] = { fg = c.syntax_type },
    ["@diff.delta"] = "DiffChange",
    ["@diff.minus"] = "DiffDelete",
    ["@diff.plus"] = "DiffAdd",
    ["@function"] = "Function",
    ["@function.builtin"] = "Function",
    ["@function.call"] = "@function",
    ["@function.macro"] = "Macro",
    ["@function.method"] = "Function",
    ["@function.method.call"] = "@function.method",
    ["@keyword"] = "Keyword",
    ["@keyword.conditional"] = "Conditional",
    ["@keyword.coroutine"] = "@keyword",
    ["@keyword.debug"] = "Debug",
    ["@keyword.directive"] = "PreProc",
    ["@keyword.directive.define"] = "Define",
    ["@keyword.exception"] = "Exception",
    ["@keyword.function"] = "@keyword",
    ["@keyword.import"] = "Include",
    ["@keyword.operator"] = "@operator",
    ["@keyword.repeat"] = "Repeat",
    ["@keyword.return"] = "@keyword",
    ["@keyword.storage"] = "StorageClass",
    ["@label"] = { fg = c.heading },
    ["@markup"] = "@none",
    ["@markup.emphasis"] = { italic = true },
    ["@markup.environment"] = "Macro",
    ["@markup.environment.name"] = "Type",
    ["@markup.heading"] = { fg = c.syntax_heading, bold = true },
    ["@markup.heading.1.markdown"] = { fg = c.heading_primary, bold = true },
    ["@markup.heading.2.markdown"] = { fg = c.heading, bold = true },
    ["@markup.heading.3.markdown"] = { fg = c.brand_end, bold = true },
    ["@markup.heading.4.markdown"] = { fg = c.link, bold = true },
    ["@markup.heading.5.markdown"] = { fg = c.success, bold = true },
    ["@markup.heading.6.markdown"] = { fg = c.muted, bold = true },
    ["@markup.italic"] = { italic = true },
    ["@markup.link"] = { fg = c.link },
    ["@markup.link.label"] = "SpecialChar",
    ["@markup.link.label.symbol"] = "Identifier",
    ["@markup.link.url"] = { fg = c.link, underline = true },
    ["@markup.list"] = { fg = c.accent },
    ["@markup.list.checked"] = { fg = c.success },
    ["@markup.list.markdown"] = { fg = c.focus, bold = true },
    ["@markup.list.unchecked"] = { fg = c.subtle },
    ["@markup.math"] = "Special",
    ["@markup.quote"] = { fg = c.muted, italic = true },
    ["@markup.raw"] = { fg = c.syntax_string },
    ["@markup.raw.markdown_inline"] = { fg = c.accent, bg = c.badge },
    ["@markup.strikethrough"] = { strikethrough = true },
    ["@markup.strong"] = { bold = true },
    ["@markup.underline"] = { underline = true },
    ["@module"] = { fg = c.syntax_type },
    ["@module.builtin"] = { fg = c.failure },
    ["@namespace.builtin"] = "@variable.builtin",
    ["@none"] = {},
    ["@number"] = "Number",
    ["@number.float"] = "Float",
    ["@operator"] = "Operator",
    ["@property"] = { fg = c.syntax_property },
    ["@punctuation.bracket"] = { fg = c.muted },
    ["@punctuation.delimiter"] = { fg = c.syntax_operator },
    ["@punctuation.special"] = { fg = c.accent },
    ["@punctuation.special.markdown"] = { fg = c.focus },
    ["@string"] = "String",
    ["@string.documentation"] = { fg = c.syntax_comment },
    ["@string.escape"] = { fg = c.syntax_constant },
    ["@string.regexp"] = { fg = c.accent },
    ["@tag"] = { fg = c.syntax_keyword },
    ["@tag.attribute"] = "@property",
    ["@tag.delimiter"] = { fg = c.subtle },
    ["@type"] = "Type",
    ["@type.builtin"] = "Type",
    ["@type.definition"] = "Typedef",
    ["@type.qualifier"] = "@keyword",
    ["@variable"] = { fg = c.text },
    ["@variable.builtin"] = { fg = c.failure },
    ["@variable.member"] = { fg = c.syntax_property },
    ["@variable.parameter"] = { fg = c.syntax_param },
    ["@variable.parameter.builtin"] = { fg = c.syntax_param },

    -- LSP semantic tokens
    ["@lsp.type.boolean"] = "@boolean",
    ["@lsp.type.builtinType"] = "@type.builtin",
    ["@lsp.type.comment"] = "@comment",
    ["@lsp.type.decorator"] = "@attribute",
    ["@lsp.type.deriveHelper"] = "@attribute",
    ["@lsp.type.enum"] = "@type",
    ["@lsp.type.enumMember"] = "@constant",
    ["@lsp.type.escapeSequence"] = "@string.escape",
    ["@lsp.type.formatSpecifier"] = "@markup.list",
    ["@lsp.type.generic"] = "@type",
    ["@lsp.type.interface"] = "@type",
    ["@lsp.type.keyword"] = "@keyword",
    ["@lsp.type.lifetime"] = "@keyword.storage",
    ["@lsp.type.namespace"] = "@module",
    ["@lsp.type.number"] = "@number",
    ["@lsp.type.operator"] = "@operator",
    ["@lsp.type.parameter"] = "@variable.parameter",
    ["@lsp.type.property"] = "@property",
    ["@lsp.type.selfKeyword"] = "@variable.builtin",
    ["@lsp.type.selfTypeKeyword"] = "@variable.builtin",
    ["@lsp.type.string"] = "@string",
    ["@lsp.type.struct"] = "@type",
    ["@lsp.type.typeAlias"] = "@type.definition",
    ["@lsp.type.typeParameter"] = "@type",
    ["@lsp.type.unresolvedReference"] = { sp = c.failure, undercurl = true },
    ["@lsp.type.variable"] = {},
    ["@lsp.typemod.class.defaultLibrary"] = "@type.builtin",
    ["@lsp.typemod.enum.defaultLibrary"] = "@type.builtin",
    ["@lsp.typemod.enumMember.defaultLibrary"] = "@constant.builtin",
    ["@lsp.typemod.function.defaultLibrary"] = "@function.builtin",
    ["@lsp.typemod.keyword.async"] = "@keyword.coroutine",
    ["@lsp.typemod.keyword.injected"] = "@keyword",
    ["@lsp.typemod.macro.defaultLibrary"] = "@function.builtin",
    ["@lsp.typemod.method.defaultLibrary"] = "@function.builtin",
    ["@lsp.typemod.operator.injected"] = "@operator",
    ["@lsp.typemod.string.injected"] = "@string",
    ["@lsp.typemod.struct.defaultLibrary"] = "@type.builtin",
    ["@lsp.typemod.type.defaultLibrary"] = "@type.builtin",
    ["@lsp.typemod.typeAlias.defaultLibrary"] = "@type.builtin",
    ["@lsp.typemod.variable.callable"] = "@function",
    ["@lsp.typemod.variable.defaultLibrary"] = "@variable.builtin",
    ["@lsp.typemod.variable.injected"] = "@variable",
    ["@lsp.typemod.variable.static"] = "@constant",

    -- LSP UI & diagnostics
    LspReferenceText = { bg = c.selected },
    LspReferenceRead = { bg = c.selected },
    LspReferenceWrite = { bg = c.selected, underline = true },
    LspSignatureActiveParameter = { bg = c.selection, bold = true },
    LspCodeLens = { fg = c.subtle },
    LspInlayHint = { fg = c.subtle, bg = c.badge },
    LspInfoBorder = { fg = c.border, bg = c.surface },

    DiagnosticError = { fg = c.failure },
    DiagnosticWarn = { fg = c.caution },
    DiagnosticInfo = { fg = c.link },
    DiagnosticHint = { fg = c.success },
    DiagnosticUnnecessary = { fg = c.subtle },
    DiagnosticVirtualTextError = { fg = c.failure, bg = diag_error_bg },
    DiagnosticVirtualTextWarn = { fg = c.caution, bg = diag_warn_bg },
    DiagnosticVirtualTextInfo = { fg = c.link, bg = diag_info_bg },
    DiagnosticVirtualTextHint = { fg = c.success, bg = diag_hint_bg },
    DiagnosticUnderlineError = { sp = c.failure, undercurl = true },
    DiagnosticUnderlineWarn = { sp = c.caution, undercurl = true },
    DiagnosticUnderlineInfo = { sp = c.link, undercurl = true },
    DiagnosticUnderlineHint = { sp = c.success, undercurl = true },

    healthError = { fg = c.failure },
    healthWarning = { fg = c.caution },
    healthSuccess = { fg = c.success },

    -- LazyVim plugins
    BufferLineIndicatorSelected = { fg = c.focus },

    GitSignsAdd = { fg = c.added },
    GitSignsChange = { fg = c.caution },
    GitSignsDelete = { fg = c.removed },
    GitSignsAddInline = { bg = c.added_word_bg },
    GitSignsDeleteInline = { bg = c.removed_word_bg },
    GitSignsChangeInline = { bg = c.selection },

    BlinkCmpMenu = { fg = c.text, bg = c.surface },
    BlinkCmpMenuBorder = { fg = c.border, bg = c.surface },
    BlinkCmpMenuSelection = { bg = c.selected, bold = true },
    BlinkCmpScrollBarGutter = { bg = c.surface },
    BlinkCmpScrollBarThumb = { bg = c.track },
    BlinkCmpLabel = { fg = c.text },
    BlinkCmpLabelDeprecated = { fg = c.subtle, strikethrough = true },
    BlinkCmpLabelMatch = { fg = c.focus, bold = true },
    BlinkCmpLabelDetail = { fg = c.subtle },
    BlinkCmpLabelDescription = { fg = c.muted },
    BlinkCmpGhostText = { fg = c.faint },
    BlinkCmpKindDefault = { fg = c.muted },
    BlinkCmpDoc = { fg = c.text, bg = c.surface },
    BlinkCmpDocBorder = { fg = c.border, bg = c.surface },
    BlinkCmpSignatureHelp = { fg = c.text, bg = c.surface },
    BlinkCmpSignatureHelpBorder = { fg = c.border, bg = c.surface },

    NoiceCmdlinePopup = { fg = c.text, bg = c.surface },
    NoiceCmdlinePopupBorder = { fg = c.border_accent, bg = c.surface },
    NoiceCmdlinePopupTitle = { fg = c.heading, bg = c.surface, bold = true },
    NoiceCmdlineIcon = { fg = c.focus },
    NoiceCmdlineIconSearch = { fg = c.caution },
    NoiceCmdlinePopupBorderSearch = { fg = c.caution, bg = c.surface },
    NoiceCmdlinePopupTitleSearch = { fg = c.caution, bg = c.surface, bold = true },
    NoiceCmdlineIconInput = { fg = c.caution },
    NoiceCmdlinePopupBorderInput = { fg = c.caution, bg = c.surface },
    NoiceCmdlinePopupTitleInput = { fg = c.caution, bg = c.surface, bold = true },
    NoiceCmdlineIconLua = { fg = c.accent },
    NoiceCmdlinePopupBorderLua = { fg = c.border_accent, bg = c.surface },
    NoiceCmdlinePopupTitleLua = { fg = c.accent, bg = c.surface, bold = true },
    NoiceConfirm = { fg = c.text, bg = c.surface },
    NoiceConfirmBorder = { fg = c.border_accent, bg = c.surface },
    NoiceMini = { fg = c.muted, bg = c.surface },
    NoiceLspProgressTitle = { fg = c.text },
    NoiceLspProgressClient = { fg = c.accent },
    NoiceLspProgressSpinner = { fg = c.focus },
    NoiceCompletionItemKindDefault = { fg = c.muted },

    SnacksDashboardNormal = { fg = c.text, bg = c.canvas },
    SnacksDashboardHeader = { fg = c.brand_mid, bold = true },
    SnacksDashboardIcon = { fg = c.focus },
    SnacksDashboardDesc = { fg = c.text },
    SnacksDashboardKey = { fg = c.key_hint, bold = true },
    SnacksDashboardFooter = { fg = c.subtle, italic = true },
    SnacksDashboardSpecial = { fg = c.accent },
    SnacksDashboardDir = { fg = c.subtle },
    SnacksDashboardFile = { fg = c.text },
    SnacksDashboardTitle = { fg = c.heading, bold = true },

    SnacksIndent = { fg = c.badge_muted, nocombine = true },
    SnacksIndentScope = { fg = c.border_accent, nocombine = true },

    SnacksInputBorder = { fg = c.border_accent, bg = c.surface },
    SnacksInputTitle = { fg = c.heading, bg = c.surface, bold = true },
    SnacksInputIcon = { fg = c.focus },

    SnacksPickerInputBorder = { fg = c.border_accent, bg = c.surface },
    SnacksPickerInputTitle = { fg = c.heading, bg = c.surface, bold = true },
    SnacksPickerBoxTitle = { fg = c.heading, bg = c.surface, bold = true },
    SnacksPickerSelected = { fg = c.focus, bold = true },
    SnacksPickerMatch = { fg = c.accent, bold = true },
    SnacksPickerListCursorLine = { bg = c.selected },
    SnacksPickerPreviewCursorLine = { bg = c.selected },
    SnacksPickerToggle = { fg = c.badge_text, bg = c.badge },
    SnacksPickerPathHidden = { fg = c.text },
    SnacksPickerGitStatusUntracked = { link = "DiagnosticError" },

    SnacksNotifierDebug = { fg = c.text, bg = c.surface },
    SnacksNotifierBorderDebug = { fg = sink(c.subtle, c.surface, 0.5), bg = c.surface },
    SnacksNotifierIconDebug = { fg = c.subtle },
    SnacksNotifierTitleDebug = { fg = c.subtle },
    SnacksNotifierError = { fg = c.text, bg = c.surface },
    SnacksNotifierBorderError = { fg = sink(c.failure, c.surface, 0.5), bg = c.surface },
    SnacksNotifierIconError = { fg = c.failure },
    SnacksNotifierTitleError = { fg = c.failure },
    SnacksNotifierInfo = { fg = c.text, bg = c.surface },
    SnacksNotifierBorderInfo = { fg = sink(c.link, c.surface, 0.5), bg = c.surface },
    SnacksNotifierIconInfo = { fg = c.link },
    SnacksNotifierTitleInfo = { fg = c.link },
    SnacksNotifierTrace = { fg = c.text, bg = c.surface },
    SnacksNotifierBorderTrace = { fg = sink(c.accent, c.surface, 0.5), bg = c.surface },
    SnacksNotifierIconTrace = { fg = c.accent },
    SnacksNotifierTitleTrace = { fg = c.accent },
    SnacksNotifierWarn = { fg = c.text, bg = c.surface },
    SnacksNotifierBorderWarn = { fg = sink(c.caution, c.surface, 0.5), bg = c.surface },
    SnacksNotifierIconWarn = { fg = c.caution },
    SnacksNotifierTitleWarn = { fg = c.caution },

    WhichKey = { fg = c.key_hint, bold = true },
    WhichKeyGroup = { fg = c.focus },
    WhichKeyDesc = { fg = c.text },
    WhichKeySeparator = { fg = c.faint },
    WhichKeyValue = { fg = c.subtle },
    WhichKeyNormal = { fg = c.text, bg = c.surface },
    WhichKeyBorder = { fg = c.border, bg = c.surface },
    WhichKeyTitle = { fg = c.heading, bg = c.surface, bold = true },

    FlashBackdrop = { fg = c.faint },
    FlashLabel = { fg = c.inverse_text, bg = c.focus, bold = true },
    FlashMatch = { fg = c.text, bg = c.selection },
    FlashCurrent = { fg = c.inverse_text, bg = c.caution, bold = true },

    TroubleNormal = { fg = c.text, bg = c.inset },
    TroubleNormalNC = { fg = c.text, bg = c.inset },
    TroubleText = { fg = c.muted },
    TroubleCount = { fg = c.badge_text, bg = c.badge, bold = true },

    GrugFarHelpHeader = { fg = c.subtle },
    GrugFarHelpHeaderKey = { fg = c.key_hint },
    GrugFarInputLabel = { fg = c.heading },
    GrugFarInputPlaceholder = { fg = c.faint },
    GrugFarResultsHeader = { fg = c.focus, bold = true },
    GrugFarResultsStats = { fg = c.accent },
    GrugFarResultsLineNo = { fg = c.subtle },
    GrugFarResultsLineColumn = { fg = c.subtle },
    GrugFarResultsMatch = { fg = c.inverse_text, bg = c.caution, bold = true },
    GrugFarResultsChangeIndicator = { fg = c.caution },

    MiniIconsGrey = { fg = c.muted },
    MiniIconsRed = { fg = c.failure },
    MiniIconsOrange = { fg = c.syntax_constant },
    MiniIconsYellow = { fg = c.caution },
    MiniIconsGreen = { fg = c.success },
    MiniIconsCyan = { fg = c.accent },
    MiniIconsAzure = { fg = c.link },
    MiniIconsBlue = { fg = c.focus },
    MiniIconsPurple = { fg = c.syntax_variable },

    LazyProgressDone = { fg = c.focus, bold = true },
    LazyProgressTodo = { fg = c.faint, bold = true },
    LazyButton = { fg = c.badge_text, bg = c.badge },
    LazyButtonActive = { fg = c.inverse_text, bg = c.focus, bold = true },
    LazyH1 = { fg = c.inverse_text, bg = c.focus, bold = true },
    LazyH2 = { fg = c.heading, bold = true },

    MasonHeader = { fg = c.inverse_text, bg = c.focus, bold = true },
    MasonHighlight = { fg = c.accent },
    MasonHighlightBlock = { fg = c.inverse_text, bg = c.focus },
    MasonHighlightBlockBold = { fg = c.inverse_text, bg = c.focus, bold = true },
    MasonMuted = { fg = c.subtle },
    MasonMutedBlock = { fg = c.badge_text, bg = c.badge },
  }

  for kind, link in pairs(lsp_kinds) do
    local base = "LspKind" .. kind
    groups[base] = link
    groups["BlinkCmpKind" .. kind] = base
    groups["NoiceCompletionItemKind" .. kind] = base
  end

  return groups
end

local function apply_terminal_colors(c)
  vim.g.terminal_color_0 = c.inset
  vim.g.terminal_color_1 = c.failure
  vim.g.terminal_color_2 = c.success
  vim.g.terminal_color_3 = c.caution
  vim.g.terminal_color_4 = c.focus
  vim.g.terminal_color_5 = c.accent
  vim.g.terminal_color_6 = c.link
  vim.g.terminal_color_7 = c.text
  vim.g.terminal_color_8 = c.faint
  vim.g.terminal_color_9 = c.failure
  vim.g.terminal_color_10 = c.syntax_string
  vim.g.terminal_color_11 = c.syntax_constant
  vim.g.terminal_color_12 = c.syntax_variable
  vim.g.terminal_color_13 = c.brand_end
  vim.g.terminal_color_14 = c.link
  vim.g.terminal_color_15 = c.text
end

function M.lualine(name)
  local c = M.palette(name)
  local b = { fg = c.badge_text, bg = c.badge }
  local mid = { fg = c.muted, bg = c.surface }
  local inactive = { fg = c.subtle, bg = c.inset }

  return {
    normal = { a = { fg = c.inverse_text, bg = c.focus, gui = "bold" }, b = b, c = mid },
    insert = { a = { fg = c.inverse_text, bg = c.success, gui = "bold" }, b = b, c = mid },
    visual = { a = { fg = c.inverse_text, bg = c.accent, gui = "bold" }, b = b, c = mid },
    replace = { a = { fg = c.inverse_text, bg = c.failure, gui = "bold" }, b = b, c = mid },
    command = { a = { fg = c.inverse_text, bg = c.caution, gui = "bold" }, b = b, c = mid },
    terminal = { a = { fg = c.inverse_text, bg = c.link, gui = "bold" }, b = b, c = mid },
    inactive = { a = inactive, b = inactive, c = inactive },
  }
end

local function sync()
  if vim.g.colors_name ~= "julia" then
    return
  end

  local detected = M.detect()
  if detected ~= active_name then
    pcall(vim.cmd, "silent colorscheme julia")
  end
end

-- Poll the exact JULIA files rather than watching parent directories: libuv's
-- directory fs_event watches subtrees recursively via FSEvents on macOS, while
-- fs_poll tracks atomic renames, creations, and deletions on individual paths.
local function watch_file(path)
  if not path or poll_handles[path] then
    return
  end

  local handle = vim.uv.new_fs_poll()
  if not handle then
    return
  end

  local ok, started = pcall(function()
    return handle:start(path, poll_interval_ms, function(err, prev, curr)
      -- Ignore the initial ENOENT report for optional files that do not exist yet.
      if err == "ENOENT" and prev and curr and prev.ino == 0 and curr.ino == 0 then
        return
      end
      vim.schedule(sync)
    end)
  end)

  if ok and started then
    poll_handles[path] = handle
  else
    handle:close()
  end
end

local function ensure_watchers()
  local state_dir = env_dir("XDG_STATE_HOME", "/.local/state/julia")
  if state_dir then
    watch_file(state_dir .. "/preferences.json")
  end

  local config_dir = env_dir("XDG_CONFIG_HOME", "/.config/julia")
  if config_dir then
    watch_file(config_dir .. "/config.toml")
    watch_file(config_dir .. "/config.json")
    watch_file(config_dir .. "/config.shared.toml")
    watch_file(config_dir .. "/config.shared.json")
  end
end

local function stop_watchers()
  for path, handle in pairs(poll_handles) do
    handle:stop()
    if not handle:is_closing() then
      handle:close()
    end
    poll_handles[path] = nil
  end
end

local function init_sync()
  ensure_watchers()
  if watcher_initialized then
    return
  end
  watcher_initialized = true

  local group = vim.api.nvim_create_augroup("julia_theme_sync", { clear = true })
  vim.api.nvim_create_autocmd("FocusGained", {
    group = group,
    callback = sync,
  })
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    callback = stop_watchers,
  })
end

function M.load(name)
  local target = (name and palettes.themes[name]) and name or M.detect()
  active_name = target
  local c = palettes.themes[target]

  if vim.g.colors_name then
    vim.cmd("hi clear")
  end

  if vim.o.background ~= "dark" then
    vim.o.background = "dark"
  end
  vim.o.termguicolors = true
  vim.g.colors_name = "julia"

  for group, hl in pairs(build_highlights(c)) do
    vim.api.nvim_set_hl(0, group, type(hl) == "string" and { link = hl } or hl)
  end

  apply_terminal_colors(c)
  init_sync()
end

return M
