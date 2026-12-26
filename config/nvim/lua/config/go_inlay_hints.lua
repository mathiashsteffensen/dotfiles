local literal_types = {
  composite_literal = true,
  ["false"] = true,
  float_literal = true,
  func_literal = true,
  imaginary_literal = true,
  int_literal = true,
  interpreted_string_literal = true,
  literal_value = true,
  ["nil"] = true,
  raw_string_literal = true,
  rune_literal = true,
  ["true"] = true,
}

local function is_raw_value(node)
  if not node then
    return false
  end

  local kind = node:type()
  if kind == "unary_expression" then
    return is_raw_value(node:field("operand")[1])
  elseif kind == "binary_expression" then
    return is_raw_value(node:field("left")[1]) and is_raw_value(node:field("right")[1])
  elseif kind == "parenthesized_expression" then
    for child in node:iter_children() do
      if child:named() and not child:extra() then
        return is_raw_value(child)
      end
    end
  end
  return literal_types[kind] == true
end

local function value_at(root, row, col)
  local node = root:named_descendant_for_range(row, col, row, col + 1)

  -- Use the whole expression, not just its first token (e.g. 1 + offset).
  while node do
    local start_row, start_col = node:start()
    if start_row ~= row or start_col ~= col then
      return
    end

    local parent = node:parent()
    if parent and (parent:type() == "argument_list" or parent:type() == "literal_element") then
      return node
    end
    node = parent
  end
end

local show_hints = vim.lsp.handlers["textDocument/inlayHint"]
local parameter_hint = 2 -- LSP InlayHintKind.Parameter

return function(err, hints, ctx)
  local bufnr = ctx.bufnr
  if
    err
    or not hints
    or #hints == 0
    or not vim.api.nvim_buf_is_loaded(bufnr)
    or vim.lsp.util.buf_versions[bufnr] ~= ctx.version
  then
    return show_hints(err, hints, ctx)
  end

  local parser = vim.treesitter.get_parser(bufnr, "go")
  local tree = parser and parser:parse()[1]
  local root = tree and tree:root()
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local encoding = vim.lsp.get_client_by_id(ctx.client_id).offset_encoding

  local filtered = vim.tbl_filter(function(hint)
    if hint.kind ~= parameter_hint then
      return true
    end
    if not root then
      return false
    end

    local row = hint.position.line
    local col = vim.str_byteindex(lines[row + 1] or "", encoding, hint.position.character, false)
    return is_raw_value(value_at(root, row, col))
  end, hints)

  return show_hints(err, filtered, ctx)
end
