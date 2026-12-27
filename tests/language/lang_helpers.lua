-- Shared helpers for the language integration suites (tests/language/).
--
-- All waits are condition-based with bounded timeouts; no arbitrary sleeps.
-- Server requests go through client:request_sync with retries, because a
-- server can be initialized before it has finished indexing the buffer.

local M = {}

function M.wait_for(predicate, timeout, interval)
    return vim.wait(timeout or 10000, predicate, interval or 50)
end

-- Wait until a client with `name` is attached to `buf` AND reports
-- initialized. Process existence alone is never sufficient evidence.
function M.wait_for_client(buf, name, timeout)
    local found = nil
    M.wait_for(function()
        local clients = vim.lsp.get_clients({ bufnr = buf, name = name })
        found = clients[1]
        return found ~= nil and found.initialized == true
    end, timeout or 30000, 100)
    return found
end

function M.position(buf, line, col)
    return {
        textDocument = { uri = vim.uri_from_bufnr(buf) },
        position = { line = line, character = col },
    }
end

-- Synchronous LSP request, retried until a response with a real result
-- arrives or `total_ms` elapse. A server can answer with a null result
-- (JSON null -> vim.NIL) while it is still indexing the buffer; that is
-- NOT a failure, so null results are retried too. Returns the full
-- response object (or nil if nothing but null/timeout came back).
function M.request_with_retry(client, method, params, timeout_ms, total_ms)
    local response = nil
    local deadline = vim.uv.now() + (total_ms or 30000)
    repeat
        local resp = client:request_sync(method, params, timeout_ms or 10000)
        if resp and resp.result ~= nil and resp.result ~= vim.NIL then
            response = resp
            break
        end
        vim.wait(300, function()
            return false
        end, 50)
    until vim.uv.now() > deadline
    return response
end

function M.hover_text(client, buf, line, col)
    local params = M.position(buf, line, col)
    params.context = nil
    local resp = M.request_with_retry(client, "textDocument/hover", params)
    if not resp or not resp.result or not resp.result.contents then
        return ""
    end
    local contents = resp.result.contents
    if type(contents) == "string" then
        return contents
    end
    if type(contents) == "table" then
        if contents.value then
            return contents.value
        end
        local parts = {}
        for _, item in ipairs(contents) do
            parts[#parts + 1] = type(item) == "string" and item or (item.value or "")
        end
        return table.concat(parts, "\n")
    end
    return ""
end

-- Normalize a definition response (Location or LocationLink[]) to
-- { uri = ..., line = ... } for the first result.
function M.definition_at(client, buf, line, col)
    local params = M.position(buf, line, col)
    local resp = M.request_with_retry(client, "textDocument/definition", params)
    if not resp or not resp.result then
        return nil
    end
    local result = resp.result
    local first = type(result) == "table" and result[1] or result
    if type(first) ~= "table" then
        return nil
    end
    if first.targetUri then
        local range = first.targetSelectionRange or first.targetRange
        return { uri = first.targetUri, line = range and range.start.line }
    end
    if first.uri and first.range then
        return { uri = first.uri, line = first.range.start.line }
    end
    return nil
end

function M.completion_labels(client, buf, line, col)
    local params = M.position(buf, line, col)
    params.context = { triggerKind = 1 }
    local resp = M.request_with_retry(client, "textDocument/completion", params)
    local labels = {}
    if not resp or not resp.result then
        return labels
    end
    local result = resp.result
    local items = result.items or result
    if type(items) ~= "table" then
        return labels
    end
    for _, item in ipairs(items) do
        if type(item) == "table" and item.label then
            labels[#labels + 1] = item.label
        end
    end
    return labels
end

function M.errors_at(buf, lnum)
    local diagnostics = vim.diagnostic.get(buf, { severity = vim.diagnostic.severity.ERROR })
    if lnum == nil then
        return diagnostics
    end
    local out = {}
    for _, diagnostic in ipairs(diagnostics) do
        if diagnostic.lnum == lnum then
            out[#out + 1] = diagnostic
        end
    end
    return out
end

-- Feed keys through the real input pipeline (mappings included). The mode()
-- report right after a synchronous feed is unreliable in headless Neovim, so
-- callers assert on observable state with M.wait_for instead.
--
-- Two headless quirks this works around:
--  1. feedkeys(..., "x") ends with an implicit <Esc> when it finishes in
--     Insert mode (see :h feedkeys()), so insert-mode mappings only fire if
--     their keys are fed while Insert mode is already established — feed the
--     mode key and the mapping key in ONE call (e.g. "i<C-l>").
--  2. LuaSnip (and cmp) append their own follow-up keys with nvim_feedkeys
--     WITHOUT the "x" flag; vim.wait does not execute those in a headless
--     -c context — only an "x" feedkeys does. The trailing empty "x" feed
--     flushes them so mappings and snippet machinery complete.
--
-- Do NOT add the "!" flag here: with "x!" a feed that ends in Insert mode
-- blocks forever waiting for input (the implicit <Esc> is what prevents it).
function M.feed(keys)
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "xt", false)
    vim.api.nvim_feedkeys("", "x", false)
end

return M