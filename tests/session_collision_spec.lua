describe("session key isolation", function()
  it("keeps projects whose paths differ only by directory separators independent", function()
    local session = require("cmake-tools.session")
    local const = require("cmake-tools.const")
    local Config = require("cmake-tools.config")
    session.setup(const)
    local a, b = Config:new(const), Config:new(const)
    a.launch_target = "one"
    b.launch_target = "two"
    session.save("/fixture/a/b", a)
    session.save("/fixture/ab", b)
    assert.equals("one", session.load("/fixture/a/b").launch_target, "RED: session key collision")
  end)
end)
