# =============================================================================
# Makefile for slit scan (wraps CMake + Ninja, README export, AUR, Flatpak)
# =============================================================================
# Run `make help` for the full list. Common ones:
#   make                  # Release build in build/ (build-<distro> in a VM)
#   make run ARGS="..."   # Build and run (e.g. ARGS=--no-splash)
#   make readme           # Export README.org -> .github/README.md
#   make release          # Check, tag, push tag, publish slit-scan to the AUR
#   make flatpak-deps     # One-time: flatpak-builder, Flathub remote, runtime
#   make flatpak flatpak-run   # Build, install and run the Flatpak
#   make aur-publish-git  # Publish slit-scan-git to the AUR
#   make clean / distclean
#
# The master PKGBUILDs live in packaging/aur/<pkg>/; the AUR clones in
# $(AUR_ROOT)/<pkg>/ are only ever written by this Makefile.
# =============================================================================

PKG_NAME      ?= slit-scan
PKG_GIT       ?= slit-scan-git
EXE_NAME      ?= slitscan
APP_ID        ?= de.atomlogik.SlitScan

# Build directories. On the host they are build/ and build-debug/. In a
# virtual machine sharing this source tree (systemd-detect-virt says so)
# each distro gets its own, named from /etc/os-release, e.g.
# build-ubuntu-24.04 and build-debug-ubuntu-24.04, so the builds of
# different distros never share a CMake cache. Override with
# DISTRO=<name>, or DISTRO= for plain build/.
IN_VM         := $(shell systemd-detect-virt --vm --quiet 2>/dev/null && echo yes)
OS_NAME       := $(shell . /etc/os-release 2>/dev/null && echo "$${ID}$${VERSION_ID:+-$$VERSION_ID}")
DISTRO        ?= $(if $(IN_VM),$(OS_NAME),)
BUILD_SUFFIX  := $(if $(DISTRO),-$(DISTRO),)
BUILD_DIR     := build$(BUILD_SUFFIX)
DEBUG_DIR     := build-debug$(BUILD_SUFFIX)
FLATPAK_DIR   := build-flatpak
PREFIX        ?= $(HOME)/.local
JOBS          ?= $(shell nproc)
ARGS          ?=

# KEEP=1 leaves .flatpak-builder/build/<module>-N in place after a failure,
# so the module's meson/CMake logs can be read.
KEEP          ?=

GITHUB_REMOTE ?= github
BOOKMARK      ?= master
AUR_ROOT      ?= /development/aur
PKGREL        ?= 1

EMACS         ?= emacs
README_ORG    := README.org
README_MD     := .github/README.md
README_EL     := tools/export-readme.el

FLATPAK_YML   := packaging/flatpak/$(APP_ID).yml
FLATPAK_REPO  := build-flatpak-repo
# The module in the manifest that builds our own code; see flatpak-shell.
FLATPAK_MODULE ?= $(PKG_NAME)
FLATPAK_KEEP  := $(if $(KEEP),--keep-build-dirs,)
# Flathub's build service mirrors screenshots here and commits them as a
# screenshots/<arch> ref; flatpak-repo does the same so the repo lint agrees.
FLATPAK_MEDIA := https://dl.flathub.org/media
FLATPAK_ARCH  ?= $(shell flatpak --default-arch)
# The runtime the manifest asks for, so flatpak-deps installs that one.
FLATPAK_RUNTIME := $(shell sed -nE "s/^runtime-version: *'?([^']+)'?.*/\1/p" $(FLATPAK_YML))

AUR_SRC       := packaging/aur/$(PKG_NAME)
AUR_SRC_GIT   := packaging/aur/$(PKG_GIT)
AUR_DEST      := $(AUR_ROOT)/$(PKG_NAME)
AUR_DEST_GIT  := $(AUR_ROOT)/$(PKG_GIT)

# Version from project(... VERSION x.y.z) in CMakeLists.txt
VERSION := $(shell sed -nE 's/.*project\([^)]*VERSION[[:space:]]+([0-9]+(\.[0-9]+)*).*/\1/p' CMakeLists.txt | head -n1)
TAG     := v$(VERSION)
TARBALL := dist/$(PKG_NAME)-$(VERSION).tar.gz
BUNDLE  := dist/$(PKG_NAME)-$(VERSION).flatpak

CMAKE_COMMON := -G Ninja -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
# In a VM, build as the packages do: the committed UI files as they
# are, rather than regenerate them into the host's shared source tree
# (and need Cambalache there), and no playground programs.
ifneq ($(IN_VM),)
CMAKE_COMMON += -DSLITSCAN_REGENERATE_UI=OFF -DENABLE_PLAYGROUND=OFF
endif

.DEFAULT_GOAL := build
.PHONY: help version build-dir deps configure build debug run run-debug install uninstall \
        readme readme-check dist tag tag-push \
        flatpak-deps flatpak-build flatpak flatpak-run flatpak-shell \
        flatpak-repo flatpak-lint flatpak-lint-repo flatpak-bundle \
        flatpak-uninstall \
        aur-prepare aur-check aur-test aur-publish \
        aur-prepare-git aur-publish-git release \
        clean clean-flatpak clean-aur distclean

# ---------------------------------------------------------------- info -------

help: ## List the targets
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z_-]+:.*## / {printf "  \033[36m%-18s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

version: ## Print the version from CMakeLists.txt
	@echo $(VERSION)

build-dir: ## Print the build directories used on this machine
	@echo "$(BUILD_DIR) $(DEBUG_DIR)$(if $(IN_VM),  (VM: $(OS_NAME)),)"

deps: ## Install build dependencies (Arch, via aura)
	aura -S --needed clang cmake ninja gtkmm-4.0 opencv yaml-cpp libzip ffmpeg

# --------------------------------------------------------------- build -------

$(BUILD_DIR)/build.ninja:
	cmake -S . -B $(BUILD_DIR) $(CMAKE_COMMON) \
	      -DCMAKE_BUILD_TYPE=Release \
	      -DCMAKE_INSTALL_PREFIX=$(PREFIX)

$(DEBUG_DIR)/build.ninja:
	cmake -S . -B $(DEBUG_DIR) $(CMAKE_COMMON) -DCMAKE_BUILD_TYPE=Debug

configure: ## Re-run CMake configure for the release build
	cmake -S . -B $(BUILD_DIR) $(CMAKE_COMMON) \
	      -DCMAKE_BUILD_TYPE=Release \
	      -DCMAKE_INSTALL_PREFIX=$(PREFIX)

build: $(BUILD_DIR)/build.ninja ## Release build in build/ (build-<distro> in a VM)
	cmake --build $(BUILD_DIR) -j $(JOBS)

debug: $(DEBUG_DIR)/build.ninja ## Debug build in build-debug/ (build-debug-<distro> in a VM)
	cmake --build $(DEBUG_DIR) -j $(JOBS)

run: build ## Build and run (ARGS="--no-splash")
	./$(BUILD_DIR)/main/$(EXE_NAME) $(ARGS)

run-debug: debug ## Debug build and run
	./$(DEBUG_DIR)/main/$(EXE_NAME) $(ARGS)

install: build ## Install to PREFIX (default ~/.local)
	cmake --install $(BUILD_DIR) --prefix $(PREFIX)

uninstall: ## Remove what install put in place
	@test -f $(BUILD_DIR)/install_manifest.txt || \
	  { echo "No install manifest; run 'make install' first."; exit 1; }
	xargs rm -vf < $(BUILD_DIR)/install_manifest.txt

# -------------------------------------------------------------- README -------

$(README_MD): $(README_ORG) $(README_EL)
	$(EMACS) --batch -l $(README_EL)

readme: $(README_MD) ## Export README.org to .github/README.md

readme-check: ## Fail if .github/README.md is older than README.org
	@test $(README_MD) -nt $(README_ORG) || \
	  { echo "$(README_MD) is out of date; run 'make readme'."; exit 1; }

# ------------------------------------------------------------- release -------

dist: ## Source tarball of the last commit (git HEAD = jj @-)
	@mkdir -p dist
	git archive --format=tar.gz --prefix=$(PKG_NAME)-$(VERSION)/ -o $(TARBALL) HEAD
	@echo "Created $(TARBALL)"

tag: ## Tag the last commit as v<version>
	@git rev-parse -q --verify refs/tags/$(TAG) >/dev/null && \
	  { echo "Tag $(TAG) already exists; bump VERSION in CMakeLists.txt."; exit 1; } || true
	git tag -a $(TAG) -m "Release $(VERSION)"
	@echo "Tagged $(TAG) on $$(git rev-parse --short HEAD)"

tag-push: ## Push the tag to GitHub
	git push $(GITHUB_REMOTE) $(TAG)

# ------------------------------------------------------------- Flatpak -------
# flatpak-builder caches each module in .flatpak-builder/, which --force-clean
# does NOT remove: it only empties $(FLATPAK_DIR), which flatpak-builder
# insists on. So every target here is incremental -- editing our own code
# rebuilds only the $(FLATPAK_MODULE) module.

flatpak-deps: ## One-time: flatpak-builder, Flathub remote, runtime and SDK
	aura -S --needed flatpak flatpak-builder
	flatpak remote-add --user --if-not-exists flathub \
	  https://dl.flathub.org/repo/flathub.flatpakrepo
	flatpak install --user --noninteractive flathub \
	  org.gnome.Platform//$(FLATPAK_RUNTIME) \
	  org.gnome.Sdk//$(FLATPAK_RUNTIME) \
	  org.flatpak.Builder

flatpak-build: ## Build the Flatpak without installing it
	flatpak-builder --force-clean $(FLATPAK_KEEP) $(FLATPAK_DIR) $(FLATPAK_YML)

flatpak: ## Build and install the Flatpak for this user
	flatpak-builder --user --install --force-clean $(FLATPAK_KEEP) \
	  $(FLATPAK_DIR) $(FLATPAK_YML)

flatpak-run: ## Run the installed Flatpak
	flatpak run $(APP_ID) $(ARGS)

flatpak-shell: ## Shell in the sandbox at our module's build dir, to iterate
	flatpak-builder --force-clean --build-shell=$(FLATPAK_MODULE) \
	  $(FLATPAK_DIR) $(FLATPAK_YML)

flatpak-uninstall: ## Remove the installed Flatpak
	flatpak uninstall --user --noninteractive $(APP_ID)

flatpak-repo: ## Build and export to a local OSTree repo (for lint and bundle)
	flatpak-builder --force-clean $(FLATPAK_KEEP) --repo=$(FLATPAK_REPO) \
	  --mirror-screenshots-url=$(FLATPAK_MEDIA) --compose-url-policy=full \
	  $(FLATPAK_DIR) $(FLATPAK_YML)
	@if test -d $(FLATPAK_DIR)/screenshots; then \
	  ostree commit --repo=$(FLATPAK_REPO) --canonical-permissions \
	    --branch=screenshots/$(FLATPAK_ARCH) $(FLATPAK_DIR)/screenshots; \
	else \
	  echo "No $(FLATPAK_DIR)/screenshots: nothing was mirrored."; \
	fi

flatpak-lint: ## Lint the manifest as Flathub's reviewers do
	flatpak run --command=flatpak-builder-lint org.flatpak.Builder \
	  manifest $(FLATPAK_YML)

flatpak-lint-repo: flatpak-repo ## Lint the exported repo (needs a full export)
	flatpak run --command=flatpak-builder-lint org.flatpak.Builder \
	  repo $(FLATPAK_REPO)

flatpak-bundle: flatpak-repo ## Single-file .flatpak to hand to someone
	@mkdir -p dist
	flatpak build-bundle $(FLATPAK_REPO) $(BUNDLE) $(APP_ID)
	@echo "Created $(BUNDLE); install it with 'flatpak install --user $(BUNDLE)'"

# ----------------------------------------------------- AUR: slit-scan --------

aur-prepare: ## Set pkgver, update checksums and .SRCINFO for slit-scan
	@test -d $(AUR_DEST)/.git || { echo "No AUR clone at $(AUR_DEST)"; exit 1; }
	@git ls-remote --exit-code --tags $(GITHUB_REMOTE) $(TAG) >/dev/null || \
	  { echo "$(TAG) is not on $(GITHUB_REMOTE); run 'make tag tag-push' first."; exit 1; }
	sed -i -E 's/^pkgver=.*/pkgver=$(VERSION)/; s/^pkgrel=.*/pkgrel=$(PKGREL)/' $(AUR_SRC)/PKGBUILD
	cp $(AUR_SRC)/PKGBUILD $(AUR_DEST)/PKGBUILD
	cd $(AUR_DEST) && updpkgsums && makepkg --printsrcinfo > .SRCINFO
	cp $(AUR_DEST)/PKGBUILD $(AUR_SRC)/PKGBUILD
	@echo "slit-scan $(VERSION)-$(PKGREL) ready in $(AUR_DEST); checksums copied back to $(AUR_SRC)"

aur-check: ## Lint both PKGBUILDs with namcap
	namcap $(AUR_SRC)/PKGBUILD $(AUR_SRC_GIT)/PKGBUILD

aur-test: aur-prepare ## Build the slit-scan package in a scratch copy
	@tmp=$$(mktemp -d) && cp $(AUR_DEST)/PKGBUILD $$tmp/ && \
	  cd $$tmp && makepkg -sf --noconfirm && namcap *.pkg.tar.zst; \
	  status=$$?; rm -rf $$tmp; exit $$status

aur-publish: readme-check aur-prepare ## Commit and push slit-scan to the AUR
	@cd $(AUR_DEST) && git --no-pager diff --stat && git --no-pager diff
	@printf "Push $(PKG_NAME) $(VERSION)-$(PKGREL) to the AUR? [y/N] "; \
	  read ans; [ "$$ans" = "y" ] || { echo "Aborted."; exit 1; }
	cd $(AUR_DEST) && git add PKGBUILD .SRCINFO && \
	  git commit -m "Update to $(VERSION)-$(PKGREL)" && git push

# ------------------------------------------------- AUR: slit-scan-git --------

aur-prepare-git: ## Copy the slit-scan-git PKGBUILD and regenerate .SRCINFO
	@test -d $(AUR_DEST_GIT)/.git || { echo "No AUR clone at $(AUR_DEST_GIT)"; exit 1; }
	cp $(AUR_SRC_GIT)/PKGBUILD $(AUR_DEST_GIT)/PKGBUILD
	cd $(AUR_DEST_GIT) && makepkg --printsrcinfo > .SRCINFO

aur-publish-git: aur-prepare-git ## Commit and push slit-scan-git (if changed)
	@cd $(AUR_DEST_GIT) && git diff --quiet HEAD -- PKGBUILD .SRCINFO && \
	  { echo "slit-scan-git: nothing to publish."; exit 0; } || true; \
	cd $(AUR_DEST_GIT) && git --no-pager diff; \
	printf "Push $(PKG_GIT) PKGBUILD changes to the AUR? [y/N] "; \
	read ans; [ "$$ans" = "y" ] || { echo "Aborted."; exit 1; }; \
	git add PKGBUILD .SRCINFO && git commit -m "Update PKGBUILD" && git push

# ---------------------------------------------------------- everything -------

release: readme-check build ## Tag, push tag, publish slit-scan to the AUR
	@printf "Release $(VERSION): tag $$(git rev-parse --short HEAD) as $(TAG) and push? [y/N] "; \
	  read ans; [ "$$ans" = "y" ] || { echo "Aborted."; exit 1; }
	$(MAKE) tag tag-push
	$(MAKE) aur-publish

# ---------------------------------------------------------------- clean ------

clean: ## Remove build products, keep CMake configuration
	-cmake --build $(BUILD_DIR) --target clean 2>/dev/null
	-cmake --build $(DEBUG_DIR) --target clean 2>/dev/null

clean-flatpak: ## Remove Flatpak build output
	rm -rf $(FLATPAK_DIR) $(FLATPAK_REPO) .flatpak-builder *.flatpak

clean-aur: ## Remove makepkg output from packaging/aur/
	find $(AUR_SRC) $(AUR_SRC_GIT) -mindepth 1 -maxdepth 1 ! -name PKGBUILD -exec rm -rf {} +

distclean: clean-flatpak clean-aur ## Remove every build directory and dist/
	rm -rf $(BUILD_DIR) $(DEBUG_DIR) dist
