.PHONY: update update-foreground update-status update-check test-updater

# Run make update from the project root; the build checkout is managed internally.
# Uses Xcode's command-line tools; the Xcode app need not be open.
update:
	python3 scripts/update_apps.py --background

update-foreground:
	python3 scripts/update_apps.py

update-status:
	python3 scripts/update_apps.py --status

update-check:
	python3 scripts/update_apps.py --check

test-updater:
	python3 -m unittest discover -s scripts/tests -p 'test_update_*.py' -v
