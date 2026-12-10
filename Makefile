PLENARY_REVISION := $(shell cat scripts/plenary-revision)
PLENARY_HEAD := $(shell git -C deps/plenary.nvim rev-parse HEAD 2>/dev/null)
.PHONY: test clean deps/plenary.nvim

test: deps/plenary.nvim
	./scripts/test

deps/plenary.nvim:
	@test -n "$(PLENARY_REVISION)"
ifneq ($(PLENARY_HEAD),$(PLENARY_REVISION))
	mkdir -p $@
	test -d $@/.git || git init -q $@
	git -C $@ remote get-url origin >/dev/null 2>&1 || git -C $@ remote add origin https://github.com/nvim-lua/plenary.nvim.git
	git -C $@ fetch --depth 1 origin $(PLENARY_REVISION)
	git -C $@ checkout --detach $(PLENARY_REVISION)
endif

clean:
	rm -rf deps/plenary.nvim
