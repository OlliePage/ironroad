.DEFAULT_GOAL := update

# Run it from the top of the repository: make -C tools update
TOP := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/..)
.PHONY: help update update-foreground update-after-server update-for-friends app-check app-check-full update-check update-local update-device update-local-check update-local-status update-phone update-watch update-background update-status test-updater --phone --watch

# TestFlight releases always contain both the phone and embedded Watch app.
UPDATE_SELECTION := $(sort $(if $(filter --phone update-phone,$(MAKECMDGOALS)),phone) $(if $(filter --watch update-watch,$(MAKECMDGOALS)),watch))
ifneq ($(word 2,$(UPDATE_SELECTION)),)
$(error Select either phone or watch; use make update-local for both)
endif
RELEASE_GOALS := $(filter update update-foreground update-for-friends update-check,$(MAKECMDGOALS))
LOCAL_GOALS := $(filter update-local update-device update-local-check update-local-status update-phone update-watch update-background update-status --phone --watch,$(MAKECMDGOALS))
ifneq ($(RELEASE_GOALS),)
ifneq ($(LOCAL_GOALS),)
$(error Do not mix TestFlight and local device targets; use make update-local for direct installation)
endif
endif
UPDATE_ARGS := $(if $(UPDATE_SELECTION),--only $(UPDATE_SELECTION))

update-foreground: update

update:
	@cd "$(TOP)" && python3 tools/scripts/prepare_testflight.py upload

# The app half of a release that also changes the server: builds and tests now, uploads once
# the server is live. See docs/operations/production-runbook.md, "A release in 20 minutes".
update-after-server:
	@cd "$(TOP)" && python3 tools/scripts/prepare_testflight.py upload --after-server

# A build that Ollie may also give to friends. It invites nobody: docs/operations/a-friend-comes-in.md.
update-for-friends:
	@cd "$(TOP)" && python3 tools/scripts/prepare_testflight.py upload --for-friends

# The app tests a release waits for; and every test that a release leaves out as well (never before one).
app-check:
	@cd "$(TOP)" && python3 tools/scripts/app_check.py

app-check-full:
	@cd "$(TOP)" && python3 tools/scripts/app_check.py --full

update-check:
	@cd "$(TOP)" && python3 tools/scripts/prepare_testflight.py check-auth

update-local update-device update-phone update-watch:
	@cd "$(TOP)" && python3 tools/scripts/update_apps.py $(UPDATE_ARGS)

--phone --watch:
	@:

update-background:
	@cd "$(TOP)" && python3 tools/scripts/update_apps.py --background $(UPDATE_ARGS)

update-status update-local-status:
	@cd "$(TOP)" && python3 tools/scripts/update_apps.py --status

update-local-check:
	@cd "$(TOP)" && python3 tools/scripts/update_apps.py --check $(UPDATE_ARGS)

help:
	@echo 'make -C tools update: test, upload and wait for internal TestFlight availability (also the default)'
	@echo 'make -C tools update-after-server: the same beside a server release; uploads once that server is live'
	@echo 'make -C tools update-for-friends: the same, as a build Ollie may also give to friends; invites nobody'
	@echo 'make -C tools app-check / app-check-full: the app tests a release waits for / every test that it leaves out as well'
	@echo 'make -C tools update-check: read-only TestFlight credentials and group preflight; does not prove signing'
	@echo 'make -C tools update-local (or update-device): direct phone and Watch installation'
	@echo 'make -C tools update-phone / update-watch: direct installation on one device'
	@echo 'make -C tools update-background / update-status / update-local-check: local device updater controls'
	@echo 'TestFlight recovery: see docs/operations/testflight.md; resume the recorded run, never re-upload'

test-updater:
	cd "$(TOP)" && python3 -B -m unittest discover -s tools/scripts/tests -p 'test_update_*.py' -v
