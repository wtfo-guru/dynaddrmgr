#!/usr/bin/env just --justfile
# boiler_plate: justfile/justfile.uv
# sync: true
# version: 2

dir_path := "src"
src_path := shell('test -d $1 && echo "src" || echo "."', dir_path)

PROJECT_NAME := `python -c "import tomllib; print(tomllib.load(open('pyproject.toml', 'rb'))['project']['name'])"`
PROJECT_VERSION := `python -c "import tomllib; print(tomllib.load(open('pyproject.toml', 'rb'))['project']['version'])"`
PACKAGE_BASE := shell('echo $1 | tr "-" "_"', PROJECT_NAME)
PACKAGE_DIR := shell('echo $1/$2', src_path, PACKAGE_BASE)
BUMP_VERSION := `grep ^current_version .bumpversion.cfg | awk '{print $NF}'`
CONST_VERSION := shell("grep '^VERSION' $1/constants.py | awk '{print $NF}'", PACKAGE_DIR)
TEST_FILES := shell('echo ./tests/**.py')

# hello is recipe's name
vars:
  @echo "PROJECT_NAME: {{PROJECT_NAME}}"
  @echo "PROJECT_VERSION: {{PROJECT_VERSION}}"
  @echo "PACKAGE_DIR: {{PACKAGE_DIR}}"
  @echo "BUMP_VERSION: {{BUMP_VERSION}}"
  @echo "CONST_VERSION: {{CONST_VERSION}}"

version-sanity:
  #!/usr/bin/env bash
  set -euo pipefail
  if [[ "{{PROJECT_VERSION}}" != "{{BUMP_VERSION}}" ]]; then
    echo "Version mismatch PROJECT_VERSION != BUMP_VERSION"
    exit 1
  elif [[ "{{PROJECT_VERSION}}" != "{{CONST_VERSION}}" ]]; then
    echo "Version mismatch PROJECT_VERSION != CONST_VERSION"
    exit 1
  else
    echo "Versions are equal {{PROJECT_VERSION}}, {{BUMP_VERSION}}, {{CONST_VERSION}}"
  fi

changelog-check:
  #!/usr/bin/env bash
  set -euo pipefail
  error() { echo "$@" >&2 ; exit 1; }
  if echo "{{PROJECT_VERSION}}" | grep -q "dev"; then
    error "Cannot pull request when dev version"
  elif ! grep -q "{{PROJECT_VERSION}}" CHANGELOG.md; then
    error "No changelog entry for {{PROJECT_VERSION}}"
  elif grep -q "Unreleased" CHANGELOG.md; then
    error "Unreleased section in CHANGELOG.md"
  else
    echo "Changelog entry found for {{PROJECT_VERSION}}"
  fi

black:
	@uv run black {{PACKAGE_DIR}} {{TEST_FILES}}

ruff: black
  uv run ruff check --fix {{PACKAGE_DIR}} {{TEST_FILES}}

mypy: ruff
	@uv run mypy {{PACKAGE_DIR}} {{TEST_FILES}}

lint: mypy
	@uv run flake8 {{PACKAGE_DIR}} {{TEST_FILES}}

package:
	@uv pip check

unit:
	@uv run pytest {{TEST_FILES}}

safety:
  #!/usr/bin/env bash
  set -euo pipefail
  proxy_host=squid.metaorg.com
  squid_port=3128
  squid_status=$(ssh "$proxy_host" 'ss -ltn | grep -q ":${squid_port} " && echo "on" || echo "off"' 2>/dev/null)
  if [[ "$squid_status" != "on" ]] ; then
    safety scan --full-report
  else
    safety --proxy-host "$squid_host" --proxy-port "$squid_port" --proxy-protocol http scan --full-report
  fi

nitpick:
	@nitpick -p . check

imports:
	@circular-import-detector {{PACKAGE_DIR}}

test: imports nitpick lint package unit

citest: lint package unit

candidate: test

uv-update:
	@uv sync --upgrade

update: uv-update safety
	@pre-commit-update-repo.sh

build: version-sanity changelog-check
	@uv build

dev-build: version-sanity
	@uv build

publish: clean-build build
  #!/usr/bin/env bash
  set -euo pipefail
  export UV_PUBLISH_USERNAME="${USER}"
  export UV_PUBLISH_PASSWORD="$(wtfpass --db "$USER" show --plain pypi/metaorg)"
  uv publish "--index" metaorg
  # manage-tag.sh -u v${{PROJECT_VERSION}} done with merge release

dev-publish: clean-build dev-build
  #!/usr/bin/env bash
  set -euo pipefail
  export UV_PUBLISH_USERNAME="${USER}"
  export UV_PUBLISH_PASSWORD="$(wtfpass --db "$USER" show --plain pypi/metaorg)"
  uv publish "--index" metaorg

clean: clean-build clean-pyc clean-test ## remove all build, test, coverage and Python artifacts

clean-build: ## remove build artifacts
	@rm -fr build/
	@rm -fr docs/_build
	@rm -fr dist/
	@rm -fr .eggs/
	@find . -name '*.egg-info' -exec rm -fr {} +
	@find . -name '*.egg' -exec rm -f {} +

clean-pyc: ## remove Python file artifacts
	@find . -name '*.pyc' -exec rm -f {} +
	@find . -name '*.pyo' -exec rm -f {} +
	@find . -name '*~' -exec rm -f {} +
	@find . -name '__pycache__' -exec rm -fr {} +

clean-test: ## remove test and coverage artifacts
	@rm -fr .tox/
	@rm -f .coverage
	@rm -fr htmlcov/
	@rm -fr .pytest_cache
	@rm -fr .mypy_cache
	@rm -fr .ruff_cache
	@rm -fr .cache

# vim: set ft=just ts=2 sw=2 et:
