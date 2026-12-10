.PHONY: test clean

test: deps/plenary.nvim
	./scripts/test

deps/plenary.nvim: scripts/plenary-revision
	mkdir -p $@
	test -d $@/.git || git init -q $@
	git -C $@ remote get-url origin >/dev/null 2>&1 || git -C $@ remote add origin https://github.com/nvim-lua/plenary.nvim.git
	git -C $@ fetch --depth 1 origin $(cat scripts/plenary-revision)
	git -C $@ checkout --detach $(cat scripts/plenary-revision)
	touch $@

clean:
	rm -rf deps/plenary.nvim

