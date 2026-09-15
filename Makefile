.DEFAULT_GOAL := update
.PHONY: update update-phone update-watch update-background update-foreground update-status update-check test-updater --phone --watch

# GNU Make consumes options itself. Use `make update -- --watch` or the alias.
UPDATE_SELECTION := $(sort $(if $(filter --phone update-phone,$(MAKECMDGOALS)),phone) $(if $(filter --watch update-watch,$(MAKECMDGOALS)),watch))
ifneq ($(word 2,$(UPDATE_SELECTION)),)
$(error Select either phone or watch; use make update for both)
endif
UPDATE_ARGS := $(if $(UPDATE_SELECTION),--only $(UPDATE_SELECTION))

# Run make update from the project root; the build checkout is managed internally.
# Uses Xcode's command-line tools; the Xcode app need not be open.
update update-foreground update-phone update-watch:
	@python3 scripts/update_apps.py $(UPDATE_ARGS)

--phone --watch:
	@:

update-background:
	@python3 scripts/update_apps.py --background $(UPDATE_ARGS)

update-status:
	@python3 scripts/update_apps.py --status

update-check:
	@python3 scripts/update_apps.py --check $(UPDATE_ARGS)

test-updater:
	python3 -m unittest discover -s scripts/tests -p 'test_update_*.py' -v
