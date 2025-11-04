PLUGIN_NAME := helm-import
REMOTE      := https://github.com/josegonzalez/$(PLUGIN_NAME)

.PHONY: install
install:
	helm plugin install $(REMOTE)

.PHONY: link
link:
	helm plugin install .