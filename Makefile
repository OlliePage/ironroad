.PHONY: update update-background update-foreground update-status update-check test-updater

# Run make update from the project root; the build checkout is managed internally.
# Uses Xcode's command-line tools; the Xcode app need not be open.
update update-foreground:
	@python3 scripts/update_apps.py

update-background:
	@python3 scripts/update_apps.py --background

update-status:
	@python3 scripts/update_apps.py --status

update-check:
	@python3 scripts/update_apps.py --check

test-updater:
	python3 -m unittest discover -s scripts/tests -p 'test_update_*.py' -v
