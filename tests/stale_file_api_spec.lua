describe("File API latest index selection", function()
  it("uses the reply referenced by the current index, not an arbitrary old codemodel", function()
    local dir = vim.fn.tempname()
    local config = require("cmake-tools.config"):new(require("cmake-tools.const"))
    config:update_build_dir(dir)
    config.build_type = "Debug"
    local reply = config.reply_directory.filename
    vim.fn.mkdir(reply, "p")
    local function write(name, value)
      vim.fn.writefile({ vim.json.encode(value) }, reply .. "/" .. name)
    end
    local function model(name)
      return { configurations = { { name = "Debug", targets = { { name = name } } } } }
    end
    write("codemodel-v2-aaa.json", model("old"))
    write("codemodel-v2-zzz.json", model("new"))
    write("index-2026-01-01T00-00-00-0000.json", {
      reply = { ["codemodel-v2"] = { jsonFile = "codemodel-v2-zzz.json" } },
    })
    local result = config:get_codemodel_targets()
    vim.fn.delete(dir, "rf")
    assert.is_true(result:is_ok())
    assert.equals("new", result.data[1].name, "RED: select codemodel via current index")
  end)
end)
