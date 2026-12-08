.PHONY: install uninstall lint test

install:
	./install.sh

uninstall:
	./install.sh --uninstall

lint:
	shellcheck bin/pass-auto-sync hooks/post-commit install.sh tests/run.sh

test:
	./tests/run.sh
