.DEFAULT_GOAL := update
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
	@python3 tools/scripts/prepare_testflight.py upload

# The app half of a release that also changes the server: builds and tests now, uploads once
# the server is live. See docs/operations/production-runbook.md, "A release in 20 minutes".
update-after-server:
	@python3 tools/scripts/prepare_testflight.py upload --after-server

# A build that Ollie may also give to friends. It invites nobody: docs/operations/a-friend-comes-in.md.
update-for-friends:
	@python3 tools/scripts/prepare_testflight.py upload --for-friends

# The app tests a release waits for; and every test that a release leaves out as well (never before one).
app-check:
	@python3 tools/scripts/app_check.py

app-check-full:
	@python3 tools/scripts/app_check.py --full

update-check:
	@python3 tools/scripts/prepare_testflight.py check-auth

update-local update-device update-phone update-watch:
	@python3 tools/scripts/update_apps.py $(UPDATE_ARGS)

--phone --watch:
	@:

update-background:
	@python3 tools/scripts/update_apps.py --background $(UPDATE_ARGS)

update-status update-local-status:
	@python3 tools/scripts/update_apps.py --status

update-local-check:
	@python3 tools/scripts/update_apps.py --check $(UPDATE_ARGS)

help:
	@echo 'make update: test, upload and wait for internal TestFlight availability (also the default)'
	@echo 'make update-after-server: the same beside a server release; uploads once that server is live'
	@echo 'make update-for-friends: the same, as a build Ollie may also give to friends; invites nobody'
	@echo 'make app-check / app-check-full: the app tests a release waits for / every test that it leaves out as well'
	@echo 'make update-check: read-only TestFlight credentials and group preflight; does not prove signing'
	@echo 'make update-local (or update-device): direct phone and Watch installation'
	@echo 'make update-phone / update-watch: direct installation on one device'
	@echo 'make update-background / update-status / update-local-check: local device updater controls'
	@echo 'TestFlight recovery: see docs/operations/testflight.md; resume the recorded run, never re-upload'

test-updater:
	python3 -B -m unittest discover -s tools/scripts/tests -p 'test_update_*.py' -v
