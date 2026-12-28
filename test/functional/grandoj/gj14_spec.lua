local t = require('test.testutil')
local n = require('test.functional.testnvim')()
local describe, it, before_each = t.describe, t.it, t.before_each
local clear, eq = n.clear, t.eq
local api = n.api
local function lua(code)
  return api.nvim_exec_lua(code, {})
end

describe('grandoj plugins temas extensibilidade', function()
  before_each(function()
    clear()
    lua([[require('grandoj.core').setup()]])
  end)

  it('plugin fixture registra acao, desativa e rollback recupera', function()
    local result = lua([[
      local plugins = require('grandoj.plugins')
      local src = vim.fn.tempname()
      vim.fn.mkdir(src, 'p')
      local function write_plugin(version, label)
        vim.fn.writefile({ vim.json.encode({
          name = 'meu-plugin', version = version,
          permissions = { 'actions', 'themes' },
        }) }, src .. '/grandoj-plugin.json')
        vim.fn.writefile({
          'local api = ...',
          "api.register_action({ id = 'ola', title = '" .. label .. "',",
          "  run = function() vim.g.plugin_rodou = '" .. label .. "' end })",
          "api.register_theme('azul', { bg = '#0a1020', fg = '#e8f0ff', accent = '#38bdf8' })",
        }, src .. '/init.lua')
      end
      write_plugin('1.0.0', 'Olá do plugin')
      local sem_confirm, err_sem = plugins.install(src, {})
      local hash_err_ok, hash_err = plugins.install(src,
        { confirm = true, sha256 = string.rep('0', 64) })
      local origem_ok, origem_err = plugins.install(
        'https://exemplo.invalid/plugin.git', { confirm = true })
      local ok, installed = plugins.install(src, { confirm = true })
      local loaded = plugins.load_all()
      local action = require('grandoj.core.actions')
        .get('plugin.meu-plugin.ola')
      if action then action.callback({}) end
      local theme_ok = require('grandoj.ui.theme')
        .palettes['meu-plugin-azul'] ~= nil
      local contrast_reject = select(1, require('grandoj.ui.theme')
        .register_variant('ruim', { bg = '#777777', fg = '#888888' }))
      -- atualiza e volta
      write_plugin('2.0.0', 'Olá v2')
      plugins.install(src, { confirm = true })
      local v2 = plugins.list()[1].version
      local rollback_ok = plugins.rollback('meu-plugin')
      local back = plugins.list()[1].version
      plugins.set_enabled('meu-plugin', false)
      local disabled = plugins.list()[1].enabled
      plugins.set_enabled('meu-plugin', true)
      return {
        sem_confirm = sem_confirm, err_sem = err_sem,
        hash_err_ok = hash_err_ok, hash_err = hash_err,
        origem_ok = origem_ok, origem_err = origem_err,
        ok = ok, installed = installed,
        loaded_ok = loaded[1] and loaded[1].ok,
        action_title = action and action.description,
        rodou = vim.g.plugin_rodou, theme_ok = theme_ok,
        contrast_reject = contrast_reject,
        v2 = v2, rollback_ok = rollback_ok, back = back,
        disabled = disabled,
      }
    ]])
    eq(false, result.sem_confirm)
    eq(true, result.err_sem:match('confirmação') ~= nil)
    eq(false, result.hash_err_ok)
    eq(true, result.hash_err:match('integridade') ~= nil)
    eq(false, result.origem_ok)
    eq(true, result.origem_err:match('origem não aprovada') ~= nil)
    eq(true, result.ok)
    eq(true, result.loaded_ok)
    eq('Olá do plugin', result.action_title)
    eq('Olá do plugin', result.rodou)
    eq(true, result.theme_ok)
    eq(false, result.contrast_reject)
    eq('2.0.0', result.v2)
    eq(true, result.rollback_ok)
    eq('1.0.0', result.back)
    eq(false, result.disabled)
  end)

  it('config exporta e importa so como dados validados', function()
    local result = lua([[
      local plugins = require('grandoj.plugins')
      local path = vim.fn.tempname() .. '.json'
      local exported = plugins.export_config(path)
      local config, errors = plugins.import_config(path)
      local lua_path = vim.fn.tempname() .. '.lua'
      vim.fn.writefile({ 'os.execute("echo nao")' }, lua_path)
      local bad, bad_errors = plugins.import_config(lua_path)
      local unknown_path = vim.fn.tempname() .. '.json'
      vim.fn.writefile({ vim.json.encode({
        grandoj_config = 1,
        config = { tema = 'dark', chave_inventada = true },
      }) }, unknown_path)
      local imported, import_errors = plugins.import_config(unknown_path)
      return {
        exported = exported, has_config = config ~= nil,
        errors = #errors, bad = bad, bad_errors = #bad_errors,
        imported = imported ~= nil, import_errors = #import_errors,
      }
    ]])
    eq(true, result.exported)
    eq(true, result.has_config)
    eq(true, result.bad == nil or result.bad == false)
    eq(true, result.bad_errors >= 1)
    eq(true, result.imported)
  end)

  it('tema troca sem crash e comandos existem', function()
    local result = lua([[
      vim.cmd('GrandoJTheme light')
      local light = vim.g.colors_name
      vim.cmd('GrandoJTheme dark')
      local dark = vim.g.colors_name
      return {
        light = light, dark = dark,
        plugins_cmd = vim.fn.exists(':GrandoJPlugins'),
        config_cmd = vim.fn.exists(':GrandoJConfig'),
        variants = require('grandoj.ui.theme').variants(),
      }
    ]])
    eq('grandoj-light', result.light)
    eq('grandoj', result.dark)
    eq(2, result.plugins_cmd)
    eq(2, result.config_cmd)
  end)
end)
